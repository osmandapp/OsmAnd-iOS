//
//  OARouteLineAppearanceHudViewController.mm
//  OsmAnd
//
//  Created by Skalii on 20.12.2021.
//  Copyright (c) 2021 OsmAnd. All rights reserved.
//

#import "OARouteLineAppearanceHudViewController.h"
#import "OABaseTrackMenuHudViewController.h"
#import "OAPluginPopupViewController.h"
#import "OARootViewController.h"
#import "OAMapViewController.h"
#import "OAMapHudViewController.h"
#import "OAMapPanelViewController.h"
#import "OAMainSettingsViewController.h"
#import "OAConfigureProfileViewController.h"
#import "OAProfileNavigationSettingsViewController.h"
#import "OAPreviewRouteLineLayer.h"
#import "OATableViewCustomFooterView.h"
#import "OAFoldersCollectionView.h"
#import "OAMapRendererView.h"
#import "OASlider.h"
#import "OADividerCell.h"
#import "OAFoldersCell.h"
#import "OASegmentedControlCell.h"
#import "OASegmentSliderTableViewCell.h"
#import "OATextLineViewCell.h"
#import "OARightIconTableViewCell.h"
#import "OACollectionSingleLineTableViewCell.h"
#import "OAAutoObserverProxy.h"
#import "OAColors.h"
#import "Localization.h"
#import "OARoutingHelper.h"
#import "OADayNightHelper.h"
#import "OAMapLayers.h"
#import "OAPreviewRouteLineInfo.h"
#import "OARouteStatisticsHelper.h"
#import "OAProducts.h"
#import "OAConcurrentCollections.h"
#import "OASizes.h"
#import "OAColoringType.h"
#import "OAApplicationMode.h"
#import "GeneratedAssetSymbols.h"
#import "OsmAnd_Maps-Swift.h"
#import <DGCharts/DGCharts-Swift.h>

static const CGFloat kAppearanceLineMargin = 20.0;

@interface OARouteAppearanceType : NSObject

@property (nonatomic) OAColoringType *coloringType;
@property (nonatomic) NSString *title;
@property (nonatomic) NSString *attrName;
@property (nonatomic) NSString *topDescription;
@property (nonatomic) NSString *bottomDescription;
@property (nonatomic, assign) BOOL isActive;

- (instancetype)initWithColoringType:(OAColoringType *)coloringType
                               title:(NSString *)title
                            attrName:(NSString *)attrName
                      topDescription:(NSString *)topDescription
                   bottomDescription:(NSString *)bottomDescription
                            isActive:(BOOL)isActive;

@end

@implementation OARouteAppearanceType

- (instancetype)initWithColoringType:(OAColoringType *)coloringType
                               title:(NSString *)title
                            attrName:(NSString *)attrName
                      topDescription:(NSString *)topDescription
                   bottomDescription:(NSString *)bottomDescription
                            isActive:(BOOL)isActive
{
    self = [super init];
    if (self)
    {
        _coloringType = coloringType;
        _title = title;
        _attrName = attrName;
        _topDescription = topDescription;
        _bottomDescription = bottomDescription;
        _isActive = isActive;
    }
    return self;
}

@end

@interface OARouteWidthMode : NSObject

@property (nonatomic) NSString *title;
@property (nonatomic) NSString *icon;
@property (nonatomic) NSString *widthKey;

+ (OARouteWidthMode *)DEFAULT;
+ (OARouteWidthMode *)THIN;
+ (OARouteWidthMode *)MEDIUM;
+ (OARouteWidthMode *)THICK;
+ (OARouteWidthMode *)CUSTOM;

+ (NSArray<OARouteWidthMode *> *)getRouteWidthModes;

@end

static OARouteWidthMode * DEFAULT;
static OARouteWidthMode * THIN;
static OARouteWidthMode * MEDIUM;
static OARouteWidthMode * THICK;
static OARouteWidthMode * CUSTOM;

static NSArray<OARouteWidthMode *> * WIDTH_MODES = @[OARouteWidthMode.THIN, OARouteWidthMode.MEDIUM, OARouteWidthMode.THICK, OARouteWidthMode.CUSTOM];

@implementation OARouteWidthMode

- (instancetype)initWithTitle:(NSString *)title icon:(NSString *)icon widthKey:(NSString *)widthKey
{
    self = [super init];
    if (self) {
        _title = title;
        _icon = icon;
        _widthKey = widthKey;
    }
    return self;
}

+ (OARouteWidthMode *)DEFAULT
{
    if (!DEFAULT)
    {
        DEFAULT = [[OARouteWidthMode alloc] initWithTitle:@"map_settings_style"
                                                     icon:nil
                                                 widthKey:nil];
    }
    return DEFAULT;
}
+ (OARouteWidthMode *)THIN
{
    if (!THIN)
    {
        THIN = [[OARouteWidthMode alloc] initWithTitle:@"rendering_value_thin_name"
                                                  icon:ACImageNameIcCustomTrackLineThin
                                              widthKey:@"thin"];
    }
    return THIN;
}

+ (OARouteWidthMode *)MEDIUM
{
    if (!MEDIUM)
    {
        MEDIUM = [[OARouteWidthMode alloc] initWithTitle:@"rendering_value_medium_name"
                                                    icon:ACImageNameIcCustomTrackLineMedium
                                                widthKey:@"medium"];
    }
    return MEDIUM;
}

+ (OARouteWidthMode *)THICK
{
    if (!THICK)
    {
        THICK = [[OARouteWidthMode alloc] initWithTitle:@"rendering_value_bold_name"
                                                   icon:ACImageNameIcCustomTrackLineBold
                                               widthKey:@"bold"];
    }
    return THICK;
}

+ (OARouteWidthMode *)CUSTOM
{
    if (!CUSTOM)
    {
        CUSTOM = [[OARouteWidthMode alloc] initWithTitle:@"shared_string_custom"
                                                    icon:ACImageNameIcCustomSlider
                                                widthKey:nil];
    }
    return CUSTOM;
}

+ (NSArray<OARouteWidthMode *> *)getRouteWidthModes
{
    return WIDTH_MODES;
}

@end

@interface OARouteLineAppearanceHudViewController() <UITableViewDelegate, UITableViewDataSource, UIScrollViewDelegate, UIColorPickerViewControllerDelegate, OAColorPickerViewControllerDelegate, OAFoldersCellDelegate, OACollectionCellDelegate, ColorCollectionViewControllerDelegate>

@property (weak, nonatomic) IBOutlet UIView *statusBarBackgroundView;

@property (weak, nonatomic) IBOutlet UIView *backButtonContainerView;
@property (weak, nonatomic) IBOutlet UIButton *backButton;
@property (weak, nonatomic) IBOutlet UIButton *backNavBarButton;

@property (weak, nonatomic) IBOutlet UIView *applyButtonContainerView;
@property (weak, nonatomic) IBOutlet UIButton *applyButton;
@property (weak, nonatomic) IBOutlet UIButton *applyNavBarButton;

@property (weak, nonatomic) IBOutlet UILabel *titleNavBarView;
@property (weak, nonatomic) IBOutlet UILabel *descriptionNavBarView;
@property (weak, nonatomic) IBOutlet UILabel *titleView;

@property (weak, nonatomic) IBOutlet UIView *contentContainer;

@property (strong, nonatomic) IBOutlet NSLayoutConstraint *backButtonLeadingConstraint;
@property (strong, nonatomic) IBOutlet NSLayoutConstraint *applyButtonTrailingConstraint;
@property (strong, nonatomic) IBOutlet NSLayoutConstraint *backNavBarLeadingConstraint;
@property (strong, nonatomic) IBOutlet NSLayoutConstraint *applyNavBarTrailingConstraint;
@property (strong, nonatomic) IBOutlet NSLayoutConstraint *titleNavBarCenterConstraint;
@property (strong, nonatomic) IBOutlet NSLayoutConstraint *titleNavBarBottomConstraint;

@property (nonatomic) OAGPXTableData *tableData;
@property (nonatomic) NSInteger sectionColors;
@property (nonatomic) OAAppSettings *settings;
@property (nonatomic) OAApplicationMode *appMode;
@property (nonatomic) OAPreviewRouteLineInfo *oldPreviewRouteLineInfo;
@property (nonatomic) OAAutoObserverProxy *mapSourceUpdatedObserver;
@property (nonatomic) OAMapPanelViewController *mapPanelViewController;
@property (nonatomic) EOARouteLineAppearancePrevScreen prevScreen;
@property (nonatomic) OAPreviewRouteLineInfo *previewRouteLineInfo;
@property (nonatomic) NSMutableArray<OASPaletteItemSolid *> *sortedColorItems;
@property (nonatomic) OAConcurrentArray<OASPaletteItemGradient *> *sortedPaletteColorItems;
@property (nonatomic) BOOL isDefaultColorRestored;
@property (nonatomic) OAGPXAppearanceCollection *appearanceCollection;
@property (nonatomic) OASPaletteItemSolid *selectedColorItem;
@property (nonatomic) OASPaletteItemGradient *selectedPaletteColorItem;
@property (nonatomic) NSInteger cellPaletteLegendIndex;
@property (nonatomic) NSInteger cellPaletteNameIndex;
@property (nonatomic) NSInteger cellColorGridIndex;

@end

@implementation OARouteLineAppearanceHudViewController
{
    OsmAndAppInstance _app;
    OARoutingHelper *_routingHelper;
    NSObject *_dataLock;

    BOOL _nightMode;
    NSString *_selectedDayNightMode;

    OAFoldersCell *_colorValuesCell;
    OACollectionViewCellState *_scrollCellsState;
    NSArray<OARouteAppearanceType *> *_coloringTypes;
    OARouteAppearanceType *_selectedType;
    OARouteWidthMode *_selectedWidthMode;
    OASPaletteItemSolid *_addedColorItemOnMac;
}

@dynamic statusBarBackgroundView, contentContainer;

- (instancetype)initWithAppMode:(OAApplicationMode *)appMode prevScreen:(EOARouteLineAppearancePrevScreen)prevScreen
{
    self = [super initWithNibName:@"OARouteLineAppearanceHudViewController"
                           bundle:nil];
    if (self)
    {
        _appMode = appMode;
        _prevScreen = prevScreen;
        [self commonInit];
    }
    return self;
}

- (void)commonInit
{
    _app = [OsmAndApp instance];
    _dataLock = [[NSObject alloc] init];
    _appearanceCollection = [OAGPXAppearanceCollection sharedInstance];
    _sortedPaletteColorItems = [[OAConcurrentArray alloc] init];
    _mapPanelViewController = [OARootViewController instance].mapPanel;
    [_mapPanelViewController.mapViewController.mapView setAzimuth:0.0];
    [_mapPanelViewController.mapViewController.mapView cancelAllAnimations];
    
    _app.mapMode = OAMapModeFree;
    _settings = [OAAppSettings sharedManager];
    _routingHelper = [OARoutingHelper sharedInstance];

    _mapSourceUpdatedObserver = [[OAAutoObserverProxy alloc] initWith:self
                                                 withHandler:@selector(onMapSourceUpdated)
                                                  andObserve:[OARootViewController instance].mapPanel.mapViewController.mapSourceUpdatedObservable];

    [self updateAllValues];
    [self setOldValues];
    [self updateRouteLayer:_previewRouteLineInfo];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(productPurchased:)
                                                 name:OAIAPProductPurchasedNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(productsRestored:)
                                                 name:OAIAPProductsRestoredNotification
                                               object:nil];
}

- (void)setOldValues
{
    _oldPreviewRouteLineInfo = [_mapPanelViewController.mapViewController.mapLayers.routeMapLayer getPreviewRouteLineInfo] ?: _previewRouteLineInfo;
}

- (void)updateAllValues
{
    _nightMode = _settings.isAppMapNightMode;
    _selectedDayNightMode = OALocalizedString(_nightMode ? @"daynight_mode_night" : @"day");
    
    _previewRouteLineInfo = [self createPreviewRouteLineInfo];
    
    _selectedColorItem = [_appearanceCollection getColorItemWithValue:(int)[_previewRouteLineInfo getCustomColor:_nightMode]] ?: [_appearanceCollection defaultLineColorItem];
    _sortedColorItems = [NSMutableArray arrayWithArray:[_appearanceCollection getAvailableColorsSortingByLastUsed]];

    OASGradientPaletteCategory *paletteCategory = [[_previewRouteLineInfo.coloringType toGradientScaleType] toPaletteCategory];
    NSArray<OASPaletteItemGradient *> *paletteItems = paletteCategory ? [[GradientPaletteHelper shared] paletteItemsWithCategory:paletteCategory sortMode:OASPaletteSortMode.lastUsedTime] : @[];
    [_sortedPaletteColorItems replaceAllWithObjectsSync:paletteItems];
    _selectedPaletteColorItem = paletteCategory ? [[GradientPaletteHelper shared] paletteItemOrDefaultWithCategory:paletteCategory name:_previewRouteLineInfo.gradientPalette] : nil;
    if (!_selectedPaletteColorItem)
        _selectedPaletteColorItem = paletteItems.firstObject;

    NSMutableArray<OARouteAppearanceType *> *types = [NSMutableArray array];
    for (OAColoringType *coloringType in [OAColoringType getRouteColoringTypes])
    {
        if ([coloringType isRouteInfoAttribute])
            continue;

        NSString *topDescription = [coloringType isGradient] ? OALocalizedString(@"route_line_color_elevation_description") : @"";
        NSString *bottomDescription = [coloringType isGradient] ? OALocalizedString(@"grey_color_undefined") : @"";
        OARouteAppearanceType *type = [[OARouteAppearanceType alloc] initWithColoringType:coloringType
                                                                                    title:coloringType.title
                                                                                 attrName:nil
                                                                           topDescription:topDescription
                                                                        bottomDescription:bottomDescription
                                                                                 isActive:YES];

        if (_previewRouteLineInfo.coloringType == coloringType)
            _selectedType = type;

        if (coloringType != OAColoringType.DEFAULT)
            [types addObject:type];
    }

    NSArray<NSString *> *attributes = [OARouteStatisticsHelper getRouteStatisticAttrsNames:YES];
    for (NSString *attribute in attributes)
    {
        NSString *title = OALocalizedString([NSString stringWithFormat:@"%@_name", attribute]);
        NSString *topDescription = OALocalizedString([NSString stringWithFormat:@"%@_description", attribute]);
        NSString *bottomDescription = OALocalizedString(@"white_color_undefined");
        OARouteAppearanceType *type = [[OARouteAppearanceType alloc] initWithColoringType:OAColoringType.ATTRIBUTE
                                                                                    title:title
                                                                                 attrName:attribute
                                                                           topDescription:topDescription
                                                                        bottomDescription:bottomDescription
                                                                                 isActive:YES];
        [types addObject:type];

        if ([_previewRouteLineInfo.coloringType isRouteInfoAttribute]
                && [_previewRouteLineInfo.routeInfoAttribute isEqualToString:attribute])
            _selectedType = type;
    }

    _coloringTypes = types;
    _scrollCellsState = [[OACollectionViewCellState alloc] init];
    _selectedWidthMode = [self findAppropriateMode:_previewRouteLineInfo.width];
}

- (OARouteWidthMode *)findAppropriateMode:(NSString *)widthKey
{
    if (widthKey)
    {
        for (OARouteWidthMode *mode in [OARouteWidthMode getRouteWidthModes])
        {
            if (mode.widthKey && [mode.widthKey isEqualToString:widthKey])
                return mode;
        }
        return OARouteWidthMode.CUSTOM;
    }
    return OARouteWidthMode.DEFAULT;
}

- (BOOL)isDefaultWidthMode
{
    return _selectedWidthMode == OARouteWidthMode.DEFAULT;
}

- (BOOL)isCustomWidthMode
{
    return _selectedWidthMode == OARouteWidthMode.CUSTOM;
}

- (void)viewDidLoad
{
    [super viewDidLoad];

    [self generateData];
    [self setupView];

    self.tableView.delegate = self;
    self.tableView.dataSource = self;
    [self.tableView registerClass:OATableViewCustomFooterView.class
        forHeaderFooterViewReuseIdentifier:[OATableViewCustomFooterView getCellIdentifier]];
    [self registerCells];
}

- (void)viewDidAppear:(BOOL)animated
{
    [super viewDidAppear:animated];
    [_mapPanelViewController.hudViewController updateControlsLayout:YES];
    [_mapPanelViewController.hudViewController updateMapRulerDataWithDelay];
    __weak __typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t) (.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [weakSelf refreshPreviewLayer];
    });
    
    [self checkColoringAvailability];
    BOOL isAvailable = [_selectedType.coloringType isAvailableInSubscription];
    if (!isAvailable && _colorValuesCell)
    {
        [_colorValuesCell.collectionView scrollToItemAtIndexPath:[NSIndexPath indexPathForRow:[_colorValuesCell.collectionView getSelectedIndex] inSection:0]
                                                atScrollPosition:UICollectionViewScrollPositionLeft
                                                        animated:YES];
    }
}

- (void)viewWillTransitionToSize:(CGSize)size withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)coordinator
{
    [super viewWillTransitionToSize:size withTransitionCoordinator:coordinator];
    __weak __typeof(self) weakSelf = self;
    [coordinator animateAlongsideTransition:^(id<UIViewControllerTransitionCoordinatorContext> context) {
        BOOL landscape = [weakSelf isLandscape];
        if (!landscape)
            [weakSelf goExpanded];
        weakSelf.backButtonContainerView.hidden = !landscape;
        weakSelf.applyButtonContainerView.hidden = !landscape;

        NSMutableArray *indexPaths = [NSMutableArray array];
        for (NSInteger i = 0; i < weakSelf.tableData.subjects.count; i++)
        {
            OAGPXTableSectionData *sectionData = weakSelf.tableData.subjects[i];
            for (NSInteger j = 0; j < sectionData.subjects.count; j++)
            {
                OAGPXTableCellData *cellData = sectionData.subjects[j];
                if ([cellData.key hasSuffix:@"_map_style"])
                    [indexPaths addObject:[NSIndexPath indexPathForRow:j inSection:i]];
            }
        }
        if (indexPaths.count > 0)
            [weakSelf.tableView reloadRowsAtIndexPaths:indexPaths withRowAnimation:UITableViewRowAnimationNone];
    } completion:^(id<UIViewControllerTransitionCoordinatorContext>  _Nonnull context) {
        [weakSelf refreshPreviewLayer];
    }];
}

- (void)registerCells
{
    [self.tableView registerNib:[UINib nibWithNibName:OADividerCell.reuseIdentifier bundle:nil] forCellReuseIdentifier:OADividerCell.reuseIdentifier];
    [self.tableView registerNib:[UINib nibWithNibName:OASwitchTableViewCell.reuseIdentifier bundle:nil] forCellReuseIdentifier:OASwitchTableViewCell.reuseIdentifier];
    [self.tableView registerNib:[UINib nibWithNibName:OAFoldersCell.reuseIdentifier bundle:nil] forCellReuseIdentifier:OAFoldersCell.reuseIdentifier];
    [self.tableView registerNib:[UINib nibWithNibName:OATextLineViewCell.reuseIdentifier bundle:nil] forCellReuseIdentifier:OATextLineViewCell.reuseIdentifier];
    [self.tableView registerNib:[UINib nibWithNibName:OASegmentedControlCell.reuseIdentifier bundle:nil] forCellReuseIdentifier:OASegmentedControlCell.reuseIdentifier];
    [self.tableView registerNib:[UINib nibWithNibName:OASegmentSliderTableViewCell.reuseIdentifier bundle:nil] forCellReuseIdentifier:OASegmentSliderTableViewCell.reuseIdentifier];
    [self.tableView registerNib:[UINib nibWithNibName:OARightIconTableViewCell.reuseIdentifier bundle:nil] forCellReuseIdentifier:OARightIconTableViewCell.reuseIdentifier];
    [self.tableView registerNib:[UINib nibWithNibName:OACollectionSingleLineTableViewCell.reuseIdentifier bundle:nil] forCellReuseIdentifier:OACollectionSingleLineTableViewCell.reuseIdentifier];
    [self.tableView registerNib:[UINib nibWithNibName:OASimpleTableViewCell.reuseIdentifier bundle:nil] forCellReuseIdentifier:OASimpleTableViewCell.reuseIdentifier];
    [self.tableView registerNib:[UINib nibWithNibName:GradientChartCell.reuseIdentifier bundle:nil] forCellReuseIdentifier:GradientChartCell.reuseIdentifier];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection
{
    [super traitCollectionDidChange:previousTraitCollection];
    
    if ([self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection])
    {
        BOOL isLightTheme = [ThemeManager shared].isLightTheme;
        [self.statusBarBackgroundView addBlurEffect:isLightTheme cornerRadius:0. padding:0.];
        [self.backButton addBlurEffect:isLightTheme cornerRadius:12. padding:0];
        [self.applyButton addBlurEffect:isLightTheme cornerRadius:12. padding:0.];
    }
}

- (void)hide
{
    __weak __typeof(self) weakSelf = self;
    [self hide:YES duration:.2 onComplete:^{
        if (weakSelf.isDefaultColorRestored)
            [weakSelf.settings.routeGradientPalette set:weakSelf.previewRouteLineInfo.gradientPalette mode:weakSelf.appMode];

        if (weakSelf.mapSourceUpdatedObserver)
        {
            [weakSelf.mapSourceUpdatedObserver detach];
            weakSelf.mapSourceUpdatedObserver = nil;
        }
        [[OADayNightHelper instance] resetTempMode];

        [weakSelf updateRouteLayer:weakSelf.oldPreviewRouteLineInfo];

        if (weakSelf.delegate)
            [weakSelf.delegate onCloseAppearance];
    }];
}

- (void)hide:(BOOL)animated duration:(NSTimeInterval)duration onComplete:(void (^)(void))onComplete
{
    __weak __typeof(self) weakSelf = self;
    [super hide:YES duration:duration onComplete:^{
        [weakSelf.mapPanelViewController.hudViewController resetToDefaultRulerLayout];
        [weakSelf.mapPanelViewController hideScrollableHudViewController];
        if (onComplete)
            onComplete();

        OARouteLayer *routeLayer = weakSelf.mapPanelViewController.mapViewController.mapLayers.routeMapLayer;
        OAPreviewRouteLineLayer *previewLayer = weakSelf.mapPanelViewController.mapViewController.mapLayers.routePreviewLayer;
        [routeLayer setPreviewRouteLineInfo:nil];
        [previewLayer setPreviewRouteLineInfo:nil];
        [weakSelf.mapPanelViewController.mapViewController runWithRenderSync:^{
            [routeLayer resetLayer];
            [previewLayer resetLayer];
            [routeLayer refreshRoute];
        }];

        if (weakSelf.prevScreen == EOARouteLineAppearancePrevScreenSettings)
        {
            UINavigationController *navigationController = [OARootViewController instance].navigationController;
            [navigationController pushViewController:[[OAMainSettingsViewController alloc] init] animated:NO];
            [navigationController pushViewController:[[OAConfigureProfileViewController alloc] initWithAppMode:weakSelf.appMode targetScreenKey:nil] animated:NO];
            [navigationController pushViewController:[[OAProfileNavigationSettingsViewController alloc] initWithAppMode:weakSelf.appMode] animated:YES];
        }
        else if (weakSelf.prevScreen == EOARouteLineAppearancePrevScreenNavigation)
        {
            [weakSelf.mapPanelViewController showRouteInfo];
            [weakSelf.mapPanelViewController showRoutePreferences];
        }
    }];
}

- (void)setupView
{
    [self setupButtonsNavigationBarView];
}

- (void)setupButtonsNavigationBarView
{
    [self updateNavigationBarHeight];
    [self.statusBarBackgroundView addBlurEffect:[ThemeManager shared].isLightTheme cornerRadius:0. padding:0.];
    [self.titleNavBarView setText:OALocalizedString(@"customize_route_line")];
    [self.descriptionNavBarView setText:_appMode.name];
    [self.titleNavBarView setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    [self.descriptionNavBarView setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];

    BOOL isRTL = [self.statusBarBackgroundView isDirectionRTL];
    UIImage *backImage = [UIImage templateImageNamed:ACImageNameIcCustomArrowBack];
    [self.backButton setImage:isRTL ? backImage.imageFlippedForRightToLeftLayoutDirection : backImage
                     forState:UIControlStateNormal];
    self.backButton.imageView.tintColor = [UIColor colorNamed:ACColorNameIconColorActive];
    [self.backButton addBlurEffect:[ThemeManager shared].isLightTheme cornerRadius:12. padding:0];
    self.backButton.accessibilityLabel = localizedString(@"shared_string_dismiss");
    backImage = [UIImage imageNamed:ACImageNameIcNavbarChevron];

    [self.backNavBarButton setImage:isRTL ? backImage.imageFlippedForRightToLeftLayoutDirection : backImage
                           forState:UIControlStateNormal];
    self.backNavBarButton.imageView.tintColor = [UIColor colorNamed:ACColorNameIconColorActive];
    [self.backNavBarButton setAttributedTitle:
                    [[NSAttributedString alloc] initWithString:OALocalizedString(@"shared_string_back")
                                                    attributes:@{ NSFontAttributeName:[UIFont preferredFontForTextStyle:UIFontTextStyleBody] }]
                                     forState:UIControlStateNormal];
    [self.backNavBarButton setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    self.backNavBarButton.titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [NSLayoutConstraint activateConstraints:@[
            [self.backNavBarButton.titleLabel.leadingAnchor constraintEqualToAnchor:self.backNavBarButton.leadingAnchor constant:20.],
            [self.backNavBarButton.titleLabel.trailingAnchor constraintEqualToAnchor:self.backNavBarButton.trailingAnchor],
            [self.backNavBarButton.titleLabel.topAnchor constraintEqualToAnchor:self.backNavBarButton.topAnchor],
            [self.backNavBarButton.titleLabel.bottomAnchor constraintEqualToAnchor:self.backNavBarButton.bottomAnchor]
    ]];

    [self.applyButton addBlurEffect:[ThemeManager shared].isLightTheme cornerRadius:12. padding:0.];
    [self.applyButton setAttributedTitle:
                    [[NSAttributedString alloc] initWithString:OALocalizedString(@"shared_string_apply")
                                                    attributes:@{ NSFontAttributeName:[UIFont scaledBoldSystemFontOfSize:17.] }]
                                forState:UIControlStateNormal];
    [self.applyNavBarButton setAttributedTitle:
                    [[NSAttributedString alloc] initWithString:OALocalizedString(@"shared_string_apply")
                                                    attributes:@{ NSFontAttributeName:[UIFont scaledBoldSystemFontOfSize:17.] }]
                                      forState:UIControlStateNormal];
    [self.applyNavBarButton setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [self.titleNavBarView.superview setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];

    self.applyNavBarButton.titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [NSLayoutConstraint activateConstraints:@[
            [self.applyNavBarButton.titleLabel.leadingAnchor constraintEqualToAnchor:self.applyNavBarButton.leadingAnchor],
            [self.applyNavBarButton.titleLabel.trailingAnchor constraintEqualToAnchor:self.applyNavBarButton.trailingAnchor],
            [self.applyNavBarButton.titleLabel.topAnchor constraintEqualToAnchor:self.applyNavBarButton.topAnchor],
            [self.applyNavBarButton.titleLabel.bottomAnchor constraintEqualToAnchor:self.applyNavBarButton.bottomAnchor]
    ]];
}

- (OARouteAppearanceType *)getRouteAppearanceType:(OAColoringType *)coloringType
{
    if (_coloringTypes)
    {
        for (OARouteAppearanceType *routeType in _coloringTypes)
        {
            if (routeType.coloringType == coloringType)
                return routeType;
        }
    }
    return [[OARouteAppearanceType alloc] initWithColoringType:coloringType
                                                         title:coloringType.title
                                                      attrName:nil
                                                   topDescription:@""
                                             bottomDescription:@""
                                             isActive:[coloringType isAvailableForDrawingRoute:[_routingHelper getRoute]
                                                                                 attributeName:nil]];
}

- (void)generateData
{
    if (_previewRouteLineInfo)
    {
        _tableData = [OAGPXTableData new];

        // color section
        OAGPXTableSectionData *colorsSectionData = [OAGPXTableSectionData withData:@{
                kTableKey: @"section_color",
                kSectionHeader: OALocalizedString(@"shared_string_color"),
                kSectionFooterHeight: @36.,
                kTableValues: @{ @"color_map_style": @(_previewRouteLineInfo.coloringType == OAColoringType.DEFAULT) }
        }];
        [colorsSectionData setData:@{
                kSectionFooter: [colorsSectionData.values[@"color_map_style"] boolValue]
                        ? [NSString stringWithFormat:OALocalizedString(@"route_line_use_map_style_color"),
                                                     [_settings.renderer get]]
                        : @""
        }];
        [_tableData.subjects addObject:colorsSectionData];

        OAGPXTableCellData *colorMapStyleCellData = [OAGPXTableCellData withData:@{
                kTableKey:@"cell_color_map_style",
                kCellType:OASwitchTableViewCell.reuseIdentifier,
                kCellTitle:OALocalizedString(@"map_widget_renderer")
        }];
        [colorsSectionData.subjects addObject:colorMapStyleCellData];

        // custom coloring settings
        _sectionColors = [_tableData.subjects indexOfObject:colorsSectionData];

        [self setColorCells];

        // width section
        OARouteLayer *routeLayer = _mapPanelViewController.mapViewController.mapLayers.routeMapLayer;
        OAGPXTableSectionData *widthSectionData = [OAGPXTableSectionData withData:@{
                kTableKey: @"section_width",
                kSectionHeader: OALocalizedString(@"shared_string_width"),
                kSectionFooter: [self isDefaultWidthMode]
                        ? [NSString stringWithFormat:OALocalizedString(@"route_line_use_map_style_width"),
                                                     [_settings.renderer get]]
                        : @"",
                kSectionFooterHeight: @36.,
                kTableValues: @{ @"custom_width_value": @([routeLayer getCustomRouteWidthMin]) }
        }];
        [_tableData.subjects addObject:widthSectionData];

        OAGPXTableCellData *widthMapStyleCellData = [OAGPXTableCellData withData:@{
                kTableKey:@"width_map_style",
                kCellType:OASwitchTableViewCell.reuseIdentifier,
                kCellTitle:OALocalizedString(@"map_widget_renderer")
        }];
        [widthSectionData.subjects addObject:widthMapStyleCellData];

        // custom width settings
        if (_previewRouteLineInfo.width && [NSCharacterSet.decimalDigitCharacterSet
                isSupersetOfSet:[NSCharacterSet characterSetWithCharactersInString:_previewRouteLineInfo.width]])
            widthSectionData.values[@"custom_width_value"] = @(_previewRouteLineInfo.width.integerValue);

        [self setWidthCells];

        // turn arrows section
        OAGPXTableSectionData *turnArrowsSectionData = [OAGPXTableSectionData withData:@{
                kTableKey: @"section_turn_arrows",
                kSectionFooter: OALocalizedString(@"turn_arrows_descr"),
                kSectionFooterHeight: @36.
        }];
        [_tableData.subjects addObject:turnArrowsSectionData];

        OAGPXTableCellData *turnArrowsCellData = [OAGPXTableCellData withData:@{
                kTableKey:@"turn_arrows",
                kCellType:OASwitchTableViewCell.reuseIdentifier,
                kCellTitle:OALocalizedString(@"turn_arrows")
        }];
        [turnArrowsSectionData.subjects addObject:turnArrowsCellData];

        // actions section
        OAGPXTableSectionData *resetSectionData = [OAGPXTableSectionData withData:@{
                kTableKey: @"section_reset",
                kSectionHeader:OALocalizedString(@"shared_string_actions"),
                kSectionFooterHeight: @60.
        }];
        [_tableData.subjects addObject:resetSectionData];

        OAGPXTableCellData *resetCellData = [OAGPXTableCellData withData:@{
                kTableKey: @"reset",
                kCellType: OARightIconTableViewCell.reuseIdentifier,
                kCellTitle: OALocalizedString(@"reset_to_original"),
                kCellRightIconName: ACImageNameIcCustomReset
        }];
        [resetSectionData.subjects addObject:resetCellData];
    }
}

- (OAGPXTableCellData *)getCellData:(NSIndexPath *)indexPath
{
    return _tableData.subjects[indexPath.section].subjects[indexPath.row];
}

- (BOOL)hasInitialState
{
    return NO;
}

- (CGFloat)expandedMenuHeight
{
    return DeviceScreenHeight / 2;
}

- (CGFloat)getToolbarHeight
{
    return self.currentState == EOADraggableMenuStateInitial ? [OAUtilities getBottomMargin] : 0.;
}

- (BOOL)stopChangingHeight:(UIView *)view
{
    return [view isKindOfClass:[UISlider class]]
            || [view isKindOfClass:[UISegmentedControl class]]
            || [view isKindOfClass:[UICollectionView class]];
}

- (void)setupModeViewShadowVisibility
{
    self.topHeaderContainerView.layer.shadowOpacity = 0.0;
}

- (BOOL)showStatusBarWhenFullScreen
{
    return YES;
}

- (BOOL)hasCustomStatusBar
{
    return YES;
}

- (CGFloat)getStatusBarHeight
{
    return [OAUtilities isIPad] ? [OAUtilities getStatusBarHeight] : [self navigationBarHeight];
}

- (CGFloat)navigationBarHeight
{
    BOOL landscapePhone = ![OAUtilities isIPad] && CGRectGetWidth(self.view.bounds) > CGRectGetHeight(self.view.bounds);
    return landscapePhone ? 128. : 100.;
}

- (void)updateNavigationBarHeight
{
    CGFloat height = [self navigationBarHeight];
    CGRect frame = self.statusBarBackgroundView.frame;
    frame.size.height = height;
    self.statusBarBackgroundView.frame = frame;
    self.titleNavBarBottomConstraint.constant = height - 100.;
}

- (void)doAdditionalLayout
{
    [self updateNavigationBarHeight];
    CGRect guideFrame = self.view.safeAreaLayoutGuide.layoutFrame;
    CGFloat leftInset = CGRectGetMinX(guideFrame);
    CGFloat rightInset = CGRectGetWidth(self.view.bounds) - CGRectGetMaxX(guideFrame);
    UIWindow *window = self.view.window;
    if (window)
    {
        CGRect viewFrame = [self.view convertRect:self.view.bounds toView:window];
        CGRect windowSafeFrame = UIEdgeInsetsInsetRect(window.bounds, window.safeAreaInsets);
        leftInset = MAX(leftInset, CGRectGetMinX(windowSafeFrame) - CGRectGetMinX(viewFrame));
        rightInset = MAX(rightInset, CGRectGetMaxX(viewFrame) - CGRectGetMaxX(windowSafeFrame));
    }
    CGFloat missingLeftInset = MAX(0., leftInset - CGRectGetMinX(guideFrame));
    CGFloat missingRightInset = MAX(0., rightInset - (CGRectGetWidth(self.view.bounds) - CGRectGetMaxX(guideFrame)));
    self.backNavBarLeadingConstraint.constant = 12. + missingLeftInset;
    self.applyNavBarTrailingConstraint.constant = 12. + missingRightInset;
    self.titleNavBarCenterConstraint.constant = (missingLeftInset - missingRightInset) / 2.;

    BOOL isRTL = [self.backButtonContainerView isDirectionRTL];
    self.backButtonLeadingConstraint.constant = [self isLandscape]
            ? (isRTL ? 0. : [self getLandscapeViewWidth] - [OAUtilities getLeftMargin] + 10.)
            : [OAUtilities getLeftMargin] + 10.;
    self.backButtonContainerView.hidden = ![self isLandscape];

    self.applyButtonTrailingConstraint.constant = [self isLandscape]
            ? (isRTL ? [self getLandscapeViewWidth] - [OAUtilities getLeftMargin] + 10. : 0.)
            : [OAUtilities getLeftMargin] + 10.;
    self.applyButtonContainerView.hidden = ![self isLandscape];
}

- (OAPreviewRouteLineInfo *)createPreviewRouteLineInfo
{
    NSInteger colorDay = [_settings.customRouteColorDay get:_appMode];
    NSInteger colorNight = [_settings.customRouteColorNight get:_appMode];
    OAColoringType *coloringType = [_settings.routeColoringType get:_appMode];
    NSString *routeInfoAttribute = [_settings.routeInfoAttribute get:_appMode];
    NSString *widthKey = [_settings.routeLineWidth get:_appMode];
    NSString *gradientPaletteName = [_settings.routeGradientPalette get:_appMode];
    BOOL showTurnArrows = [_settings.routeShowTurnArrows get:_appMode];

    OAPreviewRouteLineInfo *previewRouteLineInfo = [[OAPreviewRouteLineInfo alloc] initWithCustomColorDay:colorDay
                                                                                         customColorNight:colorNight
                                                                                             coloringType:coloringType
                                                                                       routeInfoAttribute:routeInfoAttribute
                                                                                                    width:widthKey
                                                                                          gradientPalette:gradientPaletteName
                                                                                           showTurnArrows:showTurnArrows];
    return previewRouteLineInfo;
}

- (BOOL)isSelectedTypeSlope
{
    return _selectedType.coloringType == OAColoringType.SLOPE;
}

- (BOOL)isSelectedTypeAltitude
{
    return _selectedType.coloringType == OAColoringType.ALTITUDE;
}

- (void)refreshPreviewLayer
{
    OAPreviewRouteLineLayer *previewLayer = _mapPanelViewController.mapViewController.mapLayers.routePreviewLayer;
    CGFloat scale = UIScreen.mainScreen.scale;
    OsmAnd::PointI topLeft, bottomRight;
    if (OAUtilities.isLandscapeIpadAware)
    {
        CGPoint tL = self.scrollableView.frame.origin;
        tL.x = CGRectGetMaxX(self.scrollableView.frame) * scale;
        tL.y = (CGRectGetMaxY(self.applyButton.frame) + kAppearanceLineMargin) * scale;
        CGPoint bR = self.view.frame.origin;
        bR.x = CGRectGetMaxX(self.view.frame) * scale;
        bR.y = (CGRectGetMaxY(self.view.frame) - OAUtilities.getBottomMargin - kAppearanceLineMargin) * scale;
        [_mapPanelViewController.mapViewController.mapView convert:tL toLocation:&topLeft];
        [_mapPanelViewController.mapViewController.mapView convert:bR toLocation:&bottomRight];
    }
    else
    {
        CGPoint tL = self.statusBarBackgroundView.frame.origin;
        tL.y = (CGRectGetMaxY(self.statusBarBackgroundView.frame) + kAppearanceLineMargin) * scale;
        tL.x = tL.x * scale;
        CGPoint bR = self.scrollableView.frame.origin;
        bR.x = CGRectGetMaxX(self.scrollableView.frame) * scale;
        bR.y = (bR.y - kAppearanceLineMargin) * scale;
        [_mapPanelViewController.mapViewController.mapView convert:tL toLocation:&topLeft];
        [_mapPanelViewController.mapViewController.mapView convert:bR toLocation:&bottomRight];
    }
    
    OsmAnd::AreaI area(topLeft, bottomRight);
    [previewLayer refreshRoute:area];
}

- (void)updateRouteLayer:(OAPreviewRouteLineInfo *)previewInfo
{
    OAPreviewRouteLineLayer *previewLayer = _mapPanelViewController.mapViewController.mapLayers.routePreviewLayer;
    OARouteLayer *routeLayer = _mapPanelViewController.mapViewController.mapLayers.routeMapLayer;
    [routeLayer setPreviewRouteLineInfo:previewInfo];
    [previewLayer setPreviewRouteLineInfo:previewInfo];
    __weak __typeof(self) weakSelf = self;
    [_mapPanelViewController.mapViewController runWithRenderSync:^{
        [routeLayer resetLayer];
        [previewLayer resetLayer];
        
        [routeLayer refreshRoute];
        [weakSelf refreshPreviewLayer];
    }];
}

- (void)checkColoringAvailability
{
    BOOL isAvailable = [_selectedType.coloringType isAvailableInSubscription];
    if (!isAvailable)
        [OAPluginPopupViewController askForPlugin:kInAppId_Addon_Advanced_Widgets];
    self.applyButton.userInteractionEnabled = isAvailable;
    [self.applyButton setTitleColor:isAvailable ? [UIColor colorNamed:ACColorNameIconColorActive] : [UIColor colorNamed:ACColorNameTextColorSecondary]
                           forState:UIControlStateNormal];
    self.applyNavBarButton.userInteractionEnabled = isAvailable;
    [self.applyNavBarButton setTitleColor:isAvailable ? [UIColor colorNamed:ACColorNameIconColorActive] : [UIColor colorNamed:ACColorNameTextColorSecondary]
                           forState:UIControlStateNormal];
}

- (OAGPXTableCellData *)generateTopDescriptionCellData
{
    return [OAGPXTableCellData withData:@{
            kTableKey: @"top_description",
            kCellType: OATextLineViewCell.reuseIdentifier ,
            kCellTitle: _selectedType.topDescription
    }];
}

- (OAGPXTableCellData *)generateBottomDescriptionCellData
{
    return [OAGPXTableCellData withData:@{
            kTableKey: @"bottom_description",
            kCellType: OATextLineViewCell.reuseIdentifier ,
            kCellTitle: _selectedType.bottomDescription
    }];
}

- (OAGPXTableCellData *)generatePaletteLegendCellData
{
    return [OAGPXTableCellData withData:@{
        kTableKey: @"gradientLegend",
        kCellType: GradientChartCell.reuseIdentifier
    }];
}

- (OAGPXTableCellData *)generatePaletteNameCellData
{
    return [OAGPXTableCellData withData:@{
        kTableKey: @"paletteName",
        kCellType: OASimpleTableViewCell.reuseIdentifier,
        kCellTitle: _selectedPaletteColorItem.displayName ?: @"",
        kCellTintColor: UIColorFromRGB(color_extra_text_gray)
    }];
}

- (OAGPXTableCellData *)generateGridCellData
{
    return [OAGPXTableCellData withData:@{
        kTableKey: @"color_grid",
        kCellType: OACollectionSingleLineTableViewCell.reuseIdentifier
    }];
}

- (OAGPXTableCellData *) generateAllColorsCellData
{
    return [OAGPXTableCellData withData:@{
        kTableKey: @"allColors",
        kCellType: OASimpleTableViewCell.reuseIdentifier,
        kCellTitle: OALocalizedString(@"shared_string_all_colors"),
        kCellTintColor: [UIColor colorNamed:ACColorNameIconColorActive]
    }];
}

- (void)removeCellsFromSection:(OAGPXTableSectionData *)sectionData cellKeys:(NSArray<NSString *> *)cellKeys
{
    [sectionData.subjects.copy enumerateObjectsUsingBlock:^(OAGPXTableCellData * _Nonnull cellData, NSUInteger idx, BOOL * _Nonnull stop) {
        if ([cellKeys containsObject:cellData.key])
            [sectionData.subjects removeObject:cellData];
    }];
}

- (void)removeCellFromSection:(OAGPXTableSectionData *)sectionData cellKey:(NSString *)cellKey
{
    OAGPXTableCellData *cellData = [sectionData getSubject:cellKey];
    if (cellData)
        [sectionData.subjects removeObject:cellData];
}

- (void)clearColorSection:(BOOL)withTypes
{
    OAGPXTableSectionData *sectionData = [_tableData getSubject:@"section_color"];
    if (sectionData)
    {
        if (withTypes)
        {
            [self removeCellFromSection:sectionData cellKey:@"color_types_empty_space"];
            [self removeCellFromSection:sectionData cellKey:@"color_types"];
        }
        
        NSArray *cellKeys = @[
            @"color_day_night_empty_space",
            @"color_day_night_value",
            @"color_grid",
            @"top_description",
            @"bottom_description",
            @"gradientLegend",
            @"paletteName",
            @"allColors"
        ];
        
        for (NSString *key in cellKeys) {
            [self removeCellFromSection:sectionData cellKey:key];
        }
    }
}

- (void)clearWidthSection:(BOOL)withTypes
{
    OAGPXTableSectionData *sectionData = [_tableData getSubject:@"section_width"];
    if (sectionData)
    {
        if (withTypes)
        {
            [self removeCellFromSection:sectionData cellKey:@"width_types_empty_space"];
            [self removeCellFromSection:sectionData cellKey:@"width_value"];
            [self removeCellFromSection:sectionData cellKey:@"width_slider_empty_space"];
        }

        [self removeCellFromSection:sectionData cellKey:@"width_custom_slider"];
    }
}

- (void)setColorCells
{
    _cellPaletteLegendIndex = -1;
    _cellPaletteNameIndex = -1;
    _cellColorGridIndex = -1;
    OAGPXTableSectionData *sectionData = [_tableData getSubject:@"section_color"];
    if (sectionData)
    {
        if (![sectionData.values[@"color_map_style"] boolValue])
        {
            [self clearColorSection:NO];

            OAGPXTableCellData *colorTypesCellData = [sectionData getSubject:@"color_types"];
            if (!colorTypesCellData)
            {
                [sectionData.subjects addObject:[OAGPXTableCellData withData:@{
                        kTableKey: @"color_types_empty_space",
                        kCellType: OADividerCell.reuseIdentifier,
                        kTableValues: @{ @"float_value": @10. }
                }]];
                NSMutableArray<NSDictionary *> *lineColoringTypes = [NSMutableArray array];
                for (OARouteAppearanceType *type in _coloringTypes)
                {
                    [lineColoringTypes addObject:@{
                            @"title": type.title,
                            @"available": @(type.isActive)
                    }];
                }
                [sectionData.subjects addObject:[OAGPXTableCellData withData:@{
                        kTableKey: @"color_types",
                        kCellType: OAFoldersCell.reuseIdentifier,
                        kTableValues: @{
                                @"array_value": lineColoringTypes,
                                @"selected_integer_value": @([_coloringTypes indexOfObject:_selectedType])
                        }
                }]];
            }

            if ([_selectedType.coloringType isCustomColor])
            {
                [sectionData.subjects addObject:[OAGPXTableCellData withData:@{
                        kTableKey: @"color_day_night_empty_space",
                        kCellType: OADividerCell.reuseIdentifier,
                        kTableValues: @{ @"float_value": @8. }
                }]];
                [sectionData.subjects addObject:[OAGPXTableCellData withData:@{
                        kTableKey: @"color_day_night_value",
                        kCellType: OASegmentedControlCell.reuseIdentifier,
                        kTableValues: @{ @"array_value": @[OALocalizedString(@"day"), OALocalizedString(@"daynight_mode_night")] },
                        kCellToggle: @NO
                }]];
                [sectionData.subjects addObject:[OAGPXTableCellData withData:@{
                        kTableKey: @"color_grid",
                        kCellType: OACollectionSingleLineTableViewCell.reuseIdentifier
                }]];
                [sectionData.subjects addObject:[self generateAllColorsCellData]];
            }
            else if ([_selectedType.coloringType isGradient])
            {
                [sectionData.subjects addObject:[self generatePaletteLegendCellData]];
                _cellPaletteLegendIndex = sectionData.subjects.count - 1;
                [sectionData.subjects addObject:[self generatePaletteNameCellData]];
                _cellPaletteNameIndex = sectionData.subjects.count - 1;
                [sectionData.subjects addObject:[self generateGridCellData]];
                _cellColorGridIndex = sectionData.subjects.count - 1;
                [sectionData.subjects addObject:[self generateAllColorsCellData]];
            }
            else if ([_selectedType.coloringType isRouteInfoAttribute])
            {
                [sectionData.subjects addObject:[self generateTopDescriptionCellData]];
                [sectionData.subjects addObject:[self generateBottomDescriptionCellData]];
            }
        }
        else
        {
            [self clearColorSection:YES];
        }
        OAGPXTableCellData *colorGridCellData = [sectionData getSubject:@"color_grid"];
        if (colorGridCellData)
            _cellColorGridIndex = [sectionData.subjects indexOfObject:colorGridCellData];
    }
}

- (void)setWidthCells
{
    OAGPXTableSectionData *sectionData = [_tableData getSubject:@"section_width"];
    if (sectionData)
    {
        if (![self isDefaultWidthMode])
        {
            [self clearWidthSection:NO];

            OAGPXTableCellData *widthValueCellData = [sectionData getSubject:@"width_value"];
            if (!widthValueCellData)
            {
                [sectionData.subjects addObject:[OAGPXTableCellData withData:@{
                        kTableKey: @"width_types_empty_space",
                        kCellType: OADividerCell.reuseIdentifier,
                        kTableValues: @{ @"float_value": @12. }
                }]];
                [sectionData.subjects addObject:[OAGPXTableCellData withData:@{
                        kTableKey: @"width_value",
                        kCellType: OASegmentedControlCell.reuseIdentifier,
                        kTableValues: @{ @"array_value": [OARouteWidthMode getRouteWidthModes] },
                        kCellToggle: @YES
                }]];
                [sectionData.subjects addObject:[OAGPXTableCellData withData:@{
                        kTableKey: @"width_slider_empty_space",
                        kCellType: OADividerCell.reuseIdentifier,
                        kTableValues: @{ @"float_value": [self isCustomWidthMode] ? @6. : @19. }
                }]];
            }

            OAGPXTableCellData *widthCustomSliderCellData = [sectionData getSubject:@"width_custom_slider"];
            if ([self isCustomWidthMode] && !widthCustomSliderCellData)
            {
                OARouteLayer *routeLayer = _mapPanelViewController.mapViewController.mapLayers.routeMapLayer;
                NSMutableArray<NSString *> *customWidthValues = [NSMutableArray array];
                for (NSInteger i = [routeLayer getCustomRouteWidthMin]; i <= [routeLayer getCustomRouteWidthMax]; i++)
                {
                    [customWidthValues addObject:[NSString stringWithFormat:@"%li", i]];
                }

                [sectionData.subjects addObject:[OAGPXTableCellData withData:@{
                        kTableKey: @"width_custom_slider",
                        kCellType: OASegmentSliderTableViewCell.reuseIdentifier,
                        kTableValues: @{
                                @"custom_string_value": [NSString stringWithFormat:@"%li",
                                        [sectionData.values[@"custom_width_value"] integerValue]],
                                @"array_value": customWidthValues
                        }
                }]];
            }
        }
        else
        {
            [self clearWidthSection:YES];
        }
    }
}

#pragma mark - Cell action methods

- (void)onSwitch:(BOOL)toggle tableData:(OAGPXBaseTableData *)tableData
{
    if ([tableData.key isEqualToString:@"cell_color_map_style"])
    {
        OAGPXTableSectionData *sectionData = [_tableData getSubject:@"section_color"];
        if (sectionData)
        {
            sectionData.values[@"color_map_style"] = @(toggle);
            if (toggle)
            {
                _selectedType = [self getRouteAppearanceType:OAColoringType.DEFAULT];
                self.applyButton.userInteractionEnabled = YES;
                self.applyNavBarButton.userInteractionEnabled = YES;
                [self.applyButton setTitleColor:[UIColor colorNamed:ACColorNameIconColorActive] forState:UIControlStateNormal];
                [self.applyNavBarButton setTitleColor:[UIColor colorNamed:ACColorNameIconColorActive] forState:UIControlStateNormal];
            }
            else if (_selectedType.coloringType == OAColoringType.DEFAULT)
            {
                _selectedType = [self getRouteAppearanceType:OAColoringType.CUSTOM_COLOR];
            }
            else
            {
                _selectedType = [self getRouteAppearanceType:_previewRouteLineInfo.coloringType];
            }

            _previewRouteLineInfo.coloringType = _selectedType.coloringType;
            [self updateRouteLayer:_previewRouteLineInfo];
        }
    }
    else if ([tableData.key isEqualToString:@"width_map_style"])
    {
        _selectedWidthMode = toggle ? OARouteWidthMode.DEFAULT : [OARouteWidthMode getRouteWidthModes].firstObject;
        _previewRouteLineInfo.width = _selectedWidthMode.widthKey;
        [self updateRouteLayer:_previewRouteLineInfo];
    }
    else if ([tableData.key isEqualToString:@"turn_arrows"])
    {
        _previewRouteLineInfo.showTurnArrows = toggle;
        [self updateRouteLayer:_previewRouteLineInfo];
    }
}

- (BOOL)isOn:(OAGPXBaseTableData *)tableData
{
    if ([tableData.key isEqualToString:@"cell_color_map_style"])
    {
        OAGPXTableSectionData *sectionData = [_tableData getSubject:@"section_color"];
        if (sectionData)
            return [sectionData.values[@"color_map_style"] boolValue];
    }
    else if ([tableData.key isEqualToString:@"width_map_style"])
    {
        return [self isDefaultWidthMode];
    }
    else if ([tableData.key isEqualToString:@"turn_arrows"])
    {
        return _previewRouteLineInfo.showTurnArrows;
    }

    return NO;
}

- (void)updateData:(OAGPXBaseTableData *)tableData
{
    if ([tableData.key isEqualToString:@"cell_color_map_style"] && [_selectedType.coloringType isCustomColor])
    {
        [self updateSelectedColorsIfNeeded];
    }
    else if ([tableData.key isEqualToString:@"color_types"])
    {
        tableData.values[@"selected_integer_value"] = @([_coloringTypes indexOfObject:_selectedType]);
    }
    else if ([tableData.key isEqualToString:@"color_day_night_value"])
    {
        [[OADayNightHelper instance] setTempMode:_nightMode ? DayNightModeNight : DayNightModeDay];
    }
    else if ([tableData.key isEqualToString:@"top_description"])
    {
        [tableData setData:@{ kCellTitle: _selectedType.topDescription }];
    }
    else if ([tableData.key isEqualToString:@"bottom_description"])
    {
        [tableData setData:@{ kCellTitle: _selectedType.bottomDescription }];
    }
    else if ([tableData.key isEqualToString:@"width_slider_empty_space"])
    {
        tableData.values[@"float_value"] = @([self isCustomWidthMode] ? 6. : 19.);
    }
    else if ([tableData.key isEqualToString:@"width_custom_slider"])
    {
        OAGPXTableSectionData *sectionData = [_tableData getSubject:@"section_width"];
        if (sectionData)
        {
            _previewRouteLineInfo.width = [NSString stringWithFormat:@"%li", [sectionData.values[@"custom_width_value"] integerValue]];
            [self updateRouteLayer:_previewRouteLineInfo];
            tableData.values[@"custom_string_value"] = [NSString stringWithFormat:@"%li", [sectionData.values[@"custom_width_value"] integerValue]];
        }
    }
    else if ([tableData.key isEqualToString:@"width_value"])
    {
        OAGPXTableSectionData *sectionData = [_tableData getSubject:@"section_width"];
        if (sectionData)
        {
            _previewRouteLineInfo.width = [self isCustomWidthMode]
                    ? [NSString stringWithFormat:@"%li", [sectionData.values[@"custom_width_value"] integerValue]]
                    : _selectedWidthMode.widthKey;
            [self updateRouteLayer:_previewRouteLineInfo];
        }
    }
    else if ([tableData.key isEqualToString:@"section_color"])
    {
        OAGPXTableSectionData *sectionData = (OAGPXTableSectionData *) tableData;

        [self updateSelectedColorsIfNeeded];
        [self setColorCells];

        for (OAGPXTableCellData *cellData in sectionData.subjects)
        {
            [self updateData:cellData];
        }

        [sectionData setData:@{
                kSectionFooter: [sectionData.values[@"color_map_style"] boolValue]
                        ? [NSString stringWithFormat:OALocalizedString(@"route_line_use_map_style_color"),
                                                     [_settings.renderer get]]
                        : @""
        }];
    }
    else if ([tableData.key isEqualToString:@"section_width"])
    {
        OAGPXTableSectionData *sectionData = (OAGPXTableSectionData *) tableData;

        [self setWidthCells];

        for (OAGPXTableCellData *cellData in sectionData.subjects)
        {
            [self updateData:cellData];
        }

        [sectionData setData:@{
                kSectionFooter: [self isDefaultWidthMode]
                        ? [NSString stringWithFormat:OALocalizedString(@"route_line_use_map_style_width"),
                                                     [_settings.renderer get]]
                        : @""
        }];
    }
    else if ([tableData.key isEqualToString:@"paletteName"])
    {
        [tableData setData:@{
            kCellTitle: _selectedPaletteColorItem.displayName ?: @""
        }];
    }
}

- (void)updateSelectedColorsIfNeeded
{
    NSInteger dayVal = [_previewRouteLineInfo getCustomColor:NO];
    NSInteger nightVal = [_previewRouteLineInfo getCustomColor:YES];
    if (_sortedColorItems.count > 0)
    {
        NSInteger firstVal = _sortedColorItems.firstObject.colorInt;
        if (dayVal == kDefaultRouteLineDayColor)
            [_previewRouteLineInfo setCustomColor:(int)firstVal nightMode:NO];
        if (nightVal == kDefaultRouteLineNightColor)
            [_previewRouteLineInfo setCustomColor:(int)firstVal nightMode:YES];
    }
    
    NSInteger currentValue = [_previewRouteLineInfo getCustomColor:_nightMode];
    OASPaletteItemSolid *item = nil;
    for (OASPaletteItemSolid *ci in _sortedColorItems)
    {
        if (ci.colorInt == currentValue)
        {
            item = ci;
            break;
        }
    }
    
    if (item)
    {
        _selectedColorItem = item;
    }
    else
    {
        _selectedColorItem = [_appearanceCollection getColorItemWithValue:(int)currentValue];
        if (!_selectedColorItem)
            _selectedColorItem = [_appearanceCollection defaultLineColorItem];
    }
}

- (void)updateProperty:(id)value tableData:(OAGPXBaseTableData *)tableData
{
    if ([tableData.key isEqualToString:@"color_day_night_value"])
    {
        if ([value isKindOfClass:NSNumber.class])
        {
            NSInteger index = [value integerValue];
            NSArray<NSString *> *dayNightValues = tableData.values[@"array_value"];
            _nightMode = [dayNightValues[index] isEqualToString:OALocalizedString(@"daynight_mode_night")];
            _selectedDayNightMode = _nightMode ? dayNightValues[1] : dayNightValues[0];
        }
    }
    else if ([tableData.key isEqualToString:@"width_custom_slider"])
    {
        if ([value isKindOfClass:NSNumber.class])
        {
            OAGPXTableSectionData *sectionData = [_tableData getSubject:@"section_width"];
            if (sectionData)
                sectionData.values[@"custom_width_value"] = value;
        }
    }
    else if ([tableData.key isEqualToString:@"width_value"])
    {
        if ([value isKindOfClass:NSNumber.class])
        {
            NSInteger modeIndex = ((NSNumber *) value).integerValue;
            _selectedWidthMode = [OARouteWidthMode getRouteWidthModes][modeIndex];
        }
    }
}

- (void)onButtonPressed:(OAGPXBaseTableData *)tableData
{
    if ([tableData.key isEqualToString:@"reset"])
    {
        _previewRouteLineInfo = _oldPreviewRouteLineInfo;
        [self updateAllValues];
        [self updateRouteLayer:_previewRouteLineInfo];
        [self generateData];
        [UIView transitionWithView:self.tableView
                          duration:0.35f
                           options:UIViewAnimationOptionTransitionCrossDissolve
                        animations:^(void) {
                            [self.tableView reloadData];
                        }
                        completion:nil];
    }
    else if ([tableData.key isEqualToString:@"allColors"])
    {
        ItemsCollectionViewController *vc = nil;
        if ([_selectedType.coloringType isCustomColor])
        {
            vc = [[ItemsCollectionViewController alloc] initWithCollectionType:ColorCollectionTypeColorItems items:[_appearanceCollection getAvailableColorsSortingByLastUsed] selectedItem:_selectedColorItem];
            NSIndexPath *colorsIndexPath = [NSIndexPath indexPathForRow:_cellColorGridIndex inSection:_sectionColors];
            vc.hostPaletteTableView = self.tableView;
            vc.hostPaletteIndexPath = colorsIndexPath;
            OACollectionSingleLineTableViewCell *cell = (OACollectionSingleLineTableViewCell *)[self.tableView cellForRowAtIndexPath:colorsIndexPath];
            OAColorCollectionHandler *handler = (OAColorCollectionHandler *)[cell getCollectionHandler];
            vc.hostColorHandler = handler;
        }
        else if ([_selectedType.coloringType isGradient])
        {
            vc = [[ItemsCollectionViewController alloc] initWithCollectionType:ColorCollectionTypeColorizationPaletteItems items:[_sortedPaletteColorItems asArray] selectedItem:_selectedPaletteColorItem];
        }
        
        if (vc)
        {
            vc.delegate = self;
            [self showMediumToLargeSheetViewController:vc];
        }
    }
}

- (IBAction)onBackButtonPressed:(id)sender
{
    [self hide];
}

- (IBAction)onApplyButtonPressed:(id)sender
{
    BOOL isNightMode = _nightMode;
    __weak __typeof(self) weakSelf = self;
    [self hide:YES duration:.2 onComplete:^{
        [weakSelf.settings.customRouteColorDay set:(int)[weakSelf.previewRouteLineInfo getCustomColor:NO] mode:weakSelf.appMode];
        [weakSelf.settings.customRouteColorNight set:(int)[weakSelf.previewRouteLineInfo getCustomColor:YES] mode:weakSelf.appMode];
        [weakSelf.settings.routeColoringType set:weakSelf.previewRouteLineInfo.coloringType mode:weakSelf.appMode];
        [weakSelf.settings.routeInfoAttribute set:weakSelf.previewRouteLineInfo.routeInfoAttribute mode:weakSelf.appMode];
        [weakSelf.settings.routeLineWidth set:weakSelf.previewRouteLineInfo.width mode:weakSelf.appMode];
        [weakSelf.settings.routeGradientPalette set:weakSelf.previewRouteLineInfo.gradientPalette mode:weakSelf.appMode];
        [weakSelf.settings.routeShowTurnArrows set:weakSelf.previewRouteLineInfo.showTurnArrows mode:weakSelf.appMode];
        OASPaletteItemSolid *dayItem = [weakSelf.appearanceCollection getColorItemWithValue:(int)[weakSelf.previewRouteLineInfo getCustomColor:NO]];
        OASPaletteItemSolid *nightItem = [weakSelf.appearanceCollection getColorItemWithValue:(int)[weakSelf.previewRouteLineInfo getCustomColor:YES]];
        if (isNightMode)
        {
            [weakSelf.appearanceCollection selectColor:dayItem];
            [weakSelf.appearanceCollection selectColor:nightItem];
        }
        else
        {
            [weakSelf.appearanceCollection selectColor:nightItem];
            [weakSelf.appearanceCollection selectColor:dayItem];
        }
        if (weakSelf.selectedPaletteColorItem)
            [[GradientPaletteHelper shared] markPaletteItemAsUsed:weakSelf.selectedPaletteColorItem];

        if (weakSelf.mapSourceUpdatedObserver)
        {
            [weakSelf.mapSourceUpdatedObserver detach];
            weakSelf.mapSourceUpdatedObserver = nil;
        }
        [[OADayNightHelper instance] resetTempMode];

        [weakSelf updateRouteLayer:weakSelf.previewRouteLineInfo];

        if (weakSelf.delegate)
            [weakSelf.delegate onCloseAppearance];
    }];
}

#pragma mark - OADraggableViewActions

- (void)onViewStateChanged:(CGFloat)height
{
}

- (void)onViewHeightChanged:(CGFloat)height
{
}

#pragma mark - UITableViewDataSource

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView
{
    return _tableData.subjects.count;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section
{
    return _tableData.subjects[section].subjects.count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section
{
    return _tableData.subjects[section].header;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath
{
    OAGPXTableCellData *cellData = [self getCellData:indexPath];
    UITableViewCell *outCell = nil;
    if ([cellData.type isEqualToString:OADividerCell.reuseIdentifier])
    {
        OADividerCell *cell = [self.tableView dequeueReusableCellWithIdentifier:OADividerCell.reuseIdentifier];
        cell.backgroundColor = [UIColor colorNamed:ACColorNameGroupBg];
        cell.dividerColor = [UIColor colorNamed:ACColorNameCustomSeparator];
        cell.dividerInsets = UIEdgeInsetsZero;
        cell.separatorInset = UIEdgeInsetsMake(0., self.tableView.frame.size.width, 0., 0.);
        cell.dividerHight = 0.;
        outCell = cell;
    }
    else if ([cellData.type isEqualToString:OASwitchTableViewCell.reuseIdentifier])
    {
        OASwitchTableViewCell *cell = [self.tableView dequeueReusableCellWithIdentifier:OASwitchTableViewCell.reuseIdentifier];
        [cell leftIconVisibility:NO];
        [cell descriptionVisibility:NO];
        cell.switchView.on = [self isOn:cellData];
        cell.titleLabel.text = cellData.title;
        cell.switchView.tag = indexPath.section << 10 | indexPath.row;
        [cell.switchView removeTarget:self action:NULL forControlEvents:UIControlEventValueChanged];
        [cell.switchView addTarget:self action:@selector(onSwitchPressed:) forControlEvents:UIControlEventValueChanged];
        return cell;
    }
    else if ([cellData.type isEqualToString:OAFoldersCell.reuseIdentifier])
    {
        if (_colorValuesCell == nil)
        {
            OAFoldersCell *cell = [self.tableView dequeueReusableCellWithIdentifier:OAFoldersCell.reuseIdentifier];
            _colorValuesCell = cell;
            _colorValuesCell.selectionStyle = UITableViewCellSelectionStyleNone;
            _colorValuesCell.separatorInset = UIEdgeInsetsMake(0., DeviceScreenWidth, 0., 0.);
            _colorValuesCell.collectionView.contentInset = UIEdgeInsetsMake(0., 8. , 0., 20.);
            _colorValuesCell.backgroundColor = [UIColor colorNamed:ACColorNameGroupBg];
            _colorValuesCell.collectionView.backgroundColor = [UIColor colorNamed:ACColorNameGroupBg];
            _colorValuesCell.collectionView.cellIndex = indexPath;
            _colorValuesCell.collectionView.state = _scrollCellsState;
            _colorValuesCell.collectionView.foldersDelegate = self;
        }
        if (_colorValuesCell)
        {
            NSInteger selectedIndex = [cellData.values[@"selected_integer_value"] integerValue];
            [_colorValuesCell.collectionView setValues:cellData.values[@"array_value"]
                                     withSelectedIndex:selectedIndex != NSNotFound ? selectedIndex : 0];
            [_colorValuesCell.collectionView reloadData];
        }
        outCell = _colorValuesCell;
    }
    else if ([cellData.type isEqualToString:OATextLineViewCell.reuseIdentifier])
    {
        OATextLineViewCell *cell = [self.tableView dequeueReusableCellWithIdentifier:OATextLineViewCell.reuseIdentifier];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        cell.separatorInset = UIEdgeInsetsMake(0., self.tableView.frame.size.width, 0., 0.);
        cell.textView.textColor = [UIColor colorNamed:ACColorNameTextColorSecondary];
        [cell makeSmallMargins:indexPath.row != [self tableView:tableView numberOfRowsInSection:indexPath.section] - 1];
        cell.textView.text = cellData.title;
        cell.textView.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
        outCell = cell;
    }
    else if ([cellData.type isEqualToString:OASegmentedControlCell.reuseIdentifier])
    {
        NSArray *arrayValue = cellData.values[@"array_value"];
        OASegmentedControlCell *cell = cellData.values[@"cell_value"];
        if (cell == nil)
        {
            cell = [self.tableView dequeueReusableCellWithIdentifier:OASegmentedControlCell.reuseIdentifier];
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            cell.separatorInset = UIEdgeInsetsMake(0., self.tableView.frame.size.width, 0., 0.);
            cell.backgroundColor = [UIColor colorNamed:ACColorNameGroupBg];
            cell.segmentedControl.backgroundColor = [[UIColor colorNamed:ACColorNameIconColorActive] colorWithAlphaComponent:.1];
            [cell changeHeight:YES];
            UIFont *font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
            [cell.segmentedControl setTitleTextAttributes:@{
                NSForegroundColorAttributeName : UIColor.whiteColor,
                NSFontAttributeName : font }
                                                 forState:UIControlStateSelected];
            [cell.segmentedControl setTitleTextAttributes:@{
                NSForegroundColorAttributeName : [UIColor colorNamed:ACColorNameTextColorActive],
                NSFontAttributeName : font }
                                                 forState:UIControlStateNormal];

            cell.segmentedControl.selectedSegmentTintColor = [UIColor colorNamed:ACColorNameIconColorActive];
        }
        
        [cell.segmentedControl removeAllSegments];
        for (NSInteger i = 0; i < arrayValue.count; i++)
        {
            id value = arrayValue[i];
            if ([value isKindOfClass:OARouteWidthMode.class])
                value = ((OARouteWidthMode *) value).icon;
            if ([value isKindOfClass:NSString.class])
            {
                if (cellData.toggle)
                {
                    UIImage *icon = [UIImage templateImageNamed:value];
                    if (i == cell.segmentedControl.numberOfSegments)
                        [cell.segmentedControl insertSegmentWithImage:icon atIndex:i animated:NO];
                    else
                        [cell.segmentedControl setImage:icon forSegmentAtIndex:i];
                }
                else
                {
                    if (i == cell.segmentedControl.numberOfSegments)
                        [cell.segmentedControl insertSegmentWithTitle:value atIndex:i animated:NO];
                    else
                        [cell.segmentedControl setTitle:value forSegmentAtIndex:i];
                }
            }
        }
        
        NSInteger selectedIndex = 0;
        if ([cellData.key isEqualToString:@"color_day_night_value"])
        {
            NSInteger idx = [arrayValue indexOfObject:_selectedDayNightMode];
            if (idx != NSNotFound)
                selectedIndex = idx;
        }
        else if ([cellData.key isEqualToString:@"width_value"])
        {
            NSInteger idx = [[OARouteWidthMode getRouteWidthModes] indexOfObject:_selectedWidthMode];
            if (idx != NSNotFound)
                selectedIndex = idx;
        }

        [cell.segmentedControl setSelectedSegmentIndex:selectedIndex];
        cell.segmentedControl.tag = indexPath.section << 10 | indexPath.row;
        [cell.segmentedControl removeTarget:nil action:NULL forControlEvents:UIControlEventValueChanged];
        [cell.segmentedControl addTarget:self action:@selector(segmentChanged:) forControlEvents:UIControlEventValueChanged];
        NSMutableDictionary *values = [cellData.values mutableCopy];
        values[@"cell_value"] = cell;
        [cellData setData:values];
        outCell = cell;
    }
    else if ([cellData.type isEqualToString:OASegmentSliderTableViewCell.reuseIdentifier])
    {
        OASegmentSliderTableViewCell *cell = [self.tableView dequeueReusableCellWithIdentifier:OASegmentSliderTableViewCell.reuseIdentifier];
        NSArray *arrayValue = cellData.values[@"array_value"];
        cell.topRightLabel.textColor = [UIColor colorNamed:ACColorNameTextColorActive];
        cell.topRightLabel.font = [UIFont scaledSystemFontOfSize:17. weight:UIFontWeightMedium];
        [cell showLabels:NO topRight:NO bottomLeft:YES bottomRight:YES];
        cell.bottomLeftLabel.text = arrayValue.firstObject;
        cell.bottomRightLabel.text = arrayValue.lastObject;
        [cell.sliderView setNumberOfMarks:arrayValue.count];
        cell.sliderView.selectedMark = [arrayValue indexOfObject:cellData.values[@"custom_string_value"]];
        cell.sliderView.tag = indexPath.section << 10 | indexPath.row;
        [cell.sliderView removeTarget:self action:NULL forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside];
        [cell.sliderView addTarget:self action:@selector(sliderChanged:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside];
        outCell = cell;
    }
    else if ([cellData.type isEqualToString:OARightIconTableViewCell.reuseIdentifier])
    {
        OARightIconTableViewCell *cell = [self.tableView dequeueReusableCellWithIdentifier:OARightIconTableViewCell.reuseIdentifier];
        [cell leftIconVisibility:NO];
        [cell descriptionVisibility:NO];
        cell.titleLabel.textColor = [UIColor colorNamed:ACColorNameTextColorActive];
        cell.rightIconView.tintColor = [UIColor colorNamed:ACColorNameIconColorActive];
        cell.titleLabel.text = cellData.title;
        cell.rightIconView.image = [UIImage templateImageNamed:cellData.rightIconName];
        return cell;
    }
    else if ([cellData.type isEqualToString:OACollectionSingleLineTableViewCell.reuseIdentifier])
    {
        OACollectionSingleLineTableViewCell *cell = [self.tableView dequeueReusableCellWithIdentifier:OACollectionSingleLineTableViewCell.reuseIdentifier];
        cell.separatorInset = UIEdgeInsetsZero;
        BOOL isSolidColorSelected = [_selectedType.coloringType isCustomColor];
        BOOL isGradientColorSelected = [_selectedType.coloringType isGradient];
        BOOL isRightActionButtonVisible = isSolidColorSelected || isGradientColorSelected;
        [cell rightActionButtonVisibility:isRightActionButtonVisible];
        [cell.rightActionButton setImage:isRightActionButtonVisible ? [UIImage imageNamed:ACImageNameIcCustomAdd] : nil forState:UIControlStateNormal];
        cell.rightActionButton.tag = isRightActionButtonVisible ? (indexPath.section << 10 | indexPath.row) : 0;
        cell.rightActionButton.accessibilityLabel = isRightActionButtonVisible ? OALocalizedString(isSolidColorSelected ? @"shared_string_add_color" : @"add_palette") : nil;
        [cell.rightActionButton removeTarget:nil action:nil forControlEvents:UIControlEventAllEvents];
        if ([_selectedType.coloringType isCustomColor])
        {
            OAColorCollectionHandler *colorHandler = [[OAColorCollectionHandler alloc] initWithData:@[_sortedColorItems] collectionView:cell.collectionView];
            colorHandler.delegate = self;
            colorHandler.hostVC = self;
            NSInteger selectedIndex = [_appearanceCollection indexOfColorItem:_selectedColorItem items:_sortedColorItems];
            if (selectedIndex != NSNotFound)
                [colorHandler setSelectedIndexPath:[NSIndexPath indexPathForRow:selectedIndex inSection:0]];
            [cell setCollectionHandler:colorHandler];
            [cell.rightActionButton addTarget:self action:@selector(onColorCellButtonPressed:) forControlEvents:UIControlEventTouchUpInside];
        }
        else if (isGradientColorSelected)
        {
            PaletteCollectionHandler *paletteHandler = [[PaletteCollectionHandler alloc] initWithData:@[[_sortedPaletteColorItems asArray]] collectionView:cell.collectionView];
            paletteHandler.delegate = self;
            NSInteger selectedIndex = [[GradientPaletteHelper shared] indexOf:_selectedPaletteColorItem in:[_sortedPaletteColorItems asArray]];
            OASGradientPaletteCategory *paletteCategory = [[_selectedType.coloringType toGradientScaleType] toPaletteCategory];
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
    else if ([cellData.type isEqualToString:OASimpleTableViewCell.reuseIdentifier])
    {
        OASimpleTableViewCell *cell = [self.tableView dequeueReusableCellWithIdentifier:OASimpleTableViewCell.reuseIdentifier];
        [cell leftIconVisibility:NO];
        [cell descriptionVisibility:NO];
        BOOL isPaletteName = [cellData.key isEqualToString:@"paletteName"];
        cell.selectionStyle = isPaletteName ? UITableViewCellSelectionStyleNone : UITableViewCellSelectionStyleDefault;
        cell.separatorInset = UIEdgeInsetsMake(0., isPaletteName ? 0. : self.tableView.frame.size.width, 0., 0.);
        cell.titleLabel.text = cellData.title;
        cell.titleLabel.textColor = cellData.tintColor ?: [UIColor colorNamed:ACColorNameTextColorPrimary];
        cell.titleLabel.font = [UIFont preferredFontForTextStyle:isPaletteName ? UIFontTextStyleFootnote : UIFontTextStyleBody];
        return cell;
    }
    else if ([cellData.type isEqualToString:GradientChartCell.reuseIdentifier])
    {
        GradientChartCell *cell = [self.tableView dequeueReusableCellWithIdentifier:GradientChartCell.reuseIdentifier];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        cell.separatorInset = UIEdgeInsetsMake(0, CGFLOAT_MAX, 0, 0);
        cell.heightConstraint.constant = 75;
        cell.chartView.extraTopOffset = 15;
        cell.chartView.extraBottomOffset = 24;

        [GpxUIHelper setupGradientChartWithChart:cell.chartView
                             useGesturesAndScale:NO
                                  xAxisGridColor:[UIColor colorNamed:ACColorNameChartAxisGridLine]
                                     labelsColor:[UIColor colorNamed:ACColorNameTextColorSecondary]];

        OASColorPalette *colorPalette = [_selectedPaletteColorItem getColorPalette];
        if (!colorPalette)
            return cell;

        OASGradientFileType *fileType = _selectedPaletteColorItem.properties.fileType;
        if ([_selectedPaletteColorItem isFixed])
            colorPalette = [GradientFormatter getAdjustedPaletteWithOriginalPalette:colorPalette analysis:nil fileType:fileType];

        cell.chartView.data = [GpxUIHelper buildGradientChartWithChart:cell.chartView colorPalette:colorPalette valueFormatter:[GradientFormatter getAxisFormatterWithFileType:fileType analysis:nil]];
        [cell.chartView notifyDataSetChanged];
        [cell.chartView setNeedsDisplay];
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
    OAGPXTableSectionData *sectionData = _tableData.subjects[section];
    if (!sectionData.header || sectionData.header.length == 0)
        return 0.001;
    
    CGFloat baseHeight = [OAUtilities calculateTextBounds:sectionData.header width:self.scrollableView.frame.size.width - 40. - [OAUtilities getLeftMargin] font:[UIFont preferredFontForTextStyle:UIFontTextStyleFootnote]].height;

    if (section == 0)
        baseHeight += CGRectGetHeight(self.topHeaderContainerView.frame) * 0.5;
    
    return baseHeight;
}

- (CGFloat)tableView:(UITableView *)tableView heightForFooterInSection:(NSInteger)section
{
    OAGPXTableSectionData *sectionData = _tableData.subjects[section];
    CGFloat footerHeight = sectionData.footerHeight > 0 ? sectionData.footerHeight : 0.;

    NSString *footer = sectionData.footer;
    if (!footer || footer.length == 0)
        return footerHeight > 0 ? footerHeight : 0.001;

    return [OATableViewCustomFooterView getHeight:footer width:self.tableView.bounds.size.width] + footerHeight;
}

- (UIView *)tableView:(UITableView *)tableView viewForFooterInSection:(NSInteger)section
{
    NSString *footer = _tableData.subjects[section].footer;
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

#pragma mark - Selectors

- (void)onSwitchPressed:(id)sender
{
    UISwitch *switchView = (UISwitch *) sender;
    if (switchView)
    {
        NSIndexPath *indexPath = [NSIndexPath indexPathForRow:switchView.tag & 0x3FF inSection:switchView.tag >> 10];

        OAGPXTableCellData *cellData = [self getCellData:indexPath];
        [self onSwitch:switchView.isOn tableData:cellData];

        OAGPXTableSectionData *sectionData = _tableData.subjects[indexPath.section];
        [self updateData:sectionData];

        [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:indexPath.section]
                      withRowAnimation:UITableViewRowAnimationAutomatic];
    }
}

- (void)segmentChanged:(id)sender
{
    UISegmentedControl *segment = (UISegmentedControl *) sender;
    if (segment)
    {
        NSIndexPath *indexPath = [NSIndexPath indexPathForRow:segment.tag & 0x3FF inSection:segment.tag >> 10];

        OAGPXTableCellData *cellData = [self getCellData:indexPath];
        [self updateProperty:@(segment.selectedSegmentIndex) tableData:cellData];

        OAGPXTableSectionData *sectionData = _tableData.subjects[indexPath.section];
        [self updateData:sectionData];

        [UIView setAnimationsEnabled:NO];
        [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:indexPath.section]
                      withRowAnimation:UITableViewRowAnimationNone];
        [UIView setAnimationsEnabled:YES];
    }
}

- (void)sliderChanged:(id)sender
{
    UISlider *slider = (UISlider *) sender;
    if (sender)
    {
        NSIndexPath *indexPath = [NSIndexPath indexPathForRow:slider.tag & 0x3FF inSection:slider.tag >> 10];

        OASegmentSliderTableViewCell *cell = [self.tableView cellForRowAtIndexPath:indexPath];
        OAGPXTableCellData *cellData = [self getCellData:indexPath];
        [self updateProperty:@(cell.sliderView.selectedMark + 1) tableData:cellData];
        [self updateData:cellData];

        [self.tableView reloadRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationNone];
    }
}

- (void)onColorCellButtonPressed:(UIButton *)sender
{
    NSIndexPath *indexPath = [NSIndexPath indexPathForRow:sender.tag & 0x3FF inSection:sender.tag >> 10];
    OAGPXTableCellData *cellData = [self getCellData:indexPath];
    if ([cellData.key isEqualToString:@"color_grid"])
    {
        _addedColorItemOnMac = nil;
        OAColorPickerViewController *colorViewController = [[OAColorPickerViewController alloc] init];
        colorViewController.delegate = self;
        colorViewController.closingDelegete = self;
        colorViewController.selectedColor = UIColorFromARGB(_selectedColorItem.colorInt);
        [self.navigationController presentViewController:colorViewController animated:YES completion:nil];
    }
}

- (OAColorCollectionHandler *)colorCollectionHandler
{
    if (_cellColorGridIndex == -1)
        return nil;

    NSIndexPath *colorsCollectionIndexPath = [NSIndexPath indexPathForRow:_cellColorGridIndex inSection:_sectionColors];
    OACollectionSingleLineTableViewCell *colorCell = [self.tableView cellForRowAtIndexPath:colorsCollectionIndexPath];
    OABaseCollectionHandler *colorHandler = [colorCell getCollectionHandler];
    return [colorHandler isKindOfClass:OAColorCollectionHandler.class] ? (OAColorCollectionHandler *)colorHandler : nil;
}

- (void)moveAccessibilityFocusToColorItem:(OASPaletteItemSolid *)colorItem afterDismissingViewController:(UIViewController *)viewController
{
    if (colorItem)
        [[self colorCollectionHandler] moveAccessibilityFocusToColorItem:colorItem afterDismissingViewController:viewController];
}

- (void)onPaletteCellButtonPressed:(UIButton *)sender
{
    OASGradientPaletteCategory *paletteCategory = [[_selectedType.coloringType toGradientScaleType] toPaletteCategory];
    [[GradientPaletteHelper shared] showAddPaletteEditorFrom:self paletteCategory:paletteCategory sourceView:sender];
}

#pragma mark - UIScrollViewDelegate

- (void)scrollViewDidScroll:(UIScrollView *)scrollView
{
    if ([self shouldScrollInAllModes])
        return;

    if (scrollView.contentOffset.y <= 0 || self.contentContainer.frame.origin.y != [self getStatusBarHeight])
        [scrollView setContentOffset:CGPointZero animated:NO];

    BOOL shouldShow = self.tableView.contentOffset.y > 0;
    self.topHeaderContainerView.layer.shadowOpacity = shouldShow ? 0.15 : 0.0;
}

#pragma mark - OAFoldersCellDelegate

- (void)onItemSelected:(NSInteger)index
{
    NSString *previousColoringType = _previewRouteLineInfo.coloringType.name;
    NSString *previousPaletteName = _previewRouteLineInfo.gradientPalette;
    _selectedType = _coloringTypes[index];
    if ([_selectedType.coloringType isGradient])
    {
        OASGradientPaletteCategory *paletteCategory = [[_selectedType.coloringType toGradientScaleType] toPaletteCategory];
        NSArray<OASPaletteItemGradient *> *paletteItems = paletteCategory ? [[GradientPaletteHelper shared] paletteItemsWithCategory:paletteCategory sortMode:OASPaletteSortMode.lastUsedTime] : @[];
        [_sortedPaletteColorItems replaceAllWithObjectsSync:paletteItems];
        NSString *paletteName = [_selectedType.coloringType.name isEqualToString:previousColoringType] ? previousPaletteName : [OASPaletteConstants shared].DEFAULT_NAME;
        _selectedPaletteColorItem = paletteCategory ? [[GradientPaletteHelper shared] paletteItemOrDefaultWithCategory:paletteCategory name:paletteName] : nil;
        _previewRouteLineInfo.gradientPalette = _selectedPaletteColorItem ? _selectedPaletteColorItem.id : [OASPaletteConstants shared].DEFAULT_NAME;
    }

    _previewRouteLineInfo.coloringType = _selectedType.coloringType;
    _previewRouteLineInfo.routeInfoAttribute = [_selectedType.coloringType isRouteInfoAttribute]
            ? _selectedType.attrName
            : nil;
    [self updateRouteLayer:_previewRouteLineInfo];

    OAGPXTableSectionData *sectionData = _tableData.subjects[_sectionColors];
    [self updateData:sectionData];

    [UIView transitionWithView:self.tableView
                      duration:0.35f
                       options:UIViewAnimationOptionTransitionCrossDissolve
                    animations:^(void)
                    {
                        [self.tableView reloadData];
                    }
                    completion:nil];

    [self checkColoringAvailability];
}

- (void) onMapSourceUpdated
{
    __weak __typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        [weakSelf updateRouteLayer:weakSelf.previewRouteLineInfo];
    });
}

#pragma mark - OACollectionCellDelegate

- (void)onCollectionItemSelected:(NSIndexPath *)indexPath selectedItem:(id)selectedItem collectionView:(UICollectionView *)collectionView shouldDismiss:(BOOL)shouldDismiss
{
    if ([_selectedType.coloringType isCustomColor])
    {
        if (indexPath.row < 0 || indexPath.row >= _sortedColorItems.count)
            return;
        
        OASPaletteItemSolid *picked = [selectedItem isKindOfClass:OASPaletteItemSolid.class] ? (OASPaletteItemSolid *)selectedItem : _sortedColorItems[indexPath.row];
        [self applyCustomColorItem:picked];
        if (_cellColorGridIndex > -1 && _tableData.subjects.count > _sectionColors)
        {
            OAGPXTableSectionData *sectionData = _tableData.subjects[_sectionColors];
            if (sectionData.subjects.count > _cellColorGridIndex)
            {
                OAGPXTableCellData *gridCellData = sectionData.subjects[_cellColorGridIndex];
                [self updateData:gridCellData];
                [UIView setAnimationsEnabled:NO];
                [self.tableView reloadRowsAtIndexPaths:@[[NSIndexPath indexPathForRow:_cellColorGridIndex inSection:_sectionColors]]withRowAnimation:UITableViewRowAnimationNone];
                [UIView setAnimationsEnabled:YES];
            }
        }

        return;
    }

    if (![_selectedType.coloringType isGradient])
        return;

    if (indexPath.row < 0 || indexPath.row >= [_sortedPaletteColorItems countSync])
        return;

    _selectedPaletteColorItem = [selectedItem isKindOfClass:OASPaletteItemGradient.class] ? (OASPaletteItemGradient *)selectedItem : [_sortedPaletteColorItems objectAtIndexSync:indexPath.row];
    if (_selectedPaletteColorItem)
    {
        _previewRouteLineInfo.gradientPalette = _selectedPaletteColorItem.id;
        [self updateRouteLayer:_previewRouteLineInfo];

        if (_cellPaletteNameIndex > -1 && _tableData.subjects.count >= 1)
        {
            OAGPXTableSectionData *sectionData = _tableData.subjects[_sectionColors];
            if (sectionData.subjects.count - 1 >= _cellPaletteNameIndex)
            {
                NSMutableArray<NSIndexPath *> *indexPaths = [NSMutableArray array];
                if (_cellPaletteNameIndex > -1)
                {
                    [self updateData:sectionData.subjects[_cellPaletteNameIndex]];
                    [indexPaths addObject:[NSIndexPath indexPathForRow:_cellPaletteNameIndex inSection:_sectionColors]];
                }
                if (_cellPaletteLegendIndex > -1)
                    [indexPaths addObject:[NSIndexPath indexPathForRow:_cellPaletteLegendIndex inSection:_sectionColors]];

                if (indexPaths.count > 0)
                {
                    [UIView setAnimationsEnabled:NO];
                    [self.tableView reloadRowsAtIndexPaths:indexPaths
                                          withRowAnimation:UITableViewRowAnimationNone];
                    [UIView setAnimationsEnabled:YES];
                }
            }
        }
    }
}

- (void)applyCustomColorItem:(OASPaletteItemSolid *)colorItem
{
    _selectedColorItem = colorItem;
    [_previewRouteLineInfo setCustomColor:(int)colorItem.colorInt nightMode:_nightMode];
    [self updateRouteLayer:_previewRouteLineInfo];
}

- (void)reloadCollectionData
{
    [self updateAllValues];
}

#pragma mark - ColorCollectionViewControllerDelegate

- (void)reloadData
{
    if (![_selectedType.coloringType isGradient])
        return;

    OASGradientPaletteCategory *paletteCategory = [[_selectedType.coloringType toGradientScaleType] toPaletteCategory];
    if (!paletteCategory)
        return;

    [_sortedPaletteColorItems replaceAllWithObjectsSync:[[GradientPaletteHelper shared] paletteItemsWithCategory:paletteCategory sortMode:OASPaletteSortMode.lastUsedTime]];
    if (_selectedPaletteColorItem && [[GradientPaletteHelper shared] indexOf:_selectedPaletteColorItem in:[_sortedPaletteColorItems asArray]] == NSNotFound)
    {
        _selectedPaletteColorItem = [[GradientPaletteHelper shared] defaultPaletteItemWithCategory:paletteCategory] ?: [_sortedPaletteColorItems firstObjectSync];
        _previewRouteLineInfo.gradientPalette = _selectedPaletteColorItem ? _selectedPaletteColorItem.id : [OASPaletteConstants shared].DEFAULT_NAME;
        [self updateRouteLayer:_previewRouteLineInfo];
    }
    if (_oldPreviewRouteLineInfo.gradientPalette.length > 0
        && [_oldPreviewRouteLineInfo.coloringType.name isEqualToString:_selectedType.coloringType.name]
        && ![[GradientPaletteHelper shared] paletteItemWithCategory:paletteCategory name:_oldPreviewRouteLineInfo.gradientPalette])
    {
        _oldPreviewRouteLineInfo.gradientPalette = _previewRouteLineInfo.gradientPalette;
        _isDefaultColorRestored = YES;
    }

    NSMutableArray<NSIndexPath *> *indexPaths = [NSMutableArray array];
    if (_cellColorGridIndex != -1)
        [indexPaths addObject:[NSIndexPath indexPathForRow:_cellColorGridIndex inSection:_sectionColors]];
    if (_cellPaletteNameIndex != -1 && _tableData.subjects.count > _sectionColors)
    {
        OAGPXTableSectionData *sectionData = _tableData.subjects[_sectionColors];
        if (sectionData.subjects.count > _cellPaletteNameIndex)
        {
            [self updateData:sectionData.subjects[_cellPaletteNameIndex]];
            [indexPaths addObject:[NSIndexPath indexPathForRow:_cellPaletteNameIndex inSection:_sectionColors]];
        }
    }
    if (indexPaths.count > 0)
        [self.tableView reloadRowsAtIndexPaths:indexPaths withRowAnimation:UITableViewRowAnimationNone];
}

- (void)selectPaletteItem:(OASPaletteItemGradient *)paletteItem
{
    OASGradientPaletteCategory *paletteCategory = [[_selectedType.coloringType toGradientScaleType] toPaletteCategory];
    if (paletteCategory)
        [_sortedPaletteColorItems replaceAllWithObjectsSync:[[GradientPaletteHelper shared] paletteItemsWithCategory:paletteCategory sortMode:OASPaletteSortMode.lastUsedTime]];
    NSInteger row = [[GradientPaletteHelper shared] indexOf:paletteItem in:[_sortedPaletteColorItems asArray]];
    if (row == NSNotFound)
        return;
    
    [self onCollectionItemSelected:[NSIndexPath indexPathForRow:row inSection:0] selectedItem:nil collectionView:nil shouldDismiss:YES];
}

- (void)selectColorItem:(OASPaletteItemSolid *)colorItem
{
    _sortedColorItems = [NSMutableArray arrayWithArray:[_appearanceCollection getAvailableColorsSortingByLastUsed]];
    NSInteger row = [_appearanceCollection indexOfColorItem:colorItem items:_sortedColorItems];
    if (row == NSNotFound)
        return;
    
    [self onCollectionItemSelected:[NSIndexPath indexPathForRow:row inSection:0] selectedItem:nil collectionView:nil shouldDismiss:YES];
}

- (OASPaletteItemSolid *)addAndGetNewColorItem:(UIColor *)color
{
    OASPaletteItemSolid *newColorItem = [_appearanceCollection addNewSelectedColor:color];
    if (!newColorItem)
        return nil;

    if (_cellColorGridIndex != -1)
    {
        NSIndexPath *colorsCollectionIndexPath = [NSIndexPath indexPathForRow:_cellColorGridIndex inSection:_sectionColors];
        OACollectionSingleLineTableViewCell *colorCell = [self.tableView cellForRowAtIndexPath:colorsCollectionIndexPath];
        OAColorCollectionHandler *colorHandler = (OAColorCollectionHandler *) [colorCell getCollectionHandler];
        if (colorHandler)
        {
            [_sortedColorItems insertObject:newColorItem atIndex:0];
            [colorHandler addAndSelectColor:[NSIndexPath indexPathForRow:0 inSection:0] newItem:newColorItem];
        }
    }

    return newColorItem;
}

- (void)changeColorItem:(OASPaletteItemSolid *)colorItem withColor:(UIColor *)color
{
    NSInteger row = [_appearanceCollection indexOfColorItem:colorItem items:_sortedColorItems];
    if (_cellColorGridIndex == -1 || row == NSNotFound)
        return;

    OASPaletteItemSolid *newColorItem = [_appearanceCollection changeColor:colorItem newColor:color];
    if (newColorItem)
    {
        _sortedColorItems[row] = newColorItem;
        if ([_appearanceCollection isSameColorItem:_selectedColorItem secondItem:colorItem])
            [self applyCustomColorItem:newColorItem];
        [[self colorCollectionHandler] replaceColorItem:colorItem newItem:newColorItem];
    }
}

- (OASPaletteItemSolid *)duplicateColorItem:(OASPaletteItemSolid *)colorItem
{
    OASPaletteItemSolid *duplicatedColorItem = [_appearanceCollection duplicateColor:colorItem];
    NSInteger row = [_appearanceCollection indexOfColorItem:colorItem items:_sortedColorItems];
    if (_cellColorGridIndex == -1 || row == NSNotFound || !duplicatedColorItem)
        return duplicatedColorItem;
    
    [_sortedColorItems insertObject:duplicatedColorItem atIndex:row + 1];
    [[self colorCollectionHandler] addColorItem:duplicatedColorItem afterColorItem:colorItem];
    return duplicatedColorItem;
}

- (void)deleteColorItem:(OASPaletteItemSolid *)colorItem
{
    NSInteger row = [_appearanceCollection indexOfColorItem:colorItem items:_sortedColorItems];
    if (_cellColorGridIndex == -1 || row == NSNotFound)
        return;
    
    [_appearanceCollection deleteColor:colorItem];
    [_sortedColorItems removeObjectAtIndex:row];
    [[self colorCollectionHandler] removeColorItem:colorItem];
}

#pragma mark - UIColorPickerViewControllerDelegate

- (void)colorPickerViewController:(UIColorPickerViewController *)viewController didSelectColor:(UIColor *)color continuously:(BOOL)continuously
{
    if ([OAUtilities isiOSAppOnMac])
        _addedColorItemOnMac = [self addAndGetNewColorItem:color];
}

- (void)colorPickerViewControllerDidFinish:(UIColorPickerViewController *)viewController
{
    OASPaletteItemSolid *newColorItem = [self addAndGetNewColorItem:viewController.selectedColor];
    [self moveAccessibilityFocusToColorItem:newColorItem afterDismissingViewController:viewController];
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
