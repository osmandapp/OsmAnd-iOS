//
//  OATrackMenuAppearanceHudViewController.mm
//  OsmAnd
//
//  Created by Skalii on 25.09.2021.
//  Copyright (c) 2021 OsmAnd. All rights reserved.
//

#import "OATrackMenuAppearanceHudViewController.h"
#import "OATableViewCustomFooterView.h"
#import "OAFoldersCollectionView.h"
#import "OASlider.h"
#import "OAAppData.h"
#import "OASimpleTableViewCell.h"
#import "OASwitchTableViewCell.h"
#import "OAValueTableViewCell.h"
#import "OARightIconTableViewCell.h"
#import "OACollectionSingleLineTableViewCell.h"
#import "OAColorCollectionHandler.h"
#import "OATextLineViewCell.h"
#import "OASegmentSliderTableViewCell.h"
#import "OASegmentedControlCell.h"
#import "OADividerCell.h"
#import "Localization.h"
#import "OAColors.h"
#import "OAGPXDatabase.h"
#import "OASavingTrackHelper.h"
#import "OAAutoObserverProxy.h"
#import "OAGPXAppearanceCollection.h"
#import "OsmAndApp.h"
#import "OAMapPanelViewController.h"
#import "OAMapViewController.h"
#import "OAMapLayers.h"
#import "OAIAPHelper.h"
#import "OAProducts.h"
#import "OAPluginPopupViewController.h"
#import "OARouteStatisticsHelper.h"
#import "OAConcurrentCollections.h"
#import "OASizes.h"
#import "GeneratedAssetSymbols.h"
#import "OAMapSettingsTerrainParametersViewController.h"
#import "OAColoringType.h"
#import "OsmAnd_Maps-Swift.h"
#import <DGCharts/DGCharts-Swift.h>
#import "OsmAndSharedWrapper.h"

static const NSInteger kColorsSection = 1;
static NSString * const kSpeedRangeKey = @"speed_range";

@interface OABackupGpx : NSObject

@property (nonatomic) NSInteger color;
@property (nonatomic) BOOL showStartFinish;
@property (nonatomic) CGFloat verticalExaggerationScale;
@property (nonatomic) NSInteger elevationMeters;
@property (nonatomic) BOOL joinSegments;
@property (nonatomic) BOOL showArrows;
@property (nonatomic) OASGpxLineStyleType *lineStyle;
@property (nonatomic) NSString *width;
@property (nonatomic) NSString *coloringType;
@property (nonatomic) NSString *gradientPaletteName;
@property (nonatomic) EOAGpxSplitType splitType;
@property (nonatomic) EOAGPX3DLineVisualizationByType visualization3dByType;
@property (nonatomic) EOAGPX3DLineVisualizationWallColorType visualization3dWallColorType;
@property (nonatomic) EOAGPX3DLineVisualizationPositionType visualization3dPositionType;

@property (nonatomic) double splitInterval;

@end

@implementation OABackupGpx

@end


@implementation OATrackAppearanceItem

- (instancetype)initWithColoringType:(OAColoringType *)coloringType
                               title:(NSString *)title
                            attrName:(NSString *)attrName
                         isAvailable:(BOOL)isAvailable
                           isEnabled:(BOOL)isEnabled
{
    self = [super init];
    if (self)
    {
        _coloringType = coloringType;
        _title = title;
        _attrName = attrName;
        _isAvailable = isAvailable;
        _isEnabled = isEnabled;
    }
    return self;
}

@end

@interface OATrackMenuAppearanceHudViewController() <UITableViewDelegate, UITableViewDataSource, UIScrollViewDelegate, UIColorPickerViewControllerDelegate, OAColorPickerViewControllerDelegate, OAColorsCollectionCellDelegate, ColorCollectionViewControllerDelegate, OACollectionTableViewCellDelegate>

@property (weak, nonatomic) IBOutlet UILabel *titleView;
@property (weak, nonatomic) IBOutlet UIImageView *titleIconView;

@property (weak, nonatomic) IBOutlet UIView *doneButtonContainerView;
@property (weak, nonatomic) IBOutlet UIButton *doneButton;

@property (strong, nonatomic) IBOutlet NSLayoutConstraint *doneButtonTrailingConstraint;
@property (strong, nonatomic) IBOutlet NSLayoutConstraint *bottomSeparatorTopConstraint;

@property (nonatomic) OATrackMenuViewControllerState *reopeningTrackMenuState;
@property (nonatomic) BOOL forceHiding;
@property (nonatomic) OsmAndAppInstance app;
@property (nonatomic) OAGPXAppearanceCollection *appearanceCollection;
@property (nonatomic) OASPaletteItemSolid *baseColorItem;
@property (nonatomic) OASPaletteItemSolid *selectedColorItem;
@property (nonatomic) OABackupGpx *backupGpxItem;
@property (nonatomic) OASPaletteItemGradient *selectedPaletteColorItem;
@property (nonatomic) NSIndexPath *colorsCollectionIndexPath;
@property (nonatomic) OAConcurrentArray<OASPaletteItemGradient *> *sortedPaletteColorItems;
@property (nonatomic) NSIndexPath *paletteLegendIndexPath;
@property (nonatomic) NSArray<OAGPXTableSectionData *> *tableData;

@end

@implementation OATrackMenuAppearanceHudViewController
{
    OATrackAppearanceItem *_selectedItem;
    OASGpxTrackAnalysis *_recordingSpeedAnalysis;
    OAAutoObserverProxy *_recordingObserver;
    NSArray<OATrackAppearanceItem *> *_availableColoringTypes;

    NSMutableArray<OASPaletteItemSolid *> *_sortedColorItems;
    NSIndexPath *_editColorIndexPath;
    OASPaletteItemSolid *_addedColorItemOnMac;

    OAGPXTrackWidth *_selectedWidth;
    NSArray<NSString *> *_customWidthValues;

    OAGPXTrackSplitInterval *_selectedSplit;

    NSMutableArray<OABackupGpx *> *_backupGpxItems;

    OAAppSettings *_settings;
    
    NSInteger _widthDataSectionIndex;
    NSInteger _lineStyleDataSectionIndex;
    NSInteger _track3DDataSectionIndex;
    NSInteger _splitDataSectionIndex;
    
    NSArray<OASGpxDataItem *> *_wholeFolderTracks;
    LeftIconRightStackTitleDescriptionButtonView *_trackView3DEmptyView;
    
    NSString *_selectedRouteAttributesString;

    BOOL _dataItemPersisted;
}

- (instancetype)initWithGpx:(OASTrackItem *)gpx state:(OATrackMenuViewControllerState *)state analysis:(OASGpxTrackAnalysis *)analysis {
    self = [super initWithGpx:gpx analysis:analysis];
    if (self)
    {
        _reopeningTrackMenuState = state;
    }
    return self;
}

- (instancetype)initWithGpx:(OASTrackItem *)gpx tracks:(NSArray<OASGpxDataItem *> *)tracks state:(OATrackMenuViewControllerState *)state {
    self = [super initWithGpx:gpx];
    if (self)
    {        
        _wholeFolderTracks = tracks;
        _reopeningTrackMenuState = state;
        [self setOldValues];
    }
    return self;
}

- (NSString *)getNibName
{
    return @"OATrackMenuAppearanceHudViewController";
}

- (void)commonInit
{
    _app = [OsmAndApp instance];
    _settings = [OAAppSettings sharedManager];
    _appearanceCollection = [OAGPXAppearanceCollection sharedInstance];
    _sortedPaletteColorItems = [[OAConcurrentArray alloc] init];

    _dataItemPersisted = self.gpx.isShowCurrentTrack || self.gpx.dataItem != nil;
    if (!self.gpx.isShowCurrentTrack && !self.gpx.dataItem)
    {
        OAGPXDatabase *gpxDb = [OAGPXDatabase sharedDb];
        OASGpxDataItem *dataItem = [gpxDb getGPXItem:self.gpx.path];
        if (dataItem)
        {
            _dataItemPersisted = YES;
        }
        else
        {
            OASKFile *file = self.gpx.getFile ?: [[OASKFile alloc] initWithFilePath:self.gpx.path];
            dataItem = [[OASGpxDataItem alloc] initWithFile:file];
            OASGpxFile *gpxFile = [OASGpxUtilities.shared loadGpxFileFile:file];
            if (gpxFile && !gpxFile.error)
                [dataItem readGpxParamsGpxFile:gpxFile];
        }
        self.gpx.dataItem = dataItem;
    }
    
    BOOL hasColoringType = [self getGPXColoringType].length > 0;
    NSString *coloringType = [self getGPXColoringType];

    OAColoringType *type = hasColoringType
        ? [OAColoringType getNonNullTrackColoringTypeByName:coloringType]
        : OAColoringType.TRACK_SOLID;
    
    _selectedRouteAttributesString = [type isRouteInfoAttribute] ? [type getName:coloringType] : nil;

    [self setOldValues];
    [self updateAllValues];

    if (self.isCurrentTrack)
    {
        OASavingTrackHelper *recorder = OASavingTrackHelper.sharedInstance;
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(onRecordingAnalysisChanged:) name:OARecordingTrackAnalysisUpdatedNotification object:recorder];
        _recordingObserver = [[OAAutoObserverProxy alloc] initWith:self withHandler:@selector(onRecordingAnalysisChanged:) andObserve:self.app.trackRecordingObservable];
    }
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(onProfileSettingSet:) name:kNotificationSetProfileSetting object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(productPurchased:)
                                                 name:OAIAPProductPurchasedNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(productsRestored:)
                                                 name:OAIAPProductsRestoredNotification
                                               object:nil];
}

- (void)dealloc
{
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (void)setOldValues
{
    _backupGpxItem = [[OABackupGpx alloc] init];
    _backupGpxItem.showArrows = [self getGPXShowArrows];
    _backupGpxItem.lineStyle = [self savedLineStyle];
    _backupGpxItem.showStartFinish = [self getGPXShowStartFinish];
    _backupGpxItem.verticalExaggerationScale = [self getGPXVerticalExaggerationScale];
    _backupGpxItem.elevationMeters = [self getGPXElevationMeters];
    _backupGpxItem.visualization3dByType = [self getGPXVisualization3dByType];
    _backupGpxItem.visualization3dWallColorType = [self getGPXVisualization3dWallColorType];
    _backupGpxItem.visualization3dPositionType = [self getGPXVisualizationPositionType];
    _backupGpxItem.coloringType = [self getGPXColoringType];
    _backupGpxItem.gradientPaletteName = [self getGPXGradientPaletteName];
    _backupGpxItem.color = [self getGPXColor];
    _backupGpxItem.width = [self getGPXWidth];
    _backupGpxItem.splitType = [self getGPXSplitType];
    _backupGpxItem.splitInterval = [self getGPXSplitInterval];
    _backupGpxItem.joinSegments = [self getGPXShowJoinSegments];
    
    if (_wholeFolderTracks)
    {
        _backupGpxItems = [NSMutableArray array];
        for (OASGpxDataItem *track in _wholeFolderTracks)
        {
            OABackupGpx *backupItem = [[OABackupGpx alloc] init];
            backupItem.showArrows = track.showArrows;
            backupItem.showStartFinish = track.showStartFinish;
            backupItem.verticalExaggerationScale = track.verticalExaggerationScale;
            backupItem.elevationMeters = track.elevationMeters;
            backupItem.visualization3dByType = track.visualization3dByType;
            backupItem.visualization3dWallColorType = track.visualization3dWallColorType;
            backupItem.visualization3dPositionType = track.visualization3dPositionType;
            backupItem.coloringType = track.coloringType;
            backupItem.gradientPaletteName = track.gradientPaletteName;
            backupItem.color = track.color;
            backupItem.width = track.width;
            backupItem.splitType = track.splitType;
            backupItem.splitInterval = track.splitInterval;
            backupItem.joinSegments = track.joinSegments;
            [_backupGpxItems addObject:backupItem];
        }
    }
}

- (void) restoreOldValues
{
    if (self.isCurrentTrack)
    {
        [self.settings.currentTrackWidth set:_backupGpxItem.width];
        [self.settings.currentTrackShowArrows set:_backupGpxItem.showArrows];
        [self.settings.currentTrackLineStyle set:_backupGpxItem.lineStyle.typeName];
        [self.settings.currentTrackShowStartFinish set:_backupGpxItem.showStartFinish];
        [self.settings.currentTrackIsJoinSegments set:_backupGpxItem.joinSegments];
        [self.settings.currentTrackVerticalExaggerationScale set:_backupGpxItem.verticalExaggerationScale];
        [self.settings.currentTrackElevationMeters set:(int)_backupGpxItem.elevationMeters];
        [self.settings.currentTrackVisualization3dByType set:(int)_backupGpxItem.visualization3dByType];
        [self.settings.currentTrackVisualization3dWallColorType set:(int)_backupGpxItem.visualization3dWallColorType];
        [self.settings.currentTrackVisualization3dPositionType set:(int)_backupGpxItem.visualization3dPositionType];
        
        [self.settings.currentTrackColoringType set:_backupGpxItem.coloringType.length > 0
                ? [OAColoringType getNonNullTrackColoringTypeByName:_backupGpxItem.coloringType]
                : OAColoringType.TRACK_SOLID];
        [self.settings.currentTrackColor set:(int)_backupGpxItem.color];
       
        
        [self.doc setWidthWidth:_backupGpxItem.width];
        [self.doc setShowArrowsShowArrows:_backupGpxItem.showArrows];
        [self.doc setLineStyleTypeLineStyleType:_backupGpxItem.lineStyle.typeName];
        [self.doc setShowStartFinishShowStartFinish:_backupGpxItem.showStartFinish];
        // setVerticalExaggerationScale -> setAdditionalExaggerationAdditionalExaggeration (SharedLib)
        [self.doc setAdditionalExaggerationAdditionalExaggeration:_backupGpxItem.verticalExaggerationScale];
        [self.doc setElevationMetersElevation:_backupGpxItem.elevationMeters];
        [self.doc set3DVisualizationTypeVisualizationType:[OAGPXDatabase lineVisualizationByTypeNameForType:(EOAGPX3DLineVisualizationByType)_backupGpxItem.visualization3dByType]];
        
        [self.doc set3DWallColoringTypeTrackWallColoringType:[OAGPXDatabase lineVisualizationWallColorTypeNameForType:(EOAGPX3DLineVisualizationWallColorType)_backupGpxItem.visualization3dWallColorType]];
        
        [self.doc set3DLinePositionTypeTrackLinePositionType:[OAGPXDatabase lineVisualizationPositionTypeNameForType:(EOAGPX3DLineVisualizationPositionType)_backupGpxItem.visualization3dPositionType]];
        
        [self.doc setColoringTypeColoringType:_backupGpxItem.coloringType];
        
        [self.doc setGradientColorPaletteGradientColorPaletteName:_backupGpxItem.gradientPaletteName];

        OASInt *color = [[OASInt alloc] initWithInt:(int)_backupGpxItem.color];
        [self.doc setColorColor:color];
        [self.doc setJoinSegmentIsJoinSegment:_backupGpxItem.joinSegments];
    }
    else
    {
        self.gpx.showArrows = _backupGpxItem.showArrows;
        [[self gpxLayer] setPreviewLineStyle:nil forPath:self.gpx.path];
        self.gpx.showStartFinish = _backupGpxItem.showStartFinish;
        self.gpx.verticalExaggerationScale = _backupGpxItem.verticalExaggerationScale;
        self.gpx.elevationMeters = _backupGpxItem.elevationMeters;
        self.gpx.visualization3dByType = _backupGpxItem.visualization3dByType;
        self.gpx.visualization3dWallColorType = _backupGpxItem.visualization3dWallColorType;
        self.gpx.visualization3dPositionType = _backupGpxItem.visualization3dPositionType;
        
        self.gpx.coloringType = _backupGpxItem.coloringType;
        self.gpx.gradientPaletteName = _backupGpxItem.gradientPaletteName;
        self.gpx.color = _backupGpxItem.color;
        self.gpx.width = _backupGpxItem.width;
        self.gpx.splitType = _backupGpxItem.splitType;
        self.gpx.splitInterval = _backupGpxItem.splitInterval;
        self.gpx.joinSegments = _backupGpxItem.joinSegments;
    }
    
    if (_wholeFolderTracks)
    {
        for (int i = 0; i < _wholeFolderTracks.count; i++)
        {
            OASGpxDataItem *track = _wholeFolderTracks[i];
            OABackupGpx *bakupItem = _backupGpxItems[i];
            track.showArrows = bakupItem.showArrows;
            track.showStartFinish = bakupItem.showStartFinish;
            track.verticalExaggerationScale = bakupItem.verticalExaggerationScale;
            track.elevationMeters = bakupItem.elevationMeters;
            track.visualization3dByType = bakupItem.visualization3dByType;
            track.visualization3dWallColorType = bakupItem.visualization3dWallColorType;
            track.visualization3dPositionType = bakupItem.visualization3dPositionType;
            track.coloringType = bakupItem.coloringType;
            track.gradientPaletteName = bakupItem.gradientPaletteName;
            track.color = bakupItem.color;
            track.width = bakupItem.width;
            track.splitType = bakupItem.splitType;
            track.splitInterval = bakupItem.splitInterval;
            track.joinSegments = bakupItem.joinSegments;
        }
    }
}

- (int)getGPXColor
{
    return self.isCurrentTrack
    ? [self.doc getColorDefColor:nil].intValue
    : (int)self.gpx.color;
}

- (NSString *)getGPXColoringType
{
    return self.isCurrentTrack
    ? self.doc.getColoringType
    : self.gpx.coloringType;
}

- (NSString *)getGPXGradientPaletteName
{
    return self.isCurrentTrack
    ? [self.doc getGradientColorPalette]
    : self.gpx.gradientPaletteName;
}

- (NSString *)getGPXWidth
{
    return self.isCurrentTrack
    ? [self.doc getWidthDefaultWidth:nil]
    : self.gpx.width;
}

- (float)getGPXVerticalExaggerationScale
{
    return self.isCurrentTrack
    ? [self.doc getAdditionalExaggeration]
    : self.gpx.verticalExaggerationScale;
}


- (EOAGpxSplitType)getGPXSplitType
{
    return self.isCurrentTrack
    ? [OAGPXDatabase splitTypeByName:[self.doc getSplitType]] 
    : self.gpx.splitType;
}

- (float)getGPXSplitInterval
{
    return self.isCurrentTrack
    ? [self.doc getSplitInterval]
    : self.gpx.splitInterval;
}

- (BOOL)getGPXShowArrows
{
    return self.isCurrentTrack
    ? [self.doc isShowArrows]
    : self.gpx.showArrows;
}

- (OAGPXLayer *)gpxLayer
{
    return self.mapViewController.mapLayers.gpxMapLayer;
}

- (OASGpxLineStyleType *)savedLineStyle
{
    return [[GPXDataItemGPXFileWrapper alloc] initWithGpxDataItem:self.gpx.dataItem gpxFile:self.doc].lineStyle;
}

- (OASGpxLineStyleType *)gpxLineStyle
{
    return [[self gpxLayer] previewLineStyleForPath:self.gpx.path] ?: [self savedLineStyle];
}

- (void)previewLineStyle:(OASGpxLineStyleType *)lineStyle
{
    [[self gpxLayer] setPreviewLineStyle:lineStyle == _backupGpxItem.lineStyle ? nil : lineStyle forPath:self.gpx.path];
}

- (BOOL)isLineStyleAvailable
{
    return [_selectedItem.coloringType isTrackSolid] && [self getGPXVisualization3dByType] == EOAGPX3DLineVisualizationByTypeNone;
}

- (OASGpxLineStyleType *)drawnLineStyle
{
    return [self isLineStyleAvailable] ? [self gpxLineStyle] : OASGpxLineStyleType.solid;
}

- (BOOL)getGPXShowStartFinish
{
    return self.isCurrentTrack
    ? [self.doc isShowStartFinish]
    : self.gpx.showStartFinish;
}

- (BOOL)getGPXShowJoinSegments
{
    return self.isCurrentTrack
    ? [self.doc isJoinSegments]
    : self.gpx.joinSegments;
}

- (float)getGPXElevationMeters
{
    return self.isCurrentTrack
    ? [self.doc getElevationMeters]
    : self.gpx.elevationMeters;
}

- (EOAGPX3DLineVisualizationByType)getGPXVisualization3dByType
{
    return self.isCurrentTrack
    ? [OAGPXDatabase lineVisualizationByTypeForName:self.doc.get3DVisualizationType]
    : self.gpx.visualization3dByType;
}

- (EOAGPX3DLineVisualizationWallColorType)getGPXVisualization3dWallColorType
{
    return self.isCurrentTrack
    ? [OAGPXDatabase lineVisualizationWallColorTypeForName:self.doc.get3DWallColoringType]
    : self.gpx.visualization3dWallColorType;
}

- (EOAGPX3DLineVisualizationPositionType)getGPXVisualizationPositionType
{
    return self.isCurrentTrack
    ? [OAGPXDatabase lineVisualizationPositionTypeForName:self.doc.get3DLinePositionType]
    : self.gpx.visualization3dPositionType;
}

- (void)updateAllValues
{
    _selectedColorItem = [_appearanceCollection getColorItemWithValue:[self getGPXColor]];
    if (!_selectedColorItem)
        _selectedColorItem = [_appearanceCollection defaultLineColorItem];
    _sortedColorItems = [NSMutableArray arrayWithArray:[_appearanceCollection getAvailableColorsSortingByLastUsed]];
    _baseColorItem = _selectedColorItem;

    OAColoringType *currentType = [OAColoringType getNonNullTrackColoringTypeByName:[self getGPXColoringType]];
    OASGradientPaletteCategory *paletteCategory = [[currentType toGradientScaleType] toPaletteCategory];
    NSArray<OASPaletteItemGradient *> *paletteItems = paletteCategory ? [[GradientPaletteHelper shared] paletteItemsWithCategory:paletteCategory sortMode:OASPaletteSortMode.lastUsedTime] : @[];
    [_sortedPaletteColorItems replaceAllWithObjectsSync:paletteItems];
    _selectedPaletteColorItem = paletteCategory ? [[GradientPaletteHelper shared] paletteItemOrDefaultWithCategory:paletteCategory name:[self getGPXGradientPaletteName]] : nil;
    if (!_selectedPaletteColorItem)
        _selectedPaletteColorItem = paletteItems.firstObject;

    _selectedWidth = [_appearanceCollection getWidthForValue:[self getGPXWidth]];
    if (!_selectedWidth)
        _selectedWidth = [OAGPXTrackWidth getDefault];

    _selectedSplit = [_appearanceCollection getSplitIntervalForType:[self getGPXSplitType]];
    if ([self getGPXSplitInterval] > 0 && [self getGPXSplitType] != EOAGpxSplitTypeNone)
    {
        float splitInterval = [self getGPXSplitInterval];
        NSInteger indexOfValue = [_selectedSplit.values indexOfObject:@(splitInterval)];
        if (indexOfValue != NSNotFound && _selectedSplit.titles.count > indexOfValue)
        {
            _selectedSplit.customValue = _selectedSplit.titles[indexOfValue];
        } else {
            NSLog(@"splitInterval indexOfValue is wrong: %ld | _selectedSplit.values: %lu",
                  (long)indexOfValue,
                  (unsigned long)[_selectedSplit.values count]);
        }
    }

    NSMutableArray<OATrackAppearanceItem *> *items = [NSMutableArray array];
    for (OAColoringType *coloringType in [OAColoringType getTrackColoringTypes])
    {
        if ([coloringType isRouteInfoAttribute])
            continue;

        BOOL isAvailable = [coloringType isAvailableInSubscription];

        BOOL isEnabled = [coloringType isAvailableForDrawingTrack:self.doc attributeName:nil];
        OATrackAppearanceItem *item = [[OATrackAppearanceItem alloc] initWithColoringType:coloringType
                                                                                    title:coloringType.title
                                                                                 attrName:nil
                                                                                 isAvailable:isAvailable
                                                                                 isEnabled:isEnabled];
        [items addObject:item];

        if (currentType == coloringType)
            _selectedItem = item;
    }

    NSArray<NSString *> *attributes = [OARouteStatisticsHelper getRouteStatisticAttrsNames:YES];
    for (NSString *attribute in attributes)
    {
        BOOL isAvailable = [OAColoringType.ATTRIBUTE isAvailableInSubscription];
     
        BOOL isEnabled = [OAColoringType.ATTRIBUTE isAvailableForDrawingTrack:self.doc attributeName:attribute];
        OATrackAppearanceItem *item = [[OATrackAppearanceItem alloc] initWithColoringType:OAColoringType.ATTRIBUTE
                                                                                    title:OALocalizedString([NSString stringWithFormat:@"%@_name", attribute])
                                                                                 attrName:attribute
                                                                              isAvailable:isAvailable
                                                                                isEnabled:isEnabled];
        [items addObject:item];

        if ([currentType isRouteInfoAttribute] && [[self getGPXColoringType] isEqualToString:attribute])
            _selectedItem = item;
    }

    _availableColoringTypes = items;

    NSMutableArray *customWidthValues = [NSMutableArray array];
    for (NSInteger i = [OAGPXTrackWidth getCustomTrackWidthMin]; i <= [OAGPXTrackWidth getCustomTrackWidthMax]; i++)
    {
        [customWidthValues addObject:[NSString stringWithFormat:@"%li", i]];
    }
    _customWidthValues = customWidthValues;
}

- (void)viewDidLoad
{
    [super viewDidLoad];

    self.tableView.delegate = self;
    self.tableView.dataSource = self;
    self.tableView.sectionHeaderHeight = 36.;
    self.tableView.sectionFooterHeight = 0.001;
    [self.tableView registerClass:OATableViewCustomFooterView.class
        forHeaderFooterViewReuseIdentifier:[OATableViewCustomFooterView getCellIdentifier]];
    [self.tableView registerNib:[UINib nibWithNibName:[OAButtonTableViewCell getCellIdentifier] bundle:nil] forCellReuseIdentifier:[OAButtonTableViewCell getCellIdentifier]];
    [self.tableView registerNib:[UINib nibWithNibName:[OACollectionSingleLineTableViewCell getCellIdentifier] bundle:nil]
         forCellReuseIdentifier:[OACollectionSingleLineTableViewCell getCellIdentifier]];
    [self.tableView registerNib:[UINib nibWithNibName:GradientChartCell.reuseIdentifier bundle:nil] forCellReuseIdentifier:GradientChartCell.reuseIdentifier];
    [self.tableView registerClass:[UITableViewCell class] forCellReuseIdentifier:[UITableViewCell getCellIdentifier]];
}

- (void)viewWillAppear:(BOOL)animated
{
    [super viewWillAppear:animated];

    if ([self isSelectedTypeSolid])
    {
        if (_colorsCollectionIndexPath)
        {
            [self.tableView reloadRowsAtIndexPaths:@[_colorsCollectionIndexPath] withRowAnimation:UITableViewRowAnimationNone];
            
            OACollectionSingleLineTableViewCell *colorCell = [self.tableView cellForRowAtIndexPath:_colorsCollectionIndexPath];
            NSIndexPath *selectedIndexPath = [[colorCell getCollectionHandler] getSelectedIndexPath];
            if (selectedIndexPath.row != NSNotFound && ![colorCell.collectionView.indexPathsForVisibleItems containsObject:selectedIndexPath])
            {
                [colorCell.collectionView scrollToItemAtIndexPath:selectedIndexPath
                                                 atScrollPosition:UICollectionViewScrollPositionCenteredHorizontally
                                                         animated:YES];
            }
        }
    }
    [self scrollToSectionIfNeeded];
}

- (void)viewDidAppear:(BOOL)animated
{
    [super viewDidAppear:animated];
    [self checkColoringAvailability];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection
{
    [super traitCollectionDidChange:previousTraitCollection];
    
    if ([self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection])
        [self.doneButton addBlurEffect:[ThemeManager shared].isLightTheme cornerRadius:12. padding:0.];
}

- (void)applyLocalization
{
    [self.titleView setText:OALocalizedString(@"shared_string_appearance")];
}

- (void)scrollToSectionIfNeeded
{
    if (_reopeningTrackMenuState.scrollToSectionIndex != -1 && self.tableView.numberOfSections >= _reopeningTrackMenuState.scrollToSectionIndex)
    {
        [self.tableView scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:_reopeningTrackMenuState.scrollToSectionIndex] atScrollPosition:UITableViewScrollPositionTop animated:NO];
        _reopeningTrackMenuState.scrollToSectionIndex = -1;
    }
}

- (OAGPXTableCellData *) generateDescriptionCellData:(NSString *)key description:(NSString *)description
{
    return [OAGPXTableCellData withData:@{
            kTableKey: key,
            kCellType: [OATextLineViewCell getCellIdentifier],
            kCellTitle: description
    }];
}

- (void)setupView
{
    self.titleIconView.image = [UIImage templateImageNamed:ACImageNameIcCustomAppearance];
    self.titleIconView.tintColor = [UIColor colorNamed:ACColorNameIconColorSecondary];

    [self.doneButton addBlurEffect:[ThemeManager shared].isLightTheme cornerRadius:12. padding:0.];
    [self.doneButton setAttributedTitle:
                    [[NSAttributedString alloc] initWithString:OALocalizedString(@"shared_string_done")
                                                    attributes:@{ NSFontAttributeName:[UIFont scaledBoldSystemFontOfSize:17.] }]
                               forState:UIControlStateNormal];
}

- (OAGPXTableCellData *)generateGridCellData
{
    return [OAGPXTableCellData withData:@{
        kTableKey: @"color_grid",
        kCellType: [OACollectionSingleLineTableViewCell getCellIdentifier]
    }];
}

- (OAGPXTableCellData *)generateDescriptionCellData
{
    if ([self isSelectedTypeSpeed] && self.gradientAnalysis)
    {
        NSArray<NSString *> *headlines = [GradientFormatter speedHeadlinesWithAnalysis:self.gradientAnalysis profileSpeed:self.legendProfileSpeed];
        if (headlines.count == 2)
        {
            NSString *format = OALocalizedString(@"ltr_or_rtl_combine_via_colon");
            return [OAGPXTableCellData withData:@{
                kTableKey: kSpeedRangeKey,
                kCellType: [OAValueTableViewCell getCellIdentifier],
                kCellTitle: [NSString stringWithFormat:format, OALocalizedString(@"shared_string_min"), headlines.firstObject],
                kTableValues: @{@"string_value": [NSString stringWithFormat:format, OALocalizedString(@"shared_string_max"), headlines.lastObject]}
            }];
        }
    }
    if ([self isSelectedTypeAttribute])
        return [self generateDescriptionCellData:@"color_attribute_description" description:OALocalizedString(@"white_color_undefined")];
    return nil;
}

- (OAGPXTableCellData *) generateAllColorsCellData
{
    return [OAGPXTableCellData withData:@{
        kTableKey: @"allColors",
        kCellType: [OASimpleTableViewCell getCellIdentifier],
        kCellTitle: OALocalizedString(@"shared_string_all_colors"),
        kCellTintColor: [UIColor colorNamed:ACColorNameIconColorActive]
    }];
}

- (OAGPXTableCellData *)generatePaletteNameCellData
{
    return [OAGPXTableCellData withData:@{
        kTableKey: @"paletteName",
        kCellType: [OASimpleTableViewCell getCellIdentifier],
        kCellTitle: _selectedPaletteColorItem.displayName ?: @"",
        kCellTintColor: UIColorFromRGB(color_extra_text_gray)
    }];
}

- (UIMenu *)createMenuForKey:(NSString *)key button:(UIButton *)button
{
    if ([key isEqualToString:@"visualization_3d_visualized_by"])
        return [self createVisualizedByMenuForCellButton:button];
    else if ([key isEqualToString:@"visualization_3d_wall_color"])
        return [self createWallColorMenuForCellButton:button];
    else if ([key isEqualToString:@"visualization_3d_track_line"])
        return [self createTrackLineMenuForCellButton:button];
    else if ([key isEqualToString:@"color_title"])
        return [self createColoringMenuForCellButton:button];
    NSAssert(NO, @"createMenuForKey key is not implemented");
    return nil;
}

- (void) configureVisualization3dByType:(EOAGPX3DLineVisualizationByType)type
{
    if ([self getGPXVisualization3dByType] == EOAGPX3DLineVisualizationByTypeFixedHeight)
    {
        if (self.isCurrentTrack)
            [self.doc setAdditionalExaggerationAdditionalExaggeration:kGpxExaggerationDefScale];
        else
            self.gpx.verticalExaggerationScale = kGpxExaggerationDefScale;
    }

    if (_wholeFolderTracks)
    {
        for (OASGpxDataItem *track in _wholeFolderTracks)
            track.visualization3dByType = type;
    }

    if (self.isCurrentTrack)
    {
        [self.doc set3DVisualizationTypeVisualizationType:[OAGPXDatabase lineVisualizationByTypeNameForType:(EOAGPX3DLineVisualizationByType)type]];
        
        [[_app updateRecTrackOnMapObservable] notifyEvent];
    }
    else
    {
        self.gpx.visualization3dByType = type;
        [[_app updateGpxTracksOnMapObservable] notifyEvent];
    }
    [self reloadTableWithAnimation];
}

- (void)configureVisualization3dWallColorType:(EOAGPX3DLineVisualizationWallColorType)type
{
    if (_wholeFolderTracks)
    {
        for (OASGpxDataItem *track in _wholeFolderTracks)
            track.visualization3dWallColorType = type;
    }

    if (self.isCurrentTrack)
    {
        [self.doc set3DWallColoringTypeTrackWallColoringType:[OAGPXDatabase lineVisualizationWallColorTypeNameForType:(EOAGPX3DLineVisualizationWallColorType)type]];
        
        [[_app updateRecTrackOnMapObservable] notifyEvent];
    }
    else
    {
        self.gpx.visualization3dWallColorType = type;
        
        [[_app updateGpxTracksOnMapObservable] notifyEvent];
    }
    [self reloadTableWithAnimation];
}

- (void)configureVisualizationPositionColorType:(EOAGPX3DLineVisualizationPositionType)type
{
    if (_wholeFolderTracks)
    {
        for (OASGpxDataItem *track in _wholeFolderTracks)
            track.visualization3dPositionType = type;
    }

    if (self.isCurrentTrack)
    {
        [self.doc set3DLinePositionTypeTrackLinePositionType:[OAGPXDatabase lineVisualizationPositionTypeNameForType:(EOAGPX3DLineVisualizationPositionType)type]];
        [[_app updateRecTrackOnMapObservable] notifyEvent];
    }
    else
    {
        self.gpx.visualization3dPositionType = type;
        [[_app updateGpxTracksOnMapObservable] notifyEvent];
    }
    [self reloadTableWithAnimation];
}

- (void)configureVerticalExaggerationScale:(CGFloat)scale
{
    if (_wholeFolderTracks)
    {
        for (OASGpxDataItem *track in _wholeFolderTracks)
            track.verticalExaggerationScale = scale;
    }

    if (self.isCurrentTrack)
    {
        [self.doc setAdditionalExaggerationAdditionalExaggeration:scale];
        [[_app updateRecTrackOnMapObservable] notifyEvent];
    }
    else
    {
        self.gpx.verticalExaggerationScale = scale;
        [[_app updateGpxTracksOnMapObservable] notifyEvent];
    }
    [self reloadTableWithAnimation];
}

- (void)configureElevationMeters:(NSInteger)meters
{
    if (_wholeFolderTracks)
    {
        for (OASGpxDataItem *track in _wholeFolderTracks)
            track.elevationMeters = meters;
    }
    
    if (self.isCurrentTrack)
    {
        [self.doc setElevationMetersElevation:meters];
        [[_app updateRecTrackOnMapObservable] notifyEvent];
    }
    else
    {
        self.gpx.elevationMeters = meters;
        [[_app updateGpxTracksOnMapObservable] notifyEvent];
    }
    [self reloadTableWithAnimation];
}

- (void)reloadTableWithAnimation
{
    [self generateData];
    [UIView transitionWithView:self.tableView
                      duration:0.35f
                       options:UIViewAnimationOptionTransitionCrossDissolve
                    animations:^(void) {
        [self.tableView reloadData];
    } completion:nil];
}

- (UIMenu *)createVisualizedByMenuForCellButton:(UIButton *)button
{
    NSDictionary<NSNumber *, NSString *> *visualizationTypes = @{
        @(EOAGPX3DLineVisualizationByTypeNone): @"shared_string_none",
        @(EOAGPX3DLineVisualizationByTypeAltitude): @"altitude",
        @(EOAGPX3DLineVisualizationByTypeSpeed): @"shared_string_speed",
        @(EOAGPX3DLineVisualizationByTypeHeartRate): @"map_widget_ant_heart_rate",
        @(EOAGPX3DLineVisualizationByTypeBicycleCadence): @"map_widget_ant_bicycle_cadence",
        @(EOAGPX3DLineVisualizationByTypeBicyclePower): @"map_widget_ant_bicycle_power",
        @(EOAGPX3DLineVisualizationByTypeTemperatureA): @"map_settings_weather_temp_air",
        @(EOAGPX3DLineVisualizationByTypeTemperatureW): @"map_settings_weather_temp_water",
        @(EOAGPX3DLineVisualizationByTypeSpeedSensor): @"shared_string_speed",
        @(EOAGPX3DLineVisualizationByTypeFixedHeight): @"fixed_height"
    };
    
    NSDictionary<NSNumber *, NSString *> *dataKeys = @{
        @(EOAGPX3DLineVisualizationByTypeHeartRate): OASPointAttributes.sensorTagHeartRate,
        @(EOAGPX3DLineVisualizationByTypeBicycleCadence): OASPointAttributes.sensorTagCadence,
        @(EOAGPX3DLineVisualizationByTypeBicyclePower): OASPointAttributes.sensorTagBikePower,
        @(EOAGPX3DLineVisualizationByTypeTemperatureA): OASPointAttributes.sensorTagTemperatureA,
        @(EOAGPX3DLineVisualizationByTypeTemperatureW): OASPointAttributes.sensorTagTemperatureW,
        @(EOAGPX3DLineVisualizationByTypeSpeedSensor): OASPointAttributes.sensorTagSpeed
    };
    
    NSMutableArray<UIAction *> *sensorActions = [NSMutableArray array];
    UIAction *noneAction;
    UIAction *fixedHeightAction;
    
    EOAGPX3DLineVisualizationByType visualization3dByType = [self getGPXVisualization3dByType];
    
    __weak __typeof(self) weakSelf = self;
    for (NSNumber *type in visualizationTypes.allKeys)
    {
        int typeValue = type.intValue;
        NSString *title = OALocalizedString(visualizationTypes[type]);
        NSString *dataKey = dataKeys[type];
        if (dataKey && ![self hasValidDataForKey:dataKey])
            continue;
        
        UIAction *action = [UIAction actionWithTitle:title image:nil identifier:nil handler:^(__kindof UIAction * _Nonnull action) {
            [weakSelf configureVisualization3dByType:(EOAGPX3DLineVisualizationByType)type.intValue];
        }];
        
        if (visualization3dByType == typeValue)
        {
            action.state = UIMenuElementStateOn;
        }
        
        if (typeValue == EOAGPX3DLineVisualizationByTypeNone)
            noneAction = action;
        else if (typeValue == EOAGPX3DLineVisualizationByTypeFixedHeight)
            fixedHeightAction = action;
        else
            [sensorActions addObject:action];
    }
    
    NSString *selectedTitle = visualizationTypes[@(visualization3dByType)];
    return [self createChevronMenu:OALocalizedString(selectedTitle)
                            button:button
                      menuElements:@[@[noneAction], sensorActions, @[fixedHeightAction]]];
}

- (UIMenu *)createWallColorMenuForCellButton:(UIButton *)button
{
    NSDictionary<NSNumber *, NSString *> *wallColorTypes = @{
        @(EOAGPX3DLineVisualizationWallColorTypeNone): @"shared_string_none",
        @(EOAGPX3DLineVisualizationWallColorTypeSolid): @"track_coloring_solid",
        @(EOAGPX3DLineVisualizationWallColorTypeDownwardGradient): @"downward_gradient",
        @(EOAGPX3DLineVisualizationWallColorTypeUpwardGradient): @"upward_gradient",
        @(EOAGPX3DLineVisualizationWallColorTypeAltitude): @"altitude",
        @(EOAGPX3DLineVisualizationWallColorTypeSlope): @"shared_string_slope",
        @(EOAGPX3DLineVisualizationWallColorTypeSpeed): @"shared_string_speed"
    };
    
    EOAGPX3DLineVisualizationWallColorType visualization3dWallColorType = [self getGPXVisualization3dWallColorType];
    
    NSMutableArray<UIAction *> *actions = [NSMutableArray array];
    __weak __typeof(self) weakSelf = self;
    for (NSNumber *type in wallColorTypes.allKeys)
    {
        NSString *title = OALocalizedString(wallColorTypes[type]);
        UIAction *action = [UIAction actionWithTitle:title image:nil identifier:nil handler:^(__kindof UIAction * _Nonnull action) {
            [weakSelf configureVisualization3dWallColorType:(EOAGPX3DLineVisualizationWallColorType)type.integerValue];
        }];
        
        if (visualization3dWallColorType == type.integerValue)
            action.state = UIMenuElementStateOn;
        
        [actions addObject:action];
    }
    
    NSArray<NSNumber *> *noneTypes = @[@(EOAGPX3DLineVisualizationWallColorTypeNone)];
    NSArray<NSNumber *> *colorTypes = @[@(EOAGPX3DLineVisualizationWallColorTypeSolid), @(EOAGPX3DLineVisualizationWallColorTypeDownwardGradient), @(EOAGPX3DLineVisualizationWallColorTypeUpwardGradient)];
    NSArray<NSNumber *> *dataTypes = @[@(EOAGPX3DLineVisualizationWallColorTypeAltitude), @(EOAGPX3DLineVisualizationWallColorTypeSlope), @(EOAGPX3DLineVisualizationWallColorTypeSpeed)];
    
    NSMutableArray<UIAction *> *colorActions = [NSMutableArray array];
    for (NSNumber *type in colorTypes)
    {
        [colorActions addObject:[actions objectAtIndex:[wallColorTypes.allKeys indexOfObject:type]]];
    }
    
    NSMutableArray<UIAction *> *dataActions = [NSMutableArray array];
    for (NSNumber *type in dataTypes)
    {
        [dataActions addObject:[actions objectAtIndex:[wallColorTypes.allKeys indexOfObject:type]]];
    }
    
    NSString *selectedTitle = wallColorTypes[@(visualization3dWallColorType)];
    
    NSMutableArray<UIAction *> *noneActions = [NSMutableArray array];
    NSNumber *firstNoneType = noneTypes.firstObject;
    
    if (firstNoneType)
    {
        NSUInteger index = [wallColorTypes.allKeys indexOfObject:firstNoneType];
        if (index != NSNotFound && index < actions.count)
        {
            UIAction *noneAction = actions[index];
            [noneActions addObject:noneAction];
        }
    }
    
    return [self createChevronMenu:OALocalizedString(selectedTitle)
                            button:button
                      menuElements:@[noneActions, colorActions, dataActions]];
}

- (UIMenu *)createTrackLineMenuForCellButton:(UIButton *)button
{
    NSMutableArray<UIMenuElement *> *menuElements = [NSMutableArray array];
    __weak __typeof(self) weakSelf = self;
    UIAction *top = [UIAction actionWithTitle:OALocalizedString(@"shared_string_top")
                                             image:nil
                                        identifier:nil
                                           handler:^(__kindof UIAction * _Nonnull action) {
        [weakSelf configureVisualizationPositionColorType:EOAGPX3DLineVisualizationPositionTypeTop];
    }];
    [menuElements addObject:top];

    UIAction *bottom = [UIAction actionWithTitle:OALocalizedString(@"shared_string_bottom")
                                          image:nil
                                     identifier:nil
                                        handler:^(__kindof UIAction * _Nonnull action) {
        [weakSelf configureVisualizationPositionColorType:EOAGPX3DLineVisualizationPositionTypeBottom];
    }];
    [menuElements addObject:bottom];
    
    UIAction *topBottom = [UIAction actionWithTitle:OALocalizedString(@"shared_string_top_bottom")
                                          image:nil
                                     identifier:nil
                                        handler:^(__kindof UIAction * _Nonnull action) {
        [weakSelf configureVisualizationPositionColorType:EOAGPX3DLineVisualizationPositionTypeTopBottom];
    }];
    [menuElements addObject:topBottom];
    
    
    NSInteger selectedIndex = [self getGPXVisualizationPositionType];
    if (selectedIndex >= 0 && selectedIndex < menuElements.count)
        ((UIAction *)menuElements[selectedIndex]).state = UIMenuElementStateOn;
    
    NSString *title = [menuElements[selectedIndex] title];
    
    return [self createChevronMenu:title
                            button:button
                      menuElements:@[menuElements]];
}

- (UIMenu *)createColoringMenuForCellButton:(UIButton *)button
{
    BOOL isRouteInfoAttribute = [_selectedItem.coloringType isRouteInfoAttribute];
    __weak __typeof(self) weakSelf = self;
    
    UIAction *solidColorAction = [UIAction actionWithTitle:OALocalizedString(@"track_coloring_solid", nil)
                                                     image:nil
                                                identifier:nil
                                                   handler:^(__kindof UIAction * _Nonnull action) {
        [weakSelf selectColorType:OAColoringType.TRACK_SOLID];
    }];
    solidColorAction.state = [_selectedItem.coloringType isTrackSolid] ? UIMenuElementStateOn : UIMenuElementStateOff;

    UIAction *altitudeAction = [UIAction actionWithTitle:OALocalizedString(@"altitude", nil)
                                                   image:nil
                                              identifier:nil
                                                 handler:^(__kindof UIAction * _Nonnull action) {
        [weakSelf selectColorType:OAColoringType.ALTITUDE];
    }];
    altitudeAction.state = [_selectedItem.coloringType isAltitude] ? UIMenuElementStateOn : UIMenuElementStateOff;
    altitudeAction.attributes = [self shouldAvailableItem:OAColoringType.ALTITUDE] ? 0 : UIMenuElementAttributesDisabled;
    
    UIAction *speedAction = [UIAction actionWithTitle:OALocalizedString(@"shared_string_speed", nil)
                                                image:nil
                                           identifier:nil
                                              handler:^(__kindof UIAction * _Nonnull action) {
        [weakSelf selectColorType:OAColoringType.SPEED];
    }];
    speedAction.state = [_selectedItem.coloringType isSpeed] ? UIMenuElementStateOn : UIMenuElementStateOff;
    speedAction.attributes = [self shouldAvailableItem:OAColoringType.SPEED] ? 0 : UIMenuElementAttributesDisabled;
    
    UIAction *slopeAction = [UIAction actionWithTitle:OALocalizedString(@"shared_string_slope", nil)
                                                image:nil
                                           identifier:nil
                                              handler:^(__kindof UIAction * _Nonnull action) {
        [weakSelf selectColorType:OAColoringType.SLOPE];
    }];
    slopeAction.state = [_selectedItem.coloringType isSlope] ? UIMenuElementStateOn : UIMenuElementStateOff;
    slopeAction.attributes = [self shouldAvailableItem:OAColoringType.SLOPE] ? 0 : UIMenuElementAttributesDisabled;

    NSMutableArray<UIAction *> *proColorActions = [NSMutableArray array];
    for (NSString *attribute in OASColoringType.routeStatisticsAttributesStrings)
    {
        UIAction *proAction = [self createProColorActionWithTitleKey:[attribute stringByAppendingString:@"_name"]
                                                      selectedString:attribute
                                                isRouteInfoAttribute:isRouteInfoAttribute];
        [proColorActions addObject:proAction];
    }

    return [self createChevronMenu:_selectedItem.title
                            button:button
                      menuElements:@[@[solidColorAction], @[altitudeAction, speedAction, slopeAction], proColorActions]];
}

- (UIAction *)createProColorActionWithTitleKey:(NSString *)titleKey
                               selectedString:(NSString *)selectedString
                        isRouteInfoAttribute:(BOOL)isRouteInfoAttribute
{
    NSString *title = localizedString(titleKey);
    BOOL isOsmAndProAvailable = [OAIAPHelper isOsmAndProAvailable];
    UIImage *image = isOsmAndProAvailable ? nil : [UIImage imageNamed:ACImageNameIcCustomProLogoOutlined];
    __weak __typeof(self) weakSelf = self;

    UIAction *action = [UIAction actionWithTitle:title
                                           image:image
                                      identifier:nil
                                         handler:^(__kindof UIAction * _Nonnull action) {
        if (isOsmAndProAvailable)
        {
            _selectedRouteAttributesString = selectedString;
            [weakSelf selectColorType:OAColoringType.ATTRIBUTE];
        } else if (weakSelf.navigationController)
        {
            [OAChoosePlanHelper showChoosePlanScreenWithFeature:[OAFeature ADVANCED_WIDGETS]
                                                  navController:weakSelf.navigationController];
            [weakSelf selectColorType:_selectedItem.coloringType];
        }
    }];
    
    action.state = isRouteInfoAttribute && [_selectedRouteAttributesString isEqualToString:selectedString] ? UIMenuElementStateOn : UIMenuElementStateOff;
    action.attributes = [self shouldAvailableItem:OAColoringType.ATTRIBUTE attributeName:selectedString] ? 0 : UIMenuElementAttributesDisabled;

    return action;
}

- (BOOL)shouldAvailableItem:(OAColoringType *)type
{
    return [self shouldAvailableItem:type attributeName:nil];
}

- (BOOL)shouldAvailableItem:(OAColoringType *)type attributeName:(NSString *)attributeName
{
    if (![type isTrackSolid] && [self drawnLineStyle] != OASGpxLineStyleType.solid)
        return NO;

    for (OATrackAppearanceItem *item in _availableColoringTypes)
    {
        if (![item.coloringType.name isEqualToString:type.name])
            continue;
        
        if (![item.coloringType isRouteInfoAttribute] || [item.attrName isEqualToString:attributeName])
            return item.isEnabled;
    }
    return NO;
}

- (UIMenu *)createChevronMenu:(NSString *)title
                       button:(UIButton *)button
                 menuElements:(NSArray<NSArray<UIMenuElement *> *> *)menuElements
{
    NSMutableAttributedString *attributedString = [[NSMutableAttributedString alloc] initWithString:title];
    
    NSTextAttachment *attachment = [[NSTextAttachment alloc] init];
    UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightBold];
    UIImage *image = [UIImage systemImageNamed:@"chevron.up.chevron.down" withConfiguration:config];
    image = [image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    attachment.image = image;
    
    NSAttributedString *attachmentString = [NSAttributedString attributedStringWithAttachment:attachment];
    [attributedString appendAttributedString:[[NSAttributedString alloc] initWithString:@" "]];
    [attributedString appendAttributedString:attachmentString];
    
    [button setAttributedTitle:attributedString forState:UIControlStateNormal];
    
    return [UIMenu composedMenuFrom:menuElements];
}

- (BOOL)hasValidDataForKey:(NSString *)key
{
    for (OASPointAttributes *point in self.analysis.pointAttributes)
    {
        if ([point hasValidValueTag:key])
            return YES;
    }   
    return NO;
}

- (void)generateColorsSection:(OAGPXTableSectionData *)section
{
    if (self.isCurrentTrack && [self isSelectedTypeSpeed])
        _recordingSpeedAnalysis = [OASavingTrackHelper.sharedInstance getCurrentTrackAnalysis];

    _paletteLegendIndexPath = nil;
    _colorsCollectionIndexPath = nil;
    NSMutableArray<OAGPXTableCellData *> *colorsCells = section.subjects;

    if (colorsCells.count == 0 || ![colorsCells.firstObject.key isEqualToString:@"color_title"])
    {
        [colorsCells addObject:[OAGPXTableCellData withData:@{
            kTableKey: @"color_title",
            kCellType: [OAButtonTableViewCell getCellIdentifier],
            kCellTitle: OALocalizedString(@"shared_string_coloring"),
        }]];
    }

    OAGPXTableCellData *descriptionCellData = [self generateDescriptionCellData];
    if (descriptionCellData)
        [colorsCells addObject:descriptionCellData];
    if (![self isSelectedTypeAttribute])
    {
        if ([self isSelectedTypeGradient])
        {
            [colorsCells addObject:[self generateGradientLegendCellData]];
            _paletteLegendIndexPath = [NSIndexPath indexPathForRow:colorsCells.count - 1 inSection:kColorsSection];
            [colorsCells addObject:[self generatePaletteNameCellData]];
        }
        [colorsCells addObject:[self generateGridCellData]];
        _colorsCollectionIndexPath = [NSIndexPath indexPathForRow:colorsCells.count - 1 inSection:kColorsSection];
        if ([self isSelectedTypeSolid] || [self isSelectedTypeGradient])
            [colorsCells addObject:[self generateAllColorsCellData]];
    }
    if ([self drawnLineStyle] != OASGpxLineStyleType.solid)
        [colorsCells addObject:[self generateDescriptionCellData:@"color_line_style_description" description:OALocalizedString(@"gpx_color_desc_unavailable_for_style")]];
}

- (NSMutableArray<OAGPXTableCellData *> *)generateLineStyleCells
{
    NSMutableArray<OAGPXTableCellData *> *cells = [NSMutableArray array];
    [cells addObject:[OAGPXTableCellData withData:@{
        kTableKey: @"line_style_title",
        kCellType: [OAValueTableViewCell getCellIdentifier],
        kTableValues: @{ @"string_value": [[self drawnLineStyle] getDisplayName] },
        kCellTitle: OALocalizedString(@"gpx_line_style")
    }]];
    [cells addObject:[OAGPXTableCellData withData:@{
        kTableKey: @"line_style_value",
        kCellType: [OASegmentedControlCell getCellIdentifier],
        kTableValues: @{ @"array_value": @[OASGpxLineStyleType.solid, OASGpxLineStyleType.dashed, OASGpxLineStyleType.dotted] }
    }]];
    if ([self isLineStyleAvailable])
    {
        [cells addObject:[OAGPXTableCellData withData:@{
            kTableKey: @"line_style_empty_space",
            kCellType: [OADividerCell getCellIdentifier],
            kTableValues: @{ @"float_value": @14.0 }
        }]];
    }
    else
    {
        NSString *description = [_selectedItem.coloringType isTrackSolid] ? @"gpx_line_style_desc_unavailable_for_3d" : @"gpx_line_style_desc_unavailable_for_color";
        [cells addObject:[self generateDescriptionCellData:@"line_style_description" description:OALocalizedString(description)]];
    }
    return cells;
}

- (void)generateData
{
    NSMutableArray<OAGPXTableSectionData *> *appearanceSections = [NSMutableArray array];
        
    OAGPXTableCellData *directionCellData = [OAGPXTableCellData withData:@{
            kTableKey:@"direction_arrows",
            kCellType:[OASwitchTableViewCell getCellIdentifier],
            kCellTitle:OALocalizedString(@"gpx_direction_arrows")
    }];

    OAGPXTableCellData *startFinishCellData = [OAGPXTableCellData withData:@{
            kTableKey:@"start_finish_icons",
            kCellType:[OASwitchTableViewCell getCellIdentifier],
            kCellTitle:OALocalizedString(@"track_show_start_finish_icons")
    }];
    
    [appearanceSections addObject:[OAGPXTableSectionData withData:@{
        kTableSubjects: @[directionCellData, startFinishCellData]
    }]];

    OAGPXTableSectionData *colorsSectionData = [OAGPXTableSectionData withData:@{
        kTableKey: @"colors_section",
        kTableSubjects: [NSMutableArray array],
        kSectionHeaderHeight: @36.
    }];
    [self generateColorsSection:colorsSectionData];

    [appearanceSections addObject:colorsSectionData];

    NSMutableArray<OAGPXTableCellData *> *widthCells = [NSMutableArray array];
    OAGPXTableCellData *widthTitleCellData = [OAGPXTableCellData withData:@{
            kTableKey: @"width_title",
            kCellType: [OAValueTableViewCell getCellIdentifier],
            kTableValues: @{ @"string_value": _selectedWidth.title },
            kCellTitle: OALocalizedString(@"shared_string_width")
    }];
    [widthCells addObject:widthTitleCellData];

    if ([_appearanceCollection getAvailableWidth].count > 1)
    {
        OAGPXTableCellData *widthValueCellData = [OAGPXTableCellData withData:@{
                kTableKey: @"width_value",
                kCellType: [OASegmentedControlCell getCellIdentifier],
                kTableValues: @{ @"array_value": [_appearanceCollection getAvailableWidth] },
                kCellToggle: @YES
        }];
        [widthCells addObject:widthValueCellData];
    }
    [widthCells addObject:[OAGPXTableCellData withData:@{
        kTableKey: @"width_empty_space",
        kCellType: [OADividerCell getCellIdentifier],
        kTableValues: @{ @"float_value": @14.0 }
    }]];

    if ([_selectedWidth isCustom])
        [widthCells addObject:[self generateDataForWidthCustomSliderCellData]];

    OAGPXTableSectionData *widthSectionData = [OAGPXTableSectionData withData:@{
        kTableKey: @"width_section",
        kTableSubjects: widthCells,
        kSectionHeaderHeight: @36.
    }];

    _widthDataSectionIndex = appearanceSections.count;
    [appearanceSections addObject:widthSectionData];

    _lineStyleDataSectionIndex = appearanceSections.count;
    [appearanceSections addObject:[OAGPXTableSectionData withData:@{
        kTableKey: @"line_style_section",
        kTableSubjects: [self generateLineStyleCells],
        kSectionHeaderHeight: @36.
    }]];
    
    NSMutableArray *track3DSectionItems = [NSMutableArray array];
    
    BOOL isMapsPlusAvailable = [OAIAPHelper isMapsPlusAvailable];
    BOOL isOsmAndProAvailable = [OAIAPHelper isOsmAndProAvailable];
    BOOL isAvailable3DVisualization = isMapsPlusAvailable || isOsmAndProAvailable;
    if (isAvailable3DVisualization)
    {
        // 3d Section
        OAGPXTableCellData *visualizedByCellData = [OAGPXTableCellData withData:@{
            kTableKey:@"visualization_3d_visualized_by",
            kCellType:[OAButtonTableViewCell getCellIdentifier],
            kCellTitle:OALocalizedString(@"visualization_3d_visualized_by")
        }];
        [track3DSectionItems addObject:visualizedByCellData];
        
        if ([self getGPXVisualization3dByType] != EOAGPX3DLineVisualizationByTypeNone)
            {
            OAGPXTableCellData *wallColorCellData = [OAGPXTableCellData withData:@{
                kTableKey:@"visualization_3d_wall_color",
                kCellType:[OAButtonTableViewCell getCellIdentifier],
                kCellTitle:OALocalizedString(@"visualization_3d_wall_color")
            }];
                [track3DSectionItems addObject:wallColorCellData];
            OAGPXTableCellData *trackLineData = [OAGPXTableCellData withData:@{
                kTableKey:@"visualization_3d_track_line",
                kCellType:[OAButtonTableViewCell getCellIdentifier],
                kCellTitle:OALocalizedString(@"visualization_3d_track_line")
            }];
                [track3DSectionItems addObject:trackLineData];
                
                double scaleValue = [self getGPXVerticalExaggerationScale];
                NSString *alphaValueString = scaleValue <= kGpxExaggerationDefScale ? OALocalizedString(@"shared_string_none") : (scaleValue < 1.0 ? [NSString stringWithFormat:@"x%.2f", scaleValue] : [NSString stringWithFormat:@"x%.1f", scaleValue]);
                NSString *elevationMetersValueString = [NSString stringWithFormat:@"%.0f %@", [self getGPXElevationMeters], OALocalizedString(@"m")];
                
                if ([self getGPXVisualization3dByType] != EOAGPX3DLineVisualizationByTypeFixedHeight)
                {
                    OAGPXTableCellData *verticalExaggerationData = [OAGPXTableCellData withData:@{
                        kTableKey:@"vertical_exaggeration",
                        kCellType:[OAValueTableViewCell getCellIdentifier],
                        kCellTitle:OALocalizedString(@"vertical_exaggeration"),
                        kCellIconNameKey:ACImageNameIcCustomTerrainScale,
                        kCellIconTintColor:[UIColor colorNamed:scaleValue > 1 ? ACColorNameIconColorSelected : ACColorNameIconColorDefault],
                        kTableValues:@{
                            @"string_value":alphaValueString,
                            @"accessibility_label":OALocalizedString(@"vertical_exaggeration"),
                            @"accessibility_value":alphaValueString,
                            @"accessoryType":@(UITableViewCellAccessoryDisclosureIndicator)
                        },
                    }];
                    [track3DSectionItems addObject:verticalExaggerationData];
                }
                else
                {
                    OAGPXTableCellData *wallHeightData = [OAGPXTableCellData withData:@{
                        kTableKey:@"wall_height",
                        kCellType:[OAValueTableViewCell getCellIdentifier],
                        kCellTitle:OALocalizedString(@"wall_height"),
                        kCellIconNameKey:ACImageNameIcCustomTerrainScale,
                        kCellIconTintColor:[UIColor colorNamed:scaleValue > 1 ? ACColorNameIconColorSelected : ACColorNameIconColorDefault],
                        kTableValues:@{
                            @"string_value":elevationMetersValueString,
                            @"accessibility_label":OALocalizedString(@"wall_height"),
                            @"accessibility_value":elevationMetersValueString,
                            @"accessoryType":@(UITableViewCellAccessoryDisclosureIndicator)
                        },
                    }];
                    [track3DSectionItems addObject:wallHeightData];
                }
            }
    }

    _track3DDataSectionIndex = appearanceSections.count;
    [appearanceSections addObject:[OAGPXTableSectionData withData:@{
        kTableKey:@"3d_track_section",
        kSectionHeader:[OALocalizedString(@"track_3d") upperCase],
        kSectionHeaderHeight:@36.,
        kTableSubjects:isAvailable3DVisualization ? track3DSectionItems : @[[OAGPXTableCellData withData:@{
            kTableKey:@"track_view_3d_empty_state",
            kCellType:[UITableViewCell getCellIdentifier],
        }]]
    }]];

    NSMutableArray<OAGPXTableCellData *> *splitCells = [NSMutableArray array];
    OAGPXTableCellData *splitTitleCellData = [OAGPXTableCellData withData:@{
            kTableKey: @"split_title",
            kCellType: [OAValueTableViewCell getCellIdentifier],
            kTableValues: @{ @"string_value": _selectedSplit.title },
            kCellTitle: OALocalizedString(@"gpx_split_interval")
    }];

    [splitCells addObject:splitTitleCellData];

    OAGPXTableCellData *sliderOrDescriptionCellData = [self generateDataForSplitCustomSliderCellData];

    OAGPXTableCellData *splitValueCellData = [OAGPXTableCellData withData:@{
        kTableKey: @"split_value",
        kCellType: [OASegmentedControlCell getCellIdentifier],
        kTableValues: @{ @"array_value": [_appearanceCollection getAvailableSplitIntervals] },
        kCellToggle: @NO
    }];

    [splitCells addObject:splitValueCellData];
    [splitCells addObject:sliderOrDescriptionCellData];

    OAGPXTableSectionData *splitSectionData = [OAGPXTableSectionData withData:@{
        kTableKey: @"split_section",
        kTableSubjects: splitCells,
        kSectionHeaderHeight: @36.,
        kSectionFooter: OALocalizedString(@"gpx_split_interval_descr")
    }];

    _splitDataSectionIndex = appearanceSections.count;
    [appearanceSections addObject:splitSectionData];

    OAGPXTableCellData *joinGapsCellData = [OAGPXTableCellData withData:@{
            kTableKey:@"join_gaps",
            kCellType:[OASwitchTableViewCell getCellIdentifier],
            kCellTitle:OALocalizedString(@"gpx_join_gaps")
    }];

    [appearanceSections addObject:[OAGPXTableSectionData withData:@{
            kTableSubjects: @[joinGapsCellData],
            kSectionHeaderHeight: @14.,
            kSectionFooter: OALocalizedString(@"gpx_join_gaps_descr")
    }]];

    OAGPXTableCellData *resetCellData = [OAGPXTableCellData withData:@{
            kTableKey: @"reset",
            kCellType: [OARightIconTableViewCell getCellIdentifier],
            kCellTitle: OALocalizedString(@"reset_to_original"),
            kCellRightIconName: ACImageNameIcCustomReset
    }];

    [appearanceSections addObject:[OAGPXTableSectionData withData:@{
            kTableSubjects: @[resetCellData],
            kSectionHeaderHeight: @42.,
            kSectionHeader:OALocalizedString(@"shared_string_actions"),
            kSectionFooterHeight: @60.
    }]];

    _tableData = appearanceSections;
}

- (CGFloat)initialMenuHeight
{
    return self.topHeaderContainerView.frame.origin.y + self.topHeaderContainerView.frame.size.height + [OAUtilities getBottomMargin];
}

- (BOOL)stopChangingHeight:(UIView *)view
{
    return [view isKindOfClass:[UISlider class]]
            || [view isKindOfClass:[UISegmentedControl class]]
            || [view isKindOfClass:[UICollectionView class]];
}

- (OAGPXTableCellData *)generateGradientLegendCellData
{
    return [OAGPXTableCellData withData:@{
        kTableKey: @"gradientLegend",
        kCellType: GradientChartCell.reuseIdentifier
    }];
}

- (OASGpxTrackAnalysis *)gradientAnalysis
{
    return [self isSelectedTypeSpeed] && _recordingSpeedAnalysis ? _recordingSpeedAnalysis : self.analysis;
}

- (double)legendProfileSpeed
{
    return _selectedPaletteColorItem.isFixed ? 0 : _settings.defaultSpeed.get;
}

- (void)updateValueCell:(OAValueTableViewCell *)cell data:(OAGPXTableCellData *)cellData
{
    cell.titleLabel.text = cellData.title;
    cell.valueLabel.text = cellData.values[@"string_value"];

    cell.accessibilityLabel = cell.titleLabel.text;
    cell.accessibilityValue = cell.valueLabel.text;
}

- (void)updateGradientLegendCell:(GradientChartCell *)cell
{
    if (!cell)
        return;

    OASColorPalette *colorPalette = [_selectedPaletteColorItem getColorPalette];
    if (!colorPalette)
        return;

    OASGradientFileType *fileType = _selectedPaletteColorItem.properties.fileType;
    OASGpxTrackAnalysis *analysis = self.gradientAnalysis;
    if ([_selectedPaletteColorItem isFixed])
        colorPalette = [GradientFormatter getAdjustedPaletteWithOriginalPalette:colorPalette analysis:analysis fileType:fileType];

    id<ChartAxisValueFormatter> formatter = [GradientFormatter axisFormatterWithFileType:fileType analysis:analysis profileSpeed:self.legendProfileSpeed];
    cell.chartView.data = [GpxUIHelper buildGradientChartWithChart:cell.chartView colorPalette:colorPalette valueFormatter:formatter];
    [cell.chartView notifyDataSetChanged];
    [cell.chartView setNeedsDisplay];
}

- (void)onRecordingAnalysisChanged:(id)sender
{
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!_paletteLegendIndexPath || ![self isSelectedTypeSpeed])
            return;
        OASGpxTrackAnalysis *analysis = [OASavingTrackHelper.sharedInstance getCurrentTrackAnalysis];
        if (analysis && (_recordingSpeedAnalysis ?: self.analysis).maxSpeed != analysis.maxSpeed)
        {
            _recordingSpeedAnalysis = analysis;
            [self refreshRecordingSpeedRows];
        }
    });
}

- (void)refreshRecordingSpeedRows
{
    NSInteger section = _paletteLegendIndexPath.section;
    NSInteger legendRow = _paletteLegendIndexPath.row;
    OAGPXTableSectionData *colors = _tableData[section];
    BOOL hasSpeedRange = [colors.subjects[legendRow - 1].key isEqualToString:kSpeedRangeKey];
    OAGPXTableCellData *speedRange = [self generateDescriptionCellData];
    NSInteger speedRangeRow = hasSpeedRange ? legendRow - 1 : legendRow;
    NSIndexPath *speedRangeIndexPath = [NSIndexPath indexPathForRow:speedRangeRow inSection:section];
    if (hasSpeedRange && speedRange)
    {
        colors.subjects[speedRangeRow] = speedRange;
        OAValueTableViewCell *cell = (OAValueTableViewCell *)[self.tableView cellForRowAtIndexPath:speedRangeIndexPath];
        [self updateValueCell:cell data:speedRange];
    }
    else if (hasSpeedRange || speedRange)
    {
        NSInteger rowChange = speedRange ? 1 : -1;
        _paletteLegendIndexPath = [NSIndexPath indexPathForRow:legendRow + rowChange inSection:section];
        _colorsCollectionIndexPath = [NSIndexPath indexPathForRow:_colorsCollectionIndexPath.row + rowChange inSection:section];
        if (speedRange)
        {
            [colors.subjects insertObject:speedRange atIndex:speedRangeRow];
            [self.tableView insertRowsAtIndexPaths:@[speedRangeIndexPath] withRowAnimation:UITableViewRowAnimationNone];
        }
        else
        {
            [colors.subjects removeObjectAtIndex:speedRangeRow];
            [self.tableView deleteRowsAtIndexPaths:@[speedRangeIndexPath] withRowAnimation:UITableViewRowAnimationNone];
        }
    }
    GradientChartCell *legendCell = (GradientChartCell *)[self.tableView cellForRowAtIndexPath:_paletteLegendIndexPath];
    [self updateGradientLegendCell:legendCell];
}

- (void)onProfileSettingSet:(NSNotification *)notification
{
    NSSet<NSString *> *keys = notification.userInfo[kPreferenceKeysUserInfoKey];
    if (!_paletteLegendIndexPath || ![self isSelectedTypeSpeed])
        return;
    if ([keys containsObject:_settings.defaultSpeed.key] || [keys containsObject:_settings.applicationMode.key] || [keys containsObject:_settings.speedSystem.key])
        [self reloadColorsSection];
}

- (void)reloadColorsSection
{
    [self updateData:_tableData[kColorsSection]];
    [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:kColorsSection] withRowAnimation:UITableViewRowAnimationNone];
}

- (OAGPXTableCellData *)generateDataForWidthCustomSliderCellData
{
    OAGPXTableCellData *customSliderCellData = [OAGPXTableCellData withData:@{
            kTableKey: @"width_custom_slider",
            kCellType: [OASegmentSliderTableViewCell getCellIdentifier],
            kTableValues: @{
                    @"custom_string_value": _selectedWidth.customValue,
                    @"array_value": _customWidthValues,
                    @"has_top_labels": @NO,
                    @"has_bottom_labels": @YES,
            }
    }];

    return customSliderCellData;
}

- (OAGPXTableCellData *)generateDataForSplitCustomSliderCellData
{
    OAGPXTableCellData *sliderOrDescriptionCellData;
    if (_selectedSplit.isCustom)
    {
        sliderOrDescriptionCellData = [OAGPXTableCellData withData:@{
                kTableKey: @"split_custom_slider",
                kCellType: [OASegmentSliderTableViewCell getCellIdentifier],
                kCellTitle: OALocalizedString(@"shared_string_interval"),
                kTableValues: @{
                        @"custom_string_value": _selectedSplit.customValue,
                        @"array_value": _selectedSplit.titles,
                        @"has_top_labels": @YES,
                        @"has_bottom_labels": @YES,
                }
        }];
    }
    else
    {
        sliderOrDescriptionCellData = [OAGPXTableCellData withData:@{
                kTableKey: @"split_none_descr",
                kCellType: [OATextLineViewCell getCellIdentifier],
                kCellTitle: OALocalizedString(@"gpx_split_interval_none_descr")
        }];
    }

    return sliderOrDescriptionCellData;
}

- (OAGPXTableCellData *)getCellData:(NSIndexPath *)indexPath
{
    if (indexPath.section >= _tableData.count)
        return nil;

    OAGPXTableSectionData *sectionData = _tableData[indexPath.section];
    if (indexPath.row >= sectionData.subjects.count)
        return nil;

    return sectionData.subjects[indexPath.row];
}

- (void)doAdditionalLayout
{
    [super doAdditionalLayout];
    BOOL isRTL = [self.doneButtonContainerView isDirectionRTL];
    self.doneButtonTrailingConstraint.constant = [self isLandscape]
            ? (isRTL ? [self getLandscapeViewWidth] - [OAUtilities getLeftMargin] + 10. : 0.)
            : [OAUtilities getLeftMargin] + 10.;
    self.doneButtonContainerView.hidden = ![self isLandscape] && self.currentState == EOADraggableMenuStateFullScreen;
}

- (CGFloat)getToolbarHeight
{
    return self.currentState == EOADraggableMenuStateInitial ? [OAUtilities getBottomMargin] : 0.;
}

- (BOOL)isSelectedTypeSolid
{
    return [_selectedItem.coloringType isSolidSingleColor];
}

- (BOOL)isSelectedTypeSlope
{
    return [_selectedItem.coloringType isSlope];
}

- (BOOL)isSelectedTypeSpeed
{
    return [_selectedItem.coloringType isSpeed];
}

- (BOOL)isSelectedTypeGradient
{
    return [_selectedItem.coloringType isGradient];
}

- (BOOL)isSelectedTypeAttribute
{
    return [_selectedItem.coloringType isRouteInfoAttribute];
}

- (BOOL)hasChanges
{
    if ([self getGPXShowArrows] != _backupGpxItem.showArrows)
        return YES;
    
    if ([self gpxLineStyle] != _backupGpxItem.lineStyle)
        return YES;

    if ([self getGPXShowStartFinish] != _backupGpxItem.showStartFinish)
        return YES;
    
    NSString *currentColoringType = [self getGPXColoringType].length > 0 ? [self getGPXColoringType] : OAColoringType.TRACK_SOLID.name;
    NSString *backupColoringType = _backupGpxItem.coloringType.length > 0 ? _backupGpxItem.coloringType : OAColoringType.TRACK_SOLID.name;
    if (![currentColoringType isEqualToString:backupColoringType])
        return YES;
    
    if (_baseColorItem.colorInt != _selectedColorItem.colorInt)
        return YES;
    
    NSString *currentGradientName = [self getGPXGradientPaletteName].length > 0 ? [self getGPXGradientPaletteName] : [OASPaletteConstants shared].DEFAULT_NAME;
    NSString *backupGradientName = _backupGpxItem.gradientPaletteName.length > 0 ? _backupGpxItem.gradientPaletteName : [OASPaletteConstants shared].DEFAULT_NAME;
    if (![currentGradientName isEqualToString:backupGradientName])
        return YES;
    
    NSString *currentWidth = [self getGPXWidth].length > 0 ? [self getGPXWidth] : [OAGPXTrackWidth getDefault].key ?: @"";
    NSString *backupWidth = _backupGpxItem.width.length > 0 ? _backupGpxItem.width : [OAGPXTrackWidth getDefault].key ?: @"";
    if (![currentWidth isEqualToString:backupWidth])
        return YES;
    
    if ([self getGPXVisualization3dByType] != _backupGpxItem.visualization3dByType)
        return YES;
    
    if ([self getGPXVisualizationPositionType] != _backupGpxItem.visualization3dPositionType)
        return YES;
    
    if ([self getGPXVisualization3dWallColorType] != _backupGpxItem.visualization3dWallColorType)
        return YES;
    
    if ([self getGPXVerticalExaggerationScale] != _backupGpxItem.verticalExaggerationScale)
        return YES;
    
    if ([self getGPXElevationMeters] != _backupGpxItem.elevationMeters)
        return YES;
    
    if ([self getGPXSplitType] != _backupGpxItem.splitType)
        return YES;
    
    if ([self getGPXSplitInterval] != _backupGpxItem.splitInterval)
        return YES;
    
    if ([self getGPXShowJoinSegments] != _backupGpxItem.joinSegments)
        return YES;
    
    return NO;
}

- (void)checkColoringAvailability
{
    BOOL isAvailable = [_selectedItem.coloringType isAvailableInSubscription];
    if (!isAvailable)
        [OAPluginPopupViewController askForPlugin:kInAppId_Addon_Advanced_Widgets];
    self.doneButton.userInteractionEnabled = isAvailable;
    [self.doneButton setTitleColor:isAvailable ? [UIColor colorNamed:ACColorNameIconColorActive] : [UIColor colorNamed:ACColorNameIconColorDisabled]
                           forState:UIControlStateNormal];
}

- (void)hide
{
    __weak __typeof(self) weakSelf = self;
    [self hide:YES duration:.2 onComplete:^{
        if (weakSelf.reopeningTrackMenuState)
        {
            [weakSelf restoreOldValues];
            if (!weakSelf.forceHiding)
            {
                if (weakSelf.reopeningTrackMenuState.openedFromTracksList && !weakSelf.reopeningTrackMenuState.openedFromTrackMenu && weakSelf.reopeningTrackMenuState.navControllerHistory)
                {
                    [[OARootViewController instance].navigationController setViewControllers:weakSelf.reopeningTrackMenuState.navControllerHistory animated:YES];
                }
                else
                {
                    weakSelf.reopeningTrackMenuState.openedFromTrackMenu = NO;
                    [weakSelf.mapPanelViewController openTargetViewWithGPX:weakSelf.gpx
                                                              trackHudMode:EOATrackMenuHudMode
                                                                     state:weakSelf.reopeningTrackMenuState
                                                                  analysis:weakSelf.analysis];
                }
            }
        }

        if (weakSelf.isCurrentTrack)
            [[weakSelf.app updateRecTrackOnMapObservable] notifyEvent];
        else
            [[weakSelf.app updateGpxTracksOnMapObservable] notifyEvent];
    }];
}

- (void)hide:(BOOL)animated duration:(NSTimeInterval)duration onComplete:(void (^)(void))onComplete
{
    BOOL isHiddenBySwipe = !onComplete;
    if (isHiddenBySwipe)
        [[self gpxLayer] discardLineStylePreview];

    [super hide:animated duration:duration onComplete:onComplete];
}

- (void)forceHide
{
    _forceHiding = YES;
    [super forceHide];
}

- (void)openColorPickerWithColor:(OASPaletteItemSolid *)colorItem
{
    _addedColorItemOnMac = nil;
    OAColorPickerViewController *colorViewController = [[OAColorPickerViewController alloc] init];
    colorViewController.delegate = self;
    colorViewController.closingDelegete = self;
    colorViewController.selectedColor = UIColorFromARGB(colorItem.colorInt);
    [self.navigationController presentViewController:colorViewController animated:YES completion:nil];
}

- (OAColorCollectionHandler *)colorCollectionHandler
{
    if (!_colorsCollectionIndexPath)
        return nil;

    OACollectionSingleLineTableViewCell *colorCell = [self.tableView cellForRowAtIndexPath:_colorsCollectionIndexPath];
    OABaseCollectionHandler *colorHandler = [colorCell getCollectionHandler];
    return [colorHandler isKindOfClass:OAColorCollectionHandler.class] ? (OAColorCollectionHandler *)colorHandler : nil;
}

- (void)moveAccessibilityFocusToColorItem:(OASPaletteItemSolid *)colorItem afterDismissingViewController:(UIViewController *)viewController
{
    if (colorItem)
        [[self colorCollectionHandler] moveAccessibilityFocusToColorItem:colorItem afterDismissingViewController:viewController];
}

- (IBAction)onBackButtonPressed:(id)sender
{
    if ([self hasChanges])
    {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:OALocalizedString(@"unsaved_changes") message:OALocalizedString(@"unsaved_changes_will_be_lost_discard") preferredStyle:UIAlertControllerStyleActionSheet];
        
        UIAlertAction *discardAction = [UIAlertAction actionWithTitle:OALocalizedString(@"shared_string_discard") style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull action) {
            [self hide];
        }];
        [alert addAction:discardAction];
        
        UIAlertAction *saveAction = [UIAlertAction actionWithTitle:OALocalizedString(@"shared_string_save") style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
            [self onDoneButtonPressed:nil];
        }];
        [alert addAction:saveAction];
        
        UIAlertAction *cancelAction = [UIAlertAction actionWithTitle:OALocalizedString(@"shared_string_cancel") style:UIAlertActionStyleCancel handler:nil];
        [alert addAction:cancelAction];
        
        UIButton *sourceButton = (UIButton *)sender;
        alert.popoverPresentationController.sourceView = sourceButton;
        alert.popoverPresentationController.sourceRect = sourceButton.frame;
        alert.popoverPresentationController.permittedArrowDirections = UIPopoverArrowDirectionAny;
        
        [self presentViewController:alert animated:YES completion:nil];
    }
    else
    {
        [self hide];
    }
}

- (IBAction)onDoneButtonPressed:(id)sender
{
    // Nothing changed: keep the file as it is instead of writing the default appearance into it
    BOOL hasChanges = [self hasChanges];
    OASGpxLineStyleType *previewLineStyle = [[self gpxLayer] previewLineStyleForPath:self.gpx.path];
    if (previewLineStyle)
    {
        self.gpx.lineStyle = previewLineStyle;
        [[self gpxLayer] setPreviewLineStyle:nil forPath:self.gpx.path];
    }

    __weak __typeof(self) weakSelf = self;
    [self hide:YES duration:.2 onComplete:^{
        if ([weakSelf isSelectedTypeSolid])
            [weakSelf.appearanceCollection selectColor:weakSelf.selectedColorItem];
        else if ([weakSelf isSelectedTypeGradient] && weakSelf.selectedPaletteColorItem)
            [[GradientPaletteHelper shared] markPaletteItemAsUsed:weakSelf.selectedPaletteColorItem];

        if (weakSelf.isCurrentTrack)
        {
            [weakSelf.settings.currentTrackWidth set:[weakSelf getGPXWidth]];
            [weakSelf.settings.currentTrackShowArrows set:[weakSelf getGPXShowArrows]];
            [weakSelf.settings.currentTrackLineStyle set:[weakSelf gpxLineStyle].typeName];
            [weakSelf.settings.currentTrackShowStartFinish set:[weakSelf getGPXShowStartFinish]];
            [weakSelf.settings.currentTrackIsJoinSegments set:[weakSelf getGPXShowJoinSegments]];
            [weakSelf.settings.currentTrackVerticalExaggerationScale set:[weakSelf getGPXVerticalExaggerationScale]];
            [weakSelf.settings.currentTrackElevationMeters set:[weakSelf getGPXElevationMeters]];
            [weakSelf.settings.currentTrackVisualization3dByType set:(int)[weakSelf getGPXVisualization3dByType]];
            [weakSelf.settings.currentTrackVisualization3dWallColorType set:(int)[weakSelf getGPXVisualization3dWallColorType]];
            [weakSelf.settings.currentTrackVisualization3dPositionType set:(int)[weakSelf getGPXVisualizationPositionType]];
            
            [weakSelf.settings.currentTrackColoringType set:[weakSelf getGPXColoringType].length > 0
                    ? [OAColoringType getNonNullTrackColoringTypeByName:[weakSelf getGPXColoringType]]
                    : OAColoringType.TRACK_SOLID];
            [weakSelf.settings.currentTrackColor set:(int)[weakSelf getGPXColor]];
           
            
        } else if (hasChanges) {
            OAGPXDatabase *gpxDb = [OAGPXDatabase sharedDb];
            OASGpxDataItem *dataItem = weakSelf.gpx.dataItem;
            OASKFile *file = dataItem.file ?: (weakSelf.gpx.getFile ?: [[OASKFile alloc] initWithFilePath:weakSelf.gpx.path]);

            if (_dataItemPersisted && dataItem)
                [gpxDb updateDataItem:dataItem];

            // update data in file on disk
            OASGpxFile *gpxFile = [OASGpxUtilities.shared loadGpxFileFile:file];
            [self configureGPXWith:gpxFile];
            if (previewLineStyle)
                [gpxFile setLineStyleTypeLineStyleType:previewLineStyle.typeName];
            [OASGpxUtilities.shared writeGpxFileFile:file gpxFile:gpxFile];
        }
        
        if (weakSelf.reopeningTrackMenuState)
        {
            if (weakSelf.reopeningTrackMenuState.openedFromTracksList && !weakSelf.reopeningTrackMenuState.openedFromTrackMenu && weakSelf.reopeningTrackMenuState.navControllerHistory)
            {
                [[OARootViewController instance].navigationController setViewControllers:weakSelf.reopeningTrackMenuState.navControllerHistory animated:YES];
            }
            else
            {
                weakSelf.reopeningTrackMenuState.openedFromTrackMenu = NO;
                [weakSelf.mapPanelViewController openTargetViewWithGPX:weakSelf.gpx
                                                      trackHudMode:EOATrackMenuHudMode
                                                             state:weakSelf.reopeningTrackMenuState];
            }
        }
    }];
}

- (void)configureGPXWith:(OASGpxFile *)gpxFile
{
    if (self.gpx.width.length > 0)
    {
        [gpxFile setWidthWidth:self.gpx.width];
    }
    
    [gpxFile setShowArrowsShowArrows:self.gpx.showArrows];
    [gpxFile setShowStartFinishShowStartFinish:self.gpx.showStartFinish];
    // setVerticalExaggerationScale -> setAdditionalExaggerationAdditionalExaggeration (SharedLib)
    [gpxFile setAdditionalExaggerationAdditionalExaggeration:self.gpx.verticalExaggerationScale];
    [gpxFile setElevationMetersElevation:self.gpx.elevationMeters];
    [gpxFile set3DVisualizationTypeVisualizationType:[OAGPXDatabase lineVisualizationByTypeNameForType:(EOAGPX3DLineVisualizationByType)self.gpx.visualization3dByType]];
    [gpxFile set3DWallColoringTypeTrackWallColoringType:[OAGPXDatabase lineVisualizationWallColorTypeNameForType:(EOAGPX3DLineVisualizationWallColorType)_backupGpxItem.visualization3dWallColorType]];
    [gpxFile set3DLinePositionTypeTrackLinePositionType:[OAGPXDatabase lineVisualizationPositionTypeNameForType:(EOAGPX3DLineVisualizationPositionType)self.gpx.visualization3dPositionType]];
    if (self.gpx.coloringType.length > 0)
    {
        [gpxFile setColoringTypeColoringType:self.gpx.coloringType];
    }
   
    if (self.gpx.color != 0)
    {
        OASInt *color = [[OASInt alloc] initWithInt:(int)self.gpx.color];
        [gpxFile setColorColor:color];
    }
    
    [gpxFile setSplitIntervalSplitInterval:self.gpx.splitInterval];
    [gpxFile setSplitTypeGpxSplitType:[OAGPXDatabase splitTypeNameByValue:self.gpx.splitType]];
    [gpxFile setJoinSegmentIsJoinSegment:self.gpx.joinSegments];
    
    if (self.gpx.gradientPaletteName && self.gpx.gradientPaletteName.length > 0) {
        [gpxFile setGradientColorPaletteGradientColorPaletteName:self.gpx.gradientPaletteName];
    }
}

#pragma mark - UITableViewDataSource

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView
{
    return _tableData.count;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section
{
    return _tableData[section].subjects.count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section
{
    return _tableData[section].header;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath
{
    OAGPXTableCellData *cellData = [self getCellData:indexPath];
    UITableViewCell *outCell = nil;
    if ([cellData.type isEqualToString:[OAValueTableViewCell getCellIdentifier]])
    {
        OAValueTableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:[OAValueTableViewCell getCellIdentifier]];
        if (cell == nil)
        {
            NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OAValueTableViewCell getCellIdentifier]
                                                         owner:self options:nil];
            cell = (OAValueTableViewCell *) nib[0];
            [cell leftIconVisibility:NO];
            [cell descriptionVisibility:NO];
            [cell setCustomLeftSeparatorInset:YES];
            cell.separatorInset = UIEdgeInsetsMake(0., CGFLOAT_MAX, 0., 0.);
        }
        if (cell)
        {
            cell.accessoryType =  [cellData.values.allKeys containsObject:@"accessoryType"]
                ? ((UITableViewCellAccessoryType) [cellData.values[@"accessoryType"] integerValue])
                : UITableViewCellAccessoryNone;
            cell.selectionStyle = cell.accessoryType == UITableViewCellAccessoryDisclosureIndicator ? UITableViewCellSelectionStyleDefault : UITableViewCellSelectionStyleNone;

            [self updateValueCell:cell data:cellData];
        }
        return cell;
    }
    else if ([cellData.type isEqualToString:[OARightIconTableViewCell getCellIdentifier]])
    {
        OARightIconTableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:[OARightIconTableViewCell getCellIdentifier]];
        if (cell == nil)
        {
            NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OARightIconTableViewCell getCellIdentifier]
                                                         owner:self options:nil];
            cell = (OARightIconTableViewCell *) nib[0];
            [cell leftIconVisibility:NO];
            [cell descriptionVisibility:NO];
        }
        if (cell)
        {
            cell.titleLabel.text = cellData.title;
            cell.titleLabel.textColor = [UIColor colorNamed:ACColorNameTextColorActive];
            cell.rightIconView.image = [UIImage templateImageNamed:cellData.rightIconName];
            cell.rightIconView.tintColor = [UIColor colorNamed:ACColorNameIconColorActive];
        }
        return cell;
    }
    else if ([cellData.type isEqualToString:[OASwitchTableViewCell getCellIdentifier]])
    {
        OASwitchTableViewCell *cell =
                [tableView dequeueReusableCellWithIdentifier:[OASwitchTableViewCell getCellIdentifier]];
        if (cell == nil)
        {
            NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OASwitchTableViewCell getCellIdentifier]
                                                         owner:self options:nil];
            cell = (OASwitchTableViewCell *) nib[0];
            cell.separatorInset = UIEdgeInsetsMake(0., kPaddingOnSideOfContent, 0., 0.);
            [cell leftIconVisibility:NO];
            [cell descriptionVisibility:NO];
        }
        if (cell)
        {
            cell.switchView.on = [self isOn:cellData];
            cell.titleLabel.text = cellData.title;

            cell.switchView.tag = indexPath.section << 10 | indexPath.row;
            [cell.switchView removeTarget:self action:NULL forControlEvents:UIControlEventValueChanged];
            [cell.switchView addTarget:self action:@selector(onSwitchPressed:) forControlEvents:UIControlEventValueChanged];
        }
        return cell;
    }
    else if ([cellData.type isEqualToString:[OACollectionSingleLineTableViewCell getCellIdentifier]])
    {
        OACollectionSingleLineTableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:[OACollectionSingleLineTableViewCell getCellIdentifier]];
        BOOL isSolidColorSelected = [self isSelectedTypeSolid];
        BOOL isGradientColorSelected = [self isSelectedTypeGradient];
        BOOL isRightActionButtonVisible = isSolidColorSelected || isGradientColorSelected;
        [cell rightActionButtonVisibility:isRightActionButtonVisible];
        [cell.rightActionButton setImage:isRightActionButtonVisible ? [UIImage imageNamed:ACImageNameIcCustomAdd] : nil forState:UIControlStateNormal];
        cell.rightActionButton.tag = isRightActionButtonVisible ? (indexPath.section << 10 | indexPath.row) : 0;
        cell.rightActionButton.accessibilityLabel = isRightActionButtonVisible ? OALocalizedString(isSolidColorSelected ? @"shared_string_add_color" : @"add_palette") : nil;
        [cell.rightActionButton removeTarget:nil action:nil forControlEvents:UIControlEventAllEvents];
        if (isSolidColorSelected)
        {
            OAColorCollectionHandler *colorHandler = [[OAColorCollectionHandler alloc] initWithData:@[_sortedColorItems] collectionView:cell.collectionView];
            colorHandler.delegate = self;
            colorHandler.hostVC = self;
            NSInteger selectedIndex = [_appearanceCollection indexOfColorItem:_selectedColorItem items:_sortedColorItems];
            if (selectedIndex != NSNotFound)
                [colorHandler setSelectedIndexPath:[NSIndexPath indexPathForRow:selectedIndex inSection:0]];
            [cell setCollectionHandler:colorHandler];
            [cell.rightActionButton addTarget:self action:@selector(onColorCellButtonPressed:) forControlEvents:UIControlEventTouchUpInside];
            cell.delegate = self;
        }
        else if (isGradientColorSelected)
        {
            PaletteCollectionHandler *paletteHandler = [[PaletteCollectionHandler alloc] initWithData:@[[_sortedPaletteColorItems asArray]] collectionView:cell.collectionView];
            paletteHandler.delegate = self;
            NSInteger selectedIndex = [[GradientPaletteHelper shared] indexOf:_selectedPaletteColorItem in:[_sortedPaletteColorItems asArray]];
            OASGradientPaletteCategory *paletteCategory = [[_selectedItem.coloringType toGradientScaleType] toPaletteCategory];
            OASPaletteItemGradient *defaultPaletteItem = paletteCategory ? [[GradientPaletteHelper shared] defaultPaletteItemWithCategory:paletteCategory] : nil;
            selectedIndex = selectedIndex != NSNotFound ? selectedIndex : [[GradientPaletteHelper shared] indexOf:defaultPaletteItem in:[_sortedPaletteColorItems asArray]];
            selectedIndex = selectedIndex != NSNotFound ? selectedIndex : 0;
            NSIndexPath *selectedIndexPath = [NSIndexPath indexPathForRow:selectedIndex inSection:0];
            [paletteHandler setSelectedIndexPath:selectedIndexPath];
            [cell setCollectionHandler:paletteHandler];
            [cell.rightActionButton addTarget:self action:@selector(onPaletteCellButtonPressed:) forControlEvents:UIControlEventTouchUpInside];
            cell.collectionView.contentInset = UIEdgeInsetsMake(0, 10, 0, 0);
            [cell configureTopOffset:12];
            [cell configureBottomOffset:12];
        }
        return cell;
    }
    else if ([cellData.type isEqualToString:[OATextLineViewCell getCellIdentifier]])
    {
        OATextLineViewCell *cell = [tableView dequeueReusableCellWithIdentifier:[OATextLineViewCell getCellIdentifier]];
        if (cell == nil)
        {
            NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OATextLineViewCell getCellIdentifier]
                                                         owner:self options:nil];
            cell = (OATextLineViewCell *) nib[0];
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            cell.separatorInset = UIEdgeInsetsMake(0., self.tableView.frame.size.width, 0., 0.);
        }
        if (cell)
        {
            [cell makeSmallMargins:indexPath.row != [self tableView:tableView numberOfRowsInSection:indexPath.section] - 1];
            cell.textView.text = cellData.title;
            cell.textView.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
            cell.textView.textColor = [UIColor colorNamed:ACColorNameTextColorSecondary];
        }
        outCell = cell;
    }
    else if ([cellData.type isEqualToString:[OASegmentedControlCell getCellIdentifier]])
    {
        NSArray *arrayValue = cellData.values[@"array_value"];
        OASegmentedControlCell *cell = cellData.values[@"cell_value"];
        if (cell == nil)
        {
            NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OASegmentedControlCell getCellIdentifier]
                                                         owner:self options:nil];
            cell = (OASegmentedControlCell *) nib[0];
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            cell.separatorInset = UIEdgeInsetsMake(0., self.tableView.frame.size.width, 0., 0.);
            cell.backgroundColor = [UIColor colorNamed:ACColorNameGroupBg];
            cell.segmentedControl.backgroundColor = [[UIColor colorNamed:ACColorNameButtonBgColorPrimary] colorWithAlphaComponent:.1];
            [cell changeHeight:YES];

            [cell.segmentedControl setTitleTextAttributes:@{NSForegroundColorAttributeName : [UIColor colorNamed:ACColorNameButtonTextColorPrimary]}
                                                 forState:UIControlStateSelected];
            [cell.segmentedControl setTitleTextAttributes:@{NSForegroundColorAttributeName : [UIColor colorNamed:ACColorNameButtonTextColorSecondary],
                                                                       NSFontAttributeName : [UIFont scaledBoldSystemFontOfSize:15.0f]}
                                                 forState:UIControlStateNormal];

            cell.segmentedControl.selectedSegmentTintColor = [UIColor colorNamed:ACColorNameButtonBgColorPrimary];
        }
        if (cell)
        {
            int i = 0;
            for (OAGPXTrackAppearance *value in arrayValue)
            {
                if (cellData.toggle && [value isKindOfClass:OAGPXTrackWidth.class])
                {
                    UIImage *icon = [UIImage templateImageNamed:((OAGPXTrackWidth *) value).icon];
                    if (i == cell.segmentedControl.numberOfSegments)
                        [cell.segmentedControl insertSegmentWithImage:icon atIndex:i++ animated:NO];
                    else
                        [cell.segmentedControl setImage:icon forSegmentAtIndex:i++];
                }
                else if ([value isKindOfClass:OASGpxLineStyleType.class])
                {
                    OASGpxLineStyleType *lineStyle = (OASGpxLineStyleType *) value;
                    UIImage *icon = [UIImage templateImageNamed:[@"ic_custom_line_style_" stringByAppendingString:lineStyle.typeName]];
                    icon.accessibilityLabel = [lineStyle getDisplayName];
                    if (i == cell.segmentedControl.numberOfSegments)
                        [cell.segmentedControl insertSegmentWithImage:icon atIndex:i animated:NO];
                    else
                        [cell.segmentedControl setImage:icon forSegmentAtIndex:i];
                    [cell.segmentedControl setEnabled:lineStyle == OASGpxLineStyleType.solid || [self isLineStyleAvailable] forSegmentAtIndex:i++];
                }
                else if (!cellData.toggle && [value isKindOfClass:OAGPXTrackSplitInterval.class])
                {
                    if (i == cell.segmentedControl.numberOfSegments)
                        [cell.segmentedControl insertSegmentWithTitle:value.title atIndex:i++ animated:NO];
                    else
                        [cell.segmentedControl setTitle:value.title forSegmentAtIndex:i++];
                }
            }

            NSInteger selectedIndex = 0;
            if ([cellData.key isEqualToString:@"width_value"])
                selectedIndex = [arrayValue indexOfObject:_selectedWidth];
            else if ([cellData.key isEqualToString:@"split_value"])
                selectedIndex = [arrayValue indexOfObject:_selectedSplit];
            else if ([cellData.key isEqualToString:@"line_style_value"])
                selectedIndex = [arrayValue indexOfObject:[self drawnLineStyle]];
            [cell.segmentedControl setSelectedSegmentIndex:selectedIndex];

            cell.segmentedControl.tag = indexPath.section << 10 | indexPath.row;
            [cell.segmentedControl removeTarget:nil action:NULL forControlEvents:UIControlEventValueChanged];
            [cell.segmentedControl addTarget:self
                                      action:@selector(segmentChanged:)
                            forControlEvents:UIControlEventValueChanged];

            NSMutableDictionary *values = [cellData.values mutableCopy];
            values[@"cell_value"] = cell;
            [cellData setData:values];
        }
        outCell = cell;
    }
    else if ([cellData.type isEqualToString:[OADividerCell getCellIdentifier]])
    {
        OADividerCell *cell = [tableView dequeueReusableCellWithIdentifier:[OADividerCell getCellIdentifier]];
        if (cell == nil)
        {
            NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OADividerCell getCellIdentifier] owner:self options:nil];
            cell = (OADividerCell *) nib[0];
            cell.backgroundColor = [UIColor colorNamed:ACColorNameGroupBg];
            cell.dividerColor = [UIColor colorNamed:ACColorNameGroupBg];
            cell.dividerInsets = UIEdgeInsetsZero;
            cell.separatorInset = UIEdgeInsetsMake(0., self.tableView.frame.size.width, 0., 0.);
            cell.dividerHight = 0.;
        }
        outCell = cell;
    }
    else if ([cellData.type isEqualToString:[OASegmentSliderTableViewCell getCellIdentifier]])
    {
        OASegmentSliderTableViewCell *cell =
                [tableView dequeueReusableCellWithIdentifier:[OASegmentSliderTableViewCell getCellIdentifier]];
        BOOL hasTopLabels = [cellData.values[@"has_top_labels"] boolValue];
        BOOL hasBottomLabels = [cellData.values[@"has_bottom_labels"] boolValue];
        NSArray *arrayValue = cellData.values[@"array_value"];
        if (cell == nil)
        {
            NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OASegmentSliderTableViewCell getCellIdentifier]
                                                         owner:self options:nil];
            cell = (OASegmentSliderTableViewCell *) nib[0];
        }
        if (cell)
        {
            [cell showLabels:hasTopLabels topRight:hasTopLabels bottomLeft:hasBottomLabels bottomRight:hasBottomLabels];
            cell.topLeftLabel.text = cellData.title;
            cell.topRightLabel.text = cellData.values[@"custom_string_value"];
            cell.topRightLabel.textColor = [UIColor colorNamed:ACColorNameTextColorActive];
            cell.topRightLabel.font = [UIFont scaledSystemFontOfSize:17 weight:UIFontWeightMedium];
            cell.bottomLeftLabel.text = arrayValue.firstObject;
            cell.bottomRightLabel.text = arrayValue.lastObject;
            [cell.sliderView setNumberOfMarks:arrayValue.count];
            cell.sliderView.selectedMark = [arrayValue indexOfObject:cellData.values[@"custom_string_value"]];

            cell.sliderView.tag = indexPath.section << 10 | indexPath.row;
            [cell.sliderView removeTarget:self action:NULL forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside];
            [cell.sliderView addTarget:self
                                action:@selector(sliderChanged:)
                      forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside];
        }
        outCell = cell;
    }
    else if ([cellData.type isEqualToString:[OASimpleTableViewCell getCellIdentifier]])
    {
        OASimpleTableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:[OASimpleTableViewCell getCellIdentifier]];
        if (!cell)
        {
            NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OASimpleTableViewCell getCellIdentifier] owner:self options:nil];
            cell = (OASimpleTableViewCell *) nib[0];
            [cell leftIconVisibility:NO];
            [cell descriptionVisibility:NO];
        }
        if (cell)
        {
            BOOL isPaletteName = [cellData.key isEqualToString:@"paletteName"];
            cell.selectionStyle = isPaletteName ? UITableViewCellSelectionStyleNone : UITableViewCellSelectionStyleDefault;
            cell.separatorInset = UIEdgeInsetsMake(0., isPaletteName ? 0. : self.tableView.frame.size.width, 0., 0.);
            cell.titleLabel.text = cellData.title;
            cell.titleLabel.textColor = cellData.tintColor ?: [UIColor colorNamed:ACColorNameTextColorPrimary];
            cell.titleLabel.font = [UIFont preferredFontForTextStyle:isPaletteName ? UIFontTextStyleFootnote : UIFontTextStyleBody];
        }
        return cell;
    }
    else if ([cellData.type isEqualToString:[OAButtonTableViewCell getCellIdentifier]])
    {
        OAButtonTableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:[OAButtonTableViewCell getCellIdentifier]];
        OAGPXTableSectionData *sectionData = _tableData[indexPath.section];
        BOOL is3dTrackSection = [sectionData.key isEqualToString:@"3d_track_section"];
        if (is3dTrackSection || [cellData.key isEqualToString:@"color_title"])
        {
            cell.titleLabel.text = cellData.title;
            [cell descriptionVisibility:NO];
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            [cell leftIconVisibility:NO];
            cell.leftIconView.image = nil;
            if ([cellData.key isEqualToString:@"color_title"])
            {
                if (![self isSelectedTypeAttribute])
                {
                    [cell setCustomLeftSeparatorInset:YES];
                    cell.separatorInset = UIEdgeInsetsMake(0., tableView.bounds.size.width, 0., 0.);
                }
                else
                {
                    [cell setCustomLeftSeparatorInset:NO];
                }
            }
            [cell.button setTitleColor:[UIColor colorNamed:ACColorNameTextColorActive] forState:UIControlStateHighlighted];
            cell.button.tintColor = [UIColor colorNamed:ACColorNameTextColorActive];
            cell.button.titleLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
            cell.button.menu = [self createMenuForKey:cellData.key button:cell.button];
            cell.button.showsMenuAsPrimaryAction = YES;
            cell.button.changesSelectionAsPrimaryAction = YES;
            return cell;
        }
        return nil;
    }
    else if ([cellData.type isEqualToString:[UITableViewCell getCellIdentifier]])
    {
        OAGPXTableSectionData *sectionData = _tableData[indexPath.section];
        if ([sectionData.key isEqualToString:@"3d_track_section"])
        {
            UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:[UITableViewCell getCellIdentifier]];
            if (!_trackView3DEmptyView)
            {
                _trackView3DEmptyView = LeftIconRightStackTitleDescriptionButtonView.view;
                __weak __typeof(self) weakSelf = self;
                _trackView3DEmptyView.didBottomButtonTapAction = ^{
                    [OAChoosePlanHelper showChoosePlanScreenWithFeature:OAFeature.TERRAIN navController:weakSelf.navigationController];
                };
                [_trackView3DEmptyView configureWithTitle:OALocalizedString(@"track_3d_empty_view_title")
                                              description:OALocalizedString(@"track_3d_empty_view_description")
                                              buttonTitle:OALocalizedString(@"shared_string_get")
                                                leftImage:[UIImage imageNamed:ACImageNameIcCustom3DtrackColored]
                                       leftImageTintColor:[UIColor colorNamed:ACColorNameIconColorDefault]];
            }
            
            [cell.contentView addSubview:_trackView3DEmptyView];
            _trackView3DEmptyView.translatesAutoresizingMaskIntoConstraints = NO;

            [NSLayoutConstraint activateConstraints:@[
                [_trackView3DEmptyView.leadingAnchor constraintEqualToAnchor:cell.contentView.leadingAnchor constant:20],
                [_trackView3DEmptyView.trailingAnchor constraintEqualToAnchor:cell.contentView.trailingAnchor constant:-20],
                [_trackView3DEmptyView.topAnchor constraintEqualToAnchor:cell.contentView.topAnchor constant:20],
                [_trackView3DEmptyView.bottomAnchor constraintEqualToAnchor:cell.contentView.bottomAnchor constant:-20],
            ]];
            return cell;
            
        }
        return [UITableViewCell new];
    }
    else if ([cellData.type isEqualToString:GradientChartCell.reuseIdentifier])
    {
        GradientChartCell *cell = (GradientChartCell *) [tableView dequeueReusableCellWithIdentifier:GradientChartCell.reuseIdentifier
                                                                                        forIndexPath:indexPath];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        cell.separatorInset = UIEdgeInsetsMake(0, CGFLOAT_MAX, 0, 0);
        cell.heightConstraint.constant = 60;
        cell.chartView.extraBottomOffset = 24;

        [GpxUIHelper setupGradientChartWithChart:cell.chartView
                             useGesturesAndScale:NO
                                  xAxisGridColor:[UIColor colorNamed:ACColorNameChartAxisGridLine]
                                     labelsColor:[UIColor colorNamed:ACColorNameTextColorSecondary]];

        [self updateGradientLegendCell:cell];
        return cell;
    }

    if ([outCell needsUpdateConstraints])
        [outCell updateConstraints];

    return outCell;
}

#pragma mark - UITableViewDelegate

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath
{
    OAGPXTableCellData *cellData = [self getCellData:indexPath];
    if ([cellData.type isEqualToString:[OADividerCell getCellIdentifier]])
        return [cellData.values[@"float_value"] floatValue];
    
    return UITableViewAutomaticDimension;
}

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section
{
    OAGPXTableSectionData *sectionData = _tableData[section];
    if (sectionData.headerHeight == 0.)
        return 0.001;

    return sectionData.headerHeight > 0
    ? [OAUtilities calculateTextBounds:sectionData.header
                                 width:self.scrollableView.frame.size.width - 40. - [OAUtilities getLeftMargin]
                                  font:[UIFont preferredFontForTextStyle:UIFontTextStyleFootnote]].height + sectionData.headerHeight
    : 0.001;
}

- (CGFloat)tableView:(UITableView *)tableView heightForFooterInSection:(NSInteger)section
{
    OAGPXTableSectionData *sectionData = _tableData[section];
    NSString *footer = sectionData.footer;
    CGFloat footerHeight = sectionData.footerHeight > 0 ? sectionData.footerHeight : 0.;

    if (!footer || footer.length == 0)
        return footerHeight > 0 ? footerHeight : 0.001;

    return [OATableViewCustomFooterView getHeight:footer width:self.tableView.bounds.size.width] + footerHeight;
}

- (UIView *)tableView:(UITableView *)tableView viewForFooterInSection:(NSInteger)section
{
    NSString *footer = _tableData[section].footer;
    if (!footer || footer.length == 0)
        return nil;

    OATableViewCustomFooterView *vw =
            [tableView dequeueReusableHeaderFooterViewWithIdentifier:[OATableViewCustomFooterView getCellIdentifier]];
    UIFont *textFont = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    NSMutableAttributedString *textStr = [[NSMutableAttributedString alloc] initWithString:footer attributes:@{
            NSFontAttributeName: textFont,
            NSForegroundColorAttributeName: [UIColor colorNamed:ACColorNameTextColorSecondary]
    }];
    vw.label.attributedText = textStr;
    return vw;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath
{
    OAGPXTableCellData *cellData = [self getCellData:indexPath];

    [self onButtonPressed:cellData];

    [tableView deselectRowAtIndexPath:indexPath animated:YES];
}

#pragma mark - UISwitch pressed

- (void)onSwitchPressed:(id)sender
{
    UISwitch *switchView = (UISwitch *) sender;
    NSIndexPath *indexPath = [NSIndexPath indexPathForRow:switchView.tag & 0x3FF inSection:switchView.tag >> 10];
    OAGPXTableCellData *cellData = [self getCellData:indexPath];
    if (!cellData)
        return;

    [self onSwitch:switchView.isOn tableData:cellData];

    [self.tableView reloadRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationAutomatic];
}

#pragma mark - UISegmentedControl pressed

- (void)segmentChanged:(id)sender
{
    UISegmentedControl *segment = (UISegmentedControl *) sender;
    if (segment)
    {
        NSIndexPath *indexPath = [NSIndexPath indexPathForRow:segment.tag & 0x3FF inSection:segment.tag >> 10];
        OAGPXTableCellData *cellData = [self getCellData:indexPath];
        if (!cellData)
            return;

        [self updateProperty:@(segment.selectedSegmentIndex) tableData:cellData];
        if ([cellData.key isEqualToString:@"line_style_value"])
        {
            [self updateLineStyleDependentRows];
            return;
        }

        
         [self updateData:_tableData[indexPath.section]];

        [UIView setAnimationsEnabled:NO];
        [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:indexPath.section]
                      withRowAnimation:UITableViewRowAnimationNone];
        [UIView setAnimationsEnabled:YES];
    }
}

#pragma mark - UISlider pressed

- (void)sliderChanged:(id)sender
{
    OASegmentedSlider *slider = (OASegmentedSlider *) sender;
    if (sender)
    {
        NSIndexPath *indexPath = [NSIndexPath indexPathForRow:slider.tag & 0x3FF inSection:slider.tag >> 10];
        OAGPXTableCellData *cellData = [self getCellData:indexPath];
        if (!cellData)
            return;

        OASegmentSliderTableViewCell *cell = [self.tableView cellForRowAtIndexPath:indexPath];
        if (![cell isKindOfClass:OASegmentSliderTableViewCell.class] || cell.sliderView != slider)
            return;

        [self updateProperty:@(slider.selectedMark) tableData:cellData];

        [self updateData:cellData];

        [self.tableView reloadRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationNone];
    }
}

#pragma mark - Cell action methods

- (void)onSwitch:(BOOL)toggle tableData:(OAGPXBaseTableData *)tableData
{
    if ([tableData.key isEqualToString:@"direction_arrows"])
    {
        if (_wholeFolderTracks)
        {
            for (OASGpxDataItem *track in _wholeFolderTracks)
                track.showArrows = toggle;
        }

        if (self.isCurrentTrack)
        {
            [self.doc setShowArrowsShowArrows:toggle];
            
            [[_app updateRecTrackOnMapObservable] notifyEvent];
        }
        else
        {
            self.gpx.showArrows = toggle;
            [[_app updateGpxTracksOnMapObservable] notifyEvent];
        }
    }
    else if ([tableData.key isEqualToString:@"start_finish_icons"])
    {
        if (_wholeFolderTracks)
        {
            for (OASGpxDataItem *track in _wholeFolderTracks)
                track.showStartFinish = toggle;
        }

        if (self.isCurrentTrack)
        {
            [self.doc setShowStartFinishShowStartFinish:toggle];
            [[_app updateRecTrackOnMapObservable] notifyEvent];
        }
        else
        {
            self.gpx.showStartFinish = toggle;
            [[_app updateGpxTracksOnMapObservable] notifyEvent];
        }
    }
    else if ([tableData.key isEqualToString:@"join_gaps"])
    {
        if (_wholeFolderTracks)
        {
            for (OASGpxDataItem *track in _wholeFolderTracks)
                track.joinSegments = toggle;
        }

        if (self.isCurrentTrack)
        {
            [self.doc setJoinSegmentIsJoinSegment:toggle];
            [[_app updateRecTrackOnMapObservable] notifyEvent];
        }
        else
        {
            self.gpx.joinSegments = toggle;
            [[_app updateGpxTracksOnMapObservable] notifyEvent];
        }
    }
}

- (BOOL)isOn:(OAGPXBaseTableData *)tableData
{
    if ([tableData.key isEqualToString:@"direction_arrows"])
        return [self getGPXShowArrows];
    else if ([tableData.key isEqualToString:@"start_finish_icons"])
        return [self getGPXShowStartFinish];
    else if ([tableData.key isEqualToString:@"join_gaps"])
        return [self getGPXShowJoinSegments];

    return NO;
}

- (void)updateData:(OAGPXBaseTableData *)tableData
{
    if ([tableData.key isEqualToString:@"colors_section"])
    {
        OAGPXTableSectionData *section = (OAGPXTableSectionData *) tableData;
        [self updateData:section.subjects.firstObject];
        [section.subjects removeObjectsInRange:NSMakeRange(1, section.subjects.count - 1)];
        [self generateColorsSection:section];
    }
    else if ([tableData.key isEqualToString:@"width_title"])
    {
        [tableData setData:@{ kTableValues: @{@"string_value": _selectedWidth.title } }];
    }
    else if ([tableData.key isEqualToString:@"width_value"])
    {
        [tableData setData:@{ kTableValues: @{@"array_value": [_appearanceCollection getAvailableWidth] } }];
        OAGPXTableSectionData *widthSectionData = _tableData[_widthDataSectionIndex];
        if ([_selectedWidth isCustom])
            [self updateProperty:@([_selectedWidth.customValue intValue] - 1) tableData:widthSectionData.subjects.lastObject];
    }
    else if ([tableData.key isEqualToString:@"width_section"])
    {
        OAGPXTableSectionData *widthSectionData = (OAGPXTableSectionData *)tableData;
        BOOL hasCustomSlider = [widthSectionData.subjects.lastObject.key isEqualToString:@"width_custom_slider"];
        if ([_selectedWidth isCustom] && !hasCustomSlider)
            [widthSectionData.subjects addObject:[self generateDataForWidthCustomSliderCellData]];
        else if (![_selectedWidth isCustom] && hasCustomSlider)
            [widthSectionData.subjects removeObject:widthSectionData.subjects.lastObject];

        for (OAGPXTableCellData *cellData in widthSectionData.subjects)
        {
            [self updateData:cellData];
        }
    }
    else if ([tableData.key isEqualToString:@"line_style_section"])
    {
        [((OAGPXTableSectionData *) tableData).subjects setArray:[self generateLineStyleCells]];
    }
    else if ([tableData.key isEqualToString:@"split_title"])
    {
        [tableData setData:@{ kTableValues: @{ @"string_value": _selectedSplit.title } }];
    }
    else if ([tableData.key isEqualToString:@"split_value"])
    {
        [tableData setData:@{ kTableValues: @{ @"array_value": [_appearanceCollection getAvailableSplitIntervals] } }];
    }
    else if ([tableData.key isEqualToString:@"split_section"])
    {
        NSInteger index = NSNotFound;
        OAGPXTableSectionData *section = (OAGPXTableSectionData *)tableData;
        OAGPXTableCellData *sliderOrDescriptionCellData = nil;
        for (NSInteger i = 0; i < section.subjects.count; i++)
        {
            OAGPXTableCellData *row = section.subjects[i];
            if ([row.key isEqualToString:@"split_custom_slider"] || [row.key isEqualToString:@"split_none_descr"])
            {
                sliderOrDescriptionCellData = row;
                index = i;
                break;
            }
        }
        if (index != NSNotFound)
        {
            sliderOrDescriptionCellData = [self generateDataForSplitCustomSliderCellData];
            section.subjects[index] = sliderOrDescriptionCellData;
        }
        for (OAGPXTableCellData *cellData in section.subjects)
        {
            [self updateData:cellData];
        }
    }
    else if ([tableData.key isEqualToString:@"width_custom_slider"])
    {
        [tableData setData:@{
                kTableValues: @{
                        @"custom_string_value": _selectedWidth.customValue,
                        @"array_value": _customWidthValues,
                        @"has_top_labels": @NO,
                        @"has_bottom_labels": @YES
                }
        }];
    }
    else if ([tableData.key isEqualToString:@"split_custom_slider"])
    {
        [tableData setData:@{
            kTableValues: @{
                @"custom_string_value": _selectedSplit.customValue,
                @"array_value": _selectedSplit.titles,
                @"has_top_labels": @YES,
                @"has_bottom_labels": @YES
            }
        }];
    }
}

- (void)updateLineStyleDependentRows
{
    NSString *lineStyleName = [[self drawnLineStyle] getDisplayName];
    NSIndexPath *titleIndexPath = [NSIndexPath indexPathForRow:0 inSection:_lineStyleDataSectionIndex];
    [[self getCellData:titleIndexPath] setData:@{ kTableValues: @{ @"string_value": lineStyleName } }];
    OAValueTableViewCell *titleCell = [self.tableView cellForRowAtIndexPath:titleIndexPath];
    titleCell.valueLabel.text = lineStyleName;
    titleCell.accessibilityValue = lineStyleName;

    OAGPXTableSectionData *colorsSection = _tableData[kColorsSection];
    NSInteger oldRowsCount = colorsSection.subjects.count;
    [self updateData:colorsSection];
    NSInteger newRowsCount = colorsSection.subjects.count;

    OAButtonTableViewCell *coloringCell = [self.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:kColorsSection]];
    coloringCell.button.menu = [self createColoringMenuForCellButton:coloringCell.button];

    if (oldRowsCount == newRowsCount)
        return;
    NSArray<NSIndexPath *> *indexPaths = @[[NSIndexPath indexPathForRow:MIN(oldRowsCount, newRowsCount) inSection:kColorsSection]];
    [self.tableView performBatchUpdates:^{
        if (newRowsCount > oldRowsCount)
            [self.tableView insertRowsAtIndexPaths:indexPaths withRowAnimation:UITableViewRowAnimationAutomatic];
        else
            [self.tableView deleteRowsAtIndexPaths:indexPaths withRowAnimation:UITableViewRowAnimationAutomatic];
    } completion:nil];
}

- (void)updateProperty:(id)value tableData:(OAGPXBaseTableData *)tableData
{
    if ([tableData.key isEqualToString:@"width_value"])
    {
        if ([value isKindOfClass:NSNumber.class])
        {
            _selectedWidth = [_appearanceCollection getAvailableWidth][[value intValue]];
            NSString *width = [_selectedWidth isCustom] ? _selectedWidth.customValue : _selectedWidth.key;
            if (_wholeFolderTracks)
            {
                for (OASGpxDataItem *track in _wholeFolderTracks)
                    track.width = width;
            }

            if (self.isCurrentTrack)
            {
                [self.doc setWidthWidth:width];
                [[_app updateRecTrackOnMapObservable] notifyEvent];
            }
            else
            {
                self.gpx.width = width;
                [[_app updateGpxTracksOnMapObservable] notifyEvent];
            }
        }
    }
    else if ([tableData.key isEqualToString:@"line_style_value"])
    {
        if ([value isKindOfClass:NSNumber.class])
        {
            OASGpxLineStyleType *lineStyle = ((OAGPXTableCellData *) tableData).values[@"array_value"][[value intValue]];
            if (self.isCurrentTrack)
            {
                [self.doc setLineStyleTypeLineStyleType:lineStyle.typeName];
                [[_app updateRecTrackOnMapObservable] notifyEvent];
            }
            else
            {
                [self previewLineStyle:lineStyle];
                [[_app updateGpxTracksOnMapObservable] notifyEvent];
            }
        }
    }
    else if ([tableData.key isEqualToString:@"split_value"])
    {
        if ([value isKindOfClass:NSNumber.class])
        {
            NSArray<OAGPXTrackSplitInterval *> *availableSplitIntervals = [_appearanceCollection getAvailableSplitIntervals];
            NSInteger index = [value integerValue];
            OAGPXTableSectionData *splitSection = _tableData[_splitDataSectionIndex];
            OAGPXTableCellData *sliderOrDescriptionCellData = nil;
            for (OAGPXTableCellData *row in splitSection.subjects)
            {
                if ([row.key isEqualToString:@"split_custom_slider"] || [row.key isEqualToString:@"split_none_descr"])
                {
                    sliderOrDescriptionCellData = row;
                    break;
                }
            }
            if (availableSplitIntervals.count > index)
            {
                _selectedSplit = availableSplitIntervals[index];
                CGFloat splitInterval = 0.;
                if ([_selectedSplit isCustom])
                {
                    NSInteger indexOfCustomValue = 0;
                    if ([sliderOrDescriptionCellData.values.allKeys containsObject:@"array_value"]
                            && [sliderOrDescriptionCellData.values.allKeys containsObject:@"custom_string_value"])
                    {
                        indexOfCustomValue = [sliderOrDescriptionCellData.values[@"array_value"]
                                indexOfObject:sliderOrDescriptionCellData.values[@"custom_string_value"]];
                    }
                    if (indexOfCustomValue != NSNotFound)
                        splitInterval = [_selectedSplit.values[indexOfCustomValue] doubleValue];
                }
                
                if (_wholeFolderTracks)
                {
                    for (OASGpxDataItem *track in _wholeFolderTracks)
                    {
                        track.splitType = _selectedSplit.type;
                        track.splitInterval = splitInterval;
                    }
                }
                if (_selectedSplit.type > 0 && _selectedSplit.type != EOAGpxSplitTypeNone)
                {
                    NSInteger indexOfValue = [_selectedSplit.values indexOfObject:@(splitInterval)];
                    if (indexOfValue != NSNotFound)
                        _selectedSplit.customValue = _selectedSplit.titles[indexOfValue];
                }

                if (self.isCurrentTrack)
                {
                    [self.doc setSplitIntervalSplitInterval:splitInterval];
                    [self.doc setSplitTypeGpxSplitType:[OAGPXDatabase splitTypeNameByValue:_selectedSplit.type]];
                    
                    [[_app updateRecTrackOnMapObservable] notifyEvent];
                }
                else
                {
                    self.gpx.splitType = _selectedSplit.type;
                    self.gpx.splitInterval = splitInterval;
                    
                    [[_app updateGpxTracksOnMapObservable] notifyEvent];
                }
            }
        }
    }
    else if ([tableData.key isEqualToString:@"width_custom_slider"])
    {
        if ([value isKindOfClass:NSNumber.class])
        {
            NSString *selectedValue = _customWidthValues[[value intValue]];
            if (![_selectedWidth.customValue isEqualToString:selectedValue])
            {
                _selectedWidth.customValue = selectedValue;
                if (_wholeFolderTracks)
                {
                    for (OASGpxDataItem *track in _wholeFolderTracks)
                        track.width = _selectedWidth.customValue = selectedValue;
                }
            }

            if (self.isCurrentTrack)
            {
                [self.doc setWidthWidth:selectedValue];
                [[_app updateRecTrackOnMapObservable] notifyEvent];
            }
            else
            {
                self.gpx.width = selectedValue;
                [[_app updateGpxTracksOnMapObservable] notifyEvent];
            }
        }
    }
    else if ([tableData.key isEqualToString:@"split_custom_slider"])
    {
        double splitInterval = [self getGPXSplitInterval];
        if ([value isKindOfClass:NSNumber.class])
        {
            NSString *customValue = _selectedSplit.titles[[value intValue]];
            if (![_selectedSplit.customValue isEqualToString:customValue])
            {
                _selectedSplit.customValue = customValue;
                splitInterval = _selectedSplit.values[[value intValue]].doubleValue;
                
                if (_wholeFolderTracks)
                {
                    for (OASGpxDataItem *track in _wholeFolderTracks)
                        track.splitInterval = splitInterval;
                }
            }

            if (self.isCurrentTrack)
            {
                [self.doc setSplitIntervalSplitInterval:splitInterval];
                [[_app updateRecTrackOnMapObservable] notifyEvent];
            }
            else
            {
                self.gpx.splitInterval = splitInterval;
                [[_app updateGpxTracksOnMapObservable] notifyEvent];
            }
        }
    }
}

- (void)onButtonPressed:(OAGPXBaseTableData *)tableData
{
    if ([tableData.key isEqualToString:@"allColors"])
    {
        ItemsCollectionViewController *colorCollectionViewController = nil;
        if ([self isSelectedTypeSolid])
        {
            colorCollectionViewController = [[ItemsCollectionViewController alloc] initWithCollectionType:ColorCollectionTypeColorItems items:[_appearanceCollection getAvailableColorsSortingByLastUsed] selectedItem:_selectedColorItem];
            colorCollectionViewController.delegate = self;
            
            OACollectionSingleLineTableViewCell *colorCell = [self.tableView cellForRowAtIndexPath:_colorsCollectionIndexPath];
            OAColorCollectionHandler *colorHandler = (OAColorCollectionHandler *) [colorCell getCollectionHandler];
            colorCollectionViewController.hostColorHandler = colorHandler;
        }
        else if ([self isSelectedTypeGradient])
        {
            colorCollectionViewController = [[ItemsCollectionViewController alloc] initWithCollectionType:ColorCollectionTypeColorizationPaletteItems items:[_sortedPaletteColorItems asArray] selectedItem:_selectedPaletteColorItem];
        }

        if (colorCollectionViewController)
        {
            colorCollectionViewController.delegate = self;
            [self showMediumToLargeSheetViewController:colorCollectionViewController];
        }
    }
    else if ([tableData.key isEqualToString:@"vertical_exaggeration"])
    {
        OAMapSettingsTerrainParametersViewController *controller = [[OAMapSettingsTerrainParametersViewController alloc] initWithSettingsType:EOAGPXSettingsTypeVerticalExaggeration];
        CGFloat savedVerticalExaggerationScale = [self getGPXVerticalExaggerationScale];
        [controller configureGPXVerticalExaggerationScale:savedVerticalExaggerationScale];
        controller.applyCallback = ^(CGFloat scale)
        {
            // NOTE: Due to the specifics of the navigation implementation, it is currently necessary to capture a strong reference to self
            [self configureVerticalExaggerationScale:scale];
        };
        controller.hideCallback = ^{
            // NOTE: Due to the specifics of the navigation implementation, it is currently necessary to capture a strong reference to self
            OATrackMenuViewControllerState *state = self.reopeningTrackMenuState;
            state.openedFromTracksList = state.openedFromTracksList;
            state.openedFromTrackMenu = YES;
            state.scrollToSectionIndex = _track3DDataSectionIndex;
            [self.mapViewController hideContextPinMarker];
            [self.mapPanelViewController openTargetViewWithGPX:self.gpx
                                                  trackHudMode:EOATrackAppearanceHudMode
                                                         state:state];
        };
        [self hide:YES duration:.2 onComplete:^{
            [OARootViewController.instance.mapPanel showScrollableHudViewController:controller];
        }];
    }
    else if ([tableData.key isEqualToString:@"wall_height"])
    {
        OAMapSettingsTerrainParametersViewController *controller = [[OAMapSettingsTerrainParametersViewController alloc] initWithSettingsType:EOAGPXSettingsTypeWallHeight];
        NSInteger savedElevationMeters = [self getGPXElevationMeters];
        [controller configureGPXElevationMeters:savedElevationMeters];
        // NOTE: Due to the specifics of the navigation implementation, it is currently necessary to capture a strong reference to self
        controller.applyWallHeightCallback = ^(NSInteger meters)
        {
            [self configureElevationMeters:meters];
        };
        controller.hideCallback = ^{
            // NOTE: Due to the specifics of the navigation implementation, it is currently necessary to capture a strong reference to self
            OATrackMenuViewControllerState *state = self.reopeningTrackMenuState;
            state.openedFromTracksList = state.openedFromTracksList;
            state.openedFromTrackMenu = YES;
            state.scrollToSectionIndex = _track3DDataSectionIndex;
            [self.mapViewController hideContextPinMarker];
            [self.mapPanelViewController openTargetViewWithGPX:self.gpx
                                                      trackHudMode:EOATrackAppearanceHudMode
                                                             state:state];
        };
        [self hide:YES duration:.2 onComplete:^{
            [OARootViewController.instance.mapPanel showScrollableHudViewController:controller];
        }];
    }
    else if ([tableData.key isEqualToString:@"reset"])
    {
        if (self.isCurrentTrack)
        {
            [self.settings.currentTrackWidth resetToDefault];
            [self.settings.currentTrackShowArrows resetToDefault];
            [self.settings.currentTrackLineStyle resetToDefault];
            [self.settings.currentTrackShowStartFinish resetToDefault];
            [self.settings.currentTrackIsJoinSegments resetToDefault];
            [self.settings.currentTrackVerticalExaggerationScale resetToDefault];
            [self.settings.currentTrackElevationMeters resetToDefault];
            [self.settings.currentTrackVisualization3dByType resetToDefault];
            [self.settings.currentTrackVisualization3dWallColorType resetToDefault];
            [self.settings.currentTrackVisualization3dPositionType resetToDefault];
            [self.settings.currentTrackColoringType resetToDefault];
            [self.settings.currentTrackColor resetToDefault];
            
            [self.doc setWidthWidth:[self.settings.currentTrackWidth get]];
            [self.doc setShowArrowsShowArrows:[self.settings.currentTrackShowArrows get]];
            [self.doc setLineStyleTypeLineStyleType:[self.settings.currentTrackLineStyle get]];
            [self.doc setShowStartFinishShowStartFinish:[self.settings.currentTrackShowStartFinish get]];
            // setVerticalExaggerationScale -> setAdditionalExaggerationAdditionalExaggeration (SharedLib)
            [self.doc setAdditionalExaggerationAdditionalExaggeration:[self.settings.currentTrackVerticalExaggerationScale get]];
            [self.doc setElevationMetersElevation:[self.settings.currentTrackElevationMeters get]];
            
            [self.doc set3DVisualizationTypeVisualizationType:[OAGPXDatabase lineVisualizationByTypeNameForType:(EOAGPX3DLineVisualizationByType)(EOAGPX3DLineVisualizationByType)[self.settings.currentTrackVisualization3dByType get]]];
        
            [self.doc set3DWallColoringTypeTrackWallColoringType:[OAGPXDatabase lineVisualizationWallColorTypeNameForType:(EOAGPX3DLineVisualizationWallColorType)(EOAGPX3DLineVisualizationWallColorType)[self.settings.currentTrackVisualization3dWallColorType get]]];
            
            [self.doc set3DLinePositionTypeTrackLinePositionType:[OAGPXDatabase lineVisualizationPositionTypeNameForType:(EOAGPX3DLineVisualizationPositionType)[self.settings.currentTrackVisualization3dPositionType get]]];
            
            [self.doc setColoringTypeColoringType:[self.settings.currentTrackColoringType get].name];

            OASInt *color = [[OASInt alloc] initWithInt:[self.settings.currentTrackColor get]];
            [self.doc setColorColor:color];
            [self.doc setJoinSegmentIsJoinSegment:[self.settings.currentTrackIsJoinSegments get]];
        }
        OASGpxFile *originalGpxFile = [self.gpx resetAppearanceToOriginal];
        if (!self.isCurrentTrack && originalGpxFile)
            [self previewLineStyle:[originalGpxFile getLineStyleType]];

        [self updateAllValues];
        
        if (self.isCurrentTrack)
            [[_app updateRecTrackOnMapObservable] notifyEvent];
        else
            [[_app updateGpxTracksOnMapObservable] notifyEvent];
        
        [self generateData];
        [UIView transitionWithView:self.tableView
                          duration:0.35f
                           options:UIViewAnimationOptionTransitionCrossDissolve
                        animations:^(void) {
            [self.tableView reloadData];
        } completion:nil];
    }
}

- (void)selectColorType:(OAColoringType *)selectedColoringType
{
    OATrackAppearanceItem *selectedItem;
    
    for (OATrackAppearanceItem *item in _availableColoringTypes)
    {
        if (![item.coloringType.name isEqualToString:selectedColoringType.name])
            continue;
        
        if (![item.coloringType isRouteInfoAttribute] ||
            [item.attrName isEqualToString:_selectedRouteAttributesString])
        {
            selectedItem = item;
            break;
        }
    }
    
    if (!selectedItem)
        return;
    
    NSString *previousColoringType = [self getGPXColoringType];
    NSString *previousPaletteName = [self getGPXGradientPaletteName];
    _selectedItem = selectedItem;
    if ([self isSelectedTypeGradient])
    {
        OASGradientPaletteCategory *paletteCategory = [[_selectedItem.coloringType toGradientScaleType] toPaletteCategory];
        NSArray<OASPaletteItemGradient *> *paletteItems = paletteCategory ? [[GradientPaletteHelper shared] paletteItemsWithCategory:paletteCategory sortMode:OASPaletteSortMode.lastUsedTime] : @[];
        [_sortedPaletteColorItems replaceAllWithObjectsSync:paletteItems];
        NSString *paletteName = [_selectedItem.coloringType.name isEqualToString:previousColoringType] ? previousPaletteName : [OASPaletteConstants shared].DEFAULT_NAME;
        _selectedPaletteColorItem = paletteCategory ? [[GradientPaletteHelper shared] paletteItemOrDefaultWithCategory:paletteCategory name:paletteName] : nil;
        NSString *selectedPaletteName = _selectedPaletteColorItem ? _selectedPaletteColorItem.id : [OASPaletteConstants shared].DEFAULT_NAME;
        if (!self.isCurrentTrack)
            self.gpx.gradientPaletteName = selectedPaletteName;
    }

    NSString *coloringType = [self isSelectedTypeAttribute] ? _selectedItem.attrName : _selectedItem.coloringType.name;

    if (_wholeFolderTracks)
    {
        for (OASGpxDataItem *track in _wholeFolderTracks)
            track.coloringType = coloringType;
    }

    if (self.isCurrentTrack)
    {
        [self.doc setColoringTypeColoringType:coloringType];
        if ([self isSelectedTypeGradient])
            [self.doc setGradientColorPaletteGradientColorPaletteName:_selectedPaletteColorItem ? _selectedPaletteColorItem.id : [OASPaletteConstants shared].DEFAULT_NAME];
        [[_app updateRecTrackOnMapObservable] notifyEvent];
    }
    else
    {
        self.gpx.coloringType = coloringType;
        [[_app updateGpxTracksOnMapObservable] notifyEvent];
    }

    OAGPXTableSectionData *section = _tableData[kColorsSection];
    [self updateData:section];
    [self updateData:_tableData[_lineStyleDataSectionIndex]];
    
    [UIView transitionWithView:self.tableView
                      duration:0.35f
                       options:UIViewAnimationOptionTransitionCrossDissolve
                    animations:^(void) {
        [self.tableView reloadData];
        self.doneButton.userInteractionEnabled = YES;
        [self.doneButton setTitleColor:[UIColor colorNamed:ACColorNameIconColorActive]
                              forState:UIControlStateNormal];
    }
                    completion:nil];
}

#pragma mark - Selectors

- (void)onColorCellButtonPressed:(UIButton *)sender
{
    [self onRightActionButtonPressed:sender.tag];
}

- (void)onPaletteCellButtonPressed:(UIButton *)sender
{
    OASGradientPaletteCategory *paletteCategory = [[_selectedItem.coloringType toGradientScaleType] toPaletteCategory];
    [[GradientPaletteHelper shared] showAddPaletteEditorFrom:self paletteCategory:paletteCategory sourceView:sender];
}

#pragma mark - OACollectionTableViewCellDelegate

- (void)onRightActionButtonPressed:(NSInteger)tag
{
    NSIndexPath *indexPath = [NSIndexPath indexPathForRow:tag & 0x3FF inSection:tag >> 10];
    OAGPXTableCellData *cellData = [self getCellData:indexPath];
    if ([cellData.key isEqualToString:@"color_grid"])
        [self openColorPickerWithColor:_selectedColorItem];
}

#pragma mark - ColorCollectionViewControllerDelegate

- (void)reloadData
{
    if (![self isSelectedTypeGradient])
        return;

    OASGradientPaletteCategory *paletteCategory = [[_selectedItem.coloringType toGradientScaleType] toPaletteCategory];
    if (!paletteCategory)
        return;
    
    NSArray<OASPaletteItemGradient *> *paletteItems = [[GradientPaletteHelper shared] paletteItemsWithCategory:paletteCategory sortMode:OASPaletteSortMode.lastUsedTime];
    [_sortedPaletteColorItems replaceAllWithObjectsSync:paletteItems];
    _selectedPaletteColorItem = [[GradientPaletteHelper shared] paletteItemOrDefaultWithCategory:paletteCategory name:_selectedPaletteColorItem.id];
    
    [self reloadColorsSection];
}

- (void)selectColorItem:(OASPaletteItemSolid *)colorItem
{
    _sortedColorItems = [NSMutableArray arrayWithArray:[_appearanceCollection getAvailableColorsSortingByLastUsed]];
    NSInteger index = [_appearanceCollection indexOfColorItem:colorItem items:_sortedColorItems];
    if (index != NSNotFound)
        [self onCollectionItemSelected:[NSIndexPath indexPathForRow:index inSection:0] selectedItem:nil collectionView:nil shouldDismiss:YES];
}

- (void)selectPaletteItem:(OASPaletteItemGradient *)paletteItem
{
    OASGradientPaletteCategory *paletteCategory = [[_selectedItem.coloringType toGradientScaleType] toPaletteCategory];
    if (paletteCategory)
        [_sortedPaletteColorItems replaceAllWithObjectsSync:[[GradientPaletteHelper shared] paletteItemsWithCategory:paletteCategory sortMode:OASPaletteSortMode.lastUsedTime]];
    NSInteger index = [[GradientPaletteHelper shared] indexOf:paletteItem in:[_sortedPaletteColorItems asArray]];
    if (index != NSNotFound)
        [self onCollectionItemSelected:[NSIndexPath indexPathForRow:index inSection:0] selectedItem:nil collectionView:nil shouldDismiss:YES];
}

- (OASPaletteItemSolid *)addAndGetNewColorItem:(UIColor *)color
{
    OASPaletteItemSolid *newColorItem = [_appearanceCollection addNewSelectedColor:color];
    if (!newColorItem)
        return nil;

    if (_colorsCollectionIndexPath)
    {
        OACollectionSingleLineTableViewCell *colorCell = [self.tableView cellForRowAtIndexPath:_colorsCollectionIndexPath];
        OAColorCollectionHandler *colorHandler = (OAColorCollectionHandler *) [colorCell getCollectionHandler];
        
        [_sortedColorItems insertObject:newColorItem atIndex:0];
        [colorHandler addAndSelectColor:[NSIndexPath indexPathForRow:0 inSection:0] newItem:newColorItem];
    }
    return newColorItem;
}

- (void)changeColorItem:(OASPaletteItemSolid *)colorItem withColor:(UIColor *)color
{
    if (_colorsCollectionIndexPath)
    {
        NSInteger index = [_appearanceCollection indexOfColorItem:colorItem items:_sortedColorItems];
        OASPaletteItemSolid *newColorItem = [_appearanceCollection changeColor:colorItem newColor:color];
        if (index != NSNotFound && newColorItem)
        {
            _sortedColorItems[index] = newColorItem;
            if ([_appearanceCollection isSameColorItem:_selectedColorItem secondItem:colorItem])
                [self onCollectionItemSelected:[NSIndexPath indexPathForRow:index inSection:0] selectedItem:newColorItem collectionView:nil shouldDismiss:NO];
            [[self colorCollectionHandler] replaceColorItem:colorItem newItem:newColorItem];
        }
    }
}

- (OASPaletteItemSolid *)duplicateColorItem:(OASPaletteItemSolid *)colorItem
{
    OASPaletteItemSolid *duplicatedColorItem = [_appearanceCollection duplicateColor:colorItem];
    if (_colorsCollectionIndexPath)
    {
        NSInteger index = [_appearanceCollection indexOfColorItem:colorItem items:_sortedColorItems];
        if (index == NSNotFound || !duplicatedColorItem)
            return duplicatedColorItem;

        [_sortedColorItems insertObject:duplicatedColorItem atIndex:index + 1];
        [[self colorCollectionHandler] addColorItem:duplicatedColorItem afterColorItem:colorItem];
    }
    return duplicatedColorItem;
}

- (void)deleteColorItem:(OASPaletteItemSolid *)colorItem
{
    if (_colorsCollectionIndexPath)
    {
        NSInteger index = [_appearanceCollection indexOfColorItem:colorItem items:_sortedColorItems];
        if (index == NSNotFound)
            return;

        [_appearanceCollection deleteColor:colorItem];
        [_sortedColorItems removeObjectAtIndex:index];
        [[self colorCollectionHandler] removeColorItem:colorItem];
    }
}

#pragma mark - OACollectionCellDelegate

- (void)onCollectionItemSelected:(NSIndexPath *)indexPath selectedItem:(id)selectedItem collectionView:(UICollectionView *)collectionView shouldDismiss:(BOOL)shouldDismiss
{
    NSString *paletteName = @"";
    if ([self isSelectedTypeSolid])
    {
        OASPaletteItemSolid *selectedColorItem = [selectedItem isKindOfClass:OASPaletteItemSolid.class] ? (OASPaletteItemSolid *)selectedItem : _sortedColorItems[indexPath.row];
        _selectedColorItem = selectedColorItem;
        if (!self.isCurrentTrack)
            self.gpx.color = _selectedColorItem.colorInt;
        if (_wholeFolderTracks)
        {
            for (OASGpxDataItem *track in _wholeFolderTracks)
            {
                track.color = _selectedColorItem.colorInt;
            }
        }
    }
    else if ([self isSelectedTypeGradient])
    {
        _selectedPaletteColorItem = [selectedItem isKindOfClass:OASPaletteItemGradient.class] ? (OASPaletteItemGradient *)selectedItem : [_sortedPaletteColorItems objectAtIndexSync:indexPath.row];
        if (_selectedPaletteColorItem)
        {
            paletteName = _selectedPaletteColorItem.id;
           
            if (!self.isCurrentTrack)
                self.gpx.gradientPaletteName = paletteName;
            if (_wholeFolderTracks)
            {
                for (OASGpxDataItem *track in _wholeFolderTracks)
                {
                    track.gradientPaletteName = paletteName;
                }
            }
            [self reloadColorsSection];
        }
    }
    
    if (self.isCurrentTrack)
    {
        if ([self isSelectedTypeSolid]) {
            OASInt *color = [[OASInt alloc] initWithInt:(int)_selectedColorItem.colorInt];
            [self.doc setColorColor:color];
        }
        else if ([self isSelectedTypeGradient])
        {
            if (paletteName.length > 0)
                [self.doc setGradientColorPaletteGradientColorPaletteName:paletteName];
        }
        [_app.updateRecTrackOnMapObservable notifyEvent];
    }
    else
    {
        [_app.updateGpxTracksOnMapObservable notifyEvent];
    }
}

- (void)reloadCollectionData
{
    [self updateAllValues];
}

#pragma mark - OAColorsCollectionCellDelegate

- (void)onContextMenuItemEdit:(NSIndexPath *)indexPath
{
    _editColorIndexPath = indexPath;
    [self openColorPickerWithColor:_sortedColorItems[indexPath.row]];
}

- (void)duplicateItemFromContextMenu:(NSIndexPath *)indexPath
{
    [self duplicateColorItem:_sortedColorItems[indexPath.row]];
}

- (void)deleteItemFromContextMenu:(NSIndexPath *)indexPath
{
    [self deleteColorItem:_sortedColorItems[indexPath.row]];
}

#pragma mark - UIColorPickerViewControllerDelegate

- (void)colorPickerViewController:(UIColorPickerViewController *)viewController didSelectColor:(UIColor *)color continuously:(BOOL)continuously
{
    if ([OAUtilities isiOSAppOnMac])
        _addedColorItemOnMac = [self addAndGetNewColorItem:color];
}

- (void)colorPickerViewControllerDidFinish:(UIColorPickerViewController *)viewController
{
    if (_editColorIndexPath)
    {
        if (_sortedColorItems[_editColorIndexPath.row].colorInt != (int32_t)[viewController.selectedColor toARGBNumber])
        {
            [self changeColorItem:_sortedColorItems[_editColorIndexPath.row] withColor:viewController.selectedColor];
        }
        _editColorIndexPath = nil;
    }
    else
    {
        OASPaletteItemSolid *newColorItem = [self addAndGetNewColorItem:viewController.selectedColor];
        [self moveAccessibilityFocusToColorItem:newColorItem afterDismissingViewController:viewController];
    }
}

#pragma mark - OAColorPickerViewControllerDelegate

- (void)onColorPickerDisappear:(OAColorPickerViewController *)colorPicker
{
    OASPaletteItemSolid *addedColorItem = _addedColorItemOnMac;
    _addedColorItemOnMac = nil;
    [self moveAccessibilityFocusToColorItem:addedColorItem afterDismissingViewController:colorPicker];
}

#pragma mark - OAIAPProductNotification

- (void)productPurchased:(NSNotification *)notification
{
    __weak __typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        [weakSelf generateData];
        [weakSelf.tableView reloadData];
    });
}

- (void)productsRestored:(NSNotification *)notification
{
    __weak __typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        [weakSelf generateData];
        [weakSelf.tableView reloadData];
    });
}

@end
