//
//  OATrackMenuHudViewController.mm
//  OsmAnd
//
//  Created by Skalii on 10.09.2021.
//  Copyright (c) 2021 OsmAnd. All rights reserved.
//

#import "OATrackMenuHudViewController.h"
#import "OATrackMenuHeaderView.h"
#import "OAFoldersCollectionView.h"
#import "OASaveTrackViewController.h"
#import "OATrackSegmentsViewController.h"
#import "OASelectTrackFolderViewController.h"
#import "OADeleteWaypointsViewController.h"
#import "OAEditWaypointsGroupBottomSheetViewController.h"
#import "OAEditWaypointsGroupOptionsViewController.h"
#import "OADeleteWaypointsGroupBottomSheetViewController.h"
#import "OARootViewController.h"
#import "OAMapPanelViewController.h"
#import "OAMapViewController.h"
#import "OAPluginPopupViewController.h"
#import "OARouteKey.h"
#import "OAAppData.h"
#import "OALocationServices.h"
#import "OAMapRendererView.h"
#import "OATabBar.h"
#import "OASimpleTableViewCell.h"
#import "OAValueTableViewCell.h"
#import "OATextMultilineTableViewCell.h"
#import "OATextLineViewCell.h"
#import "OATitleIconRoundCell.h"
#import "OATitleDescriptionIconRoundCell.h"
#import "OATitleSwitchRoundCell.h"
#import "OAPointWithRegionTableViewCell.h"
#import "OASelectionCollapsableCell.h"
#import "OASegmentTableViewCell.h"
#import "OAQuadItemsWithTitleDescIconCell.h"
#import "OARadiusCellEx.h"
#import "Localization.h"
#import "OAColors.h"
#import "OARoutingHelper.h"
#import "OATargetPointsHelper.h"
#import "OASavingTrackHelper.h"
#import "OASelectedGPXHelper.h"
#import "OAGPXUIHelper.h"
#import "OAGPXDocumentPrimitives.h"
#import "OAMapActions.h"
#import "OARouteProvider.h"
#import "OAOsmAndFormatter.h"
#import "OAGpxWptItem.h"
#import "OADefaultFavorite.h"
#import "OAMapLayers.h"
#import "OATrackMenuUIBuilder.h"
#import "QuadRect.h"
#import "OAImageDescTableViewCell.h"
#import "OAEditDescriptionViewController.h"
#import "OAWikiArticleHelper.h"
#import "OAMapHudViewController.h"
#import "OAOsmUploadGPXViewConroller.h"
#import "OANetworkRouteDrawable.h"
#import "OATrackMenuTabSegments.h"
#import "OAGPXAppearanceCollection.h"
#import "OAProducts.h"
#import "MBProgressHUD.h"
#import "GeneratedAssetSymbols.h"
#import <SafariServices/SafariServices.h>
#import "OsmAnd_Maps-Swift.h"
#import <DGCharts/DGCharts-Swift.h>
#import "OsmAndSharedWrapper.h"
#import "OAFavoritesHelper.h"
#import "OAFavoriteItem.h"
#import "OAEditGroupViewController.h"
#import "OAButton.h"
#import "OANativeUtilities.h"

#define kGpxDescriptionImageHeight 149
#define kOverviewTabIndex @0
#define kAltutudeTabIndex @1
#define kSpeedTabIndex @2
#define kWebsiteCellName @"website"

@implementation OATrackMenuViewControllerState

+ (instancetype)withPinLocation:(CLLocationCoordinate2D)pinLocation openedFromMap:(BOOL)openedFromMap
{
    OATrackMenuViewControllerState *state = [[OATrackMenuViewControllerState alloc] init];
    if (state)
    {
        state.pinLocation = pinLocation;
        state.openedFromMap = openedFromMap;
        state.scrollToSectionIndex = -1;
    }
    return state;
}

@end

@interface OATrackMenuHudViewController() <UITableViewDelegate, UITableViewDataSource, UIScrollViewDelegate, UITabBarDelegate, SFSafariViewControllerDelegate, OASaveTrackViewControllerDelegate, OASegmentSelectionDelegate, OATrackMenuViewControllerDelegate, OASelectTrackFolderDelegate, OAEditWaypointsGroupOptionsDelegate, OAFoldersCellDelegate, OAEditDescriptionViewControllerDelegate, ChartHelperDelegate, SelectRouteActivityViewControllerDelegate, OAEditGroupViewControllerDelegate>

@property (weak, nonatomic) IBOutlet UIView *statusBarBackgroundView;
@property (weak, nonatomic) IBOutlet UIButton *backButton;
@property (weak, nonatomic) IBOutlet UIView *groupsButtonContainerView;
@property (weak, nonatomic) IBOutlet UIButton *groupsButton;
@property (weak, nonatomic) IBOutlet UIView *contentContainer;
@property (weak, nonatomic) IBOutlet OATabBar *tabBarView;

@property (strong, nonatomic) IBOutlet NSLayoutConstraint *groupsButtonTrailingConstraint;

@property (nonatomic) OASTrackItem *gpx;
@property (nonatomic) BOOL isShown;
@property (nonatomic) TrackChartHelper *trackChartHelper;
@property (nonatomic) OATrackMenuHeaderView *headerView;
@property (nonatomic) OAGPXTableData *tableData;
@property (nonatomic) EOATrackMenuHudTab selectedTab;
@property (nonatomic) OARouteKey *routeKey;
@property (nonatomic) UIImage *cachedImage;
@property (nonatomic) BOOL isImageDownloadFinished;
@property (nonatomic) BOOL isImageDownloadSucceed;
@property (nonatomic) NSString *cachedImageURL;
@property (nonatomic) BOOL isViewVisible;
@property (nonatomic) OATrackMenuUIBuilder *uiBuilder;
@property (nonatomic) OAGPXUIHelper *gpxUIHelper;
@property (nonatomic) NSMutableDictionary<NSString *, NSMutableArray<OAGpxWptItem *> *> *waypointGroups;
@property (nonatomic) BOOL isTabSelecting;

@end

@implementation OATrackMenuHudViewController
{
    OsmAndAppInstance _app;
    OATravelGuidesImageCacheHelper *_imagesCacheHelper;

    OAAutoObserverProxy *_locationUpdateObserver;
    OAAutoObserverProxy *_headingUpdateObserver;
    
    OAEditGroupViewController *_editGroupController;
    
    NSTimeInterval _lastUpdate;

    NSString *_exportFileName;
    NSString *_exportFilePath;
    NSString *_editingWaypointsGroupName;
    

    OATrackMenuViewControllerState *_reopeningState;
    BOOL _forceHiding;
    BOOL _pushedNewScreen;

    NSArray<NSString *> *_waypointSortedGroupNames;

    BOOL _isHeaderBlurred;
    BOOL _wasFirstOpening;
    BOOL _isContextMenuVisible;
    BOOL _shouldUpdateTable;
    BOOL _isNewRoute;

    OASKQuadRect *_docRect;
    CLLocationCoordinate2D _docCenter;

    NSArray<UIViewController *> *_navControllerHistory;
}

@dynamic gpx, isShown, backButton, statusBarBackgroundView, contentContainer;

- (instancetype)initWithGpx:(OASTrackItem *)gpx
{
    self = [super initWithGpx:gpx];
    if (self)
    {
        _selectedTab = EOATrackMenuHudOverviewTab;
        [self commonInit];
    }
    return self;
}

- (instancetype)initWithGpx:(OASTrackItem *)gpx tab:(EOATrackMenuHudTab)tab
{
    self = [super initWithGpx:gpx];
    if (self)
    {
        _selectedTab = tab >= EOATrackMenuHudOverviewTab ? tab : EOATrackMenuHudOverviewTab;
        [self commonInit];
    }
    return self;
}

- (instancetype)initWithGpx:(OASTrackItem *)gpx routeKey:(OARouteKey *)routeKey state:(OATargetMenuViewControllerState *)state analysis:(OASGpxTrackAnalysis *)analysis
{
    self = [super initWithGpx:gpx analysis:analysis];
    if (self)
    {
        if ([state isKindOfClass:OATrackMenuViewControllerState.class])
        {
            if (gpx.isShowCurrentTrack)
                self.doc = [OASavingTrackHelper.sharedInstance currentTrack];
            else if (!self.doc)
                self.doc = [OASGpxUtilities.shared loadGpxFileFile:gpx.getFile];
            _docRect = self.doc.getRect;
            double clat = _docRect.bottom / 2.0 + _docRect.top / 2.0;
            double clon = _docRect.left / 2.0 + _docRect.right / 2.0;
            _docCenter = CLLocationCoordinate2DMake(clat, clon);

            _reopeningState = (OATrackMenuViewControllerState *) state;
            if (routeKey && _reopeningState.routeKey != routeKey)
                _reopeningState.routeKey = routeKey;
            _isNewRoute = _reopeningState.routeKey != nil
                && [[self.doc.path stringByDeletingLastPathComponent].lastPathComponent isEqualToString:@"Temp"];
            _routeKey = _reopeningState.routeKey ?: [OARouteKey fromGpxFile:self.doc];
            if (_routeKey && !_reopeningState.trackIcon)
            {
                OANetworkRouteDrawable *drawable = [[OANetworkRouteDrawable alloc] initWithRouteKey:_routeKey];
                _reopeningState.trackIcon = drawable.getIcon;
            }
            _selectedTab = _reopeningState.lastSelectedTab;
            if (_reopeningState.navControllerHistory)
                _navControllerHistory = _reopeningState.navControllerHistory;
            [self commonInit];
        }
    }
    return self;
}

- (NSString *)getNibName
{
    return @"OATrackMenuHudViewController";
}

- (void)setupUIBuilder
{
    _uiBuilder = [[OATrackMenuUIBuilder alloc] initWithSelectedTab:_selectedTab isCurrentTrack:self.isCurrentTrack];
    _uiBuilder.trackMenuDelegate = self;
}

- (void)commonInit
{
    _app = [OsmAndApp instance];
    _trackChartHelper = [self getLineChartHelper];
    _gpxUIHelper = [[OAGPXUIHelper alloc] init];
    _imagesCacheHelper = [OATravelGuidesImageCacheHelper sharedDatabase];

    [self setupUIBuilder];
}

- (void)viewDidLoad
{
    [super viewDidLoad];

    if ([self openedFromMap])
        [self.backButton setImage:[UIImage imageNamed:ACImageNameIcCustomCancel] forState:UIControlStateNormal];
    
    [self.backButton addBlurEffect:[ThemeManager shared].isLightTheme cornerRadius:12. padding:0];

    self.tableView.delegate = self;
    self.tableView.dataSource = self;

    [self startLocationServices];

    if (_reopeningState)
    {
        if (_reopeningState.showingState != EOADraggableMenuStateInitial)
            [self updateShowingState:_reopeningState.showingState];
        if (_reopeningState.openedFromTracksList)
            [OARootViewController instance].navigationController.interactivePopGestureRecognizer.enabled = NO;
    }

    UIImage *groupsImage = [UIImage imageNamed:ACImageNameIcCustomFolderVisible];
    [self.groupsButton setImage:groupsImage forState:UIControlStateNormal];
    self.groupsButton.imageView.tintColor = [UIColor colorNamed:ACColorNameIconColorActive];
    [self.groupsButton addBlurEffect:[ThemeManager shared].isLightTheme cornerRadius:12. padding:0];
    BOOL isRTL = [self.groupsButton isDirectionRTL];
    self.groupsButton.titleEdgeInsets = UIEdgeInsetsMake(0., isRTL ? -4. : 0., 0., isRTL ? 0. : -4.);
    self.groupsButton.imageEdgeInsets = UIEdgeInsetsMake(0., isRTL ? 10. : -4., 0., isRTL ? -4. : 10.);
    [self updateGroupsButton];
   
    if (_selectedTab == EOATrackMenuHudSegmentsTab)
        [self selectTabOnLaunch:_reopeningState.selectedStatisticsTab];
}

- (void) selectTabOnLaunch:(EOATrackMenuHudSegmentsStatisticsTab)selectedStatisticsTab
{
    [_uiBuilder runAdditionalActions];
    NSNumber *tabIndex = kOverviewTabIndex;
    if (selectedStatisticsTab == EOATrackMenuHudSegmentsStatisticsOverviewTab)
        tabIndex = kOverviewTabIndex;
    else if (selectedStatisticsTab == EOATrackMenuHudSegmentsStatisticsAltitudeTab)
        tabIndex = kAltutudeTabIndex;
    else if (selectedStatisticsTab == EOATrackMenuHudSegmentsStatisticsAltitudeTab)
        tabIndex = kSpeedTabIndex;
    
    if (_tableData && _tableData.subjects.count > 0)
    {
        for (OAGPXTableSectionData *sectionData in _tableData.subjects)
        {
            if (sectionData.subjects.count > 0)
            {
                for (OAGPXTableCellData *cellData in sectionData.subjects)
                {
                    if ([cellData.type isEqualToString:[OASegmentTableViewCell getCellIdentifier]])
                    {
                        cellData.values[@"selected_index_int_value"] = tabIndex;
                        [_uiBuilder updateData:cellData];
                        [self.tableView reloadData];
                        break;
                    }
                }
            }
        }
    }
}

- (void)viewWillAppear:(BOOL)animated
{
    [super viewWillAppear:animated];
    _isViewVisible = NO;
}

- (void)viewDidAppear:(BOOL)animated
{
    [super viewDidAppear:animated];
    _wasFirstOpening = YES;
    _pushedNewScreen = NO;
}

- (void)viewWillTransitionToSize:(CGSize)size withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)coordinator
{
    [super viewWillTransitionToSize:size withTransitionCoordinator:coordinator];
    __weak __typeof(self) weakSelf = self;
    [coordinator animateAlongsideTransition:^(id<UIViewControllerTransitionCoordinatorContext>  _Nonnull context) {
        if (weakSelf.headerView)
        {
            weakSelf.headerView.sliderView.hidden = [weakSelf isLandscape];
            [weakSelf.headerView updateFrame:[weakSelf isLandscape] ? [weakSelf getLandscapeViewWidth] : DeviceScreenWidth];
        }

        if (weakSelf.selectedTab == EOATrackMenuHudOverviewTab && weakSelf.headerView)
        {
            weakSelf.headerView.statisticsCollectionView.contentInset = UIEdgeInsetsMake(0., 20. , 0., 20.);
            NSArray<NSIndexPath *> *visibleItems = weakSelf.headerView.statisticsCollectionView.indexPathsForVisibleItems;
            if (visibleItems && visibleItems.count > 0 && visibleItems.firstObject.row == 0)
            {
                [weakSelf.headerView.statisticsCollectionView scrollToItemAtIndexPath:visibleItems.firstObject
                                                                     atScrollPosition:UICollectionViewScrollPositionLeft
                                                                             animated:NO];
            }
        }
        if (weakSelf.selectedTab == EOATrackMenuHudPointsTab && weakSelf.headerView)
        {
            weakSelf.headerView.groupsCollectionView.contentInset = UIEdgeInsetsMake(0., 16 , 0., 16);
            NSArray<NSIndexPath *> *visibleItems = weakSelf.headerView.groupsCollectionView.indexPathsForVisibleItems;
            if (visibleItems && visibleItems.count > 0 && visibleItems.firstObject.row == 0)
            {
                [weakSelf.headerView.groupsCollectionView scrollToItemAtIndexPath:visibleItems.firstObject
                                                                 atScrollPosition:UICollectionViewScrollPositionLeft
                                                                         animated:NO];
            }
        }
        else if (weakSelf.selectedTab == EOATrackMenuHudSegmentsTab && weakSelf.tableData.subjects.count > 0)
        {
            NSMutableArray *indexPaths = [NSMutableArray array];
            for (NSInteger i = 0; i < weakSelf.tableData.subjects.count; i++)
            {
                OAGPXTableSectionData *sectionData = weakSelf.tableData.subjects[i];
                for (NSInteger j = 0; j < sectionData.subjects.count; j++)
                {
                    OAGPXTableCellData *cellData = sectionData.subjects[j];
                    if ([cellData.type isEqualToString:[OARadiusCellEx getCellIdentifier]])
                        [indexPaths addObject:[NSIndexPath indexPathForRow:j inSection:i]];
                }
            }
            if (indexPaths.count > 0)
                [weakSelf.tableView reloadRowsAtIndexPaths:indexPaths withRowAnimation:UITableViewRowAnimationNone];
        }
    } completion:^(id<UIViewControllerTransitionCoordinatorContext>  _Nonnull context) {
        weakSelf.trackChartHelper.isLandscape = [weakSelf isLandscape];
        weakSelf.trackChartHelper.screenBBox = CGRectMake(
                [weakSelf isLandscape] ? [weakSelf getLandscapeViewWidth] : 0.,
                0.,
                [weakSelf isLandscape] ? DeviceScreenWidth - [weakSelf getLandscapeViewWidth] : DeviceScreenWidth,
                [weakSelf isLandscape] ? DeviceScreenHeight : DeviceScreenHeight - [weakSelf getViewHeight]);
    }];
}

- (void)viewWillDisappear:(BOOL)animated
{
    [super viewWillDisappear:animated];
    _isViewVisible = YES;
    // Moving to another scene also calls viewWillDisappear; it must not restore the Tracks list.
    if (![OARootViewController instance].movingBetweenWindowScenes)
        [self restoreNavControllerHistoryIfNeeded];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection
{
    [super traitCollectionDidChange:previousTraitCollection];
    
    if ([self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection])
    {
        BOOL isLightTheme = [ThemeManager shared].isLightTheme;
        [self.backButton addBlurEffect:isLightTheme cornerRadius:12. padding:0];
        [self.groupsButton addBlurEffect:isLightTheme cornerRadius:12. padding:0];
        [self.toolBarView addBlurEffect:isLightTheme cornerRadius:0. padding:0.];
        if (_isHeaderBlurred)
            [_headerView addBlurEffect:isLightTheme cornerRadius:0. padding:0.];
    }
}

- (void)hide
{
    __weak __typeof(self) weakSelf = self;
    [self hide:YES duration:.2 onComplete:^{
        [weakSelf.mapViewController hideContextPinMarker];
    }];
}

- (void)forceHide
{
    _forceHiding = YES;
    [super forceHide];
}

- (void)hide:(BOOL)animated duration:(NSTimeInterval)duration onComplete:(void (^)(void))onComplete
{
    __weak __typeof(self) weakSelf = self;
    [super hide:YES duration:duration onComplete:^{
        if (weakSelf.routeKey && !_pushedNewScreen)
            [weakSelf.mapViewController hideTempGpxTrack];
        [weakSelf stopLocationServices];
        [weakSelf.mapViewController.mapLayers.gpxMapLayer hideCurrentStatisticsLocation];
        if (onComplete)
            onComplete();
        [weakSelf.headerView removeFromSuperview];
    }];
}

- (void)restoreNavControllerHistoryIfNeeded
{
    if (_forceHiding)
    {
        [[OARootViewController instance].navigationController restoreForceHidingScrollableHud];
    }
    else if (!_pushedNewScreen && _reopeningState && _reopeningState.openedFromTracksList)
    {
        if (_navControllerHistory && _navControllerHistory.count > 0)
        {
            [[OARootViewController instance].navigationController setViewControllers:_navControllerHistory animated:YES];
        }
        [OARootViewController instance].navigationController.interactivePopGestureRecognizer.enabled = YES;
    }
}

- (UIView *)getCustomHeader
{
    return _headerView;
}

- (CGFloat)getToolbarHeight
{
    if (@available(iOS 26.0, *))
        return [OAUtilities getBottomMargin] == 0 ? 80. : [super getToolbarHeight];
    else
        return [super getToolbarHeight];
}

- (CGFloat)initialMenuHeight
{
    return [_headerView getInitialHeight:self.toolBarView.frame.size.height];
}

- (CGFloat)expandedMenuHeight
{
    if (![self isFirstStateChanged] && _selectedTab == EOATrackMenuHudOverviewTab)
        return self.toolBarView.frame.size.height + _headerView.frame.size.height - 0.5;

    return DeviceScreenHeight / 2;
}

- (BOOL)hasCustomHeaderFooter
{
    return YES;
}

- (void)setupView
{
    [_uiBuilder setupTabBar:self.tabBarView
                parentWidth:self.scrollableView.frame.size.width];
    self.tabBarView.delegate = self;
    [self.tabBarView makeTranslucent:[ThemeManager shared].isLightTheme];
    [self.toolBarView addBlurEffect:[ThemeManager shared].isLightTheme cornerRadius:0. padding:0.];

    [self setupTableView];
}

- (void)setupTableView
{
    if (_selectedTab == EOATrackMenuHudActionsTab)
        self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    else
        self.tableView.separatorStyle = UITableViewCellSeparatorStyleSingleLine;

    if (_selectedTab == EOATrackMenuHudPointsTab)
        self.tableView.estimatedRowHeight = 66.;
    else
        self.tableView.estimatedRowHeight = 48.;
}

- (NSArray<NSDictionary *> *)generateGroupCollectionData
{
    NSMutableArray<NSDictionary *> *groupsData = [NSMutableArray array];
    for (NSString *groupName in _waypointSortedGroupNames)
    {
        [groupsData addObject:@{
                @"title": groupName.length > 5 ? [[groupName substringToIndex:5] stringByAppendingString:@"..."] : groupName,
                @"enabled": @([self isWaypointsGroupVisible:groupName])
        }];
    }
    return groupsData;
}

- (void)setupHeaderView
{
    if (_headerView)
        [_headerView removeFromSuperview];

    _headerView = [[OATrackMenuHeaderView alloc] initWithFrame:CGRectMake(
            0.,
            CGRectGetMaxY(self.statusBarBackgroundView.frame),
            [self isLandscape] ? [self getLandscapeViewWidth] : DeviceScreenWidth,
            0.
    )];
    _headerView.trackMenuDelegate = self;
    _headerView.sliderView.hidden = [self isLandscape];
    [_headerView updateSelectedTab:_selectedTab];
    [_headerView setDescription];

    if (_selectedTab == EOATrackMenuHudOverviewTab)
    {
        _headerView.statisticsCollectionView.contentInset = UIEdgeInsetsMake(0., 20., 0., 20.);
        
        [_headerView generateGpxBlockStatistics:self.analysis
                                    withoutGaps:!self.gpx.joinSegments && (self.isCurrentTrack
                                            ? (self.doc.tracks.count == 0 || self.doc.tracks.firstObject.generalTrack)
                                            : (self.doc.tracks.count > 0 && self.doc.tracks.firstObject.generalTrack))];
    }
    else if (_selectedTab == EOATrackMenuHudPointsTab)
    {
        _headerView.groupsCollectionView.foldersDelegate = self;
        _headerView.groupsCollectionView.contentInset = UIEdgeInsetsMake(0., 16. , 0., 16.);
        [_headerView setGroupsCollection:[self generateGroupCollectionData] withSelectedIndex:0];
    }

    BOOL isRoute = _routeKey != nil;
    NSString *localizedTitle = isRoute ? _routeKey.localizedTitle : @"";
    [_headerView updateHeader:self.isCurrentTrack
                   shownTrack:self.isShown
               isNetworkRoute:_isNewRoute
            routeIcon:isRoute ? _reopeningState.trackIcon : [UIImage imageNamed:ACImageNameIcCustomTrip]
                        title:localizedTitle.length > 0 ? localizedTitle : self.gpx.gpxFileNameWithoutExtension
                  nearestCity:self.gpx.nearestCity];

    [self.scrollableView addSubview:_headerView];

    CGRect topHeaderContainerFrame = self.topHeaderContainerView.frame;
    topHeaderContainerFrame.size.height = _headerView.frame.size.height;
    self.topHeaderContainerView.frame = topHeaderContainerFrame;

    [self.scrollableView bringSubviewToFront:self.toolBarView];
    [self.scrollableView bringSubviewToFront:self.statusBarBackgroundView];
}

- (void)generateData
{
    _tableData = [_uiBuilder generateSectionsData];
    if (_selectedTab == EOATrackMenuHudOverviewTab)
        [self fetchDescriptionImageIfNeeded];
}

- (NSString *)normalizedImageUrl:(NSString *)url
{
    NSString *prefix = [OATravelArticle.IMAGE_ROOT_URL stringByAppendingString:@"thumb/"];
    if (![url hasPrefix:prefix])
        return url;

    NSRange suffixRange = [url rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"?#"]];
    NSUInteger pathEnd = suffixRange.location == NSNotFound ? url.length : suffixRange.location;
    NSString *path = [url substringWithRange:NSMakeRange(prefix.length, pathEnd - prefix.length)];
    NSMutableArray<NSString *> *segments = [[path componentsSeparatedByString:@"/"] mutableCopy];

    // Match TravelArticle's iOS encoding so Android URLs reuse existing HTTP cache entries.
    // Decode each segment once, then re-encode delimiters and '%' to preserve the URL structure.
    NSMutableCharacterSet *allowedCharacters = [NSCharacterSet.URLQueryAllowedCharacterSet mutableCopy];
    [allowedCharacters removeCharactersInString:@"/?#%"];
    for (NSUInteger i = 0; i < segments.count; i++)
    {
        NSString *decodedSegment = [segments[i] stringByRemovingPercentEncoding];
        if (!decodedSegment)
            return url;
        // Keep encoded dot segments from becoming path traversal components.
        if ([decodedSegment isEqualToString:@"."] || [decodedSegment isEqualToString:@".."])
            continue;
        NSString *encodedSegment = [decodedSegment stringByAddingPercentEncodingWithAllowedCharacters:allowedCharacters];
        if (!encodedSegment)
            return url;
        segments[i] = encodedSegment;
    }
    return [[prefix stringByAppendingString:[segments componentsJoinedByString:@"/"]]
            stringByAppendingString:[url substringFromIndex:pathEnd]];
}

- (void)fetchDescriptionImageIfNeeded
{
    OAGPXTableSectionData *sectionData = [_tableData getSubject:@"section_description"];
    if (sectionData)
    {
        OAGPXTableCellData *cellData = [sectionData getSubject:@"image"];
        if (cellData)
        {
            NSString *imageLink = cellData.values[@"img"];
            NSString *url = imageLink.length > 0 ? [self normalizedImageUrl:imageLink] : nil;
            NSURL *imageURL = url.length > 0 ? [NSURL URLWithString:url] : nil;
            if (!imageURL)
            {
                _isImageDownloadFinished = YES;
                _isImageDownloadSucceed = NO;
                _cachedImage = nil;
                _cachedImageURL = nil;
                return;
            }
            if (!_cachedImage || ![url isEqualToString:_cachedImageURL])
            {
                _isImageDownloadFinished = NO;
                _cachedImage = nil;
                _cachedImageURL = url;

                __weak __typeof(self) weakSelf = self;
                // NSURLSession defaults to NSURLRequestUseProtocolCachePolicy, reusing fresh cached images
                // according to HTTP cache headers to avoid downloading the same image on every opening.
                [[[NSURLSession sharedSession] dataTaskWithURL:imageURL
                                            completionHandler:^(NSData *data, NSURLResponse *response, NSError *error)
                {
                    if (!weakSelf)
                        return;

                    BOOL successfulResponse = ![response isKindOfClass:NSHTTPURLResponse.class]
                        || (((NSHTTPURLResponse *)response).statusCode >= 200 && ((NSHTTPURLResponse *)response).statusCode < 300);
                    UIImage *image = !error && successfulResponse ? [UIImage imageWithData:data] : nil;
                    dispatch_async(dispatch_get_main_queue(), ^{
                        __strong __typeof(weakSelf) strongSelf = weakSelf;
                        if (!strongSelf)
                            return;

                        strongSelf.isImageDownloadFinished = YES;
                        strongSelf.isImageDownloadSucceed = image != nil;
                        if (!strongSelf.isViewVisible)
                        {
                            strongSelf.cachedImage = image;
                            NSIndexPath *imageCellIndex = [NSIndexPath indexPathForRow:[sectionData.subjects indexOfObject:cellData]
                                                                             inSection:[strongSelf.tableData.subjects indexOfObject:sectionData]];
                            [strongSelf.tableView reloadRowsAtIndexPaths:@[imageCellIndex]
                                                      withRowAnimation:UITableViewRowAnimationAutomatic];
                        }
                    });
                }] resume];
            }
        }
    }
}

- (BOOL)isTabSelecting
{
    return _isTabSelecting;
}

- (BOOL)adjustCentering
{
    return (![self openedFromMap] && !_wasFirstOpening) || (_reopeningState.forceAdjustCentering);
}

- (BOOL)stopChangingHeight:(UIView *)view
{
    return [view isKindOfClass:[ElevationChart class]] || [view isKindOfClass:[UICollectionView class]];
}

- (void)doAdditionalLayout
{
    [super doAdditionalLayout];
    BOOL isRTL = [self.groupsButtonContainerView isDirectionRTL];
    self.groupsButtonTrailingConstraint.constant = [self isLandscape]
            ? (isRTL ? [self getLandscapeViewWidth] - [OAUtilities getLeftMargin] + 10. : 0.)
            : [OAUtilities getLeftMargin] + 10.;
    self.groupsButtonContainerView.hidden = ![self isLandscape] && self.currentState == EOADraggableMenuStateFullScreen;
}

- (OAGPXTableCellData *)getCellData:(NSIndexPath *)indexPath
{
    return _tableData.subjects[indexPath.section].subjects[indexPath.row];
}

- (void)showAlertWithText:(NSString *)text
{
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:nil
                                                                   message:text
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:OALocalizedString(@"shared_string_ok")
                                              style:UIAlertActionStyleDefault
                                            handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (OATrackMenuViewControllerState *)getCurrentState
{
    OATrackMenuViewControllerState *state = _reopeningState ? _reopeningState : [[OATrackMenuViewControllerState alloc] init];
    state.lastSelectedTab = _selectedTab;
    state.gpxFilePath = self.gpx.gpxFilePath;
    state.showingState = self.currentState;
    state.scrollToSectionIndex = -1;

    return state;
}

- (OATrackMenuViewControllerState *)getCurrentStateForAnalyze:(NSArray<NSNumber *> *)types
{
    OATrackMenuViewControllerState *state = [self getCurrentState];
    state.routeStatistics = types;
    return state;
}

- (void)startLocationServices
{
    [self updateDistanceAndDirection:YES];
    _locationUpdateObserver = [[OAAutoObserverProxy alloc] initWith:self
                                                        withHandler:@selector(updateDistanceAndDirection)
                                                         andObserve:_app.locationServices.updateLocationObserver];
    _headingUpdateObserver = [[OAAutoObserverProxy alloc] initWith:self
                                                       withHandler:@selector(updateDistanceAndDirection)
                                                        andObserve:_app.locationServices.updateHeadingObserver];
}

- (void)updateGpxData:(BOOL)replaceGPX updateDocument:(BOOL)updateDocument
{
    [super updateGpxData:replaceGPX updateDocument:updateDocument];
    [self updateWaypointsData];
    [self updateWaypointSortedGroups];
}

- (void)updateWaypointsData
{
    if (!_waypointGroups)
        _waypointGroups = [NSMutableDictionary dictionary];
    else
        [_waypointGroups removeAllObjects];

    if ([self.doc hasWptPt])
    {
        for (OASWptPt *gpxWpt in self.doc.getPointsList)
        {
            OAGpxWptItem *gpxWptItem = [OAGpxWptItem withGpxWpt:gpxWpt];
            gpxWptItem.gpxFile = self.doc;
            if (!self.isCurrentTrack)
                gpxWptItem.docPath = self.doc.path;
            if (gpxWpt.category.length == 0)
            {
                NSMutableArray<OAGpxWptItem *> *withoutGroup = _waypointGroups[OALocalizedString(@"shared_string_gpx_points")];
                if (!withoutGroup)
                {
                    withoutGroup = [NSMutableArray array];
                    [withoutGroup addObject:gpxWptItem];
                    _waypointGroups[OALocalizedString(@"shared_string_gpx_points")] = withoutGroup;
                }
                else
                {
                    [withoutGroup addObject:gpxWptItem];
                }
            }
            else
            {
                NSMutableArray<OAGpxWptItem *> *group = _waypointGroups[gpxWpt.category];
                if (!group)
                {
                    group = [NSMutableArray array];
                    [group addObject:gpxWptItem];
                    _waypointGroups[gpxWpt.category] = group;
                }
                else
                {
                    [group addObject:gpxWptItem];
                }
            }
        }
    }

    if ([self.doc hasRtePt])
    {
        for (OASWptPt *rtePt in [self.doc getRoutePoints])
        {
            OAGpxWptItem *rtePtItem = [OAGpxWptItem withGpxWpt:rtePt];
            rtePtItem.gpxFile = self.doc;
            if (!self.isCurrentTrack)
                rtePtItem.docPath = self.doc.path;
            rtePtItem.routePoint = YES;
            NSMutableArray<OAGpxWptItem *> *rtePtsGroup = _waypointGroups[OALocalizedString(@"route_points")];
            if (!rtePtsGroup)
            {
                rtePtsGroup = [NSMutableArray array];
                [rtePtsGroup addObject:rtePtItem];
                _waypointGroups[OALocalizedString(@"route_points")] = rtePtsGroup;
            }
            else
            {
                [rtePtsGroup addObject:rtePtItem];
            }
        }
    }
}

- (void)updateWaypointSortedGroups
{
    _waypointSortedGroupNames = _waypointGroups ? [_waypointGroups.allKeys
            sortedArrayUsingComparator:^NSComparisonResult(NSString *obj1, NSString *obj2) {
                return [obj1 isEqualToString:OALocalizedString(@"route_points")] ? NSOrderedDescending
                        : [obj2 isEqualToString:OALocalizedString(@"route_points")] ? NSOrderedAscending
                                : [obj1 compare:obj2];
            }]: [NSArray array];
}

- (void)updateDistanceAndDirection
{
    __weak __typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        [weakSelf updateDistanceAndDirection:NO];
    });
}

- (void)updateDistanceAndDirection:(BOOL)forceUpdate
{
    if (_isContextMenuVisible && !forceUpdate)
    {
        _shouldUpdateTable = YES;
        return;
    }

    if ([[NSDate date] timeIntervalSince1970] - _lastUpdate < 0.3 && !forceUpdate)
        return;

    _lastUpdate = [[NSDate date] timeIntervalSince1970];

    // Obtain fresh location and heading
    CLLocation *newLocation = _app.locationServices.lastKnownLocation;
    if (!newLocation)
        return;
    BOOL hasLocation = [self.gpx.dataItem getParameterParameter:OASGpxParameter.startLat];
    if (_selectedTab == EOATrackMenuHudOverviewTab && hasLocation)
    {
        CLLocationDirection newHeading = _app.locationServices.lastKnownHeading;
        CLLocationDirection newDirection = (newLocation.speed >= 1 /* 3.7 km/h */ && newLocation.course >= 0.0f)
                ? newLocation.course : newHeading;

        CLLocationCoordinate2D gpxLocation = kCLLocationCoordinate2DInvalid;
        if ([self openedFromMap])
            gpxLocation = [self getPinLocation];
        if (!CLLocationCoordinate2DIsValid(gpxLocation))
            gpxLocation = [self getCenterGpxLocation];
        OsmAnd::LatLon latLon(gpxLocation.latitude, gpxLocation.longitude);
        const auto &trackPosition31 = OsmAnd::Utilities::convertLatLonTo31(latLon);
        const auto trackLon = OsmAnd::Utilities::get31LongitudeX(trackPosition31.x);
        const auto trackLat = OsmAnd::Utilities::get31LatitudeY(trackPosition31.y);

        const auto distance = OsmAnd::Utilities::distance(
                newLocation.coordinate.longitude,
                newLocation.coordinate.latitude,
                trackLon,
                trackLat
        );
        [_headerView setDirection:[OAOsmAndFormatter getFormattedDistance:distance]];
        CGFloat itemDirection = [_app.locationServices radiusFromBearingToLocation:[
                [CLLocation alloc] initWithLatitude:trackLat longitude:trackLon]];
        _headerView.directionIconView.transform = CGAffineTransformMakeRotation(
                OsmAnd::Utilities::normalizedAngleDegrees(itemDirection - newDirection) * (M_PI / 180));
    }
    else if (_selectedTab == EOATrackMenuHudPointsTab)
    {
        __weak __typeof(self) weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{
            [weakSelf updateDistanceAndDirectionForPointsTab];
        });
    }
}

- (void)updateDistanceAndDirectionForPointsTab
{
    if (_isContextMenuVisible)
    {
        _shouldUpdateTable = YES;
        return;
    }
    
    NSArray<NSIndexPath *> *visibleRows = [self.tableView indexPathsForVisibleRows];
    NSMutableArray<NSIndexPath *> *rowsToReload = [NSMutableArray array];
    for (NSIndexPath *visibleRow in visibleRows)
    {
        OAGPXTableCellData *cellData = self.tableData.subjects[visibleRow.section].subjects[visibleRow.row];
        if ([cellData.key hasPrefix:@"cell_waypoints_group_"])
            continue;
        
        [self.uiBuilder updateProperty:@"update_distance_and_direction" tableData:cellData];
        [rowsToReload addObject:visibleRow];
    }
    
    if (rowsToReload.count > 0)
        [self.tableView reloadRowsAtIndexPaths:[rowsToReload copy] withRowAnimation:UITableViewRowAnimationNone];
}

- (void)updateGroupsButton
{
    int hiddenGroupsCount = 0;
    for (OASGpxUtilitiesPointsGroup *group in self.doc.pointsGroups.allValues)
        hiddenGroupsCount += group.hidden ? 1 : 0;

    NSInteger groupsCount = [self.doc hasRtePt] ? _waypointSortedGroupNames.count - 1 : _waypointSortedGroupNames.count;
    [self.groupsButton setTitle:[NSString stringWithFormat:@"%li/%li", groupsCount - hiddenGroupsCount, groupsCount]
                       forState:UIControlStateNormal];
    self.groupsButtonContainerView.hidden = groupsCount == 0;
    self.groupsButton.hidden = groupsCount == 0;
    if (_selectedTab == EOATrackMenuHudPointsTab)
    {
        [_headerView setGroupsCollection:[self generateGroupCollectionData]
                       withSelectedIndex:[_headerView.groupsCollectionView getSelectedIndex]];
    }
}

- (void)fitSelectedPointsGroupOnMap:(NSInteger)groupIndex
{
    if (_waypointSortedGroupNames.count > groupIndex && _tableData.subjects.count - 1 > groupIndex)
    {
        OAGPXTableSectionData *sectionData = _tableData.subjects[groupIndex];
        if (sectionData.values[@"quad_rect_value_points_area"])
        {
            CGSize screenBBox = CGSizeMake(
                    [self isLandscape] ? DeviceScreenWidth - [self getLandscapeViewWidth] : DeviceScreenWidth,
                    [self isLandscape] ? DeviceScreenHeight : DeviceScreenHeight - [self getViewHeight]
            );
            auto leftInset =  [self isLandscape] ? [self getLandscapeViewWidth] : 0.;
            auto bottomInset =  [self isLandscape] ? [self getViewHeight] : 0.;
            QuadRect *pointsRect = sectionData.values[@"quad_rect_value_points_area"];
            [self.mapPanelViewController displayAreaOnMap:CLLocationCoordinate2DMake(pointsRect.top, pointsRect.left)
                                              bottomRight:CLLocationCoordinate2DMake(pointsRect.bottom, pointsRect.right)
                                                  maxZoom:18.
                                               screenBBox:screenBBox
                                              bottomInset:bottomInset
                                                leftInset:leftInset
                                                 topInset:0.];
            if (![self isAdjustedMapViewPort])
                [self adjustViewPort:[self isLandscape]];
        }
    }
}

- (IBAction)onBackButtonPressed:(id)sender
{
    if (_reopeningState.temporarilyShown && self.isShown && !self.isCurrentTrack)
        [self.settings hideGpx:@[self.gpx.gpxFilePath] update:YES];
    [self hide];
}

- (IBAction)onGroupsButtonPressed:(id)sender
{
    OAEditWaypointsGroupOptionsViewController *editWaypointsGroupOptions =
            [[OAEditWaypointsGroupOptionsViewController alloc]
                    initWithScreenType:EOAEditWaypointsGroupVisibleScreen
                             groupName:nil];
    editWaypointsGroupOptions.delegate = self;
    UINavigationController *navigationController = [[UINavigationController alloc] initWithRootViewController:editWaypointsGroupOptions];
    [self presentViewController:navigationController animated:YES completion:nil];
}

#pragma mark - OATrackMenuViewControllerDelegate

- (void)openAnalysis:(NSArray<NSNumber *> *)types
{
    if (!self.analysis && ![self.gpx isShowCurrentTrack])
        self.analysis = [self.gpx.dataItem getAnalysis];
    [self openAnalysis:self.analysis
               segment:[TrackChartHelper getTrackSegment:self.analysis
                                                 gpxItem:self.doc]
             withTypes:types];
}

- (void)openAnalysis:(OASGpxTrackAnalysis *)analysis
             segment:(OASTrkSegment *)segment
           withTypes:(NSArray<NSNumber *> *)types
{
    if (!self.doc || !self.gpx || !analysis || !segment)
        return;

    _pushedNewScreen = YES;
    __weak __typeof(self) weakSelf = self;
    [self hide:YES duration:.2 onComplete:^{
        OATrackMenuViewControllerState *state = [weakSelf getCurrentStateForAnalyze:types];
        state.openedFromTrackMenu = YES;
        OASGpxFile *gpxFile = weakSelf.doc;
        if (!gpxFile)
            weakSelf.doc = [OASGpxUtilities.shared loadGpxFileFile:([weakSelf.gpx getFile] ?: [[OASKFile alloc] initWithFilePath:weakSelf.gpx.path])];
        
        [weakSelf.mapPanelViewController openTargetViewWithRouteDetailsGraph:weakSelf.doc
                                                                   trackItem:weakSelf.gpx
                                                                    analysis:analysis
                                                                     segment:segment
                                                            menuControlState:state
                                                                     isRoute:NO];
    }];
}

- (OARouteKey *)getRouteKey
{
    return _routeKey;
}

- (OASGpxTrackAnalysis *)getGeneralAnalysis
{
    if (!self.analysis)
        [self updateAnalysis];

    return self.analysis;
}

- (OASTrkSegment *)getGeneralSegment
{
    return [self.doc getGeneralSegment];
}

- (NSArray<OASTrkSegment *> *)getSegments
{
    if (self.doc)
        return [self.doc getNonEmptyTrkSegmentsRoutesOnly:NO];

    return @[];
}

- (void)editSegment
{
    _pushedNewScreen = YES;
    OATrackMenuViewControllerState *state = [self getCurrentState];
    state.openedFromTrackMenu = YES;
    OASGpxFile *currentTrack = self.isCurrentTrack ? self.doc : nil;
    NSString *absolutePath = currentTrack == nil ? [OsmAndApp.instance.gpxPath stringByAppendingPathComponent:self.gpx.gpxFilePath] : nil;
    [self hide:YES duration:.2 onComplete:^{
        if (currentTrack != nil)
            [PlanRouteScrollableViewController openCurrentTrackWithGpxFile:currentTrack trackMenuState:state];
        else
            [PlanRouteScrollableViewController openExistingTrackWithFilePath:absolutePath trackMenuState:state];
    }];
}

- (void)deleteAndSaveSegment:(OASTrkSegment *)segment
{
    if (self.doc && segment && (self.isCurrentTrack ? [self.savingHelper removeSegment:segment fromCurrentTrack:self.doc] : [self.doc removeTrkSegmentSegment:segment]))
    {
        OASKFile *file = [[OASKFile alloc] initWithFilePath:self.doc.path];
        [OASGpxUtilities.shared writeGpxFileFile:file gpxFile:self.doc];
        
        [self.doc processPoints];
        [self updateGpxData:YES updateDocument:YES];

        if (self.isCurrentTrack)
        {
            [_app.updateRecTrackOnMapObservable notifyEvent];
        }
        else
        {
            [OASelectedGPXHelper.instance markTrackForReload:self.doc.path];
            [_app.updateGpxTracksOnMapObservable notifyEvent];
        }
        
        [_uiBuilder resetDataInTab:_selectedTab];
        [self generateData];

        [UIView transitionWithView: self.tableView
                          duration: 0.35f
                           options: UIViewAnimationOptionTransitionCrossDissolve
                        animations: ^(void) {
            [self.tableView reloadData];
        } completion:^(BOOL finished) {
            [self.mapViewController.mapLayers.gpxMapLayer hideCurrentStatisticsLocation];
        }];

        if (_headerView)
            [_headerView setDescription];
    }
}

- (void)openEditSegmentScreen:(OASTrkSegment *)segment
                     analysis:(OASGpxTrackAnalysis *)analysis
{
    OAEditWaypointsGroupBottomSheetViewController *editWaypointsBottomSheet =
            [[OAEditWaypointsGroupBottomSheetViewController alloc] initWithSegment:segment
                                                                          analysis:analysis];
    editWaypointsBottomSheet.trackMenuDelegate = self;
    [editWaypointsBottomSheet presentInViewController:self];
}

- (void)refreshLocationServices
{
    if (_selectedTab == EOATrackMenuHudPointsTab)
    {
        if (_waypointGroups.allKeys.count > 0)
            [self startLocationServices];
        else
            [self stopLocationServices];
    }
}

- (NSMutableDictionary<NSString *, NSMutableArray<OAGpxWptItem *> *> *)getWaypointsData
{
    return _waypointGroups;
}

- (NSArray<NSString *> *)getWaypointSortedGroups
{
    return _waypointSortedGroupNames;
}

- (NSInteger)getWaypointsCount:(NSString *)groupName
{
    return [_waypointGroups.allKeys containsObject:groupName] ? _waypointGroups[groupName].count : 0;
}

- (NSInteger)getWaypointsGroupColor:(NSString *)groupName
{
    if ([self isRteGroup:groupName])
        return [UIColorFromRGB(color_footer_icon_gray) toARGBNumber];

    if (groupName && groupName.length > 0 && [self getWaypointsCount:groupName] > 0)
    {
        OAGpxWptItem *waypoint = _waypointGroups[groupName].firstObject;
        NSInteger color = [waypoint.point getColor];
        if (color != 0)
            return color;
    }

    return [[OADefaultFavorite getDefaultColor] toARGBNumber];
}

- (BOOL)isWaypointsGroupVisible:(NSString *)groupName
{
    OASGpxUtilitiesPointsGroup *group = self.doc.pointsGroups[[self isDefaultGroup:groupName] ? @"" : groupName];
    return !group || !group.hidden;
}

- (void)setWaypointsGroupVisible:(NSString *)groupName show:(BOOL)show
{
    OASGpxUtilitiesPointsGroup *group = self.doc.pointsGroups[[self isDefaultGroup:groupName] ? @"" : groupName];
    if (group)
    {
        group.hidden = !show;
        OASKFile *file = [[OASKFile alloc] initWithFilePath:self.doc.path];
        [OASGpxUtilities.shared writeGpxFileFile:file gpxFile:self.doc];
    }

    if (_selectedTab == EOATrackMenuHudPointsTab)
    {
        OAGPXTableSectionData *sectionData = [_tableData getSubject:[NSString stringWithFormat:@"section_waypoints_group_%@", groupName]];
        if (sectionData)
        {
            [_uiBuilder updateData:sectionData];

            [self.tableView reloadRowsAtIndexPaths:@[[NSIndexPath indexPathForRow:0
                                                                        inSection:[_tableData.subjects indexOfObject:sectionData]]]
                                  withRowAnimation:UITableViewRowAnimationNone];
        }
    }

    [self updateGroupsButton];

    __weak __typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (weakSelf.isCurrentTrack)
        {
            [weakSelf.mapViewController.mapLayers.gpxRecMapLayer refreshGpxWaypoints];
        }
        else
        {
            [weakSelf.mapViewController.mapLayers.gpxMapLayer updateCachedGpxItem:weakSelf.doc.path];
            [weakSelf.mapViewController.mapLayers.gpxMapLayer refreshGpxWaypoints];
        }
    });
}

- (void)deleteWaypointsGroup:(NSString *)groupName
           selectedWaypoints:(NSArray<OAGpxWptItem *> *)selectedWaypoints
{
    BOOL canDeleteGroup = ![self isRteGroup:groupName];
    NSMutableArray<NSNumber *> *waypointsIdxToDelete = [NSMutableArray array];
    NSArray<OAGpxWptItem *> *waypointsToDelete = selectedWaypoints ?: _waypointGroups[groupName];
    for (OAGpxWptItem *waypoint in _waypointGroups[groupName])
    {
        if ([waypointsToDelete containsObject:waypoint])
            [waypointsIdxToDelete addObject:@([_waypointGroups[groupName] indexOfObject:waypoint])];
    }

    NSString *path = nil;
    if (!self.isCurrentTrack)
    {
        path = self.gpx.path;
        if (path.length == 0 && self.gpx.gpxFilePath.length > 0)
            path = [_app.gpxPath stringByAppendingPathComponent:self.gpx.gpxFilePath];
    }
    if (![self.mapViewController deleteWpts:waypointsToDelete docPath:path])
    {
        NSLog(@"[OATrackMenu] Failed to delete waypoints from %@", path);
        return;
    }

    NSMutableDictionary *dataToUpdate = [@{
            @"delete_group_name_index": @([_waypointSortedGroupNames indexOfObject:groupName]),
            @"delete_waypoints_idx": waypointsIdxToDelete
    } mutableCopy];

    [self updateGpxData:YES updateDocument:YES];
    BOOL isGroupEmpty = _waypointGroups[groupName].count == 0;
    dataToUpdate[@"delete_empty_group"] = @(isGroupEmpty);
    if (canDeleteGroup && isGroupEmpty)
    {
        NSString *groupKey = [self isDefaultGroup:groupName] ? @"" : groupName;
        BOOL groupMetadataDeleted = NO;
        NSArray<NSString *> *groupKeys = [self.doc.pointsGroups.allKeys copy];
        for (NSString *key in groupKeys)
        {
            OASGpxUtilitiesPointsGroup *group = self.doc.pointsGroups[key];
            NSString *name;
            if (key.length == 0)
                name = OALocalizedString(@"shared_string_gpx_points");
            else if (group.name.length > 0)
                name = group.name;
            else
                name = key;
            if ([key isEqualToString:groupKey] || [name isEqualToString:groupName])
            {
                [self.doc.pointsGroups removeObjectForKey:key];
                groupMetadataDeleted = YES;
            }
        }

        if (groupMetadataDeleted && !self.isCurrentTrack)
        {
            NSString *path = self.doc.path;
            if (path.length == 0 && self.gpx.gpxFilePath.length > 0)
            {
                path = [_app.gpxPath stringByAppendingPathComponent:self.gpx.gpxFilePath];
            }
            if (path.length > 0)
            {
                OASKFile *file = [[OASKFile alloc] initWithFilePath:path];
                self.doc.author = [OAAppVersion getFullVersionWithAppName];
                [OASGpxUtilities.shared writeGpxFileFile:file gpxFile:self.doc];
            }
        }
    }

    [_uiBuilder updateProperty:dataToUpdate tableData:_tableData];
    [_uiBuilder updateData:_tableData];

    [self.tableView reloadData];
    [self updateGroupsButton];
    if (_headerView)
    {
        [_headerView setDescription];
        [_headerView updateFrame:_headerView.frame.size.width];
    }
}

- (void)changeWaypointsGroup:(NSString *)groupName
                newGroupName:(NSString *)newGroupName
{
    NSMutableDictionary *dataToUpdate = [NSMutableDictionary dictionary];
    dataToUpdate[@"old_group_name_index"] = @([_waypointSortedGroupNames indexOfObject:groupName]);
    if (newGroupName)
    {
        dataToUpdate[@"new_group_name"] = newGroupName;
        dataToUpdate[@"exist_group_name_index"] = @([_waypointSortedGroupNames indexOfObject:newGroupName]);
    }

    OAGPXAppearanceCollection *appearanceCollection = [OAGPXAppearanceCollection sharedInstance];
    NSMutableArray<OASWptPt *> *changedRecordingPoints = [NSMutableArray array];
    NSMutableArray<OAGpxWptItem *> *waypoints = _waypointGroups[groupName];
    for (OAGpxWptItem *waypoint in waypoints)
    {
        if (newGroupName)
        {
           waypoint.point.category = newGroupName;
        }

        if (self.isCurrentTrack)
        {
            OAGPXAppearanceCollection *appearanceCollection = [OAGPXAppearanceCollection sharedInstance];
            [appearanceCollection selectColor:[appearanceCollection getColorItemWithValue:[waypoint.point getColor]]];
            [changedRecordingPoints addObject:waypoint.point];
        }
    }

    NSMutableArray<OAGpxWptItem *> *existWaypoints;
    if (newGroupName)
    {
        [_waypointGroups removeObjectForKey:groupName];
        NSInteger existI = [dataToUpdate[@"exist_group_name_index"] integerValue];
        if (existI != NSNotFound)
        {
            existWaypoints = _waypointGroups[newGroupName];
            if (existWaypoints)
            {
                for (OAGpxWptItem *existWaypoint in existWaypoints)
                {
                    existWaypoint.color = UIColorFromRGB([self getWaypointsGroupColor:groupName]);
                    if (self.isCurrentTrack)
                    {
                        OAGPXAppearanceCollection *appearanceCollection = [OAGPXAppearanceCollection sharedInstance];
                        [appearanceCollection selectColor:[appearanceCollection getColorItemWithValue:[existWaypoint.point getColor]]];
                        [changedRecordingPoints addObject:existWaypoint.point];
                    }
                    else
                    {
                        [appearanceCollection selectColor:[appearanceCollection getColorItemWithValue:[existWaypoint.color toARGBNumber]]];
                    }
                }
                [existWaypoints addObjectsFromArray:waypoints];
            }
        }
        else
        {
            _waypointGroups[newGroupName] = waypoints;
        }
        if (self.doc.pointsGroups.count > 0)
        {
            NSString *oldKey = [self isDefaultGroup:groupName] ? @"" : groupName;
            NSString *newKey = [self isDefaultGroup:newGroupName] ? @"" : newGroupName;
            if (![oldKey isEqualToString:newKey])
            {
                OASGpxUtilitiesPointsGroup *metaGroup = self.doc.pointsGroups[oldKey];
                if (metaGroup)
                {
                    metaGroup.name = newGroupName;
                    [self.doc.pointsGroups removeObjectForKey:oldKey];
                    self.doc.pointsGroups[newKey] = metaGroup;
                }
            }
        }
    }
    [self updateWaypointSortedGroups];

    if (!self.isCurrentTrack)
    {
        NSString *path = [_app.gpxPath stringByAppendingPathComponent:self.gpx.gpxFilePath];
        [self.mapViewController updateWpts:existWaypoints ? existWaypoints :waypoints docPath:path updateMap:YES];
    }
    else
    {
        OAMapViewController *mapViewController = self.mapViewController;
        [self.savingHelper saveWpts:changedRecordingPoints completion:^(BOOL saved) {
            if (!saved)
            {
                NSLog(@"Failed to save recording waypoint group");
                return;
            }
            [mapViewController.mapLayers.gpxRecMapLayer refreshGpxWaypoints];
        }];
    }

    if (newGroupName)
    {
        NSInteger newI = [_waypointSortedGroupNames indexOfObject:newGroupName];
        if (newI != NSNotFound)
            dataToUpdate[@"new_group_name_index"] = @(newI);
    }

    [_uiBuilder updateProperty:dataToUpdate tableData:_tableData];
    [_uiBuilder updateData:_tableData];

    [self.tableView reloadData];
    [self updateGroupsButton];
    if (_headerView)
        [_headerView setDescription];
}

- (void)changeWaypointsGroup:(NSString *)groupName appearance:(WaypointsGroupAppearance *)appearance
{
    if (_waypointGroups[groupName].count == 0 || appearance.isEmpty)
        return;

    if (self.isCurrentTrack)
        [self changeRecordingWaypointsGroup:groupName appearance:appearance];
    else
        [self changeTrackWaypointsGroup:groupName appearance:appearance];
}

- (void)changeTrackWaypointsGroup:(NSString *)groupName appearance:(WaypointsGroupAppearance *)appearance
{
    NSArray<OAGpxWptItem *> *waypoints = [_waypointGroups[groupName] copy];
    for (OAGpxWptItem *waypoint in waypoints)
    {
        [waypoint prepareForEditing];
        [appearance applyToPoint:waypoint.point];
    }

    NSString *path = [_app.gpxPath stringByAppendingPathComponent:self.gpx.gpxFilePath];
    if ([self.mapViewController updateWpts:waypoints appearance:appearance docPath:path])
        [appearance applyToGroupsOfPoints:[waypoints valueForKey:@"point"] inGpxFile:self.doc];
    else
        NSLog(@"[OATrackMenu] Failed to save waypoint group appearance to %@", path);
    [self refreshWaypointsGroup:groupName];
}

- (void)changeRecordingWaypointsGroup:(NSString *)groupName appearance:(WaypointsGroupAppearance *)appearance
{
    NSArray<OASWptPt *> *points = [_waypointGroups[groupName] valueForKey:@"point"];
    NSMutableArray<OASWptPt *> *values = [NSMutableArray arrayWithCapacity:points.count];
    for (OASWptPt *point in points)
    {
        OASWptPt *value = [[OASWptPt alloc] initWithWptPt:point];
        [appearance applyToPoint:value];
        [values addObject:value];
    }

    OASGpxFile *gpxFile = self.doc;
    OAMapViewController *mapViewController = self.mapViewController;
    self.tableView.userInteractionEnabled = NO;
    __weak __typeof(self) weakSelf = self;
    [self.savingHelper saveWpts:points values:values completion:^(BOOL saved) {
        weakSelf.tableView.userInteractionEnabled = YES;
        if (!saved)
        {
            NSLog(@"[OATrackMenu] Failed to save recording waypoint group appearance");
            return;
        }

        for (OASWptPt *point in points)
            [appearance applyToPoint:point];
        [appearance applyToGroupsOfPoints:points inGpxFile:gpxFile];
        [mapViewController.mapLayers.gpxRecMapLayer refreshGpxWaypoints];
        [weakSelf refreshWaypointsGroup:groupName];
    }];
}

- (void)refreshWaypointsGroup:(NSString *)groupName
{
    for (OAGpxWptItem *waypoint in _waypointGroups[groupName])
    {
        OASGpxFile *gpxFile = waypoint.gpxFile;
        waypoint.point = waypoint.originalPoint;
        waypoint.gpxFile = gpxFile;
    }
    [_uiBuilder updateData:_tableData];
    [self.tableView reloadData];
}

- (void)openConfirmDeleteWaypointsScreen:(NSString *)groupName
{
    OADeleteWaypointsGroupBottomSheetViewController *deleteWaypointsGroupBottomSheet =
            [[OADeleteWaypointsGroupBottomSheetViewController alloc] initWithGroupName:groupName];
    deleteWaypointsGroupBottomSheet.trackMenuDelegate = self;
    [deleteWaypointsGroupBottomSheet presentInViewController:self];
}

- (void)openDeleteWaypointsScreen:(OAGPXTableData *)tableData
{
    OADeleteWaypointsViewController *deleteWaypointsViewController =
            [[OADeleteWaypointsViewController alloc] initWithSectionsData:tableData];
    deleteWaypointsViewController.trackMenuDelegate = self;
    UINavigationController *navigationController = [[UINavigationController alloc] initWithRootViewController:deleteWaypointsViewController];
    [self presentViewController:navigationController animated:YES completion:nil];
}

- (void)openNewWaypointScreen
{
    _pushedNewScreen = YES;
    __weak __typeof(self) weakSelf = self;
    [self hide:YES duration:.2 onComplete:^{
        OATrackMenuViewControllerState *state = [weakSelf getCurrentState];
        state.openedFromTrackMenu = YES;
        [weakSelf.mapPanelViewController openTargetViewWithNewGpxWptMovableTarget:weakSelf.gpx
                                                                 menuControlState:state];
    }];
}

- (NSString *)getGpxName
{
    NSString *localizedTitle = _routeKey ? _routeKey.localizedTitle : @"";
    return localizedTitle.length > 0 ? localizedTitle : self.gpx.gpxFileNameWithoutExtension;
}

- (NSString *)checkGroupName:(NSString *)groupName
{
    return !groupName || groupName.length == 0 ? OALocalizedString(@"shared_string_gpx_points") : groupName;
}

- (BOOL)isDefaultGroup:(NSString *)groupName
{
    return [groupName isEqualToString:OALocalizedString(@"shared_string_gpx_points")];
}

- (BOOL)isRteGroup:(NSString *)groupName
{
    return [groupName isEqualToString:OALocalizedString(@"route_points")];
}

- (void)updateChartHighlightValue:(ElevationChart *)chart
                          segment:(OASTrkSegment *)segment
{
    CLLocationCoordinate2D pinLocation = [self getPinLocation];
    LineChartData *lineData = chart.lineData;
    NSArray<id<ChartDataSetProtocol>> *ds = lineData != nil ? lineData.dataSets : nil;
    if (ds && ds.count > 0 && segment)
    {
        float pos;
        double totalDistance = 0;
        OASWptPt *previousPoint = nil;
        for (OASWptPt *currentPoint in segment.points)
        {
           if (currentPoint.lat == pinLocation.latitude
                   && currentPoint.lon == pinLocation.longitude)
            {
                totalDistance += getDistance(previousPoint.lat,
                                             previousPoint.lon,
                                             currentPoint.lat,
                                             currentPoint.lon);
                pos = (float) (totalDistance / [GpxUIHelper getDivXWithDataSet:ds[0]]);

                float lowestVisibleX = chart.lowestVisibleX;
                float highestVisibleX = chart.highestVisibleX;
                float nextVisibleX = lowestVisibleX + (pos - chart.lastHighlighted.x);
                float oneFourthDiff = (highestVisibleX - lowestVisibleX) / 4;
                if (pos > oneFourthDiff)
                    nextVisibleX = pos - oneFourthDiff;

                [chart moveViewToX:nextVisibleX];

                [chart highlightValueWithX:pos
                              dataSetIndex:0
                                 dataIndex:-1];

                break;
            }

            if (previousPoint)
            {
                totalDistance += getDistance(previousPoint.lat,
                        previousPoint.lon,
                        currentPoint.lat,
                        currentPoint.lon);
            }
            previousPoint = currentPoint;
        }
    }
}

- (TrackChartHelper *)getLineChartHelper
{
    if (!_trackChartHelper)
    {
        _trackChartHelper = [[TrackChartHelper alloc] initWithGpxDoc:self.doc];
        _trackChartHelper.delegate = self;
        _trackChartHelper.isLandscape = [self isLandscape];
        _trackChartHelper.screenBBox = CGRectMake(
                [self isLandscape] ? [self getLandscapeViewWidth] : 0.,
                0.,
                [self isLandscape] ? DeviceScreenWidth - [self getLandscapeViewWidth] : DeviceScreenWidth,
                [self isLandscape] ? DeviceScreenHeight : DeviceScreenHeight - [self getViewHeight]);
    }
    return _trackChartHelper;
}

- (OASTrack *)getTrack:(OASTrkSegment *)segment
{
    for (OASTrack *trk in self.doc.tracks)
    {
        if ([trk.segments containsObject:segment])
            return trk;
    }
    return nil;
}

- (NSString *)getTrackSegmentTitle:(OASTrkSegment *)segment
{
    OASTrack *track = [self getTrack:segment];
    if (track)
        return [OAGPXUIHelper buildTrackSegmentName:self.doc track:track segment:segment];
    return nil;
}

- (NSString *)getDirName
{
    NSString *dirName = [OAUtilities capitalizeFirstLetter:self.gpx.gpxFolderName];
    return dirName.length > 0 ? dirName : OALocalizedString(@"shared_string_gpx_tracks");
}

- (NSString *)getGpxFileSize
{
    NSString *absolutePath = self.gpx.path;
    NSDictionary *fileAttributes = [NSFileManager.defaultManager attributesOfItemAtPath:absolutePath error:nil];
    return [NSByteCountFormatter stringFromByteCount:fileAttributes.fileSize
                                          countStyle:NSByteCountFormatterCountStyleFile];
}

- (OASAuthor *)getAuthor
{
    return self.doc.metadata.author;
}

- (OASCopyright *)getCopyright
{
    return self.doc.metadata.copyright;
}

- (OASMetadata *)getMetadata;
{
    return self.doc.metadata;
}

- (OASRouteActivity *)getGpxActivity
{
    OASRouteActivity *activity = [[OASRouteActivityHelper shared] findRouteActivityId:self.doc.metadata.extensions[@"osmand:activity"]];
    return activity;
}

- (NSString *)getKeywords
{
    return self.doc.metadata.keywords;
}

- (NSArray<OALink *> *)getLinks
{
    if (self.doc.metadata.link && self.doc.metadata.link.href && self.doc.metadata.link.href.length > 0)
    {
        OALink *link = [OALink new];
        link.url = [NSURL URLWithString:self.doc.metadata.link.href];
        return @[link];
    }
    return @[];
}

- (NSString *)getCreatedOn
{
    NSTimeInterval time = [self.gpx.creationDate timeIntervalSince1970];
    if (time < 0)
    {
        NSFileManager *manager = NSFileManager.defaultManager;
        NSDictionary *attrs = [manager attributesOfItemAtPath:self.doc.path error:nil];
        time = attrs.fileModificationDate.timeIntervalSince1970;
    }
    if (time > 0)
    {
        return [NSDateFormatter localizedStringFromDate:[NSDate dateWithTimeIntervalSince1970:time]
                                              dateStyle:NSDateFormatterMediumStyle
                                              timeStyle:NSDateFormatterNoStyle];
    }

    return @"";
}

- (NSString *)generateDescription
{
    switch (_selectedTab)
    {
        case EOATrackMenuHudOverviewTab:
        {
            if (self.doc.metadata.desc && self.doc.metadata.desc.length > 0)
            {
                return self.doc.metadata.desc;
            }
            else
            {
                NSString *descExtension = [self.doc.metadata getExtensionsToRead][@"desc"];
                if (descExtension)
                    return descExtension;

                break;
            }
        }
        case EOATrackMenuHudSegmentsTab:
        {
            return [NSString stringWithFormat:OALocalizedString(@"ltr_or_rtl_combine_via_colon"),
                    OALocalizedString(@"gpx_selection_segment_title"),
                    @([self getGeneralSegment] ? _tableData.subjects.count - 1 : _tableData.subjects.count).stringValue];
        }
        case EOATrackMenuHudPointsTab:
        {
            return [NSString stringWithFormat:@"%@: %li", OALocalizedString(@"shared_string_groups"), _waypointGroups.allKeys.count];
        }
        default:
        {
            return @"";
        }
    }
    return @"";
}

- (NSString *)getMetadataImageLink
{
    if (self.doc.metadata.link && self.doc.metadata.link.href && self.doc.metadata.link.href.length > 0)
    {
		NSString *link = self.doc.metadata.link.href;
        NSString *lowerCaseLink = [link lowerCase];
        if ([lowerCaseLink containsString:@".jpg"] ||
            [lowerCaseLink containsString:@".jpeg"] ||
            [lowerCaseLink containsString:@".png"] ||
            [lowerCaseLink containsString:@".bmp"] ||
            [lowerCaseLink containsString:@".webp"])
        {
            return link;
        }
    }
    return nil;
}

- (BOOL)changeTrackVisible
{
    _reopeningState.temporarilyShown = NO;
    BOOL visible = [super changeTrackVisible];
    [_uiBuilder resetDataInTab:_selectedTab == EOATrackMenuHudOverviewTab ? EOATrackMenuHudActionsTab : EOATrackMenuHudOverviewTab];
    return visible;
}

- (BOOL)isTrackVisible
{
    return self.isShown;
}

- (BOOL)currentTrack
{
    return self.isCurrentTrack;
}

- (BOOL)isJoinSegments
{
    return self.gpx.dataItem ? self.gpx.joinSegments : [self.doc isJoinSegments];
}

- (CLLocationCoordinate2D)getCenterGpxLocation
{
    return _docCenter;
}

- (CLLocationCoordinate2D)getPinLocation
{
    return _reopeningState.pinLocation;
}

- (void)openAppearance
{
    _pushedNewScreen = YES;
    __weak __typeof(self) weakSelf = self;
    [self hide:YES duration:.2 onComplete:^{
        OATrackMenuViewControllerState *state = [weakSelf getCurrentState];
        state.openedFromTrackMenu = YES;
        [weakSelf.mapPanelViewController openTargetViewWithGPX:weakSelf.gpx
                                              trackHudMode:EOATrackAppearanceHudMode
                                                         state:state analysis:self.analysis];
    }];
}

- (void)openExport:(UIView *)sourceView
{
    CGRect touchPointArea = CGRectZero;
    if ([sourceView isKindOfClass:UIButton.class])
    {
        UIButton *topButtonShare = (UIButton *)sourceView;
        touchPointArea = [self.view convertRect:topButtonShare.bounds fromView:topButtonShare];
    }
    else if ([sourceView isKindOfClass:UITableViewCell.class])
    {
        UITableViewCell *actionsTabCell = (UITableViewCell *)sourceView;
        NSIndexPath *indexPath = [self.tableView indexPathForCell:actionsTabCell];
        touchPointArea = [self.view convertRect:[self.tableView rectForRowAtIndexPath:indexPath] fromView:self.tableView];
    }
    OASGpxDataItem *dataItem = self.gpx.dataItem;
    if (!dataItem && ![self isCurrentTrack])
    {
        OASKFile *file = [self.gpx getFile] ?: [[OASKFile alloc] initWithFilePath:self.gpx.path];
        dataItem = [[OAGPXDatabase sharedDb] getGPXItem:self.gpx.path] ?: [[OASGpxDataItem alloc] initWithFile:file];
    }
    if (dataItem || [self isCurrentTrack])
    {
        [_gpxUIHelper openExportForTrack:dataItem
                                  gpxDoc:self.doc
                          isCurrentTrack:[self isCurrentTrack]
                        inViewController:self
              hostViewControllerDelegate:nil
                          touchPointArea:touchPointArea];
    }
}

- (void)openNavigation
{
    if ([self.doc getNonEmptySegmentsCount] > 1)
    {
        OATrackSegmentsViewController *trackSegmentViewController = [[OATrackSegmentsViewController alloc] initWithFile:self.doc];
        trackSegmentViewController.delegate = self;
        [self presentViewController:trackSegmentViewController animated:YES completion:nil];
    }
    else
    {
        if (![[OARoutingHelper sharedInstance] isFollowingMode])
            [self.mapPanelViewController.mapActions stopNavigationWithoutConfirm];

        _pushedNewScreen = YES;
        [self.mapPanelViewController.mapActions enterRoutePlanningModeGivenGpx:self.gpx
                                                                          from:nil
                                                                      fromName:nil
                                                useIntermediatePointsByDefault:YES
                                                                    showDialog:YES];
        [self hide];
    }
}

- (void)saveNetworkRoute
{
    NSString *folderPath = [_app.gpxPath stringByAppendingPathComponent:@"Travel"];
    if (![[NSFileManager defaultManager] fileExistsAtPath:folderPath])
        [[NSFileManager defaultManager] createDirectoryAtPath:folderPath withIntermediateDirectories:NO attributes:nil error:nil];
    
    NSString *filename = self.doc.path.lastPathComponent;
    if (!filename || filename.length == 0)
        filename = [OAUtilities generateCurrentDateFilename];
        
    NSString *path = [self createUniqueFileName:filename path:folderPath];

    OASKFile *file = [[OASKFile alloc] initWithFilePath:path];
    [OASGpxUtilities.shared writeGpxFileFile:file gpxFile:self.doc];
    self.doc.path = path;
    
    OAGPXDatabase *gpxDb = [OAGPXDatabase sharedDb];
    OASGpxDataItem *gpx = [gpxDb getGPXItem:path];
    if (!gpx)
    {
        gpx = [gpxDb addGPXFileToDBIfNeeded:path];
        if (!gpx)
        {
            NSLog(@"[ERROR] saveNetworkRoute");
            return;
        }
        OASGpxTrackAnalysis *analysis = [gpx getAnalysis];
        
        if (analysis.locationStart)
        {
            OAPOI *nearestCityPOI = [OAGPXUIHelper searchNearestCity:analysis.locationStart.position];
            NSString *nearestCityString = nearestCityPOI ? nearestCityPOI.nameLocalized : @"";
            [[OASGpxDbHelper shared] updateDataItemParameterItem:gpx
                                                       parameter:OASGpxParameter.nearestCityName
                                                           value:nearestCityString];
        }
    }
    self.gpx = [[OASTrackItem alloc] initWithFile:gpx.file];
    self.gpx.dataItem = [[OAGPXDatabase sharedDb] getGPXItem:self.gpx.path];

    _routeKey = [OARouteKey fromGpxFile:self.doc];
    _isNewRoute = NO;
    [self.mapViewController hideTempGpxTrack];
    self.isShown = NO;
    [self changeTrackVisible];
    
    [_headerView updateHeader:self.isCurrentTrack
                   shownTrack:self.isShown
               isNetworkRoute:_isNewRoute
                    routeIcon:_reopeningState.trackIcon
                        title:[self getGpxName]
                  nearestCity:self.gpx.nearestCity];
    [self setupUIBuilder];
    [_uiBuilder setupTabBar:self.tabBarView
                parentWidth:self.scrollableView.frame.size.width];
    [self generateData];
    [self.tableView reloadData];
}

- (NSString *) createUniqueFileName:(NSString *)fileName path:(NSString *)path
{
    NSFileManager *fileMan = [NSFileManager defaultManager];
    if ([fileMan fileExistsAtPath:[path stringByAppendingPathComponent:fileName]])
    {
        NSString *ext = [fileName pathExtension];
        NSString *newName;
        for (int i = 1; i < 100000; i++) {
            newName = [[NSString stringWithFormat:@"%@_(%d)", [fileName stringByDeletingPathExtension], i] stringByAppendingPathExtension:ext];
            NSString *newPath = [path stringByAppendingPathComponent:newName];
            if (![fileMan fileExistsAtPath:newPath])
                break;
        }
        return [path stringByAppendingPathComponent:newName];
    }
    return [path stringByAppendingPathComponent:fileName];
}

- (void)openDescription
{
    _pushedNewScreen = YES;
    OAEditDescriptionViewController *editDescController = [[OAEditDescriptionViewController alloc] initWithDescription:[self generateDescription] isNew:NO isEditing:NO readOnly:NO];
    editDescController.delegate = self;
    [self.navigationController pushViewController:editDescController animated:YES];
}

- (void)openDescriptionEditor
{
    _pushedNewScreen = YES;
    OAEditDescriptionViewController *editDescController = [[OAEditDescriptionViewController alloc] initWithDescription:[self generateDescription] isNew:NO isEditing:YES readOnly:NO];
    editDescController.delegate = self;
    [self.navigationController pushViewController:editDescController animated:YES];
}

- (void)openDescriptionReadOnly:(NSString *)description
{
    _pushedNewScreen = YES;
    OAEditDescriptionViewController *routeDescController = [[OAEditDescriptionViewController alloc] initWithDescription:description
                                                                                                                  isNew:NO
                                                                                                              isEditing:NO
                                                                                                               readOnly:YES];
    [self.navigationController pushViewController:routeDescController animated:YES];
}

- (void)openNameTagsScreenWith:(NSArray<NSDictionary *> *)tagsArray 
{
    _pushedNewScreen = YES;
    POITagsDetailsViewController *tagsDetailsController = [[POITagsDetailsViewController alloc] initWithTags:tagsArray];
    tagsDetailsController.tagTitle = OALocalizedString(@"shared_string_name");
    UINavigationController *navigationController = [[UINavigationController alloc] initWithRootViewController:tagsDetailsController];
    [self.navigationController presentViewController:navigationController animated:YES completion:nil];
}

- (void)openSelectRouteActivityScreen
{
    _pushedNewScreen = YES;
    SelectRouteActivityViewController *routeActivityController = [[SelectRouteActivityViewController alloc] initWithGpxFile:self.doc];
    routeActivityController.delegate = self;
    [self.navigationController pushViewController:routeActivityController animated:YES];
}

- (void)openDuplicateTrack
{
    OASaveTrackViewController *saveTrackViewController = [[OASaveTrackViewController alloc]
            initWithFileName:self.gpx.gpxFileName.stringByDeletingPathExtension
                    filePath:self.gpx.gpxFilePath
                   showOnMap:YES
             simplifiedTrack:NO
                   duplicate:YES];

    saveTrackViewController.delegate = self;
    UINavigationController *navigationController = [[UINavigationController alloc] initWithRootViewController:saveTrackViewController];
    [self presentViewController:navigationController animated:YES completion:nil];
}

- (void)openMoveTrack
{
    OASelectTrackFolderViewController *selectFolderView = [[OASelectTrackFolderViewController alloc] initWithGPX:self.gpx];
    selectFolderView.delegate = self;
    UINavigationController *navigationController = [[UINavigationController alloc] initWithRootViewController:selectFolderView];
    [self presentViewController:navigationController animated:YES completion:nil];
}

- (void)openWptOnMap:(OAGpxWptItem *)gpxWptItem
{
    _forceHiding = YES;
    __weak __typeof(self) weakSelf = self;
    [self hide:YES duration:.2 onComplete:^{
        [weakSelf.mapPanelViewController openTargetViewWithWpt:gpxWptItem pushed:NO];
    }];
}

- (void)openURL:(NSString *)url sourceView:(UIView *)sourceView
{
    if ([url isValidEmail])
    {
        [[UIApplication sharedApplication] openURL:[NSURL URLWithString:[@"mailto:" stringByAppendingString:url]] options:@{} completionHandler:nil];
    }
    else if ([url containsString:OAWikiAlgorithms.wikipediaDomain])
    {
        __weak __typeof(self) weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{
            MBProgressHUD *progressHUD = [[MBProgressHUD alloc] initWithView:weakSelf.view];
            progressHUD.removeFromSuperViewOnHide = YES;
            progressHUD.labelText = OALocalizedString(@"wiki_article_search_text");
            [weakSelf.view addSubview:progressHUD];
            [weakSelf.view bringSubviewToFront:progressHUD];

            OAIAPHelper *helper = [OAIAPHelper sharedInstance];
            if ([helper.wiki isPurchased])
            {
                [OAWikiArticleHelper showWikiArticle:[weakSelf collectTrackPoints] url:url onStart:^{
                    [progressHUD show:YES];
                } sourceView:sourceView onComplete:^{
                    [progressHUD hide:YES];
                }];
            }
            else
            {
                [OAPluginPopupViewController askForPlugin:kInAppId_Addon_Wiki];
            }
        });
    }
    else
    {
        [self openSafariWith:url];
    }
}


- (void)openSafariWith:(NSString *)link
{
    if (link.length == 0)
    {
        NSLog(@"Error: Empty link provided.");
        return;
    }
    
    NSURL *url = [NSURL URLWithString:link];
    if (!url)
    {
        NSLog(@"Error: Invalid URL provided: %@", link);
        return;
    }
    
    NSString *scheme = [url.scheme lowercaseString];
    if (![scheme hasPrefix:@"http"])
    {
        NSString *appendedLink = [@"http://" stringByAppendingString:link];
        url = [NSURL URLWithString:appendedLink];
    }
    
    SFSafariViewController *safariViewController = [[SFSafariViewController alloc] initWithURL:url];
    [self presentViewController:safariViewController animated:YES completion:nil];
}

- (NSArray<CLLocation *> *)collectTrackPoints
{
    NSMutableArray<CLLocation *> *points = [NSMutableArray array];
    if (self.doc)
    {
        for (OASWptPt *wptPt in [self.doc getPointsList])
        {
            [points addObject:[[CLLocation alloc] initWithLatitude:[wptPt getLatitude] longitude:[wptPt getLongitude]]];
        }
    }
    
    return points;
}

- (void)openArticleById:(OATravelArticleIdentifier *)articleId lang:(NSString *)lang
{
    _pushedNewScreen = YES;
    OATravelArticleDialogViewController *vc = [[OATravelArticleDialogViewController alloc] initWithArticleId:articleId lang:lang];
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)showAlertDeleteTrack
{
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:nil message:self.isCurrentTrack ? OALocalizedString(@"track_clear_q") : OALocalizedString(@"gpx_remove") preferredStyle:UIAlertControllerStyleAlert];

    [alert addAction:[UIAlertAction actionWithTitle:OALocalizedString(@"shared_string_no") style:UIAlertActionStyleDefault handler:nil]];

    __weak __typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:OALocalizedString(@"shared_string_yes") style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        if (weakSelf.isCurrentTrack)
        {
            weakSelf.settings.mapSettingTrackRecording = NO;
            [weakSelf.savingHelper clearData];
            dispatch_async(dispatch_get_main_queue(), ^{
                [weakSelf.mapViewController hideRecGpxTrack];
            });
        }
        else
        {
            if (weakSelf.isShown)
                [weakSelf.settings hideGpx:@[weakSelf.gpx.gpxFilePath] update:YES];

            OASKFile *file = weakSelf.gpx.getFile ?: [[OASKFile alloc] initWithFilePath:weakSelf.gpx.path];
            if (weakSelf.gpx.dataItem)
            {
                [[OAGPXDatabase sharedDb] removeGpxItem:weakSelf.gpx.dataItem withLocalRemove:YES];
            }
            else
            {
                [[OASGpxDbHelper shared] removeFile:file];
                [[NSFileManager defaultManager] removeItemAtPath:weakSelf.gpx.path error:nil];
            }
            [SharedLibSmartFolderHelper.shared onGpxFileDeletedGpxFile:file];
        }

        [weakSelf hide];
    }]];

    [self presentViewController:alert animated:YES completion:nil];
}

- (void)showAlertRenameTrack {
    NSString *gpxFileName = self.gpx.gpxFileName.lastPathComponent;
    NSString *gpxFileNameWithoutExtension = [gpxFileName stringByDeletingPathExtension];
    
    if (gpxFileNameWithoutExtension.length > 0) {
        __weak __typeof(self) weakSelf = self;
        NSString *message = [NSString stringWithFormat:@"%@ %@", OALocalizedString(@"gpx_enter_new_name"), gpxFileNameWithoutExtension];
       
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:OALocalizedString(@"rename_track")
                                                                       message:message
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addTextFieldWithConfigurationHandler:^(UITextField * _Nonnull textField) {
            textField.text = gpxFileNameWithoutExtension;
        }];
        [alert addAction:[UIAlertAction actionWithTitle:OALocalizedString(@"shared_string_cancel")
                                                  style:UIAlertActionStyleCancel
                                                handler:nil]];
        [alert addAction:[UIAlertAction actionWithTitle:OALocalizedString(@"shared_string_ok")
                                                  style:UIAlertActionStyleDefault
                                                handler:^(UIAlertAction *_Nonnull action) {
            UITextField *textField = alert.textFields.firstObject;
            NSString *newName = [textField.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];

            if (newName.length > 0)
            {
                NSString *fileExtension = @".gpx";
                NSString *newNameToChange = newName;
                if ([newName hasSuffix:fileExtension])
                {
                    newNameToChange = [newName substringToIndex:newName.length - fileExtension.length];
                }
                __weak __typeof(self) weakSelf = self;
                [weakSelf.gpxUIHelper renameTrack:weakSelf.gpx.dataItem
                                              doc:weakSelf.doc
                                          newName:newNameToChange
                                           hostVC:weakSelf updatedTrackItemСallback:^(OASTrackItem *updatedTrackItem) {
                    weakSelf.gpx = updatedTrackItem;
                }];
            }
            else
            {
                [weakSelf.gpxUIHelper renameTrack:nil
                                              doc:nil
                                          newName:nil
                                           hostVC:weakSelf
                         updatedTrackItemСallback:nil];
            }
        }]];
        [self presentViewController:alert animated:YES completion:nil];
    }
}

- (void) openUploadGpxToOSM
{
    _pushedNewScreen = YES;
    OAOsmUploadGPXViewConroller *vc = [[OAOsmUploadGPXViewConroller alloc] initWithGPXItems:@[self.gpx]];
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)stopLocationServices
{
    if (_locationUpdateObserver)
    {
        [_locationUpdateObserver detach];
        _locationUpdateObserver = nil;
    }
    if (_headingUpdateObserver)
    {
        [_headingUpdateObserver detach];
        _headingUpdateObserver = nil;
    }
}

- (BOOL)openedFromMap
{
    return _reopeningState ? _reopeningState.openedFromMap : NO;
}

- (void)reloadSections:(NSIndexSet *)sections
{
    [self.tableView reloadSections:sections
                  withRowAnimation:UITableViewRowAnimationNone];
}

- (UIMenu *)createWaypointsGroupMenuForGroupName:(NSString *)groupName
{
    __weak __typeof(self) weakSelf = self;
    NSString *displayName = groupName;
    BOOL isVisible = [self isWaypointsGroupVisible:displayName];
    
    UIAction *toggleVisibility = [UIAction actionWithTitle:OALocalizedString(isVisible ? @"shared_string_hide_from_map" : @"shared_string_show_on_map") image:[UIImage imageNamed:isVisible ? @"ic_custom_hide_outlined" : ACImageNameIcCustomMapPinOutlined] identifier:nil handler:^(__kindof UIAction * _Nonnull action) {
        BOOL currentVisible = [weakSelf isWaypointsGroupVisible:displayName];
        [weakSelf setWaypointsGroupVisible:displayName show:!currentVisible];
    }];
    
    UIAction *renameAction = [UIAction actionWithTitle:OALocalizedString(@"shared_string_rename") image:[UIImage imageNamed:ACImageNameIcCustomEdit] identifier:nil handler:^(__kindof UIAction * _Nonnull action) {
        [weakSelf showRenameWaypointsGroupOptionsForName:displayName];
    }];
    
    UIAction *changeAppearanceAction = [UIAction actionWithTitle:OALocalizedString(@"change_appearance") image:[UIImage imageNamed:ACImageNameIcCustomAppearanceOutlined] identifier:nil handler:^(__kindof UIAction * _Nonnull action) {
        [weakSelf showAppearanceForWaypointsGroup:displayName];
    }];
    
    UIAction *copyAsNewFolderAction = [UIAction actionWithTitle:OALocalizedString(@"copy_as_new_folder") image:[UIImage imageNamed:ACImageNameIcCustomFolderAddOutlined] identifier:nil handler:^(__kindof UIAction * _Nonnull action) {
        [weakSelf copyWaypointsGroupAsNewFolderWithName:displayName];
    }];
    
    UIAction *addToExistingFolderAction = [UIAction actionWithTitle:OALocalizedString(@"add_to_a_folder") image:[UIImage imageNamed:ACImageNameIcCustomFolderOpen] identifier:nil handler:^(__kindof UIAction * _Nonnull action) {
        [weakSelf presentAddToExistingFolderForGroupName:displayName];
    }];
    
    UIMenu *copyToFavoritesMenu = [UIMenu menuWithTitle:OALocalizedString(@"add_to_favorites") image:[UIImage imageNamed:ACImageNameIcCustomCopy] identifier:nil options:0 children:@[copyAsNewFolderAction, addToExistingFolderAction]];
    
    UIAction *deleteAction = [UIAction actionWithTitle:OALocalizedString(@"shared_string_delete") image:[UIImage imageNamed:ACImageNameIcCustomTrashOutlined] identifier:nil handler:^(__kindof UIAction * _Nonnull action) {
        [weakSelf openConfirmDeleteWaypointsScreen:displayName];
    }];
    deleteAction.attributes = UIMenuElementAttributesDestructive;
    
    BOOL containsRoutePoints = [self isRteGroup:displayName] && [self.doc hasRtePt];
    NSMutableArray<UIMenuElement *> *menuElements = [NSMutableArray arrayWithObjects:toggleVisibility, renameAction, nil];
    if (!containsRoutePoints)
        [menuElements addObject:changeAppearanceAction];
    [menuElements addObjectsFromArray:@[copyToFavoritesMenu, deleteAction]];

    return [UIMenu menuWithTitle:@"" image:nil identifier:nil options:0 children:menuElements];
}

- (void)showRenameWaypointsGroupOptionsForName:(NSString *)groupName
{
    _editingWaypointsGroupName = groupName;
    [self presentWaypointsGroupOptionsWithScreenType:EOAEditWaypointsGroupRenameScreen groupName:groupName];
}

- (void)showAppearanceForWaypointsGroup:(NSString *)groupName
{
    NSMutableArray<OASWptPt *> *points = [NSMutableArray array];
    for (OAGpxWptItem *waypoint in _waypointGroups[groupName])
        [points addObject:waypoint.point];

    NSArray<OASGpxUtilitiesPointsGroup *> *groups = [WaypointsGroupAppearance groupsForPoints:points inGpxFile:self.doc];
    FavoritesChangeAppearanceViewController *controller = [[FavoritesChangeAppearanceViewController alloc] initWithWaypoints:points groups:groups];
    __weak __typeof(self) weakSelf = self;
    controller.onApply = ^(UIColor *color, NSString *iconName, NSString *backgroundIconName) {
        WaypointsGroupAppearance *appearance = [[WaypointsGroupAppearance alloc] initWithColor:color iconName:iconName backgroundIconName:backgroundIconName];
        [weakSelf changeWaypointsGroup:groupName appearance:appearance];
    };
    UINavigationController *navigationController = [[UINavigationController alloc] initWithRootViewController:controller];
    navigationController.modalInPresentation = YES;
    [self presentViewController:navigationController animated:YES completion:nil];
}

- (void)copyWaypointsGroupAsNewFolderWithName:(NSString *)groupName
{
    _editingWaypointsGroupName = groupName;
    [self presentWaypointsGroupOptionsWithScreenType:EOAEditWaypointsGroupCopyToFavoritesScreen groupName:groupName];
}

- (void)presentWaypointsGroupOptionsWithScreenType:(EOAEditWaypointsGroupScreen)screenType groupName:(NSString *)groupName
{
    OAEditWaypointsGroupOptionsViewController *editWaypointsGroupOptions = [[OAEditWaypointsGroupOptionsViewController alloc] initWithScreenType:screenType groupName:groupName];
    editWaypointsGroupOptions.delegate = self;
    UINavigationController *navigationController = [[UINavigationController alloc] initWithRootViewController:editWaypointsGroupOptions];
    [self presentViewController:navigationController animated:YES completion:nil];
}

- (void)presentAddToExistingFolderForGroupName:(NSString *)groupName
{
    _editingWaypointsGroupName = groupName;
    NSMutableArray<NSString *> *groupNames = [NSMutableArray array];
    for (OAFavoriteGroup *group in [OAFavoritesHelper favoriteGroups])
    {
        [groupNames addObject:group.name];
    }
    
    _editGroupController = [[OAEditGroupViewController alloc] initWithGroupName:nil groups:[groupNames copy]];
    _editGroupController.delegate = self;
    UINavigationController *navigationController = [[UINavigationController alloc] initWithRootViewController:_editGroupController];
    [self presentViewController:navigationController animated:YES completion:nil];
}

#pragma mark - ChartHelperDelegate

- (void)centerMapOnBBox:(OASKQuadRect *)rect
{
    [self.mapPanelViewController displayAreaOnMap:CLLocationCoordinate2DMake(rect.top, rect.left)
                                      bottomRight:CLLocationCoordinate2DMake(rect.bottom, rect.right)
                                      bottomInset:([self isLandscape] ? 0. : [self getViewHeight])
                                        leftInset:([self isLandscape] ? [self getLandscapeViewWidth] : 0.)];
}

- (void)adjustViewPort:(BOOL)landscape
{
    [super adjustViewPort:landscape];
}

- (void)showCurrentHighlitedLocation:(TrackChartPoints *)trackChartPoints
{
    [self.mapViewController.mapLayers.gpxMapLayer showCurrentHighlitedLocation:trackChartPoints];
}

- (void)showCurrentStatisticsLocation:(TrackChartPoints *)trackChartPoints
{
    [self.mapViewController.mapLayers.gpxMapLayer showCurrentStatisticsLocation:trackChartPoints];
}

#pragma mark - Cell action methods

- (void)updateData:(OAGPXBaseTableData *)tableData
{
    [_uiBuilder updateData:tableData];
}

- (void)updateProperty:(id)value tableData:(OAGPXBaseTableData *)tableData
{
    [_uiBuilder updateProperty:value tableData:tableData];
}

#pragma mark - OASelectTrackFolderDelegate

- (void)onFolderSelected:(NSString *)selectedFolderName
{
    __weak __typeof(self) weakSelf = self;
    [_gpxUIHelper copyGPXToNewFolder:selectedFolderName renameToNewName:nil deleteOriginalFile:YES openTrack:NO trackItem:self.gpx gpxFile:self.doc updatedTrackItemСallback:^(OASTrackItem *updatedTrackItem) {
        weakSelf.gpx = updatedTrackItem;
    }];
    
    [_uiBuilder resetDataInTab:EOATrackMenuHudOverviewTab];
    if (_selectedTab == EOATrackMenuHudActionsTab)
    {
        OAGPXTableSectionData *sectionData = [_tableData getSubject:@"section_change"];
        if (sectionData)
        {
            OAGPXTableCellData *cellData = [sectionData getSubject:@"change_move"];
            if (cellData)
            {
                [_uiBuilder updateData:cellData];

                [UIView setAnimationsEnabled:NO];
                [self.tableView reloadRowsAtIndexPaths:@[[NSIndexPath indexPathForRow:[sectionData.subjects indexOfObject:cellData]
                                                                            inSection:[_tableData.subjects indexOfObject:sectionData]]]
                                      withRowAnimation:UITableViewRowAnimationNone];
                [UIView setAnimationsEnabled:YES];
            }
        }
    }
}

- (void)onFolderAdded:(NSString *)addedFolderName
{
    NSString *newFolderPath = [OsmAndApp.instance.gpxPath stringByAppendingPathComponent:addedFolderName];
    if (![[NSFileManager defaultManager] fileExistsAtPath:newFolderPath])
        [[NSFileManager defaultManager] createDirectoryAtPath:newFolderPath
                                  withIntermediateDirectories:NO
                                                   attributes:nil
                                                        error:nil];

    [self onFolderSelected:addedFolderName];
}

#pragma mark - OASaveTrackViewControllerDelegate

- (void)onSaveAsNewTrack:(NSString *)fileName
               showOnMap:(BOOL)showOnMap
         simplifiedTrack:(BOOL)simplifiedTrack
               openTrack:(BOOL)openTrack
{
    [_gpxUIHelper copyGPXToNewFolder:fileName.stringByDeletingLastPathComponent
                     renameToNewName:[fileName.lastPathComponent stringByAppendingPathExtension:@"gpx"]
                  deleteOriginalFile:NO
                           openTrack:YES
                           trackItem:self.gpx
                          completion:nil];
}

#pragma mark - OASegmentSelectionDelegate

- (void)onSegmentSelected:(NSInteger)position gpx:(OASGpxDataItem *)gpx
{
    [OAAppSettings.sharedManager.gpxRouteSegment set:position];
    [self.mapPanelViewController.mapActions setGPXRouteParamsWithDocument:self.doc path:self.doc.path];
    [OARoutingHelper.sharedInstance recalculateRouteDueToSettingsChange];
    [[OATargetPointsHelper sharedInstance] updateRouteAndRefresh:YES];

    OAGPXRouteParamsBuilder *paramsBuilder = OARoutingHelper.sharedInstance.getCurrentGPXRoute;
    if (paramsBuilder)
    {
        [paramsBuilder setSelectedSegment:position];
        NSArray<CLLocation *> *ps = [paramsBuilder getPoints];
        if (ps.count > 0)
        {
            OATargetPointsHelper *tg = [OATargetPointsHelper sharedInstance];
            [tg clearStartPoint:NO];
            CLLocation *loc = ps.lastObject;
            [tg navigateToPoint:loc updateRoute:YES intermediate:-1];
        }
    }

    [self.mapPanelViewController.mapActions stopNavigationWithoutConfirm];

    _pushedNewScreen = YES;
    [self.mapPanelViewController.mapActions enterRoutePlanningModeGivenGpx:self.doc
                                                                      path:self.gpx.gpxFilePath
                                                                      from:nil
                                                                  fromName:nil
                                            useIntermediatePointsByDefault:YES
                                                                showDialog:YES];
    [self hide];
}

#pragma mark - UITabBarDelegate

- (void)tabBar:(UITabBar *)tabBar didSelectItem:(UITabBarItem *)item
{
    if (_selectedTab != item.tag)
    {
        _isTabSelecting = YES;
        if (_selectedTab == EOATrackMenuHudSegmentsTab)
            [self.mapViewController.mapLayers.gpxMapLayer hideCurrentStatisticsLocation];

        if (_selectedTab == EOATrackMenuHudOverviewTab || _selectedTab == EOATrackMenuHudPointsTab)
            [self stopLocationServices];

        _selectedTab = (EOATrackMenuHudTab) item.tag;
        [_uiBuilder updateSelectedTab:_selectedTab];

        [self setupTableView];
        [self generateData];
        [self setupHeaderView];
        [_uiBuilder runAdditionalActions];

        BOOL animated = self.currentState != EOADraggableMenuStateFullScreen;
        if (_selectedTab == EOATrackMenuHudActionsTab)
        {
            [self goFullScreen:animated];
        }
        else if ([self isFirstStateChanged])
        {
            if (self.currentState == EOADraggableMenuStateInitial)
                [self goExpanded:animated];
            else
                [self updateView:animated];
        }
        else
        {
            [self updateView:animated];
        }

        [UIView transitionWithView:self.tableView
                          duration:0.35f
                           options:UIViewAnimationOptionTransitionCrossDissolve
                        animations:^(void) {
                            [self.tableView reloadData];
                            [self.tableView setContentOffset:CGPointZero];
                        }
                        completion: ^(BOOL finished) {
                            self.isTabSelecting = NO;
                            if (self.selectedTab == EOATrackMenuHudOverviewTab || (self.selectedTab == EOATrackMenuHudPointsTab && self.waypointGroups.count > 0))
                                [self startLocationServices];
                        }];
    }
}

#pragma mark - UITableViewDataSource

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView
{
    return _tableData.subjects.count;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section
{
    OAGPXTableSectionData *sectionData = _tableData.subjects[section];
    if (_selectedTab == EOATrackMenuHudPointsTab)
    {
        OAGPXTableCellData *groupCellData = sectionData.subjects.firstObject;
        BOOL isGroup = [groupCellData.key hasPrefix:@"cell_waypoints_group_"];
        return (isGroup && groupCellData.toggle) || !isGroup ? sectionData.subjects.count : 1;
    }

    return sectionData.subjects.count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section
{
    return _tableData.subjects[section].header;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath
{
    OAGPXTableCellData *cellData = [self getCellData:indexPath];
    NSInteger tag = indexPath.section << 10 | indexPath.row;
    BOOL isWebsite = [cellData.key isEqualToString:kWebsiteCellName] || [cellData.key hasPrefix:@"link_"] || [cellData.key isEqualToString:@"relation_id"] || [OAWikiAlgorithms isUrl:cellData.desc] || [cellData.desc isValidEmail];
    UITableViewCell *outCell = nil;
    if ([cellData.type isEqualToString:[OASimpleTableViewCell getCellIdentifier]])
    {
        OASimpleTableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:[OASimpleTableViewCell getCellIdentifier]];
        if (cell == nil)
        {
            NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OASimpleTableViewCell getCellIdentifier] owner:self options:nil];
            cell = (OAValueTableViewCell *) nib[0];
            [cell leftIconVisibility:NO];
            [cell descriptionVisibility:NO];
        }
        if (cell)
        {
            cell.textLabel.font = [cellData.values.allKeys containsObject:@"font_value"]
                    ? cellData.values[@"font_value"] : [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
            cell.selectionStyle = cellData.toggle ? UITableViewCellSelectionStyleDefault : UITableViewCellSelectionStyleNone;
            cell.titleLabel.text = cellData.title;
            cell.titleLabel.textColor = cellData.tintColor ?: [UIColor colorNamed:ACColorNameTextColorPrimary];
        }
        outCell = cell;
    }
    else if ([cellData.type isEqualToString:[OAValueTableViewCell getCellIdentifier]])
    {
        OAValueTableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:[OAValueTableViewCell getCellIdentifier]];
        if (cell == nil)
        {
            NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OAValueTableViewCell getCellIdentifier] owner:self options:nil];
            cell = (OAValueTableViewCell *) nib[0];
            [cell leftIconVisibility:NO];
            [cell descriptionVisibility:NO];
        }
        if (cell)
        {
            cell.separatorInset =
                    UIEdgeInsetsMake(0., _selectedTab == EOATrackMenuHudSegmentsTab ? self.tableView.frame.size.width : 20., 0., 0.);

            UIColor *tintColor = cellData.tintColor ?: [UIColor colorNamed:ACColorNameTextColorPrimary];

            cell.textLabel.font = [cellData.values.allKeys containsObject:@"font_value"]
                    ? cellData.values[@"font_value"] : [UIFont preferredFontForTextStyle:UIFontTextStyleBody];

            cell.selectionStyle = cellData.toggle || isWebsite ? UITableViewCellSelectionStyleDefault : UITableViewCellSelectionStyleNone;
            cell.titleLabel.text = cellData.title;
            cell.titleLabel.textColor = tintColor;
            cell.valueLabel.text = cellData.desc;
            
            if (isWebsite)
                cell.valueLabel.textColor = [UIColor colorNamed:ACColorNameTextColorActive];
            else
                cell.valueLabel.textColor = [UIColor colorNamed:ACColorNameTextColorSecondary];

            if (cellData.rightIconName)
            {
                cell.accessoryView = [[UIImageView alloc] initWithImage:[UIImage templateImageNamed:cellData.rightIconName]];
                cell.accessoryView.tintColor = tintColor;
                cell.accessoryType = UITableViewCellAccessoryNone;
            }
            else
            {
                cell.accessoryView = nil;
                cell.accessoryType = [cellData.key hasPrefix:@"description"] || [cellData.key isEqualToString:@"name"] || [cellData.key isEqualToString:@"gpxActivity"] ? UITableViewCellAccessoryDisclosureIndicator : UITableViewCellAccessoryNone;
            }
        }
        outCell = cell;
    }
    else if ([cellData.type isEqualToString:[OATextMultilineTableViewCell getCellIdentifier]])
    {
        OATextMultilineTableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:[OATextMultilineTableViewCell getCellIdentifier]];
        if (cell == nil)
        {
            NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OATextMultilineTableViewCell getCellIdentifier] owner:self options:nil];
            cell = (OATextMultilineTableViewCell *) nib[0];
            cell.separatorInset = UIEdgeInsetsMake(0., 20., 0., 0.);
            [cell leftIconVisibility:NO];
            [cell clearButtonVisibility:NO];
            cell.textView.textContainer.maximumNumberOfLines = 10;
            cell.textView.textContainer.lineBreakMode = NSLineBreakByTruncatingTail;
        }
        if (cell)
        {
            cell.textView.attributedText = cellData.values[@"attr_string_value"];
            cell.textView.linkTextAttributes = @{NSForegroundColorAttributeName: [UIColor colorNamed:ACColorNameTextColorActive]};
            [cell.textView sizeToFit];
        }
        return cell;
    }
    else if ([cellData.type isEqualToString:[OATextLineViewCell getCellIdentifier]])
    {
        OATextLineViewCell *cell = [tableView dequeueReusableCellWithIdentifier:[OATextLineViewCell getCellIdentifier]];
        if (cell == nil)
        {
            NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OATextLineViewCell getCellIdentifier] owner:self options:nil];
            cell = (OATextLineViewCell *) nib[0];
            cell.separatorInset = UIEdgeInsetsZero;
        }
        if (cell)
        {
            cell.textView.text = cellData.title;
            cell.textView.textColor = [UIColor colorNamed:ACColorNameTextColorActive];
        }
        outCell = cell;
    }
    else if ([cellData.type isEqualToString:[OATitleIconRoundCell getCellIdentifier]])
    {
        OATitleIconRoundCell *cell =
                [tableView dequeueReusableCellWithIdentifier:[OATitleIconRoundCell getCellIdentifier]];
        if (cell == nil)
        {
            NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OATitleIconRoundCell getCellIdentifier]
                                                         owner:self options:nil];
            cell = (OATitleIconRoundCell *) nib[0];
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            cell.backgroundColor = UIColor.clearColor;
        }
        if (cell)
        {
            cell.titleView.font = [cellData.values.allKeys containsObject:@"font_value"]
                    ? cellData.values[@"font_value"] : [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
            cell.titleView.text = cellData.title;
            cell.textColorNormal = cellData.tintColor ?: [UIColor colorNamed:ACColorNameTextColorPrimary];

            cell.iconColorNormal = cellData.tintColor ?: [UIColor colorNamed:ACColorNameIconColorActive];
            cell.iconView.image = [UIImage templateImageNamed:cellData.rightIconName];

            BOOL isLast = indexPath.row == [self tableView:tableView numberOfRowsInSection:indexPath.section] - 1;
            [cell roundCorners:(indexPath.row == 0) bottomCorners:isLast hasLeftMargin:YES];
            cell.separatorView.hidden = isLast;
            
            cell.userInteractionEnabled = !cellData.isDisabled;
            cell.textColorNormal = [UIColor colorNamed: cellData.isDisabled ? ACColorNameTextColorSecondary : ACColorNameTextColorPrimary];
            cell.iconColorNormal = [UIColor colorNamed: cellData.isDisabled ? ACColorNameIconColorDisabled : ACColorNameIconColorActive];
        }
        outCell = cell;
    }
    else if ([cellData.type isEqualToString:[OATitleDescriptionIconRoundCell getCellIdentifier]])
    {
        OATitleDescriptionIconRoundCell *cell =
                [tableView dequeueReusableCellWithIdentifier:[OATitleDescriptionIconRoundCell getCellIdentifier]];
        if (cell == nil)
        {
            NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OATitleDescriptionIconRoundCell getCellIdentifier]
                                                         owner:self options:nil];
            cell = (OATitleDescriptionIconRoundCell *) nib[0];
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            cell.backgroundColor = UIColor.clearColor;
            cell.textColorNormal = [UIColor colorNamed:ACColorNameTextColorPrimary];
            cell.iconColorNormal = [UIColor colorNamed:ACColorNameIconColorActive];
        }
        if (cell)
        {
            cell.titleView.text = cellData.title;
            cell.descrView.text = cellData.desc;

            cell.iconView.image = [UIImage templateImageNamed:cellData.rightIconName];

            BOOL isLast = indexPath.row == [self tableView:tableView numberOfRowsInSection:indexPath.section] - 1;
            [cell roundCorners:(indexPath.row == 0) bottomCorners:isLast hasLeftMargin:YES];
            cell.separatorView.hidden = isLast;
            
            cell.userInteractionEnabled = !cellData.isDisabled;
            cell.textColorNormal = [UIColor colorNamed: cellData.isDisabled ? ACColorNameTextColorSecondary : ACColorNameTextColorPrimary];
            cell.iconColorNormal = [UIColor colorNamed: cellData.isDisabled ? ACColorNameIconColorDisabled : ACColorNameIconColorActive];
        }
        outCell = cell;
    }
    else if ([cellData.type isEqualToString:[OATitleSwitchRoundCell getCellIdentifier]])
    {
        OATitleSwitchRoundCell *cell = [tableView dequeueReusableCellWithIdentifier:[OATitleSwitchRoundCell getCellIdentifier]];
        if (cell == nil)
        {
            NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OATitleSwitchRoundCell getCellIdentifier] owner:self options:nil];
            cell = (OATitleSwitchRoundCell *) nib[0];
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            cell.backgroundColor = UIColor.clearColor;
            cell.textColorNormal = [UIColor colorNamed:ACColorNameTextColorActive];
        }
        if (cell)
        {
            cell.titleView.text = cellData.title;

            BOOL isLast = indexPath.row == [self tableView:tableView numberOfRowsInSection:indexPath.section] - 1;
            [cell roundCorners:(indexPath.row == 0) bottomCorners:isLast hasLeftMargin:YES];
            cell.separatorView.hidden = isLast;

            cell.switchView.on = [_uiBuilder isOn:cellData];

            cell.switchView.tag = tag;
            [cell.switchView removeTarget:self action:NULL forControlEvents:UIControlEventValueChanged];
            [cell.switchView addTarget:self action:@selector(onSwitchPressed:) forControlEvents:UIControlEventValueChanged];
        }
        outCell = cell;
    }
    else if ([cellData.type isEqualToString:[OAPointWithRegionTableViewCell getCellIdentifier]])
    {
        OAPointWithRegionTableViewCell *cell =
                [self.tableView dequeueReusableCellWithIdentifier:[OAPointWithRegionTableViewCell getCellIdentifier]];
        if (cell == nil)
        {
            NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OAPointWithRegionTableViewCell getCellIdentifier]
                                                         owner:self
                                                       options:nil];
            cell = (OAPointWithRegionTableViewCell *) nib[0];
            cell.separatorInset = UIEdgeInsetsMake(0., 66., 0., 0.);
        }
        if (cell)
        {
            [cell.titleView setText:cellData.title];
            [cell.iconView setImage:cellData.leftIcon];
            [cell setRegion:cellData.desc];
            [cell setDirection:cellData.values[@"string_value_distance"]];
            cell.showWaypointImageView.image = [UIImage imageNamed:ACImageNameIcCustomLocationMarkerOutlined];
            cell.showWaypointImageView.tintColor = [UIColor colorNamed:ACColorNameIconColorDefault];
            cell.showWaypointButton.accessibilityLabel = [NSString stringWithFormat:OALocalizedString(@"show_something_on_map"), cellData.title];
            [cell.showWaypointButton removeTarget:nil action:nil forControlEvents:UIControlEventTouchUpInside];
            cell.showWaypointButton.tag = indexPath.section << 10 | indexPath.row;
            [cell.showWaypointButton addTarget:self action:@selector(showWaypoint:) forControlEvents:UIControlEventTouchUpInside];
            [cell setShowWaypointButtonVisiblity:YES];

            cell.directionIconView.transform =
                    CGAffineTransformMakeRotation([cellData.values[@"float_value_direction"] floatValue]);
            if (![cell.directionIconView.tintColor isEqual:UIColorFromRGB(color_active_light)])
            {
                cell.directionIconView.image = [UIImage imageNamed:ACImageNameIcSmallDirection];
                cell.directionIconView.tintColor = UIColorFromRGB(color_active_light);
            }
            cell.accessibilityIdentifier = [UITestAccessibilityIdentifier gpxTrackMenuWaypoint:cellData.title];
        }
        outCell = cell;
    }
    else if ([cellData.type isEqualToString:[OASelectionCollapsableCell getCellIdentifier]])
    {
        OASelectionCollapsableCell *cell =
        [self.tableView dequeueReusableCellWithIdentifier:[OASelectionCollapsableCell getCellIdentifier]];
        if (cell == nil)
        {
            NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OASelectionCollapsableCell getCellIdentifier]
                                                         owner:self
                                                       options:nil];
            cell = (OASelectionCollapsableCell *) nib[0];
            cell.separatorInset = UIEdgeInsetsMake(0., 20., 0., 0.);
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            [cell makeSelectable:NO];
        }
        if (cell)
        {
            BOOL isWaypointsGroup = [cellData.key hasPrefix:@"cell_waypoints_group_"];
            [cell showOptionsButton:![self isRteGroup:cellData.title]];
            [cell showMenuButton:isWaypointsGroup];
            [cell.titleView setText:cellData.title];

            [cell.leftIconView setImage:cellData.leftIcon];
            cell.leftIconView.tintColor = [cellData.tintColor toARGBNumber] == 0 ? [OADefaultFavorite getDefaultColor] : cellData.tintColor;

            [cell.optionsButton setImage:[UIImage templateImageNamed:ACImageNameIcCustomOverflowMenu]
                                forState:UIControlStateNormal];
            cell.optionsButton.imageView.tintColor = [UIColor colorNamed:ACColorNameIconColorActive];

            cell.arrowIconView.tintColor = [UIColor colorNamed:ACColorNameIconColorActive];
            cell.arrowIconView.image = [UIImage templateImageNamed:cellData.rightIconName];
            if (!cellData.toggle && [cell isDirectionRTL])
                cell.arrowIconView.image = cell.arrowIconView.image.imageFlippedForRightToLeftLayoutDirection;

            cell.openCloseGroupButton.tag = tag;
            [cell.openCloseGroupButton removeTarget:nil action:nil forControlEvents:UIControlEventAllEvents];
            [cell.openCloseGroupButton addTarget:self
                                          action:@selector(openCloseGroupButtonAction:)
                                forControlEvents:UIControlEventTouchUpInside];

            cell.optionsButton.tag = tag;
            [cell.optionsButton removeTarget:nil action:nil forControlEvents:UIControlEventAllEvents];
            [cell.optionsButton addTarget:self
                                   action:@selector(cellExtraButtonPressed:)
                         forControlEvents:UIControlEventTouchUpInside];
            
            cell.optionsGroupButton.tag = tag;
            [cell.optionsGroupButton removeTarget:nil action:nil forControlEvents:UIControlEventAllEvents];
            [cell.optionsGroupButton addTarget:self
                                        action:@selector(cellExtraButtonPressed:)
                              forControlEvents:UIControlEventTouchUpInside];
            
            if (isWaypointsGroup)
            {
                __weak __typeof(self) weakSelf = self;
                cell.menuButton.contextMenuInteractionEnabled = YES;
                cell.menuButton.showsMenuAsPrimaryAction = YES;
                cell.menuButton.menu = [self createWaypointsGroupMenuForGroupName:cellData.title];
                cell.menuButton.onMenuWillBeginInteraction = ^{
                    __strong __typeof(weakSelf) strongSelf = weakSelf;
                    if (!strongSelf)
                        return;
                    strongSelf->_isContextMenuVisible = YES;
                };
                cell.menuButton.onMenuDidEndInteraction = ^{
                    __strong __typeof(weakSelf) strongSelf = weakSelf;
                    if (!strongSelf)
                        return;

                    if (strongSelf->_shouldUpdateTable)
                    {
                        strongSelf->_shouldUpdateTable = NO;
                        [strongSelf updateDistanceAndDirection:YES];
                    }
                    
                    strongSelf->_isContextMenuVisible = NO;
                };
            }
        }
        outCell = cell;
    }
    else if ([cellData.type isEqualToString:[OASegmentTableViewCell getCellIdentifier]])
    {
        OASegmentTableViewCell *cell =
                [tableView dequeueReusableCellWithIdentifier:[OASegmentTableViewCell getCellIdentifier]];
        if (cell == nil)
        {
            NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OASegmentTableViewCell getCellIdentifier]
                                                         owner:self
                                                       options:nil];
            cell = (OASegmentTableViewCell *) nib[0];
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            cell.separatorInset = UIEdgeInsetsMake(0, CGFLOAT_MAX, 0, 0);
            UIFont *font = [UIFont scaledSystemFontOfSize:14.];
            [cell.segmentControl setTitleTextAttributes:@{ NSFontAttributeName : font } forState:UIControlStateNormal];
            [cell.segmentControl setTitleTextAttributes:@{ NSFontAttributeName : font } forState:UIControlStateSelected];
        }
        if (cell)
        {
            NSInteger segmentsCount = 0;
            for (NSString *key in cellData.values.allKeys)
            {
                if ([key hasPrefix:@"tab_"])
                    segmentsCount++;
            }

            [cell.segmentControl setTitle:cellData.values[@"tab_0_string_value"] forSegmentAtIndex:0];
            if (segmentsCount == 3)
            {
                if (cell.segmentControl.numberOfSegments < 2)
                    [cell.segmentControl insertSegmentWithTitle:cellData.values[@"tab_1_string_value"] atIndex:1 animated:NO];
                else
                    [cell.segmentControl setTitle:cellData.values[@"tab_1_string_value"] forSegmentAtIndex:1];
                if (cell.segmentControl.numberOfSegments < 3)
                    [cell.segmentControl insertSegmentWithTitle:cellData.values[@"tab_2_string_value"] atIndex:2 animated:NO];
                else
                    [cell.segmentControl setTitle:cellData.values[@"tab_2_string_value"] forSegmentAtIndex:2];
            }
            else if (segmentsCount == 2)
            {
                NSString *value = cellData.values[[cellData.values.allKeys containsObject:@"tab_2_string_value"] ? @"tab_2_string_value" : @"tab_1_string_value"];
                if (cell.segmentControl.numberOfSegments < 2)
                    [cell.segmentControl insertSegmentWithTitle:value atIndex:1 animated:NO];
                else
                    [cell.segmentControl setTitle:value forSegmentAtIndex:1];
                if (cell.segmentControl.numberOfSegments == 3)
                    [cell.segmentControl removeSegmentAtIndex:2 animated:NO];
            }
            else
            {
                if (cell.segmentControl.numberOfSegments > 2)
                    [cell.segmentControl removeSegmentAtIndex:2 animated:NO];
                if (cell.segmentControl.numberOfSegments > 1)
                    [cell.segmentControl removeSegmentAtIndex:1 animated:NO];
            }

            cell.segmentControl.tag = tag;
            [cell.segmentControl removeTarget:nil action:NULL forControlEvents:UIControlEventValueChanged];
            [cell.segmentControl addTarget:self action:@selector(segmentChanged:) forControlEvents:UIControlEventValueChanged];
            NSInteger selectedIndex = [cellData.values[@"selected_index_int_value"] integerValue];
            cell.segmentControl.selectedSegmentIndex = selectedIndex != NSNotFound ? selectedIndex : 0;
        }
        return cell;
    }
    else if ([cellData.type isEqualToString:ElevationChartCell.reuseIdentifier])
    {
        OAGPXTableSectionData *sectionData = _tableData.subjects[indexPath.section];
        return sectionData.values[@"cell_value"];
    }
    else if ([cellData.type isEqualToString:[OARadiusCellEx getCellIdentifier]])
    {
        OARadiusCellEx *cell = [tableView dequeueReusableCellWithIdentifier:[OARadiusCellEx getCellIdentifier]];
        if (cell == nil)
        {
            NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OARadiusCellEx getCellIdentifier] owner:self options:nil];
            cell = (OARadiusCellEx *) nib[0];
            cell.buttonRight.imageView.layer.cornerRadius = 12;
            cell.buttonRight.imageView.backgroundColor = [[UIColor colorNamed:ACColorNameIconColorActive] colorWithAlphaComponent:0.1];
            cell.buttonRight.tintColor = [UIColor colorNamed:ACColorNameIconColorActive];
            [cell.buttonRight setTitleColor:[UIColor colorNamed:ACColorNameTextColorActive] forState:UIControlStateNormal];
            [cell.buttonLeft setTitleColor:[UIColor colorNamed:ACColorNameTextColorActive] forState:UIControlStateNormal];
        }
        if (cell)
        {
            [cell.buttonLeft setTitle:cellData.values[@"left_title_string_value"] forState:UIControlStateNormal];

            cell.buttonLeft.titleLabel.font = [UIFont scaledSystemFontOfSize:17 weight:UIFontWeightMedium];
            cell.buttonLeft.tag = tag;
            [cell.buttonLeft removeTarget:nil action:nil forControlEvents:UIControlEventAllEvents];
            [cell.buttonLeft addTarget:self
                                action:@selector(cellButtonPressed:)
                      forControlEvents:UIControlEventTouchUpInside];

            [cell showButtonRight:cellData.toggle];
            if (cellData.toggle)
            {
                UIImage *rightIcon = [UIImage imageNamed:cellData.values[@"right_icon_string_value"]];
                rightIcon = [OAUtilities resizeImage:rightIcon newSize:CGSizeMake(30., 30.)];
                [cell.buttonRight setImage:[OAUtilities getTintableImage:rightIcon] forState:UIControlStateNormal];
                cell.buttonRight.contentHorizontalAlignment = UIControlContentHorizontalAlignmentRight;
                cell.buttonRight.imageView.backgroundColor = UIColor.clearColor;
                cell.buttonRight.imageView.tintColor = [UIColor colorNamed:ACColorNameIconColorActive];

                CGFloat buttonWidth = ((![self isLandscape] ? tableView.frame.size.width
                        : tableView.frame.size.width - [OAUtilities getLeftMargin]) - 40) / 2;
                CGFloat imageWidth = cell.buttonRight.imageView.image.size.width;

                cell.buttonRight.titleEdgeInsets = UIEdgeInsetsMake(0., 0., 0., imageWidth + 6);
                cell.buttonRight.imageEdgeInsets = UIEdgeInsetsMake(0., buttonWidth - imageWidth, 0., 0.);

                [cell.buttonRight setTitle:cellData.values[@"right_title_string_value"] forState:UIControlStateNormal];
                cell.buttonRight.titleLabel.font = [UIFont scaledSystemFontOfSize:17 weight:UIFontWeightMedium];
                cell.buttonRight.tag = tag;
                [cell.buttonRight removeTarget:nil action:nil forControlEvents:UIControlEventAllEvents];
                [cell.buttonRight addTarget:self
                                     action:@selector(cellButtonPressed:)
                           forControlEvents:UIControlEventTouchUpInside];
            }
        }
        outCell = cell;
    }
    else if ([cellData.type isEqualToString:[OAQuadItemsWithTitleDescIconCell getCellIdentifier]])
    {
        OAQuadItemsWithTitleDescIconCell *cell = [tableView dequeueReusableCellWithIdentifier:[OAQuadItemsWithTitleDescIconCell getCellIdentifier]];
        if (cell == nil)
        {
            NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OAQuadItemsWithTitleDescIconCell getCellIdentifier] owner:self options:nil];
            cell = (OAQuadItemsWithTitleDescIconCell *) nib[0];
            cell.separatorInset = UIEdgeInsetsZero;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;

            UIColor *tintColor = [UIColor colorNamed:ACColorNameIconColorSecondary];
            cell.topLeftIcon.tintColor = tintColor;
            cell.topRightIcon.tintColor = tintColor;
            cell.bottomLeftIcon.tintColor = tintColor;
            cell.bottomRightIcon.tintColor = tintColor;
        }
        if (cell)
        {
            NSDictionary *titles = cellData.values[@"titles"];
            NSDictionary *icons = cellData.values[@"icons"];
            NSDictionary *descriptions = cellData.values[@"descriptions"];

            cell.topLeftTitle.text = titles[@"top_left_title_string_value"];
            cell.topRightTitle.text = titles[@"top_right_title_string_value"];
            cell.bottomLeftTitle.text = titles[@"bottom_left_title_string_value"];
            cell.bottomRightTitle.text = titles[@"bottom_right_title_string_value"];

            cell.topLeftIcon.image = [UIImage templateImageNamed:icons[@"top_left_icon_name_string_value"]];
            cell.topRightIcon.image = [UIImage templateImageNamed:icons[@"top_right_icon_name_string_value"]];
            cell.bottomLeftIcon.image = [UIImage templateImageNamed:icons[@"bottom_left_icon_name_string_value"]];
            cell.bottomRightIcon.image = [UIImage templateImageNamed:icons[@"bottom_right_icon_name_string_value"]];

            cell.topLeftDescription.text = descriptions[@"top_left_description_string_value"];
            cell.topRightDescription.text = descriptions[@"top_right_description_string_value"];
            cell.bottomLeftDescription.text = descriptions[@"bottom_left_description_string_value"];
            cell.bottomRightDescription.text = descriptions[@"bottom_right_description_string_value"];

            [cell showBottomButtons:cellData.toggle];
        }
        outCell = cell;
    }
    else if ([cellData.type isEqualToString:[OAImageDescTableViewCell getCellIdentifier]])
    {
        OAImageDescTableViewCell* cell = [tableView dequeueReusableCellWithIdentifier:[OAImageDescTableViewCell getCellIdentifier]];
        if (cell == nil)
        {
            NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OAImageDescTableViewCell getCellIdentifier] owner:self options:nil];
            cell = (OAImageDescTableViewCell *)[nib objectAtIndex:0];
        }
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        cell.separatorInset = UIEdgeInsetsMake(0., DBL_MAX, 0., 0.);
        cell.iconView.contentMode = UIViewContentModeScaleAspectFill;
        cell.descView.hidden = YES;
        cell.imageBottomToLabelConstraint.priority = 1;
        cell.imageBottomConstraint.priority = 1000;
        cell.imageBottomConstraint.constant = 0;

        if (!_isImageDownloadFinished)
        {
            cell.activityIndicatorView.hidden = NO;
            [cell.activityIndicatorView startAnimating];
            cell.iconView.image = nil;
            cell.iconViewHeight.constant = 40;
        }
        else
        {
            cell.activityIndicatorView.hidden = YES;
            [cell.activityIndicatorView stopAnimating];
            if (_isImageDownloadSucceed)
            {
                cell.iconView.image = _cachedImage;
                cell.imageTopConstraint.constant = 16;
                cell.iconViewHeight.constant = kGpxDescriptionImageHeight;
            }
            else
            {
                cell.iconView.image = nil;
                cell.imageTopConstraint.constant = 1;
                cell.iconViewHeight.constant = 1;
            }
        }
        outCell =  cell;
    }
    else if ([cellData.type isEqualToString:[OAArticleTravelCell getCellIdentifier]])
    {
        OAArticleTravelCell *cell = [tableView dequeueReusableCellWithIdentifier:[OAArticleTravelCell getCellIdentifier]];
        if (cell == nil)
        {
            NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OAArticleTravelCell getCellIdentifier] owner:self options:nil];
            cell = (OAArticleTravelCell *) [nib objectAtIndex:0];
            [cell imageVisibility:YES];
            [cell bookmarkIconVisibility:NO];
            cell.imagePreview.contentMode = UIViewContentModeScaleAspectFill;
            cell.imagePreview.layer.cornerRadius = 11;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
        }
        if (cell)
        {
            cell.article = cellData.values[@"article"];
            cell.articleLang = cellData.values[@"lang"];
            cell.arcticleTitle.text = cellData.title;
            cell.arcticleDescription.text = cellData.desc;
            cell.regionLabel.text = cellData.values[@"isPartOf"];

            NSString *iconName = cellData.rightIconName;
            OADownloadMode *downloadMode = _app.data.travelGuidesImagesDownloadMode;
            if (iconName.length > 0 && downloadMode)
            {
                //fetch image from db. if not found -  start async downloading.
                [_imagesCacheHelper fetchSingleImageByURL:iconName customKey:nil downloadMode:downloadMode onlyNow:NO onComplete:^(NSString *imageData) {
                    dispatch_async(dispatch_get_main_queue(), ^{
                        if (imageData && imageData.length > 0)
                        {
                            UIImage *image = [OAImageToStringConverter base64StringToImage:imageData];
                            if (image)
                            {
                                cell.imagePreview.image = image;
                                [cell noImageIconVisibility:NO];
                            }
                        }
                        else
                        {
                            [cell noImageIconVisibility:YES];
                        }
                    });
                }];
            }
            else
            {
                [cell noImageIconVisibility:YES];
            }
            outCell = cell;
        }
    }

    if ([outCell needsUpdateConstraints])
        [outCell updateConstraints];

    return outCell;
}

#pragma mark - UITableViewDelegate

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath
{
    OAGPXTableCellData *cellData = [self getCellData:indexPath];
    if ([cellData.type isEqualToString:[OATitleIconRoundCell getCellIdentifier]])
        return [OATitleIconRoundCell getHeight:cellData.title cellWidth:tableView.bounds.size.width];
    else if ([cellData.type isEqualToString:[OATitleDescriptionIconRoundCell getCellIdentifier]])
        return [OATitleDescriptionIconRoundCell getHeight:cellData.title descr:cellData.desc cellWidth:tableView.bounds.size.width];
    else if ([cellData.type isEqualToString:[OATitleSwitchRoundCell getCellIdentifier]])
        return [OATitleSwitchRoundCell getHeight:cellData.title cellWidth:tableView.bounds.size.width];

    return UITableViewAutomaticDimension;
}

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section
{
    OAGPXTableSectionData *sectionData = _tableData.subjects[section];
    CGFloat sectionHeaderHeight = sectionData.headerHeight > 0 ? sectionData.headerHeight : 0.01;
    return section == 0 ? sectionHeaderHeight + _headerView.frame.size.height : sectionHeaderHeight;
}

- (CGFloat)tableView:(UITableView *)tableView heightForFooterInSection:(NSInteger)section
{
    return _tableData.subjects && _tableData.subjects.count > 0 && section == _tableData.subjects.count - 1
            ? self.toolBarView.frame.size.height + 60. : 0.01;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath
{
    OAGPXTableCellData *cellData = [self getCellData:indexPath];
    [_uiBuilder onButtonPressed:cellData sourceView:[tableView cellForRowAtIndexPath:indexPath]];
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
}

- (UIContextMenuConfiguration *)tableView:(UITableView *)tableView contextMenuConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath point:(CGPoint)point
{
    OAGPXTableCellData *cellData = [self getCellData:indexPath];
    if (_selectedTab == EOATrackMenuHudOverviewTab && [cellData.type isEqualToString:[OAValueTableViewCell getCellIdentifier]])
    {
        NSMutableArray<UIMenuElement *> *menuElements = [NSMutableArray array];
        __weak __typeof(self) weakSelf = self;
        UIAction *copyAction = [UIAction actionWithTitle:OALocalizedString(@"shared_string_copy")
                                                   image:[UIImage systemImageNamed:@"copy"]
                                              identifier:nil
                                                 handler:^(__kindof UIAction * _Nonnull action) {
            OAGPXTableCellData *cellData = [weakSelf getCellData:indexPath];
            NSString *textToCopy = [cellData.values.allKeys containsObject:@"url"] ? cellData.values[@"url"] : cellData.desc;
            [[UIPasteboard generalPasteboard] setString:textToCopy];
        }];
        copyAction.accessibilityLabel = OALocalizedString(@"shared_string_copy");
        
        [menuElements addObject:copyAction];
        UIMenu *contextMenu = [UIMenu menuWithChildren:menuElements];
        return [UIContextMenuConfiguration configurationWithIdentifier:nil
                                                       previewProvider:nil
                                                        actionProvider:^UIMenu * _Nullable(NSArray<UIMenuElement *> * _Nonnull suggestedActions) {
            return contextMenu;
        }];
    }
    return nil;
}

#pragma mark - Selectors

- (void)onSwitchPressed:(id)sender
{
    UISwitch *switchView = (UISwitch *) sender;
    NSIndexPath *indexPath = [NSIndexPath indexPathForRow:switchView.tag & 0x3FF inSection:switchView.tag >> 10];
    OAGPXTableCellData *cellData = [self getCellData:indexPath];
    [_uiBuilder onSwitch:switchView.isOn tableData:cellData];
}

- (void)openCloseGroupButtonAction:(id)sender
{
    UIButton *button = (UIButton *)sender;
    NSIndexPath *indexPath = [NSIndexPath indexPathForRow:button.tag & 0x3FF inSection:button.tag >> 10];
    OAGPXTableCellData *cellData = [self getCellData:indexPath];
    [cellData setData:@{
            kCellToggle: @(!cellData.toggle)
    }];
    [cellData setData:@{
            kCellRightIconName: cellData.toggle ? ACImageNameIcCustomArrowUp : ACImageNameIcCustomArrowRight
    }];

    [self.tableView beginUpdates];
    [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:indexPath.section]
                  withRowAnimation:UITableViewRowAnimationNone];
    [self.tableView endUpdates];
}

- (void)cellExtraButtonPressed:(id)sender
{
    UIButton *button = (UIButton *) sender;
    NSIndexPath *indexPath = [NSIndexPath indexPathForRow:button.tag & 0x3FF inSection:button.tag >> 10];
    OAGPXTableCellData *cellData = [self getCellData:indexPath];
    [_uiBuilder onButtonPressed:cellData sourceView:[self.tableView cellForRowAtIndexPath:indexPath]];
}

- (void)cellButtonPressed:(id)sender
{
    UIButton *button = (UIButton *) sender;
    NSIndexPath *indexPath = [NSIndexPath indexPathForRow:button.tag & 0x3FF inSection:button.tag >> 10];
    OAGPXTableCellData *cellData = [self getCellData:indexPath];

    if ([cellData.key hasPrefix:@"segment_buttons_"])
    {
        for (UIGestureRecognizer *recognizer in self.tableView.gestureRecognizers)
        {
            if ([recognizer isKindOfClass:UIPanGestureRecognizer.class])
            {
                BOOL isLeftButton = [recognizer locationInView:self.view].x < self.tableView.frame.size.width / 2;
                BOOL isRTL = [button isDirectionRTL];
                cellData.values[@"is_left_button_selected"] = @(((isLeftButton && !isRTL) || (!isLeftButton && isRTL)));
                [_uiBuilder onButtonPressed:cellData sourceView:button];
                [cellData.values removeObjectForKey:@"is_left_button_selected"];
                break;
            }
        }
    }
    else if (![cellData.key hasPrefix:@"cell_waypoints_group_"])
    {
        [_uiBuilder onButtonPressed:cellData sourceView:button];
    }
}

- (BOOL)showWaypoint:(id)sender
{
    UIButton *btn = (UIButton *)sender;
    NSIndexPath *indexPath = [NSIndexPath indexPathForRow:btn.tag & 0x3FF inSection:btn.tag >> 10];
    OAGPXTableCellData *cellData = [self getCellData:indexPath];
    OAGpxWptItem *gpxWptItem = cellData.values[@"waypoint"];
    double lat = gpxWptItem.point.lat;
    double lon = gpxWptItem.point.lon;
    CGSize viewSize = self.view.bounds.size;
    BOOL isLandscaped = [OAUtilities isLandscapeIpadAware];
    CGFloat bottomInset = 0;
    CGFloat leftInset = 0;
    
    if (isLandscaped)
        leftInset = (viewSize.width - self.scrollableView.frame.size.width) / 2 + self.scrollableView.frame.size.width - kCorrectionMinLeftSpace;
    else
        bottomInset = (viewSize.height - self.scrollableView.frame.size.height) / 2 + self.scrollableView.frame.size.height - self.groupsButtonContainerView.frame.size.height;
    
    [self.mapPanelViewController goToTargetPoint:lat longitude:lon];
    
    Point31 targetPoint = [OANativeUtilities convertFromPointI:OsmAnd::Utilities::convertLatLonTo31(OsmAnd::LatLon(lat, lon))];
    [self.mapViewController correctPosition:targetPoint
                           originalCenter31:targetPoint
                                  leftInset:leftInset
                                bottomInset:bottomInset
                                 centerBBox:NO
                                   animated:NO];
    
    return NO;
}

- (void)segmentChanged:(id)sender
{
    UISegmentedControl *segment = (UISegmentedControl *) sender;
    NSIndexPath *indexPath = [NSIndexPath indexPathForRow:segment.tag & 0x3FF inSection:segment.tag >> 10];
    OAGPXTableCellData *cellData = [self getCellData:indexPath];
    cellData.values[@"selected_index_int_value"] = @(segment.selectedSegmentIndex);

    [_uiBuilder updateData:cellData];

    NSInteger rowToUpdateIndex = [cellData.values[@"row_to_update_int_value"] integerValue];
    if (rowToUpdateIndex != NSNotFound)
    {
        [self.tableView reloadRowsAtIndexPaths:@[
                        [NSIndexPath indexPathForRow:rowToUpdateIndex
                                           inSection:indexPath.section]]
                              withRowAnimation:UITableViewRowAnimationNone];
    }
}

#pragma mark - UIScrollViewDelegate

- (void)scrollViewDidScroll:(UIScrollView *)scrollView
{
    if (_selectedTab == EOATrackMenuHudSegmentsTab || _selectedTab == EOATrackMenuHudPointsTab)
    {
        if (!_isHeaderBlurred && scrollView.contentOffset.y > 0)
        {
            [_headerView addBlurEffect:[ThemeManager shared].isLightTheme cornerRadius:0. padding:0.];
            _isHeaderBlurred = YES;
        }
        else if (_isHeaderBlurred && scrollView.contentOffset.y <= 0)
        {
            [_headerView removeBlurEffect];
            _headerView.backgroundColor = [UIColor colorNamed:ACColorNameGroupBg];
            _isHeaderBlurred = NO;
        }
        if (_selectedTab == EOATrackMenuHudPointsTab && _waypointSortedGroupNames.count > 0)
        {
            CGPoint p = scrollView.contentOffset;
            p.y += _headerView.frame.size.height;
            NSIndexPath *ip = [self.tableView indexPathForRowAtPoint:p];
            if (ip && ip.section > 0)
            {
                p.y += [self tableView:self.tableView heightForHeaderInSection:ip.section];
                ip = [self.tableView indexPathForRowAtPoint:p];
            }
            if (ip)
            {
                [_headerView setSelectedIndexGroupsCollection:ip.section];
                if (ip.section < _waypointSortedGroupNames.count)
                {
                    [_headerView.groupsCollectionView scrollToItemAtIndexPath:[NSIndexPath indexPathForRow:ip.section inSection:0]
                                                             atScrollPosition:UICollectionViewScrollPositionCenteredHorizontally
                                                                     animated:YES];
                }
            }
        }
    }

    if ([self shouldScrollInAllModes])
        return;

    if (scrollView.contentOffset.y <= 0 || self.contentContainer.frame.origin.y != self.view.safeAreaInsets.top)
        [scrollView setContentOffset:CGPointZero animated:NO];

    BOOL shouldShow = self.tableView.contentOffset.y > 0;
    self.topHeaderContainerView.layer.shadowOpacity = shouldShow ? 0.15 : 0.0;
}

#pragma mark - OAFoldersCellDelegate

- (void)onItemSelected:(NSInteger)index
{
    if (_selectedTab == EOATrackMenuHudPointsTab)
    {
        CGRect rectForSection = [self.tableView rectForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:index]];
        [self.tableView setContentOffset:CGPointMake(0, rectForSection.origin.y - _headerView.frame.size.height)
                                animated:NO];
        [self fitSelectedPointsGroupOnMap:index];
        [_headerView.groupsCollectionView reloadData];
        [self.mapPanelViewController.hudViewController updateMapRulerDataWithDelay];
    }
}

#pragma mark - OAEditDescriptionViewControllerDelegate

- (void) descriptionChanged:(NSString *)descr
{
    self.doc.metadata.desc = descr;
        
    if (!descr || descr.length == 0)
    {
        NSString *descExtension = [self.doc.metadata getExtensionsToWrite][@"desc"];
        if (descExtension)
            [self.doc.metadata removeExtensionsWriterKey:@"desc"];
    }
    
    OASKFile *file = [[OASKFile alloc] initWithFilePath:self.doc.path];
    [OASGpxUtilities.shared writeGpxFileFile:file gpxFile:self.doc];
    
    if (_headerView)
    {
        [_headerView setDescription];
        [_headerView updateFrame:_headerView.frame.size.width];
    }
    OAGPXTableSectionData *sectionData = [_tableData getSubject:@"section_description"];
    if (sectionData)
    {
        [_uiBuilder updateData:sectionData];
        [self fetchDescriptionImageIfNeeded];

        [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:[_tableData.subjects indexOfObject:sectionData]]
                      withRowAnimation:UITableViewRowAnimationNone];
    }
}

#pragma mark - OAEditDescriptionViewControllerDelegate

- (void)didApplyRouteActivitySelection
{
    [_headerView updateGpxActivityContainerView];
    OAGPXTableSectionData *sectionData = [_tableData getSubject:@"section_info"];
    if (sectionData)
    {
        NSUInteger idx = [_tableData.subjects indexOfObject:sectionData];
        if (idx != NSNotFound)
        {
            [_uiBuilder updateData:sectionData];
            [self.tableView performBatchUpdates:^{
                [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:idx] withRowAnimation:UITableViewRowAnimationNone];
            } completion:nil];
        }
    }
}

#pragma mark - SFSafariViewControllerDelegate

- (void)safariViewControllerDidFinish:(SFSafariViewController *)controller
{
    [controller dismissViewControllerAnimated:YES completion:nil];
}

#pragma mark - OAEditWaypointsGroupOptionsDelegate

- (void)updateWaypointsGroup:(NSString *)groupName
{
    [self changeWaypointsGroup:_editingWaypointsGroupName newGroupName:groupName];
    _editingWaypointsGroupName = nil;
}

- (void)copyToFavorites:(NSString *)groupName
{
    NSArray<OAGpxWptItem *> *waypoints = [self getWaypointsData][_editingWaypointsGroupName];
    NSMutableArray<OAFavoriteItem *> *favoriteItems = [NSMutableArray array];
    for (OAGpxWptItem *waypoint in waypoints)
    {
        OAFavoriteItem *favoriteItem = [OAFavoriteItem fromWpt:waypoint.point category:groupName];
        [favoriteItems addObject:favoriteItem];
    }
    
    NSInteger duplicateCount = [OAFavoritesHelper copyToFavorites:favoriteItems];
    if (duplicateCount > 0)
    {
        NSString *message = [NSString stringWithFormat:OALocalizedString(@"msg_favorites_skipped_as_existing"), (int)duplicateCount];
        [OAUtilities showToast:message details:nil duration:4 inView:self.view];
    }
    _editingWaypointsGroupName = nil;
}

#pragma mark - OAEditGroupViewControllerDelegate

- (void)groupChanged
{
    [self copyToFavorites:_editGroupController.groupName];
    _editGroupController = nil;
}

@end
