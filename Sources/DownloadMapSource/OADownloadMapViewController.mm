//
//  OADownloadMapViewController.mm
//  OsmAnd Maps
//
//  Created by Anna Bibyk on 18.05.2020.
//  Copyright © 2020 OsmAnd. All rights reserved.
//

#import "OADownloadMapViewController.h"
#import "OAAppSettings.h"
#import "OARootViewController.h"
#import "OAMapViewController.h"
#import "OAMapPanelViewController.h"
#import "OsmAndApp.h"
#import "OAAppData.h"
#import "OASelectMapSourceViewController.h"
#import "OAAlertBottomSheetViewController.h"
#import "OAMapRendererView.h"
#import "OAMapCreatorHelper.h"
#import "OASQLiteTileSource.h"
#import "OAResourcesUIHelper.h"
#import "OAAutoObserverProxy.h"
#import "GeneratedAssetSymbols.h"
#import "OAMapSource.h"
#import "OASizes.h"
#import "Localization.h"
#import "OAColors.h"
#import "OAValueTableViewCell.h"
#import "OAPreviewZoomLevelsCell.h"
#import "OACustomPickerTableViewCell.h"
#import "OsmAnd_Maps-Swift.h"

#include <OsmAndCore/Utilities.h>
#include <OsmAndCore/Map/IOnlineTileSources.h>
#include <OsmAndCore/Map/OnlineTileSources.h>
#include <OsmAndCore/Map/OnlineRasterMapLayerProvider.h>

#define kMapTypeSection 0
#define kZoomSection 1
#define kZoomTilesRow 0
#define kMinZoomRow 1
#define kMinZoomPickerRow 2
#define kMaxZoomRow 3
#define kMaxZoomPickerRow 4
#define kDownloadInfoSection 2
#define kNumberOfTilesRow 0
#define kDownloadSizeRow 1

typedef OsmAnd::ResourcesManager::ResourceType OsmAndResourceType;

@interface OADownloadMapViewController() <UITableViewDelegate, UITableViewDataSource, OACustomPickerTableViewCellDelegate, OAMapSourceSelectionDelegate>

@property (weak, nonatomic) IBOutlet UITableView *tableView;
@property (weak, nonatomic) IBOutlet UIButton *cancelButton;
@property (weak, nonatomic) IBOutlet UIButton *downloadButton;
@property (nonatomic) UIImage *minZoomTileImage;
@property (nonatomic) UIImage *maxZoomTileImage;

@end

@interface OADownloadMapViewController () <OAPreviewZoomLevelsCellDelegate>
@end

@implementation OADownloadMapViewController
{
    OAMapRendererView *_mapView;
    NSArray<NSArray *> *_data;
    
    int _currentZoom;
    int _minZoom;
    int _maxZoom;
    NSInteger _numberOfTiles;
    CGFloat _downloadSize;
    NSArray<NSString *> *_possibleZoomValues;
    BOOL _minZoomPickerIsShown;
    BOOL _maxZoomPickerIsShown;
    
    EOADownloadMapLayer _layer;
    OAMapSource *_selectedSource;
    OAResourceItem *_currentItem;
    NSUInteger _previewRequestGeneration;
    OAAutoObserverProxy* _framePreparedObserver;
    CGRect _selectionRect;
    __weak UIView *_selectionHostView;
}

- (UIView *) getMiddleView
{
    return self.contentView;
}

- (CGFloat) getNavBarHeight
{
    return defaultNavBarHeight;
}

- (BOOL) supportMapInteraction
{
    return YES;
}

- (BOOL) supportFullScreen
{
    return NO;
}

- (BOOL) hasTopToolbar
{
    return YES;
}

- (BOOL)offerMapDownload
{
    return NO;
}

- (UIView *) getBottomView
{
    return self.bottomToolBarView;
}

- (BOOL) shouldShowToolbar
{
    return YES;
}

- (BOOL) disableScroll
{
    return YES;
}

- (BOOL) hasBottomToolbar
{
    return YES;
}

- (BOOL) isMapFrameNeeded
{
    return YES;
}

- (BOOL)hideButtons
{
    return YES;
}

- (ETopToolbarType) topToolbarType
{
    return ETopToolbarTypeFixed;
}

- (BOOL) isLandscape
{
    return (OAUtilities.isLandscape || OAUtilities.isIPad) && !OAUtilities.isWindowed;
}

- (CGFloat) contentHeight
{
    return DeviceScreenHeight * kOATargetPointViewFullHeightKoef;
}

- (CGFloat) mapHeightKoef
{
    if ([self isLandscape])
        return 0.7;
    // Portrait: the settings panel takes what is left under a square selection frame (like Android)
    CGFloat koef = (DeviceScreenHeight - [self safeTopInset] - [self getNavBarHeight] - DeviceScreenWidth - 10.) / DeviceScreenHeight;
    return MAX(koef, 0.4);
}

- (void) applyLocalization
{
    [self setTitle:OALocalizedString(@"shared_string_download_map")];
    [self.cancelButton setTitle:OALocalizedString(@"shared_string_cancel") forState:UIControlStateNormal];
    [self.downloadButton setTitle:OALocalizedString(@"shared_string_download") forState:UIControlStateNormal];
}

- (NSAttributedString *) getAttributedTypeStr
{
    return nil;
}

- (NSString *) getTypeStr
{
    return nil;
}

- (NSString *)getCommonTypeStr
{
    return @"";
}

- (instancetype)initWithLayer:(EOADownloadMapLayer)layer
{
    self = [super init];
    
    if (self)
    {
        _layer = layer;
    }
    return self;
}

- (void) viewDidLoad
{
    [super viewDidLoad];
    self.tableView.separatorColor = [SeparatorAppearance color];
    _framePreparedObserver = [[OAAutoObserverProxy alloc] initWith:self
                                                       withHandler:@selector(onMapRendererFramePrepared)
                                                        andObserve:[OARootViewController instance].mapPanel.mapViewController.framePreparedObservable];
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.bottomToolBarView.backgroundColor = [UIColor colorNamed:ACColorNameGroupBg];
    [self updateToolBar];
    _cancelButton.layer.cornerRadius = 9.0;
    _downloadButton.layer.cornerRadius = 9.0;
    _downloadButton.titleLabel.adjustsFontSizeToFitWidth = YES;
    _downloadButton.titleLabel.minimumScaleFactor = 0.6;
    _downloadButton.titleLabel.lineBreakMode = NSLineBreakByClipping;
    _downloadButton.contentEdgeInsets = UIEdgeInsetsMake(0., 8., 0., 8.);
    _mapView = [OARootViewController instance].mapPanel.mapViewController.mapView;
    _currentZoom = _mapView.zoom;
    _minZoomPickerIsShown = NO;
    _maxZoomPickerIsShown = NO;
    [self refreshSource];
    self.tableView.contentInset = UIEdgeInsetsMake(0.0, 0.0, self.bottomToolBarView.bounds.size.height, 0.0);
}

- (void)viewWillAppear:(BOOL)animated
{
    [super viewWillAppear:animated];
    OAResourceItem *item = [OADownloadMapLayerHelper resourceItemForLayer:_layer];
    OAMapSource *source = [OADownloadMapLayerHelper mapSourceForLayer:_layer];
    if (![source isEqual:_selectedSource] || !item || !_currentItem)
        [self refreshSource];
}

- (void)refreshSource
{
    _minZoomTileImage = nil;
    _maxZoomTileImage = nil;
    _selectedSource = [[OADownloadMapLayerHelper mapSourceForLayer:_layer] copy];
    _currentItem = [OADownloadMapLayerHelper resourceItemForLayer:_layer];
    _currentZoom = _mapView.zoom;
    _minZoomPickerIsShown = NO;
    _maxZoomPickerIsShown = NO;
    [self setZoomValues];
    self.downloadButton.enabled = _currentItem && _possibleZoomValues.count > 0;
    [self calculateDownloadInfo];
    [self setupView];
    [self.tableView reloadData];
}

- (void) dealloc
{
    if (_framePreparedObserver && [_framePreparedObserver isAttached])
        [_framePreparedObserver detach];
}

- (void) setZoomValues
{
    _minZoom = (int)[self getDefaultItemMinZoom];
    _maxZoom = (int)[self getItemMaxZoom];
    _possibleZoomValues = [self getPossibleZoomValues];
    [self downloadZoomedTiles];
}

- (OAResourceItem *) getCurrentItem
{
    return _currentItem;
}

- (NSInteger) getDefaultItemMinZoom
{
    if (_currentZoom > [self getItemMaxZoom])
        return [self getItemMaxZoom];
    else if (_currentZoom < [self getItemMinZoom])
        return [self getItemMinZoom];
    else
        return _currentZoom;
}

- (NSInteger) getItemMinZoom
{
    OAResourceItem *item = [self getCurrentItem];
    if (item)
    {
        if ([item isKindOfClass:OAOnlineTilesResourceItem.class])
        {
            OAOnlineTilesResourceItem *onlineSource = (OAOnlineTilesResourceItem *) item;
            return onlineSource.onlineTileSource->minZoom;
        }
        else if ([item isKindOfClass:OASqliteDbResourceItem.class])
        {
            OASqliteDbResourceItem *sqliteItem = (OASqliteDbResourceItem *) item;
            OASQLiteTileSource *ts = [[OASQLiteTileSource alloc] initWithFilePath:sqliteItem.path];
            return MAX(ts.minimumZoomSupported, 1);
        }
    }
    return 1;
}

- (NSInteger) getItemMaxZoom
{
    OAResourceItem *item = [self getCurrentItem];
    if (item)
    {
        if ([item isKindOfClass:OAOnlineTilesResourceItem.class])
        {
            OAOnlineTilesResourceItem *onlineSource = (OAOnlineTilesResourceItem *) item;
            return onlineSource.onlineTileSource->maxZoom;
        }
        else if ([item isKindOfClass:OASqliteDbResourceItem.class])
        {
            OASqliteDbResourceItem *sqliteItem = (OASqliteDbResourceItem *) item;
            OASQLiteTileSource *ts = [[OASQLiteTileSource alloc] initWithFilePath:sqliteItem.path];
            return ts.maximumZoomSupported;
        }
    }
    return 1;
}

- (NSMutableArray<NSString *> *) getPossibleZoomValues
{
    NSMutableArray<NSString *> *zoomArray = [[NSMutableArray alloc] init];
    if (!_currentItem)
        return zoomArray;
    for (NSInteger i = [self getItemMinZoom]; i <= [self getItemMaxZoom]; i++)
        [zoomArray addObject:[NSString stringWithFormat: @"%ld", i]];
    return zoomArray;
}

- (void) setupView
{
    NSMutableArray *tableData = [NSMutableArray array];
    NSMutableArray *mapTypeArr = [NSMutableArray array];
    NSMutableArray *zoomLevelArr = [NSMutableArray array];
    NSMutableArray *generalInfoArr = [NSMutableArray array];
    NSString *mapSourceName;
    mapSourceName = _selectedSource.name ?: @"";
    [mapTypeArr addObject:@{
        @"type" : [OAValueTableViewCell getCellIdentifier],
        @"title" : [OADownloadMapLayerHelper titleForLayer:_layer],
        @"value" : mapSourceName,
    }];
    [zoomLevelArr addObject:@{
        @"type" : [OAPreviewZoomLevelsCell getCellIdentifier],
        @"value" : OALocalizedString(@"preview_of_selected_zoom_levels"),
    }];
    [zoomLevelArr addObject:@{
        @"title" : OALocalizedString(@"rec_interval_minimum"),
        @"value" : [NSString stringWithFormat:@"%d", _minZoom],
        @"type"  : [OAValueTableViewCell getCellIdentifier],
        @"clickable" : @(YES)
    }];
    [zoomLevelArr addObject:@{
        @"type" : [OACustomPickerTableViewCell getCellIdentifier],
        @"isVisible" : @(_minZoomPickerIsShown),
    }];
    [zoomLevelArr addObject:@{
        @"title" : OALocalizedString(@"shared_string_maximum"),
        @"value" : [NSString stringWithFormat:@"%d", _maxZoom],
        @"type" : [OAValueTableViewCell getCellIdentifier],
        @"clickable" : @(YES)
    }];
    [zoomLevelArr addObject:@{
        @"type" : [OACustomPickerTableViewCell getCellIdentifier],
        @"isVisible" : @(_maxZoomPickerIsShown),
    }];
    [generalInfoArr addObject:@{
        @"type" : [OAValueTableViewCell getCellIdentifier],
        @"title" : OALocalizedString(@"number_of_tiles"),
        @"value" : [NSString stringWithFormat:@"%ld", _numberOfTiles],
        @"clickable" : @(NO)
    }];
    [generalInfoArr addObject:@{
        @"type" : [OAValueTableViewCell getCellIdentifier],
        @"title" : OALocalizedString(@"download_size"),
        @"value" : [NSString stringWithFormat:@"~ %@", [NSByteCountFormatter stringFromByteCount:_downloadSize countStyle:NSByteCountFormatterCountStyleFile]],
        @"clickable" : @(NO)
    }];
    [tableData addObject:mapTypeArr];
    [tableData addObject:zoomLevelArr];
    [tableData addObject:generalInfoArr];
    _data = [NSArray arrayWithArray:tableData];
}

- (void) cancelPressed
{
    if (self.delegate)
        [self.delegate btnCancelPressed];
}

- (IBAction) cancelButtonPressed:(id)sender {
    if (self.delegate)
        [self.delegate btnCancelPressed];
}

- (IBAction)downloadButtonPressed:(id)sender
{
    OAResourceItem *item = [OADownloadMapLayerHelper resourceItemForLayer:_layer];
    OAMapSource *source = [OADownloadMapLayerHelper mapSourceForLayer:_layer];
    if (!item || ![source isEqual:_selectedSource])
    {
        [self refreshSource];
        if (!item)
            [OAAlertBottomSheetViewController showAlertWithMessage:OALocalizedString(@"maps_could_not_be_downloaded") cancelTitle:OALocalizedString(@"shared_string_close")];
        return;
    }
    _currentItem = item;
    // Take the area now: the map may move while the progress screen opens
    [self calculateDownloadInfo];
    const auto area = [self selectedArea31];
    OAMapTileDownloader *tileDownloader = [[OAMapTileDownloader alloc] initWithItem:[self getCurrentItem] minZoom:_minZoom maxZoom:_maxZoom left31:area.left() top31:area.top() right31:area.right() bottom31:area.bottom()];
    DownloadMapProgressViewController *downloadMapProgressVC = [[DownloadMapProgressViewController alloc] initWithDownloader:tileDownloader numberOfTiles:_numberOfTiles];
    [[OARootViewController instance].navigationController pushViewController:downloadMapProgressVC animated:YES];
}

- (void)calculateDownloadInfo
{
    _numberOfTiles = 0;
    _downloadSize = 0;
    if (!_currentItem)
    {
        [self updateDownloadButtonTitle];
        return;
    }
    const auto visibleArea = [self selectedArea31];
    for (int zoom = _minZoom; zoom <= _maxZoom; zoom++)
    {
        for (const auto& area : [OAResourcesUIHelper tileAreasFor:_currentItem visibleArea:visibleArea zoom:static_cast<OsmAnd::ZoomLevel>(zoom)])
            _numberOfTiles += (NSInteger(area.right()) - area.left() + 1) * (NSInteger(area.bottom()) - area.top() + 1);
    }
    _downloadSize = _numberOfTiles * 12000;
    [self updateDownloadButtonTitle];
}

- (void)updateDownloadButtonTitle
{
    NSString *title = OALocalizedString(@"shared_string_download");
    if (_numberOfTiles > 0)
        title = [NSString stringWithFormat:@"%@ · %@", title, [NSByteCountFormatter stringFromByteCount:_downloadSize countStyle:NSByteCountFormatterCountStyleFile]];
    [self.downloadButton setTitle:title forState:UIControlStateNormal];
}

// The 31-bit bounding box of the orange selection frame (not of the whole screen)
- (OsmAnd::AreaI)selectedArea31
{
    const auto visibleArea = _mapView.renderer->getMapState().visibleBBoxShifted;
    UIView *hostView = _selectionHostView;
    if (!hostView || CGRectIsEmpty(_selectionRect))
        return visibleArea;
    CGRect rect = [hostView convertRect:_selectionRect toView:_mapView];
    CGFloat scale = _mapView.contentScaleFactor;
    CGPoint corners[] = {
        CGPointMake(CGRectGetMinX(rect) * scale, CGRectGetMinY(rect) * scale),
        CGPointMake(CGRectGetMaxX(rect) * scale, CGRectGetMinY(rect) * scale),
        CGPointMake(CGRectGetMinX(rect) * scale, CGRectGetMaxY(rect) * scale),
        CGPointMake(CGRectGetMaxX(rect) * scale, CGRectGetMaxY(rect) * scale)
    };
    int left = INT_MAX, top = INT_MAX, right = INT_MIN, bottom = INT_MIN;
    for (const auto& corner : corners)
    {
        OsmAnd::PointI location;
        if (![_mapView convert:corner toLocation:&location])
            return visibleArea;
        left = MIN(left, location.x);
        right = MAX(right, location.x);
        top = MIN(top, location.y);
        bottom = MAX(bottom, location.y);
    }
    return OsmAnd::AreaI(top, left, bottom, right);
}

- (void) onMapRendererFramePrepared
{
    dispatch_async(dispatch_get_main_queue(), ^{
        [self calculateDownloadInfo];
        [self setupView];
        [self.tableView reloadData];
    });
}

- (void) viewWillTransitionToSize:(CGSize)size withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)coordinator
{
    [super viewWillTransitionToSize:size withTransitionCoordinator:coordinator];
    [coordinator animateAlongsideTransition:^(id<UIViewControllerTransitionCoordinatorContext>  _Nonnull context) {
        self.tableView.contentInset = UIEdgeInsetsMake(0.0, 0.0, self.bottomToolBarView.bounds.size.height, 0.0);
        if (self.delegate)
           [self.delegate requestFullMode];
        if (self.delegate && self.isLandscape)
            [self.delegate contentChanged];
        [self updateToolBar];
    } completion:nil];
}

- (void) updateToolBar
{
    CGRect frame = self.bottomToolBarView.frame;
    frame.size.height = twoButtonsBottmomSheetHeight + [OAUtilities getBottomMargin];
    frame.origin.y = [self contentHeight] - frame.size.height;
    self.bottomToolBarView.frame = frame;
}

- (void) setupToolBarButtonsWithWidth:(CGFloat)width
{
    CGFloat w = width - 32.0 - OAUtilities.getLeftMargin;
    CGRect leftBtnFrame = _cancelButton.frame;
    CGRect rightBtnFrame = _downloadButton.frame;
    if (_downloadButton.isDirectionRTL)
    {
        rightBtnFrame.origin.x = 16.0 + OAUtilities.getLeftMargin;
        rightBtnFrame.size.width = w / 2 - 8;
        
        leftBtnFrame.origin.x = CGRectGetMaxX(rightBtnFrame) + 16.;
        leftBtnFrame.size.width = rightBtnFrame.size.width;

        _cancelButton.frame = leftBtnFrame;
        _downloadButton.frame = rightBtnFrame;
    }
    else
    {
        leftBtnFrame.origin.x = 16.0 + OAUtilities.getLeftMargin;
        leftBtnFrame.size.width = w / 2 - 8;
        _cancelButton.frame = leftBtnFrame;

        rightBtnFrame.origin.x = CGRectGetMaxX(leftBtnFrame) + 16.;
        rightBtnFrame.size.width = leftBtnFrame.size.width;
        _downloadButton.frame = rightBtnFrame;
    }
}

- (void)downloadZoomedTiles
{
    NSUInteger generation = ++_previewRequestGeneration;
    NSString *minZoomTileUrl = [self getZoomTileUrl:_minZoom];
    NSString *maxZoomTileUrl = [self getZoomTileUrl:_maxZoom];
    if (!minZoomTileUrl || !maxZoomTileUrl)
        return;
    __weak __typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^(void) {
        NSData *minZoomData = [NSData dataWithContentsOfURL:[NSURL URLWithString:minZoomTileUrl]];
        NSData *maxZoomData = [NSData dataWithContentsOfURL:[NSURL URLWithString:maxZoomTileUrl]];
        UIImage *minZoomImage = minZoomData ? [[UIImage alloc] initWithData:minZoomData] : nil;
        UIImage *maxZoomImage = maxZoomData ? [[UIImage alloc] initWithData:maxZoomData] : nil;
        dispatch_async(dispatch_get_main_queue(), ^(void) {
            __strong __typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf || generation != strongSelf->_previewRequestGeneration)
                return;
            strongSelf.minZoomTileImage = minZoomImage;
            strongSelf.maxZoomTileImage = maxZoomImage;
            [strongSelf.tableView reloadRowsAtIndexPaths:@[[NSIndexPath indexPathForRow:kZoomTilesRow inSection:kZoomSection]] withRowAnimation:UITableViewRowAnimationFade];
        });
    });
}

- (NSString *)getZoomTileUrl:(NSInteger)zoom
{
    OAResourceItem *item = [self getCurrentItem];
    const auto point = OsmAnd::Utilities::convert31ToLatLon(_mapView.target31);
    const auto tileId = OsmAnd::TileId::fromXY(OsmAnd::Utilities::getTileNumberX(zoom, point.longitude), OsmAnd::Utilities::getTileNumberY(zoom, point.latitude));
    NSString *url = [[NSString alloc] init];
    if (item)
    {
        if ([item isKindOfClass:OAOnlineTilesResourceItem.class])
        {
            OAOnlineTilesResourceItem *onlineSource = (OAOnlineTilesResourceItem *) item;
            NSString *urlToLoad = onlineSource.onlineTileSource->urlToLoad.toNSString();
            QList<QString> randomsArray;
            int32_t serverY = tileId.y;
            if (onlineSource.onlineTileSource->invertedYTile)
                serverY = (1 << zoom) - 1 - serverY;
            url = OsmAnd::OnlineRasterMapLayerProvider::buildUrlToLoad(QString::fromNSString(urlToLoad), randomsArray, tileId.x, serverY, OsmAnd::ZoomLevel(zoom)).toNSString();
        }
        else if ([item isKindOfClass:OASqliteDbResourceItem.class])
        {
            OASqliteDbResourceItem *sqliteSource = (OASqliteDbResourceItem *) item;
            OASQLiteTileSource *ts = [[OASQLiteTileSource alloc] initWithFilePath:sqliteSource.path];
            url = [ts getUrlToLoad:tileId.x y:tileId.y zoom:(int)zoom];
        }
    }
    return url;
}

#pragma mark - TableView

- (NSInteger) numberOfSectionsInTableView:(UITableView *)tableView
{
    return [_data count];
}

- (NSInteger) tableView:(nonnull UITableView *)tableView numberOfRowsInSection:(NSInteger)section
{
    return [_data[section] count];
}

- (nonnull UITableViewCell *) tableView:(nonnull UITableView *)tableView cellForRowAtIndexPath:(nonnull NSIndexPath *)indexPath
{
    NSDictionary *item = [self getItem:indexPath];
    NSString *cellType = item[@"type"];
    if ([cellType isEqualToString:[OAPreviewZoomLevelsCell getCellIdentifier]])
    {
        OAPreviewZoomLevelsCell* cell = [tableView dequeueReusableCellWithIdentifier:[OAPreviewZoomLevelsCell getCellIdentifier]];
        if (cell == nil)
        {
            NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OAPreviewZoomLevelsCell getCellIdentifier] owner:self options:nil];
            cell = (OAPreviewZoomLevelsCell *)[nib objectAtIndex:0];
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
        }
        if (cell)
        {
            cell.delegate = self;
            [cell.minLevelZoomButton setImage:(_minZoomTileImage == nil ? [UIImage imageNamed:ACImageNameImgPlaceholderOnlineSource] : _minZoomTileImage) forState:UIControlStateNormal];
            [cell.maxLevelZoomButton setImage:(_maxZoomTileImage == nil ? [UIImage imageNamed:ACImageNameImgPlaceholderOnlineSource] : _maxZoomTileImage) forState:UIControlStateNormal];
            cell.minZoomPropertyLabel.text = [NSString stringWithFormat:@"%d",_minZoom];
            cell.maxZoomPropertyLabel.text = [NSString stringWithFormat:@"%d",_maxZoom];
            cell.descriptionLabel.text = item[@"value"];
        }
        return cell;
    }
    else if ([cellType isEqualToString:[OAValueTableViewCell getCellIdentifier]])
    {
        OAValueTableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:[OAValueTableViewCell getCellIdentifier]];
        if (cell == nil)
        {
            NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OAValueTableViewCell getCellIdentifier] owner:self options:nil];
            cell = (OAValueTableViewCell *) nib[0];
            [cell leftIconVisibility:NO];
            [cell descriptionVisibility:NO];
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
        }
        if (cell)
        {
            cell.titleLabel.text = item[@"title"];
            cell.valueLabel.text = item[@"value"];
            if (![item[@"title"] isEqualToString:OALocalizedString(@"map_settings_type")])
                cell.valueLabel.textColor = [item[@"clickable"] boolValue] ? [UIColor colorNamed:ACColorNameTextColorPrimary] : [UIColor colorNamed:ACColorNameTextColorSecondary];
            if (indexPath.row == kMaxZoomRow && !_maxZoomPickerIsShown)
                cell.separatorInset = UIEdgeInsetsZero;
            else
                cell.separatorInset = UIEdgeInsetsMake(0., 16.0, 0., 0.);
        }
        return cell;
    }
    else if ([cellType isEqualToString:[OACustomPickerTableViewCell getCellIdentifier]])
    {
        OACustomPickerTableViewCell* cell;
        cell = (OACustomPickerTableViewCell *)[tableView dequeueReusableCellWithIdentifier:[OACustomPickerTableViewCell getCellIdentifier]];
        if (cell == nil)
        {
            NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OACustomPickerTableViewCell getCellIdentifier] owner:self options:nil];
            cell = (OACustomPickerTableViewCell *)[nib objectAtIndex:0];
        }
        cell.dataArray = _possibleZoomValues;
        NSInteger zoom = indexPath.row == kMinZoomPickerRow ? _minZoom : _maxZoom;
        [cell.picker selectRow:zoom - [self getItemMinZoom] inComponent:0 animated:NO];
        cell.picker.tag = indexPath.row;
        cell.delegate = self;
        cell.hidden = ![item[@"isVisible"] boolValue];
        return cell;
    }
    return nil;
}

- (CGFloat) tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section
{
    if (section == kMapTypeSection)
        return 0.01;
    else if (section == kZoomSection)
        return 38;
    else
        return 8.0;
}

- (NSString*) tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section
{
    return section == kZoomSection ? OALocalizedString(@"shared_string_zoom_levels") : @"";
}

- (CGFloat) tableView:(UITableView *)tableView heightForFooterInSection:(NSInteger)section
{
    if (section != kZoomSection)
        return 1.0;

    CGFloat width = MAX(1.0, CGRectGetWidth(tableView.bounds) - (kPaddingOnSideOfContent + [OAUtilities getLeftMargin]) * 2);
    NSString *text = [self tableView:tableView titleForFooterInSection:section];
    return [OAUtilities calculateTextBounds:text width:floor(width) font:[UIFont preferredFontForTextStyle:UIFontTextStyleFootnote]].height + kPaddingOnSideOfFooterWithText;
}

- (NSString *) tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section
{
    return section == kZoomSection ? OALocalizedString(@"zoom_levels_difference_description") : @"";
}

- (CGFloat) tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath
{
    if (indexPath.section == kZoomSection && (indexPath.row == kMinZoomPickerRow || indexPath.row == kMaxZoomPickerRow))
    {
        if ((indexPath.row == kMinZoomPickerRow && _minZoomPickerIsShown) || (indexPath.row == kMaxZoomPickerRow && _maxZoomPickerIsShown))
            return UITableViewAutomaticDimension;
        else
            return 0.01;
    }
    return UITableViewAutomaticDimension;
}

- (void) tableView:(UITableView *)tableView willDisplayHeaderView:(UIView *)view forSection:(NSInteger)section
{
    UITableViewHeaderFooterView *vw = (UITableViewHeaderFooterView *) view;
    [vw.textLabel setTextColor:[UIColor colorNamed:ACColorNameTextColorSecondary]];
}

- (void) tableView:(UITableView *)tableView willDisplayFooterView:(UIView *)view forSection:(NSInteger)section
{
    UITableViewHeaderFooterView *vw = (UITableViewHeaderFooterView *) view;
    [vw.textLabel setTextColor:[UIColor colorNamed:ACColorNameTextColorSecondary]];
}

- (NSIndexPath *)tableView:(UITableView *)tableView willSelectRowAtIndexPath:(NSIndexPath *)indexPath
{
    if (indexPath.section == kMapTypeSection
        || (indexPath.section == kZoomSection && (indexPath.row == kMinZoomRow || indexPath.row == kMaxZoomRow)))
        return indexPath;
    return nil;
}

- (void) tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath
{
    if (indexPath.section == kZoomSection)
    {
        if (indexPath.row == kMinZoomRow)
            [self toggleZoomPickerForRow:kMinZoomPickerRow];
        else
            [self toggleZoomPickerForRow:kMaxZoomPickerRow];
    }
    if (indexPath.section == kMapTypeSection)
    {
        OASelectMapSourceViewController *mapSource = [[OASelectMapSourceViewController alloc] init];
        mapSource.delegate = self;
        mapSource.layer = _layer;
        [OARootViewController.instance.mapPanel presentViewController:mapSource animated:YES completion:nil];
    }
    [tableView deselectRowAtIndexPath:indexPath animated:NO];
}

- (void) toggleZoomPickerForRow:(NSInteger)rowIndex
{
    if (rowIndex == kMinZoomPickerRow)
    {
        if (_maxZoomPickerIsShown)
            _maxZoomPickerIsShown = !_maxZoomPickerIsShown;
        _minZoomPickerIsShown = !_minZoomPickerIsShown;
    }
    else if (rowIndex == kMaxZoomPickerRow)
    {
        if (_minZoomPickerIsShown)
            _minZoomPickerIsShown = !_minZoomPickerIsShown;
        _maxZoomPickerIsShown = !_maxZoomPickerIsShown;
    }
    else
    {
        return;
    }
    [self.tableView beginUpdates];
    [self setupView];
    [self.tableView reloadRowsAtIndexPaths:@[[NSIndexPath indexPathForRow:rowIndex inSection:kZoomSection],
                                            [NSIndexPath indexPathForRow:kMaxZoomRow inSection:kZoomSection]] withRowAnimation:UITableViewRowAnimationFade];
    [self.tableView endUpdates];
}

- (NSDictionary *) getItem:(NSIndexPath *)indexPath
{
    return _data[indexPath.section][indexPath.row];
}

#pragma mark - Picker

- (void) updatePickerCell:(NSInteger)value zoomRow:(NSInteger)zoomPickerRow
{
    UITableViewCell *cell = [self.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:zoomPickerRow inSection:kZoomSection]];
    if ([cell isKindOfClass:OACustomPickerTableViewCell.class])
    {
        OACustomPickerTableViewCell *cellRes = (OACustomPickerTableViewCell *) cell;
        [cellRes.picker selectRow:value inComponent:0 animated:NO];
    }
}

- (void) customPickerValueChanged:(NSString *)value tag:(NSInteger)pickerTag
{
    int intValue = [value intValue];
    NSInteger zoomRow = 0;
    if (pickerTag == kMinZoomPickerRow)
    {
        if (intValue <= _maxZoom)
        {
            _minZoom = intValue;
        }
        else
        {
            _minZoom = _maxZoom;
            [self updatePickerCell:_minZoom - [self getItemMinZoom] zoomRow:kMinZoomPickerRow];
        }
        zoomRow = kMinZoomRow;
        [self downloadZoomedTiles];
    }
    else if (pickerTag == kMaxZoomPickerRow)
    {
        if (intValue >= _minZoom)
        {
            _maxZoom = intValue;
        }
        else
        {
            _maxZoom = _minZoom;
            [self updatePickerCell:_maxZoom - [self getItemMinZoom] zoomRow:kMaxZoomPickerRow];
        }
        zoomRow = kMaxZoomRow;
        [self downloadZoomedTiles];
    }
    [self calculateDownloadInfo];
    [self setupView];
    [self.tableView reloadRowsAtIndexPaths:@[[NSIndexPath indexPathForRow:zoomRow inSection:kZoomSection],
                                             [NSIndexPath indexPathForRow:kNumberOfTilesRow inSection:kDownloadInfoSection],
                                             [NSIndexPath indexPathForRow:kDownloadSizeRow inSection:kDownloadInfoSection]] withRowAnimation:UITableViewRowAnimationFade];
}

#pragma mark - Map Frame

- (CGFloat)safeTopInset
{
    UIWindow *window = [OARootViewController instance].view.window;
    return MAX(window.safeAreaInsets.top, window.windowScene.statusBarManager.statusBarFrame.size.height);
}

- (void) addMapFrameLayer:(CGRect)mapFrame view:(UIView *)view
{
    // Called on every layout: drop the layers of the previous layout, or stale dimming stays on screen
    [self removeMapFrameLayer:view];
    BOOL landscape = [self isLandscape];
    CGFloat bottomSafeArea = (landscape ? OAUtilities.getBottomMargin : 0.0);
    CGFloat statusBarHeight = (landscape ? OAUtilities.getStatusBarHeight : 0.0);
    CGRect selectionRect = CGRectMake(mapFrame.origin.x + 8, mapFrame.origin.y + 8 + statusBarHeight, mapFrame.size.width - 16 - OAUtilities.getLeftMargin, mapFrame.size.height - 26 - bottomSafeArea - statusBarHeight);
    BOOL selectionChanged = !CGRectEqualToRect(selectionRect, _selectionRect) || _selectionHostView != view;
    _selectionRect = selectionRect;
    _selectionHostView = view;
    if (selectionChanged)
        [self calculateDownloadInfo];
    UIBezierPath *backgroundViewPath = [UIBezierPath bezierPathWithRect: mapFrame];
    UIBezierPath *mapBorderPath = [UIBezierPath bezierPathWithRoundedRect:selectionRect cornerRadius: 4];
    
    [backgroundViewPath appendPath:mapBorderPath];
    [backgroundViewPath setUsesEvenOddFillRule:YES];
    CAShapeLayer *backgroundLayer = [CAShapeLayer layer];
    backgroundLayer.path = backgroundViewPath.CGPath;
    backgroundLayer.fillRule = kCAFillRuleEvenOdd;
    backgroundLayer.fillColor = [UIColor blackColor].CGColor;
    backgroundLayer.opacity = 0.5;
    backgroundLayer.name = @"backgroundLayer";
    [view.layer addSublayer:backgroundLayer];
    
    CAShapeLayer *frameLayer = [CAShapeLayer layer];
    frameLayer.path = mapBorderPath.CGPath;
    frameLayer.fillColor = nil;
    frameLayer.strokeColor = [UIColorFromRGB(color_chart_orange) CGColor];
    frameLayer.lineWidth = 2.0;
    frameLayer.name = @"frameLayer";
    [view.layer addSublayer:frameLayer];
    
    CATextLayer *captionLayer = [CATextLayer layer];
    captionLayer.frame = CGRectMake(mapFrame.origin.x, mapFrame.origin.y + mapFrame.size.height - 17 - bottomSafeArea, mapFrame.size.width, 17);
    captionLayer.fontSize = 13;
    [captionLayer setContentsScale:[[UIScreen mainScreen] scale]];
    captionLayer.foregroundColor = [UIColor whiteColor].CGColor;
    captionLayer.alignmentMode = kCAAlignmentCenter;
    captionLayer.string = OALocalizedString(@"move_map_to_select_area");
    captionLayer.name = @"captionLayer";
    [view.layer addSublayer:captionLayer];
}

- (void) removeMapFrameLayer:(UIView *)view
{
    NSMutableArray<CALayer *> *layersToRemove = [NSMutableArray array];
    for (CALayer *subLayer in view.layer.sublayers)
        if([subLayer.name isEqual: @"backgroundLayer"] || [subLayer.name isEqual: @"frameLayer"] || [subLayer.name isEqual: @"captionLayer"])
            [layersToRemove addObject:subLayer];
    for (CALayer *subLayer in layersToRemove)
        [subLayer removeFromSuperlayer];
}

- (BOOL) isBottomsControlVisible
{
    return NO;
}

#pragma mark - OAMapSourceSelectionDelegate

- (void)onNewSourceSelected
{
    [self refreshSource];
}

#pragma mark - OAPreviewZoomLevelsCellDelegate

- (void) toggleMinZoomPickerRow
{
    [self toggleZoomPickerForRow:kMinZoomPickerRow];
}

- (void) toggleMaxZoomPickerRow
{
    [self toggleZoomPickerForRow:kMaxZoomPickerRow];
}

@end
