//
//  OAMapHudViewController.mm
//  OsmAnd
//
//  Created by Alexey Pelykh on 8/21/13.
//  Copyright (c) 2013 OsmAnd. All rights reserved.
//

#import "OAMapHudViewController.h"
#import "OAAppSettings.h"
#import "OADownloadsManager.h"
#import "OAMapRulerView.h"
#import "OAMapInfoController.h"
#import "OAMapPanelViewController.h"
#import "OAMapViewTrackingUtilities.h"
#import "OAColors.h"
#import "OALocationServices.h"
#import "OAMapViewState.h"
#import "OADownloadMapWidget.h"
#import <JASidePanelController.h>
#import <UIViewController+JASidePanel.h>
#import "OsmAndApp.h"
#import "OAObservable.h"
#import "OAAppData.h"
#import "OAAutoObserverProxy.h"
#import "OAMapViewController.h"
#import "OARootViewController.h"
#import "OAOverlayUnderlayView.h"
#import "OAToolbarViewController.h"
#import "OAFloatingButtonsHudViewController.h"
#import "OADownloadProgressView.h"
#import "OARoutingProgressView.h"
#import "OAMapWidgetRegistry.h"
#import "OAWeatherPlugin.h"
#import "OAWeatherToolbar.h"
#import "Localization.h"
#import "OAProfileGeneralSettingsParametersViewController.h"
#import "OAReverseGeocoder.h"
#import "OAMapRendererViewProtocol.h"
#import "OAApplicationMode.h"
#import "OsmAnd_Maps-Swift.h"
#import "GeneratedAssetSymbols.h"
#import "OAMapStyleSettings.h"
#import "OAWeatherHelper.h"
#import "StartupLogging.h"

#define _(name) OAMapModeHudViewController__##name
#define commonInit _(commonInit)

static const float kButtonWidth = 48.0;
static const float kButtonOffset = 16.0;
static const float kWidgetsOffset = 3.0;
static const float kDistanceMeters = 100.0;
static const float kGridCellWidthPt = 8.0;
static const CGFloat kProgressViewTopMargin = 12.0;
static const NSTimeInterval kWidgetsUpdateFrameInterval = 1.0 / 30.0;


@interface OAMapHudViewController () <OAMapInfoControllerProtocol, UIGestureRecognizerDelegate>

@property (nonatomic) OADownloadProgressView *downloadView;
@property (nonatomic) OARoutingProgressView *routingProgressView;

@end

@implementation OAMapHudViewController
{
    OsmAndAppInstance _app;
    OAAppSettings *_settings;

    OAAutoObserverProxy* _mapModeObserver;
    OAAutoObserverProxy* _mapAzimuthObserver;
    OAAutoObserverProxy* _mapZoomObserver;
    OAAutoObserverProxy* _mapLocationObserver;
    OAAutoObserverProxy* _appearanceObserver;

    OAMapPanelViewController *_mapPanelViewController;
    OAMapViewController* _mapViewController;

    UIPanGestureRecognizer* _grMove;
    UILongPressGestureRecognizer *_compassLongPressRecognizer;
    UITapGestureRecognizer *_compassSingleTapRecognizer;
    UITapGestureRecognizer *_compassDoubleTapRecognizer;
    
    OAAutoObserverProxy* _dayNightModeObserver;
    OAAutoObserverProxy* _locationServicesStatusObserver;

    BOOL _driveModeActive;
    BOOL _hudButtonsVisible;
    BOOL _safeAreaLayoutUpdateScheduled;
    BOOL _isTransitioningWidgetLayout;
    
    OAAutoObserverProxy* _downloadTaskProgressObserver;
    OAAutoObserverProxy* _downloadTaskCompletedObserver;
    OAAutoObserverProxy* _locationServicesUpdateFirstTimeObserver;
    OAAutoObserverProxy* _lastMapSourceChangeObserver;
    OAAutoObserverProxy* _applicaionModeObserver;
    OAAutoObserverProxy *_weatherSettingsChangeObserver;
    OAAutoObserverProxy *_weatherSourceChangeObserver;

    OAOverlayUnderlayView* _overlayUnderlayView;
    
    NSLayoutConstraint *_bottomRulerConstraint;
    NSLayoutConstraint *_leftRulerConstraint;
    
    CLLocation *_previousLocation;
    dispatch_queue_t _locationAddressQueue;
    uint64_t _locationAddressRequestId;
    
    NSTimeInterval _lastWidgetsUpdateTime;
    
    BOOL _cachedLocationAvailableState;

    CGFloat _baseBottomBarLeadingConstant;
    CGFloat _baseBottomBarTrailingConstant;
    
    CGFloat _lastRulerLeftAbs;
    CGFloat _lastExtraTop;
    CGFloat _lastExtraBottom;
    
    BOOL _isCacheValidForRuler;
    BOOL _isCacheValidForTop;
    BOOL _isCacheValidForBottom;
    BOOL _lastIgnoreAllPanels;
    BOOL _lastIgnoreBottomSidePanels;
    
    MapHudLayout *_lastRulerLayoutRef;
    MapHudLayout *_lastTopLayoutRef;
    MapHudLayout *_lastBottomLayoutRef;
}

- (instancetype) initWithNibName:(NSString *)nibNameOrNil bundle:(NSBundle *)nibBundleOrNil
{
    self = [super initWithNibName:nibNameOrNil bundle:nibBundleOrNil];
    if (self)
    {
        [self commonInit];
    }
    return self;
}

- (void) commonInit
{
    _mapHudType = EOAMapHudBrowse;
    _hudButtonsVisible = YES;
    _locationAddressQueue = dispatch_queue_create("net.osmand.maps.location-address", DISPATCH_QUEUE_SERIAL);
    
    _app = [OsmAndApp instance];
    _settings = [OAAppSettings sharedManager];

    _mapPanelViewController = [OARootViewController instance].mapPanel;
    _mapViewController = _mapPanelViewController.mapViewController;

    _mapModeObserver = [[OAAutoObserverProxy alloc] initWith:self
                                                 withHandler:@selector(onMapModeChanged)
                                                  andObserve:_app.mapModeObservable];
    _mapLocationObserver = [[OAAutoObserverProxy alloc] initWith:self
                                                     withHandler:@selector(onMapChanged:withKey:)
                                                      andObserve:_mapViewController.mapObservable];
    _appearanceObserver = [[OAAutoObserverProxy alloc] initWith:self
                                                     withHandler:@selector(onMapAppearanceChanged:withKey:)
                                                      andObserve:_app.appearanceChangeObservable];
    _mapAzimuthObserver = [[OAAutoObserverProxy alloc] initWith:self
                                                    withHandler:@selector(onMapAzimuthChanged:withKey:andValue:)
                                                     andObserve:_mapViewController.azimuthObservable];
    _mapZoomObserver = [[OAAutoObserverProxy alloc] initWith:self
                                                 withHandler:@selector(onMapZoomChanged:withKey:andValue:)
                                                  andObserve:_mapViewController.zoomObservable];
    _dayNightModeObserver = [[OAAutoObserverProxy alloc] initWith:self
                                                      withHandler:@selector(onDayNightModeChanged)
                                                       andObserve:_app.dayNightModeObservable];
    
    _downloadTaskProgressObserver = [[OAAutoObserverProxy alloc] initWith:self
                                                              withHandler:@selector(onDownloadTaskProgressChanged:withKey:andValue:)
                                                               andObserve:_app.downloadsManager.progressCompletedObservable];
    _downloadTaskCompletedObserver = [[OAAutoObserverProxy alloc] initWith:self
                                                               withHandler:@selector(onDownloadTaskFinished:withKey:andValue:)
                                                                andObserve:_app.downloadsManager.completedObservable];
    _locationServicesUpdateFirstTimeObserver = [[OAAutoObserverProxy alloc] initWith:self
                                                                withHandler:@selector(onLocationServicesFirstTimeUpdate)
                                                                 andObserve:_app.locationServices.updateFirstTimeObserver];
    _lastMapSourceChangeObserver = [[OAAutoObserverProxy alloc] initWith:self
                                                             withHandler:@selector(onLastMapSourceChanged)
                                                              andObserve:_app.data.lastMapSourceChangeObservable];

    _applicaionModeObserver = [[OAAutoObserverProxy alloc] initWith:self
                                                        withHandler:@selector(onApplicationModeChanged:)
                                                         andObserve:[OsmAndApp instance].applicationModeChangedObservable];

    _weatherSettingsChangeObserver = [[OAAutoObserverProxy alloc] initWith:self
                                                        withHandler:@selector(onWeatherSettingsChange:withKey:andValue:)
                                                         andObserve:[OsmAndApp instance].data.weatherSettingsChangeObservable];
    
    _weatherSourceChangeObserver = [[OAAutoObserverProxy alloc] initWith:self
                                                        withHandler:@selector(onWeatherSourceChanged:withKey:andValue:)
                                                         andObserve:[OsmAndApp instance].data.weatherSourceChangeObservable];
    
    _locationServicesStatusObserver = [[OAAutoObserverProxy alloc] initWith:self
                                                                        withHandler:@selector(onLocationServicesStatusChanged)
                                                                         andObserve:_app.locationServices.statusObservable];

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onProfileSettingSet:) name:kNotificationSetProfileSetting object:nil];
    if ([OAUtilities isPhoneDuo])
    {
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(requestWidgetScreenLayoutUpdate) name:OAScreenOrientationHelper.screenOrientationChangedKey object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(requestWidgetScreenLayoutUpdate) name:OAScreenOrientationHelper.unfoldedScreenChangedKey object:nil];
    }
    
    _cachedLocationAvailableState = NO;
}

- (void) viewDidLoad
{
    [super viewDidLoad];
    LogStartup(@"viewDidLoad");

    _baseBottomBarLeadingConstant = self.bottomBarLeadingConstraint.constant;
    _baseBottomBarTrailingConstant = self.bottomBarTrailingConstraint.constant;
    [self updateBottomBarConstraints];

    _mapInfoController = [[OAMapInfoController alloc] initWithHudViewController:self];

    _driveModeButton.hidden = NO;
    _driveModeButton.userInteractionEnabled = YES;
    [self updateRouteButton:NO followingMode:NO];

    self.statusBarViewHeightConstraint.constant = self.view.safeAreaInsets.top;
    self.bottomBarViewHeightConstraint.constant = [OAUtilities getBottomMargin];
    
    _topWidgetsView.accessibilityIdentifier = @"widgets_panel_top";
    _leftWidgetsView.accessibilityIdentifier = @"widgets_panel_left";
    _bottomWidgetsView.accessibilityIdentifier = @"widgets_panel_bottom";
    _rightWidgetsView.accessibilityIdentifier = @"widgets_panel_right";

    _mapHudLayout = [[MapHudLayout alloc] initWithContainerView:self.view];
    [_mapHudLayout configureWithLeftWidgetsPanel:_leftWidgetsView rightWidgetsPanel:_rightWidgetsView topBarPanelContainer:_topWidgetsView bottomBarPanelContainer:_bottomWidgetsView];
    [self setupMapHudButtonsPosition];
    
    [_compassImage removeFromSuperview];
    [_compassButton addSubview:_compassImage];
    _compassImage.translatesAutoresizingMaskIntoConstraints = YES;
    _compassImage.frame = CGRectMake(9.0, 9.0, 30.0, 30.0);
    _compassImage.transform = CGAffineTransformMakeRotation(-_mapViewController.mapRendererView.azimuth / 180.0f * M_PI);
    
    OAMapButtonsHelper *mapButtonHelper = [OAMapButtonsHelper sharedInstance];
    [self setupCompassButton];
    [self setupButton:_mapSettingsButton shouldShow:[self shouldShowConfigureMap] appearanceParams:[[mapButtonHelper getConfigureMapButtonState] createAppearanceParams]];
    [self setupButton:_searchButton shouldShow:[self shouldShowSearch] appearanceParams:[[mapButtonHelper getSearchButtonState] createAppearanceParams]];
    [self setupButton:_optionsMenuButton shouldShow:[self shouldShowMenu] appearanceParams:[[mapButtonHelper getMenuButtonState] createAppearanceParams]];
    [self setupButton:_driveModeButton shouldShow:[self shouldShowNavigation] appearanceParams:[[mapButtonHelper getNavigationModeButtonState] createAppearanceParams]];
    [self setupButton:_mapModeButton shouldShow:[self shouldShowMyLocation] appearanceParams:[[mapButtonHelper getMyLocationButtonState] createAppearanceParams]];
    [self setupButton:_zoomInButton shouldShow:[self shouldShowZoomIn] appearanceParams:[[mapButtonHelper getZoomInButtonState] createAppearanceParams]];
    [self setupButton:_zoomOutButton shouldShow:[self shouldShowZoomOut] appearanceParams:[[mapButtonHelper getZoomOutButtonState] createAppearanceParams]];

    [self updateWeatherButtonVisibility];

    _zoomInButton.enabled = [_mapViewController canZoomIn];
    _zoomOutButton.enabled = [_mapViewController canZoomOut];
    
    self.floatingButtonsController = [[OAFloatingButtonsHudViewController alloc] initWithMapHudViewController:self];
    self.floatingButtonsController.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self addChildViewController:self.floatingButtonsController];

    self.floatingButtonsController.view.frame = self.view.frame;
    [self.view addSubview:self.floatingButtonsController.view];

    self.weatherContoursButton.alpha = 0.;
    self.weatherLayersButton.alpha = 0.;

    // IOS-218
    self.rulerLabel = [[OAMapRulerView alloc] initWithFrame:CGRectMake(0, 0, kMapRulerMinWidth, 25)];
    self.rulerLabel.accessibilityIdentifier = @"map_ruler_view";
    self.rulerLabel.translatesAutoresizingMaskIntoConstraints = YES;
    [_mapHudLayout addWidget:self.rulerLabel];
    self.rulerLabel.hidden = YES;
    self.rulerLabel.userInteractionEnabled = NO;

    [self updateColors];
    [self addAccessibilityLabels];

    _mapInfoController.delegate = self;

    _compassSingleTapRecognizer = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleSingleTapCompass)];
    _compassSingleTapRecognizer.numberOfTapsRequired = 1;
    _compassSingleTapRecognizer.delaysTouchesBegan = YES;

    _compassDoubleTapRecognizer = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleDoubleTapCompass)];
    _compassDoubleTapRecognizer.numberOfTapsRequired = 2;

    [_compassSingleTapRecognizer requireGestureRecognizerToFail:_compassDoubleTapRecognizer];

    [self.compassButton addGestureRecognizer:_compassSingleTapRecognizer];
    [self.compassButton addGestureRecognizer:_compassDoubleTapRecognizer];

    _compassLongPressRecognizer = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(handleLongPressCompass)];
    _compassLongPressRecognizer.minimumPressDuration = .5;
    [self.compassButton addGestureRecognizer:_compassLongPressRecognizer];

    _compassSingleTapRecognizer.delegate = self;
    _compassDoubleTapRecognizer.delegate = self;
    _compassLongPressRecognizer.delegate = self;

    [self configureWeatherContoursButton];

    [self.leftWidgetsView addShadow];
    [self.rightWidgetsView addShadow];
    [self.middleWidgetsView addShadow];
}

- (void)setupCompassButton
{
    [self setupButtonVisibilityFor:_compassButton shouldShow:[self shouldShowCompass]];
    [self updateCompassButton];
}

- (void)setupButton:(OAHudButton *)button shouldShow:(BOOL)shouldShow appearanceParams:(ButtonAppearanceParams *)appearanceParams
{
    [self setupButtonVisibilityFor:button shouldShow:shouldShow];
    [self updateMapButtonAppearance:button appearanceParams:appearanceParams];
}

- (void)setupButtonVisibilityFor:(OAHudButton *)button shouldShow:(BOOL)shouldShow
{
    button.alpha = shouldShow ? 1.0 : 0.0;
    button.userInteractionEnabled = button.alpha > 0.0;
    button.hidden = !shouldShow;
}

- (void)configureWeatherContoursButton
{
    [_weatherContoursButton configure];
    __weak __typeof(self) weakSelf = self;
    _weatherContoursButton.onTapMenuAction = ^{
        [weakSelf updateStateWeatherContoursButton];
        [weakSelf configureWeatherContoursButton];
    };
}

- (void)updateStateWeatherContoursButton
{
    NSString *contourName = OsmAndApp.instance.data.contourName;
    BOOL isEnabledContourButton = [[OAMapStyleSettings sharedInstance] isAnyWeatherContourLinesEnabled] || contourName.length > 0;
    [_weatherContoursButton setImage:[UIImage templateImageNamed:isEnabledContourButton ? @"ic_custom_contour_lines" : @"ic_custom_contour_lines_disabled"] forState:UIControlStateNormal];
    UIColor *color = [UIColor colorNamed:isEnabledContourButton ? ACColorNameMapButtonBgColorActive : ACColorNameMapButtonBgColorDefault];

    _weatherContoursButton.tintColorDay = color.dark;
    _weatherContoursButton.tintColorNight = color.light;
    [_weatherContoursButton updateColorsForPressedState:NO];
}

- (void)updateStateWeatherLayersButton
{
    BOOL allLayersAreDisabled = OAWeatherHelper.sharedInstance.allLayersAreDisabled;
    [_weatherLayersButton setImage:[UIImage templateImageNamed:allLayersAreDisabled ? @"ic_custom_overlay_map_disabled" : ACImageNameIcCustomOverlayMap] forState:UIControlStateNormal];
    
    UIColor *color = [UIColor colorNamed:allLayersAreDisabled ? ACColorNameMapButtonBgColorDefault : ACColorNameMapButtonBgColorActive];
    
    _weatherLayersButton.tintColorDay = color.dark;
    _weatherLayersButton.tintColorNight = color.light;
    [_weatherLayersButton updateColorsForPressedState:NO];
}

- (CGFloat) getExtraScreenOffset
{
    return kButtonOffset + ([OAUtilities isLandscape] ? [OAUtilities getLeftMargin] : 0.);
}

- (void) viewWillAppear:(BOOL)animated
{
    [super viewWillAppear:animated];
    
    if (self.toolbarViewController)
        [self.toolbarViewController onViewWillAppear:self.mapHudType];
    
    //IOS-222
    if ([[NSUserDefaults standardUserDefaults] objectForKey:kUDLastMapModePositionTrack] && !_driveModeActive)
    {
        OAMapMode mapMode = (OAMapMode) [[NSUserDefaults standardUserDefaults] integerForKey:kUDLastMapModePositionTrack];
        [_app setMapMode:mapMode];
    }
    [self updateMapModeButton];
    _driveModeActive = NO;
    
    BOOL hasInitialURL = _app.initialURLMapState != nil;
    if (_settings.settingShowZoomButton || (!hasInitialURL && !self.contextMenuMode))
        [self updateControlsLayout:YES];

    [self updateMapRulerDataWithDelay];

    if (hasInitialURL)
        _app.initialURLMapState = nil;
}

- (void)viewIsAppearing:(BOOL)animated
{
    [super viewIsAppearing:animated];

    // Subscribe once the HUD has a window, outside its layout callbacks.
    if ([OAUtilities isPhoneDuo] && self.view.window)
        [[OAScreenOrientationHelper sharedInstance] observeUnfoldedScreenIn:self.view.window];
}

- (void) viewDidAppear:(BOOL)animated
{
    [super viewDidAppear:animated];
    
    if (self.toolbarViewController)
        [self.toolbarViewController onViewDidAppear:self.mapHudType];

    if ([OAUtilities isPhoneDuo])
        [self requestWidgetScreenLayoutUpdate];
    
    LogStartup(@"viewDidAppear");
    MarkStartupFinished();
}

- (void) viewWillDisappear:(BOOL)animated
{
    [super viewWillDisappear:animated];

    if (self.toolbarViewController)
        [self.toolbarViewController onViewWillDisappear:self.mapHudType];
}

- (void) viewWillLayoutSubviews
{
    if (_overlayUnderlayView)
    {
        if (OAUtilities.isLandscape || OAUtilities.isIPad)
        {
            CGFloat w = (self.view.frame.size.width < 570) ? 200 : 300;
            CGFloat h = [_overlayUnderlayView getHeight:w];
            
            CGFloat x = self.view.frame.size.width / 2. - w / 2.;
            CGFloat y = ([_overlayUnderlayView isTwoSlidersVisible]) ? CGRectGetMaxY(_driveModeButton.frame) - h : CGRectGetMinY(_driveModeButton.frame);
            _overlayUnderlayView.frame = CGRectMake(x, y, w, h);
        }
        else
        {
            CGFloat x1 = _driveModeButton.frame.origin.x;
            CGFloat x2 = MIN(_zoomInButton.frame.origin.x, _zoomOutButton.frame.origin.x) - 8.0;
            CGFloat w = x2 - x1;
            CGFloat h = [_overlayUnderlayView getHeight:w];
            _overlayUnderlayView.frame = CGRectMake(x1, CGRectGetMinY(_driveModeButton.frame) - 16. - h, w, h);
        }
    }
}

- (void)viewDidLayoutSubviews
{
    [super viewDidLayoutSubviews];

    if (_downloadView)
    {
        CGRect frame = [self getDownloadViewFrame];
        if (!CGRectEqualToRect(_downloadView.frame, frame))
            _downloadView.frame = frame;
        if (_routingProgressView)
        {
            CGRect routingFrame = [self getRoutingProgressViewFrame];
            if (!CGRectEqualToRect(_routingProgressView.frame, routingFrame))
                _routingProgressView.frame = routingFrame;
        }
    }
}

- (void)requestWidgetScreenLayoutUpdate
{
    if (_isTransitioningWidgetLayout || !self.viewIfLoaded.window)
        return;

    [_mapInfoController updateWidgetsForScreenLayout];
}

-(void) viewWillTransitionToSize:(CGSize)size withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)coordinator
{
    _isTransitioningWidgetLayout = YES;
    [super viewWillTransitionToSize:size withTransitionCoordinator:coordinator];
    [coordinator animateAlongsideTransition:^(id<UIViewControllerTransitionCoordinatorContext> context) {
        self.statusBarViewHeightConstraint.constant = self.view.safeAreaInsets.top;
        self.bottomBarViewHeightConstraint.constant = [OAUtilities getBottomMargin];
        if (_mapInfoController.weatherToolbarVisible)
            [_mapInfoController updateWeatherToolbarVisible];
        [_mapInfoController viewWillTransition:size];
        [self resetToDefaultRulerLayout];
    } completion:^(id<UIViewControllerTransitionCoordinatorContext>  _Nonnull context) {
        [_mapInfoController recreateControls];
        [self updateBottomBarConstraints];
        [self updateControlsLayout:YES];
        [self updateMapRulerData];
        _isTransitioningWidgetLayout = NO;
        if ([OAUtilities isPhoneDuo])
            [self requestWidgetScreenLayoutUpdate];
    }];
}

- (void)viewSafeAreaInsetsDidChange
{
    [super viewSafeAreaInsetsDidChange];
    self.statusBarViewHeightConstraint.constant = self.view.safeAreaInsets.top;
    self.bottomBarViewHeightConstraint.constant = [OAUtilities getBottomMargin];
    [self updateBottomBarConstraints];
    if (_safeAreaLayoutUpdateScheduled)
        return;
    _safeAreaLayoutUpdateScheduled = YES;
    __weak __typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        __strong __typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf)
            return;
        [strongSelf->_mapHudLayout onContainerSizeChanged];
        strongSelf->_safeAreaLayoutUpdateScheduled = NO;
    });
}

-(void) addAccessibilityLabels
{
    self.mapSettingsButton.accessibilityLabel = OALocalizedString(@"configure_map");
    self.searchButton.accessibilityLabel = OALocalizedString(@"shared_string_search");
    self.optionsMenuButton.accessibilityLabel = OALocalizedString(@"shared_string_menu");
    self.driveModeButton.accessibilityLabel = OALocalizedString(@"shared_string_navigation");
    self.mapModeButton.accessibilityLabel = OALocalizedString(@"shared_string_my_location");
    self.zoomInButton.accessibilityLabel = OALocalizedString(@"key_hint_zoom_in");
    self.zoomOutButton.accessibilityLabel = OALocalizedString(@"key_hint_zoom_out");
    self.compassButton.accessibilityLabel = OALocalizedString(@"map_widget_compass");
    self.weatherContoursButton.accessibilityLabel = OALocalizedString(@"shared_string_contours");
    self.weatherLayersButton.accessibilityLabel = OALocalizedString(@"shared_string_layers");
}

- (void) setupMapHudButtonsPosition
{
    [self registerMapButton:_mapSettingsButton stateClass:[MapSettingsButtonState class]];
    [self registerMapButton:_searchButton stateClass:[SearchButtonState class]];
    [self registerMapButton:_compassButton stateClass:[CompassButtonState class]];
    [self registerMapButton:_zoomOutButton stateClass:[ZoomOutButtonState class]];
    [self registerMapButton:_zoomInButton stateClass:[ZoomInButtonState class]];
    [self registerMapButton:_mapModeButton stateClass:[MyLocationButtonState class]];
    [self registerMapButton:_optionsMenuButton stateClass:[OptionsMenuButtonState class]];
    [self registerMapButton:_driveModeButton stateClass:[DriveModeButtonState class]];
}

- (void) registerMapButton:(OAHudButton *)button stateClass:(Class)stateClass
{
    button.useCustomPosition = NO;
    button.useDefaultAppearance = [button isKindOfClass:CompassButtonState.class];
    button.buttonState = [[stateClass alloc] init];
    [_mapHudLayout addMapButton:button];
}

- (void) resetToDefaultRulerLayout
{
    BOOL isLandscape = [OAUtilities isLandscape];
    BOOL isIPad = [OAUtilities isIPad];
    OATargetPointType target = _mapPanelViewController.activeTargetType;
    BOOL isTrackMenuVisible = target == OATargetGPX;
    BOOL isPlanRouteVisible = target == OATargetRoutePlanning;
    BOOL isWeatherVisible = _mapInfoController.weatherToolbarVisible;
    BOOL hasHUD = _mapPanelViewController.scrollableHudViewController != nil;
    BOOL isSidePanelPlanRoute = isPlanRouteVisible
        && hasHUD
        && [_mapPanelViewController.scrollableHudViewController isLeftSidePresentation];
    CGFloat sidePanelLeftOffset = 0.0;
    if (isSidePanelPlanRoute)
    {
        CGFloat panelRight = [_mapPanelViewController.scrollableHudViewController getLandscapeViewWidth];
        sidePanelLeftOffset = MAX(0.0, panelRight - self.view.safeAreaInsets.left);
    }
    [self.mapHudLayout setExternalLeftOverlay:sidePanelLeftOffset];
    CGFloat leftOffset = kButtonOffset;
    BOOL shouldApply = NO;
    if (isLandscape || isSidePanelPlanRoute)
    {
        if ([_mapPanelViewController isTargetMapRulerNeeds])
        {
            leftOffset += [_mapPanelViewController getTargetContainerWidth];
            shouldApply = YES;
        }
        else if (isPlanRouteVisible)
        {
            leftOffset += kButtonWidth + kButtonOffset;
            if (hasHUD)
            {
                leftOffset += [_mapPanelViewController.scrollableHudViewController getLandscapeViewWidth];
                shouldApply = YES;
            }
        }
        else if (isWeatherVisible)
        {
            leftOffset += self.weatherToolbar.frame.size.width + 70.f;
            shouldApply = YES;
        }
        else if (isTrackMenuVisible)
        {
            if (hasHUD)
            {
                leftOffset += [_mapPanelViewController.scrollableHudViewController getLandscapeViewWidth];
                shouldApply = YES;
            }
        }
    }
    
    if (!isLandscape && isIPad && isTrackMenuVisible && hasHUD && !shouldApply)
    {
        leftOffset += [_mapPanelViewController.scrollableHudViewController getLandscapeViewWidth];
        shouldApply = YES;
    }
    
    CGFloat applied = shouldApply ? leftOffset : 0.0f;
    BOOL layoutChanged = _lastRulerLayoutRef != self.mapHudLayout;
    BOOL needUpdate = !_isCacheValidForRuler || layoutChanged || fabs(_lastRulerLeftAbs - applied) > 0.0f;
    if (self.mapHudLayout && needUpdate)
    {
        _isCacheValidForRuler = YES;
        _lastRulerLayoutRef = self.mapHudLayout;
        _lastRulerLeftAbs = applied;
        [self.mapHudLayout setExternalRulerLeftOffset:applied];
    }
}

- (void)updateMapRulerData
{
    CGFloat oldWidth = CGRectGetWidth(self.rulerLabel.frame);
    [self.rulerLabel setRulerData:[_mapViewController calculateMapRuler]];
    CGFloat newWidth = CGRectGetWidth(self.rulerLabel.frame);
    if (fabs(newWidth - oldWidth) >= kGridCellWidthPt)
        [_mapHudLayout updateButtons];
}

- (void)updateMapRulerDataWithDelay
{
    dispatch_time_t popTime = dispatch_time(DISPATCH_TIME_NOW, 2.0 * NSEC_PER_SEC);
    dispatch_after(popTime, dispatch_get_main_queue(), ^(void){
        [self updateMapRulerData];
    });
}

- (BOOL) shouldShowCompass
{
    return _mapViewController.mapRendererView && [self shouldShowCompass:_mapViewController.mapRendererView.azimuth];
}

- (BOOL)shouldShowConfigureMap
{
    return [[[[OAMapButtonsHelper sharedInstance] getConfigureMapButtonState] visibilityPref] get];
}

- (BOOL)shouldShowSearch
{
    return [[[[OAMapButtonsHelper sharedInstance] getSearchButtonState] visibilityPref] get];
}

- (BOOL)shouldShowMenu
{
    return [[[[OAMapButtonsHelper sharedInstance] getMenuButtonState] visibilityPref] get];
}

- (BOOL)shouldShowNavigation
{
    return [[[[OAMapButtonsHelper sharedInstance] getNavigationModeButtonState] visibilityPref] get];
}

- (BOOL)shouldShowMyLocation
{
    return [[[[OAMapButtonsHelper sharedInstance] getMyLocationButtonState] visibilityPref] get];
}

- (BOOL)shouldShowZoomIn
{
    return [[[[OAMapButtonsHelper sharedInstance] getZoomInButtonState] visibilityPref] get];
}

- (BOOL)shouldShowZoomOut
{
    return [[[[OAMapButtonsHelper sharedInstance] getZoomOutButtonState] visibilityPref] get];
}

- (BOOL)needsSettingsForWeatherToolbar
{
    return _mapInfoController.weatherToolbarVisible || _weatherToolbar.needsSettingsForToolbar;
}

- (void)changeWeatherToolbarVisible
{
    _mapInfoController.weatherToolbarVisible = !_mapInfoController.weatherToolbarVisible;
    [_app.data.weatherSettingsChangeObservable notifyEventWithKey:kWeatherSettingsChanging
                                                         andValue:@(_mapInfoController.weatherToolbarVisible || _weatherToolbar.needsSettingsForToolbar)];
}

- (void)hideWeatherToolbarIfNeeded
{
    if (_mapInfoController.weatherToolbarVisible)
        [self changeWeatherToolbarVisible];
}

- (void)onWeatherSettingsChange:(id)observer withKey:(id)key andValue:(id)value
{
    dispatch_async(dispatch_get_main_queue(), ^{
        NSString *operation = (NSString *) key;
        if ([operation isEqualToString:kWeatherSettingsChanged])
            [_weatherToolbar updateInfo];
    });
}

- (void)onWeatherSourceChanged:(id)observer withKey:(id)key andValue:(id)value
{
    dispatch_async(dispatch_get_main_queue(), ^{
        [self configureWeatherContoursButton];
    });
}

- (BOOL) shouldShowCompass:(float)azimuth
{
    NSInteger rotateMap = [_settings.rotateMap get];
    CompassVisibility compassVisibility = [[[OAMapButtonsHelper sharedInstance] getCompassButtonState] getVisibility];
    return ((azimuth != 0.0 || rotateMap != ROTATE_MAP_NONE) && compassVisibility == CompassVisibilityVisibleIfMapRotated) || compassVisibility == CompassVisibilityAlwaysVisible;
}

- (BOOL) isOverlayUnderlayViewVisible
{
    return _overlayUnderlayView && _overlayUnderlayView.superview != nil;
}

- (BOOL)isQuickActionsSheetVisible
{
    return [_floatingButtonsController isActionSheetVisible];
}

- (void) updateOverlayUnderlayView
{
    BOOL shouldOverlaySliderBeVisible = _app.data.overlayMapSource && [_settings getOverlayOpacitySliderVisibility];
    BOOL shouldUnderlaySliderBeVisible = _app.data.underlayMapSource && [_settings getUnderlayOpacitySliderVisibility];
    
    if (shouldOverlaySliderBeVisible || shouldUnderlaySliderBeVisible)
    {
        if (!_overlayUnderlayView)
        {
            _overlayUnderlayView = [[OAOverlayUnderlayView alloc] init];
        }
        else
        {
            [_overlayUnderlayView updateView];
            [self.view setNeedsLayout];
        }
        
        if (!_overlayUnderlayView.superview)
        {
            [self.view addSubview:_overlayUnderlayView];
        }
    }
    else
    {
        if (_overlayUnderlayView && _overlayUnderlayView.superview)
        {
            [_overlayUnderlayView removeFromSuperview];
        }
    }
}

- (IBAction) onMapModeButtonClicked:(id)sender
{
    [self updateMapModeButton];

    [[OAMapViewTrackingUtilities instance] backToLocationImpl];
}

- (void) onDayNightModeChanged
{
    dispatch_async(dispatch_get_main_queue(), ^{
        [self updateColors];
    });
}

- (void) onLocationServicesStatusChanged
{
    dispatch_async(dispatch_get_main_queue(), ^{
        [self updateMapModeButtonIfNeeded];
    });
}

- (void) updateColors
{
    [self updateMapSettingsButton];
    [self updateCompassButton];
    
    [_searchButton updateColorsForPressedState:NO];
    [_zoomInButton updateColorsForPressedState:NO];
    [_zoomOutButton updateColorsForPressedState:NO];

    [self updateMapModeButton];

    [_optionsMenuButton updateColorsForPressedState:NO];

    [_floatingButtonsController updateColors];
    [self.rulerLabel updateColors];
    [_mapPanelViewController updateColors];
    _statusBarView.backgroundColor = [self getStatusBarBackgroundColor];
    [self updateBottomBarViewBackgroundColor];
    [self setNeedsStatusBarAppearanceUpdate];
}

- (void) onMapModeChanged
{
    dispatch_async(dispatch_get_main_queue(), ^{
        [self updateMapModeButton];
    });
}

- (BOOL)isLocationAvailable
{
    return _app.locationServices.lastKnownLocation && _app.locationServices.status == OALocationServicesStatusActive && !_app.locationServices.denied;
}

- (void) updateMapModeButtonIfNeeded
{
    if (_cachedLocationAvailableState != [self isLocationAvailable])
        [self updateMapModeButton];
}

- (void) updateMapModeButton
{
    UIImage *iconImage = [[[OAMapButtonsHelper sharedInstance] getMyLocationButtonState] previewIcon];
    if ([self isLocationAvailable])
    {
        switch (_app.mapMode)
        {
            case OAMapModeFree: // Free mode
            {
                [_mapModeButton setImage:iconImage forState:UIControlStateNormal];
                _mapModeButton.unpressedColorDay = [UIColor colorNamed:ACColorNameMapButtonBgColorActive].light;
                _mapModeButton.unpressedColorNight = [UIColor colorNamed:ACColorNameMapButtonBgColorActive].dark;
                _mapModeButton.tintColorDay = UIColor.whiteColor;
                _mapModeButton.tintColorNight = UIColor.whiteColor;
                _mapModeButton.accessibilityHint = OALocalizedString(@"with_permission_my_position_value");
                _mapModeButton.borderWidthNight = 0;
                break;
            }
                
            case OAMapModePositionTrack: // Trace point
            {
                [_mapModeButton setImage:iconImage forState:UIControlStateNormal];
                _mapModeButton.unpressedColorDay = [UIColor colorNamed:ACColorNameMapButtonBgColorDefault].light;
                _mapModeButton.unpressedColorNight = [UIColor colorNamed:ACColorNameMapButtonBgColorDefault].dark;
                _mapModeButton.tintColorDay = [UIColor colorNamed:ACColorNameMapButtonIconColorActive].light;
                _mapModeButton.tintColorNight = [UIColor colorNamed:ACColorNameMapButtonIconColorActive].dark;
                _mapModeButton.accessibilityHint = nil;
                _mapModeButton.borderWidthNight = 2;
                break;
            }

            default:
                break;
        }
        _cachedLocationAvailableState = YES;
    }
    else
    {
        [_mapModeButton setImage:iconImage forState:UIControlStateNormal];
        _mapModeButton.unpressedColorDay = [UIColor colorNamed:ACColorNameMapButtonBgColorDefault].light;
        _mapModeButton.unpressedColorNight = [UIColor colorNamed:ACColorNameMapButtonBgColorDefault].dark;
        _mapModeButton.tintColorDay = [UIColor colorNamed:ACColorNameMapButtonIconColorDefault].light;
        _mapModeButton.tintColorNight = [UIColor colorNamed:ACColorNameMapButtonIconColorDefault].dark;
        _mapModeButton.borderWidthNight = 2;
        _mapModeButton.accessibilityHint = OALocalizedString(@"without_permission_my_position_value");
        _mapModeButton.accessibilityValue = OALocalizedString(@"shared_string_location_unknown");
        _cachedLocationAvailableState = NO;
    }
    
    [_mapModeButton updateColorsForPressedState:NO];

    if (_overlayUnderlayView && _overlayUnderlayView.superview)
    {
        [_overlayUnderlayView updateView];
        [self.view setNeedsLayout];
    }
}

- (IBAction) onMapSettingsButtonClick:(id)sender
{
    [_mapPanelViewController mapSettingsButtonClick:sender];
}

- (IBAction) onSearchButtonClick:(id)sender
{
    [_mapPanelViewController searchButtonClick:sender];
}

- (IBAction) onWeatherToolbarButtonClick:(id)sender
{
    [self changeWeatherToolbarVisible];
}

- (IBAction)onWeatherLayersButtonClick:(id)sender
{
    auto weatherLayerSettingsViewController = [WeatherLayerSettingsViewController new];
    __weak __typeof(self) weakSelf = self;
    weatherLayerSettingsViewController.onChangeSwitchLayerAction = ^{
        [weakSelf updateStateWeatherLayersButton];
    };

    UINavigationController *navigationController = [[UINavigationController alloc] initWithRootViewController:weatherLayerSettingsViewController];
    navigationController.modalPresentationStyle = UIModalPresentationPageSheet;

    UISheetPresentationController *sheet = navigationController.sheetPresentationController;
    if (sheet)
    {
        sheet.detents = @[UISheetPresentationControllerDetent.mediumDetent];
        sheet.preferredCornerRadius = 20;
        sheet.widthFollowsPreferredContentSizeWhenEdgeAttached = YES;
    }

    [OARootViewController.instance.navigationController presentViewController:navigationController animated:YES completion:nil];
}

- (IBAction) onOptionsMenuButtonDown:(id)sender
{
    self.sidePanelController.recognizesPanGesture = YES;
}

- (IBAction) onOptionsMenuButtonClicked:(id)sender
{
    self.sidePanelController.recognizesPanGesture = YES;
    [self.sidePanelController showLeftPanelAnimated:YES];
}

- (void) onMapAzimuthChanged:(id)observable withKey:(id)key andValue:(id)value
{
    dispatch_async(dispatch_get_main_queue(), ^{
        
        if (self.toolbarViewController)
            [self.toolbarViewController onMapAzimuthChanged:observable withKey:key andValue:value];
        
        CGFloat angle = -[value floatValue] / 180.0f * M_PI;
        _compassImage.transform = CGAffineTransformMakeRotation(angle);
        [_floatingButtonsController rotateMapOrientationButtonIfExistsWith:angle];
        
        BOOL showCompass = [self shouldShowCompass:[value floatValue]];
        [self updateCompassVisibility:showCompass];
        [self updateMapModeButtonIfNeeded];
    });
}

- (IBAction) onZoomInButtonClicked:(id)sender
{
    [_mapViewController zoomInAndAdjustTiltAngle];
}

- (IBAction) onZoomOutButtonClicked:(id)sender
{
    [_mapViewController zoomOutAndAdjustTiltAngle];
    [_mapViewController calculateMapRuler];
}

- (void) onMapZoomChanged:(id)observable withKey:(id)key andValue:(id)value
{
    dispatch_async(dispatch_get_main_queue(), ^{
        _zoomInButton.enabled = [_mapViewController canZoomIn];
        _zoomOutButton.enabled = [_mapViewController canZoomOut];
        
        [self updateMapRulerData];
    });
}

- (void) onMapAppearanceChanged:(id)observable withKey:(id)key
{
    [self viewDidAppear:false];
}

- (void) onMapChanged:(id)observable withKey:(id)key
{
    dispatch_async(dispatch_get_main_queue(), ^{
        
        if (self.toolbarViewController)
            [self.toolbarViewController onMapChanged:observable withKey:key];
        
        [self updateMapRulerData];
        [self updateMapModeButtonIfNeeded];
    });
}

- (void)handleLongPressCompass
{
    OAProfileGeneralSettingsParametersViewController *settingsViewController = [[OAProfileGeneralSettingsParametersViewController alloc] initMapOrientationFromMap];
    UINavigationController *navigationController = [[UINavigationController alloc] initWithRootViewController:settingsViewController];
    navigationController.modalPresentationStyle = UIModalPresentationPageSheet;
    UISheetPresentationController *sheet = navigationController.sheetPresentationController;
    if (sheet)
    {
        sheet.detents = @[UISheetPresentationControllerDetent.mediumDetent];
        sheet.preferredCornerRadius = 20;
    }
    
    [self.navigationController presentViewController:navigationController animated:YES completion:nil];
}

- (void)handleSingleTapCompass
{
    [[OAAppSettings sharedManager].mapManuallyRotatingAngle set:0];
    [[OAMapViewTrackingUtilities instance] animatedAlignAzimuthToNorth];
}

- (void)handleDoubleTapCompass
{
    [[OAMapViewTrackingUtilities instance] switchRotateMapMode];
}

- (void) onLocationServicesFirstTimeUpdate
{
    dispatch_async(dispatch_get_main_queue(), ^{
        [self updateMapModeButton];
    });
}

- (IBAction) onDriveModeButtonClicked:(id)sender
{
    [[OARootViewController instance].mapPanel onNavigationClick:NO];
}

- (void)updateDependentButtons
{
    [self updateDependentButtonsVisibility];
    [_floatingButtonsController updateButtonsAppearance];
    [_mapHudLayout updateButtons];
}

- (void)updateDependentButtonsVisibility
{
    [_floatingButtonsController updateViewVisibility];
}

- (void) onApplicationModeChanged:(OAApplicationMode *)prevMode
{
    dispatch_async(dispatch_get_main_queue(), ^{
        [self updateMapButtonsVisibilityAndAppearance];
        [self updateColors];
        [self recreateAllControls];
        if (@available(iOS 16.0, *))
            [self setNeedsUpdateOfSupportedInterfaceOrientations];
    });
}

- (void) onProfileSettingSet:(NSNotification *)notification
{
    NSSet<NSString *> *preferenceKeys = notification.userInfo[kPreferenceKeysUserInfoKey];
    if (preferenceKeys.count == 0)
        return;

    BOOL rulerModeChanged = [preferenceKeys containsObject:_settings.rulerMode.key];
    if (rulerModeChanged)
    {
        // The mode is shared by all Radius ruler widgets, including those outside the settings form.
        for (OAMapWidgetInfo *widgetInfo in [OAMapWidgetRegistry.sharedInstance getWidgetInfosForType:OAWidgetType.radiusRuler])
        {
            if ([widgetInfo.widget isKindOfClass:RulerDistanceWidget.class])
                [(RulerDistanceWidget *)widgetInfo.widget updateRulerIcon];
        }
    }
    if (rulerModeChanged || [preferenceKeys containsObject:_settings.showCompassControlRuler.key])
        [_mapInfoController updateRuler];
    
    OAMapButtonsHelper *mapButtonsHelper = [OAMapButtonsHelper sharedInstance];
    CompassButtonState *compassButtonState = [mapButtonsHelper getCompassButtonState];
    Map3DButtonState *map3DButtonState = [mapButtonsHelper getMap3DButtonState];
    MapSettingsButtonState *configureMapButtonState = [mapButtonsHelper getConfigureMapButtonState];
    SearchButtonState *searchButtonState = [mapButtonsHelper getSearchButtonState];
    OptionsMenuButtonState *menuButtonState = [mapButtonsHelper getMenuButtonState];
    DriveModeButtonState *navigationButtonState = [mapButtonsHelper getNavigationModeButtonState];
    MyLocationButtonState *myLocationButtonState = [mapButtonsHelper getMyLocationButtonState];
    ZoomInButtonState *zoomInButtonState = [mapButtonsHelper getZoomInButtonState];
    ZoomOutButtonState *zoomOutButtonState = [mapButtonsHelper getZoomOutButtonState];
    
    BOOL compassChanged = [preferenceKeys intersectsSet:[self compassPropertyKeysForButtonState:compassButtonState]];
    BOOL colorsChanged = [preferenceKeys intersectsSet:[self keysFromPreferences:@[
        _settings.profileIconColor,
        _settings.profileCustomIconColor
    ]]];
    BOOL widgetPanelAppearanceChanged = [preferenceKeys intersectsSet:
        [WidgetPanelAppearancePreferencesRegistrar preferenceKeysWithSettings:_settings]];
    BOOL panelsLayoutModeChanged = [preferenceKeys intersectsSet:[self keysFromPreferences:@[
        [_settings panelsLayoutModeForAppMode:[_settings.applicationMode get]]
    ]]];
    BOOL screenElementsModeChanged = [preferenceKeys intersectsSet:[self keysFromPreferences:@[
        _settings.useSeparateLayouts
    ]]];
    BOOL unfoldedScreenModeChanged = [preferenceKeys containsObject:_settings.unfoldedScreenMode.key];
    
    BOOL quickActionChanged = [preferenceKeys intersectsSet:[self quickActionPropertyKeys:mapButtonsHelper]];
    BOOL map3DChanged = [preferenceKeys intersectsSet:[self buttonStateAppearanceKeysForVisibilityPref:map3DButtonState.visibilityPref buttonState:map3DButtonState]];
    BOOL configureMapChanged = [preferenceKeys intersectsSet:[self buttonStateAppearanceKeysForVisibilityPref:configureMapButtonState.visibilityPref buttonState:configureMapButtonState]];
    BOOL searchChanged = [preferenceKeys intersectsSet:[self buttonStateAppearanceKeysForVisibilityPref:searchButtonState.visibilityPref buttonState:searchButtonState]];
    BOOL menuChanged = [preferenceKeys intersectsSet:[self buttonStateAppearanceKeysForVisibilityPref:menuButtonState.visibilityPref buttonState:menuButtonState]];
    BOOL navigationChanged = [preferenceKeys intersectsSet:[self buttonStateAppearanceKeysForVisibilityPref:navigationButtonState.visibilityPref buttonState:navigationButtonState]];
    BOOL myLocationChanged = [preferenceKeys intersectsSet:[self buttonStateAppearanceKeysForVisibilityPref:myLocationButtonState.visibilityPref buttonState:myLocationButtonState]];
    BOOL zoomInChanged = [preferenceKeys intersectsSet:[self buttonStateAppearanceKeysForVisibilityPref:zoomInButtonState.visibilityPref buttonState:zoomInButtonState]];
    BOOL zoomOutChanged = [preferenceKeys intersectsSet:[self buttonStateAppearanceKeysForVisibilityPref:zoomOutButtonState.visibilityPref buttonState:zoomOutButtonState]];
    
    if (!compassChanged && !colorsChanged && !widgetPanelAppearanceChanged && !panelsLayoutModeChanged && !screenElementsModeChanged && !unfoldedScreenModeChanged && !map3DChanged && !quickActionChanged
        && !configureMapChanged && !searchChanged && !menuChanged && !navigationChanged
        && !myLocationChanged && !zoomInChanged && !zoomOutChanged)
        return;
    
    dispatch_async(dispatch_get_main_queue(), ^{
        if (compassChanged)
        {
            [self updateCompassButton];
            [_mapHudLayout updateButtons];
        }
        if (colorsChanged)
            [self updateColors];
        if (panelsLayoutModeChanged || widgetPanelAppearanceChanged)
            [_mapInfoController recreateControls];
        else if (screenElementsModeChanged)
            [_mapInfoController updateLayout];
        if (unfoldedScreenModeChanged)
            [_mapInfoController updateWidgetsForScreenLayout];
        if (map3DChanged || quickActionChanged)
            [self updateDependentButtons];
        if (configureMapChanged)
        {
            [self updateMapButton:_mapSettingsButton
                       showButton:[self shouldShowConfigureMap]
                 appearanceParams:[[mapButtonsHelper getConfigureMapButtonState] createAppearanceParams]];
        }
        if (searchChanged)
        {
            [self updateMapButton:_searchButton
                       showButton:[self shouldShowSearch]
                 appearanceParams:[[mapButtonsHelper getSearchButtonState] createAppearanceParams]];
        }
        if (menuChanged)
        {
            [self updateMapButton:_optionsMenuButton
                       showButton:[self shouldShowMenu]
                 appearanceParams:[[mapButtonsHelper getMenuButtonState] createAppearanceParams]];
        }
        if (navigationChanged)
        {
            [self updateMapButton:_driveModeButton
                       showButton:[self shouldShowNavigation]
                 appearanceParams:[[mapButtonsHelper getNavigationModeButtonState] createAppearanceParams]];
        }
        if (myLocationChanged)
        {
            [self updateMapButton:_mapModeButton
                       showButton:[self shouldShowMyLocation]
                 appearanceParams:[[mapButtonsHelper getMyLocationButtonState] createAppearanceParams]];
        }
        if (zoomInChanged)
        {
            [self updateMapButton:_zoomInButton
                       showButton:[self shouldShowZoomIn]
                 appearanceParams:[[mapButtonsHelper getZoomInButtonState] createAppearanceParams]];
        }
        if (zoomOutChanged)
        {
            [self updateMapButton:_zoomOutButton
                       showButton:[self shouldShowZoomOut]
                 appearanceParams:[[mapButtonsHelper getZoomOutButtonState] createAppearanceParams]];
        }
    });
}

- (NSSet<NSString *> *)keysFromPreferences:(NSArray<OACommonPreference *> *)preferences
{
    NSMutableSet<NSString *> *keys = [NSMutableSet setWithCapacity:preferences.count];
    for (OACommonPreference *pref in preferences)
    {
        if (pref.key.length > 0)
            [keys addObject:pref.key];
    }
    return [keys copy];
}

- (NSSet<NSString *> *)buttonStateAppearanceKeysForVisibilityPref:(OACommonPreference *)visibilityPref
                                                         buttonState:(MapButtonState *)buttonState
{
    return [self keysFromPreferences:@[
        visibilityPref,
        [buttonState storedCornerRadiusPref],
        [buttonState storedOpacityPref],
        [buttonState storedSizePref],
        [buttonState storedIconPref]
    ]];
}

- (NSSet<NSString *> *)compassPropertyKeysForButtonState:(CompassButtonState *)buttonState
{
    NSMutableSet<NSString *> *keys = [NSMutableSet setWithSet:[self buttonStateAppearanceKeysForVisibilityPref:buttonState.visibilityPref buttonState:buttonState]];
    if (_settings.rotateMap.key.length > 0)
        [keys addObject:_settings.rotateMap.key];
    return [keys copy];
}

- (NSSet<NSString *> *)quickActionPropertyKeys:(OAMapButtonsHelper *)helper
{
    NSMutableSet<NSString *> *keys = [NSMutableSet set];
    for (QuickActionButtonState *buttonState in [helper getButtonsStates])
    {
        [keys unionSet:[self keysFromPreferences:@[
            buttonState.statePref,
            [buttonState storedCornerRadiusPref],
            [buttonState storedOpacityPref],
            [buttonState storedSizePref],
            [buttonState storedIconPref],
            buttonState.quickActionsPref
        ]]];
    }
    if (_settings.rotateMap.key.length > 0)
        [keys addObject:_settings.rotateMap.key];
    return [keys copy];
}

- (void)updateMapButton:(OAHudButton *)button showButton:(BOOL)showButton appearanceParams:(ButtonAppearanceParams *)appearanceParams
{
    [self updateMapButtonVisibilityAndAppearance:button showButton:showButton appearanceParams:appearanceParams completionHandler:^{
        [_mapHudLayout updateButtons];
    }];
    [self updateColors];
}

- (void)updateMapButtonVisibilityAndAppearance:(OAHudButton *)button showButton:(BOOL)showButton appearanceParams:(ButtonAppearanceParams *)appearanceParams completionHandler:(void (^)(void))completionHandler
{
    [self updateMapButtonVisibility:button showButton:showButton completionHandler:completionHandler];
    [self updateMapButtonAppearance:button appearanceParams:appearanceParams];
}

- (void)updateMapButtonVisibility:(UIButton *)button showButton:(BOOL)showButton completionHandler:(void (^)(void))completionHandler
{
    BOOL needShow = button.alpha == 0.0 && showButton;
    BOOL needHide = button.alpha == 1.0 && !showButton;
    if (needShow)
        button.hidden = NO;
    if (needHide)
        button.userInteractionEnabled = NO;
    [UIView animateWithDuration:.25 animations:^{
        button.alpha = needShow ? 1.0 : 0.0;
    } completion:^(BOOL finished) {
        if (needShow)
            button.userInteractionEnabled = button.alpha > 0.0;
        if (needHide)
            button.hidden = YES;
        if (completionHandler)
            completionHandler();
    }];
}

- (void)updateMapButtonsVisibilityAndAppearance
{
    [self updateMapButtonsVisibilityAndAppearance:[self getShowButtons] appearanceButtons:[self getAppearanceButtons] completionHandler:^{
        [self updateDependentButtons];
    }];
}

- (NSDictionary<NSNumber *, NSArray<OAHudButton *> *> *)getShowButtons
{
    NSMutableDictionary<NSNumber *, NSArray<OAHudButton *> *> *showButtons = [NSMutableDictionary dictionary];
    NSMutableArray<OAHudButton *> *needShow = [NSMutableArray array];
    NSMutableArray<OAHudButton *> *needHide = [NSMutableArray array];
    
    if ([self shouldShowConfigureMap])
        [needShow addObject:_mapSettingsButton];
    else
        [needHide addObject:_mapSettingsButton];
    
    if ([self shouldShowSearch])
        [needShow addObject:_searchButton];
    else
        [needHide addObject:_searchButton];
    
    if ([self shouldShowMenu])
        [needShow addObject:_optionsMenuButton];
    else
        [needHide addObject:_optionsMenuButton];
    
    if ([self shouldShowNavigation])
        [needShow addObject:_driveModeButton];
    else
        [needHide addObject:_driveModeButton];
    
    if ([self shouldShowMyLocation])
        [needShow addObject:_mapModeButton];
    else
        [needHide addObject:_mapModeButton];
    
    if ([self shouldShowZoomIn])
        [needShow addObject:_zoomInButton];
    else
        [needHide addObject:_zoomInButton];
    
    if ([self shouldShowZoomOut])
        [needShow addObject:_zoomOutButton];
    else
        [needHide addObject:_zoomOutButton];
    
    showButtons[@(YES)] = needShow;
    showButtons[@(NO)] = needHide;
    
    return showButtons;
}

- (NSDictionary<ButtonAppearanceParams *, OAHudButton *> *)getAppearanceButtons
{
    OAMapButtonsHelper *mapButtonsHelper = [OAMapButtonsHelper sharedInstance];
    NSMutableDictionary<ButtonAppearanceParams *, OAHudButton *> *appearanceButtons = [NSMutableDictionary dictionary];
    
    ButtonAppearanceParams *configureParams = [[mapButtonsHelper getConfigureMapButtonState] createAppearanceParams];
    ButtonAppearanceParams *searchParams = [[mapButtonsHelper getSearchButtonState] createAppearanceParams];
    ButtonAppearanceParams *menuParams = [[mapButtonsHelper getMenuButtonState] createAppearanceParams];
    ButtonAppearanceParams *navParams = [[mapButtonsHelper getNavigationModeButtonState] createAppearanceParams];
    ButtonAppearanceParams *myLocParams = [[mapButtonsHelper getMyLocationButtonState] createAppearanceParams];
    ButtonAppearanceParams *zoomInParams = [[mapButtonsHelper getZoomInButtonState] createAppearanceParams];
    ButtonAppearanceParams *zoomOutParams = [[mapButtonsHelper getZoomOutButtonState] createAppearanceParams];

    appearanceButtons[configureParams] = _mapSettingsButton;
    appearanceButtons[searchParams] = _searchButton;
    appearanceButtons[menuParams] = _optionsMenuButton;
    appearanceButtons[navParams] = _driveModeButton;
    appearanceButtons[myLocParams] = _mapModeButton;
    appearanceButtons[zoomInParams] = _zoomInButton;
    appearanceButtons[zoomOutParams] = _zoomOutButton;
    
    return appearanceButtons;
}

- (void)updateMapButtonsVisibilityAndAppearance:(NSDictionary<NSNumber *, NSArray<OAHudButton *> *> *)showButtons appearanceButtons:(NSDictionary<ButtonAppearanceParams *, OAHudButton*> *)appearanceButtons completionHandler:(void (^)(void))completionHandler
{
    [self updateMapButtonsVisibility:showButtons completionHandler:completionHandler];
    for (ButtonAppearanceParams *params in appearanceButtons)
        [self updateMapButtonAppearance:appearanceButtons[params] appearanceParams:params];
}

- (void)updateMapButtonsVisibility:(NSDictionary<NSNumber *, NSArray<OAHudButton *> *> *)buttons completionHandler:(void (^)(void))completionHandler
{
    NSArray<OAHudButton *> *needShowButtons = buttons[@(YES)];
    NSArray<OAHudButton *> *needHideButtons = buttons[@(NO)];
    for (OAHudButton *button in needShowButtons)
        button.hidden = NO;
    for (OAHudButton *button in needHideButtons)
        button.userInteractionEnabled = NO;
    [UIView animateWithDuration:.25 animations:^{
        for (OAHudButton *button in needShowButtons)
            button.alpha = 1.0;
        for (OAHudButton *button in needHideButtons)
            button.alpha = 0.0;
    } completion:^(BOOL finished) {
        for (OAHudButton *button in needShowButtons)
            button.userInteractionEnabled = button.alpha > 0.0;
        for (OAHudButton *button in needHideButtons)
            button.hidden = YES;
        
        if (completionHandler)
            completionHandler();
    }];
}

- (void)updateMapButtonAppearance:(OAHudButton *)button appearanceParams:(ButtonAppearanceParams *)appearanceParams
{
    [button setCustomAppearanceParams:appearanceParams];
}

- (void) updateCompassVisibility:(BOOL)showCompass
{
    BOOL needShow = _compassButton.alpha == 0.0 && showCompass && _hudButtonsVisible;
    BOOL needHide = _compassButton.alpha == 1.0 && !showCompass;
    if (needShow)
        [self showCompass];
    else if (needHide)
        [self hideCompass];
}

- (void) updateWeatherButtonVisibility
{
    if (!self.weatherToolbar.hidden && (_weatherContoursButton.alpha < 1. || _weatherLayersButton.alpha < 1.))
        [self showWeatherButton];
    else if (self.weatherToolbar.hidden &&(_weatherContoursButton.alpha > 0 || _weatherLayersButton.alpha > 0))
        [self hideWeatherButton];
}

- (void) showCompass
{
    _compassButton.hidden = NO;
    [UIView animateWithDuration:.25 animations:^{
        _compassButton.alpha = 1.0;
    } completion:^(BOOL finished) {
        _compassButton.userInteractionEnabled = _compassButton.alpha > 0.0;
    }];
}

- (void) showWeatherButton
{
    [self updateStateWeatherContoursButton];
    [self updateStateWeatherLayersButton];
    
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(hideWeatherButtonImpl) object:nil];
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(showWeatherButtonImpl) object:nil];
    [self performSelector:@selector(showWeatherButtonImpl) withObject:NULL afterDelay:0.];
}

- (void)showWeatherButtonImpl
{
    [UIView animateWithDuration:.25 animations:^{
        _weatherContoursButton.alpha = 1.0;
        _weatherLayersButton.alpha = 1.0;
    } completion:^(BOOL finished) {
        _weatherContoursButton.userInteractionEnabled = _weatherContoursButton.alpha > 0.0;
        _weatherLayersButton.userInteractionEnabled = _weatherLayersButton.alpha > 0.0;
    }];
}

- (void) hideCompass
{
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(hideCompassImpl) object:nil];
    [self performSelector:@selector(hideCompassImpl) withObject:NULL afterDelay:5.0];
}

- (void) hideCompassImpl
{
    _compassButton.userInteractionEnabled = NO;
    [UIView animateWithDuration:.25 animations:^{
        _compassButton.alpha = 0.0;
    } completion:^(BOOL finished) {
        _compassButton.hidden = YES;
    }];
}

- (void) updateCompassButton
{
    OACommonInteger *rotateMap = _settings.rotateMap;
    BOOL showCompass = [self shouldShowCompass];
    _compassImage.image = [[[OAMapButtonsHelper sharedInstance] getCompassButtonState] previewIcon];
    
    if ([rotateMap get] == ROTATE_MAP_NONE)
        _compassButton.accessibilityValue = OALocalizedString(@"rotate_map_north_opt");
    else if ([rotateMap get] == ROTATE_MAP_BEARING)
        _compassButton.accessibilityValue = OALocalizedString(@"rotate_map_bearing_opt");
    else if ([rotateMap get] == ROTATE_MAP_MANUAL)
        _compassButton.accessibilityValue = OALocalizedString(@"rotate_map_manual_opt");
    else
        _compassButton.accessibilityValue = OALocalizedString(@"rotate_map_compass_opt");
    
    [self updateCompassVisibility:showCompass];
    [self updateMapButtonAppearance:_compassButton appearanceParams:[[[OAMapButtonsHelper sharedInstance] getCompassButtonState] createAppearanceParams]];
    _compassImage.center = CGPointMake(_compassButton.frame.size.width / 2, _compassButton.frame.size.height / 2);
    [_compassButton setImage:nil forState:UIControlStateNormal];
    [_compassButton updateColorsForPressedState:NO];
}

- (void)hideWeatherButton
{
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(showWeatherButtonImpl) object:nil];
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(hideWeatherButtonImpl) object:nil];
    [self performSelector:@selector(hideWeatherButtonImpl) withObject:NULL afterDelay:0.];
}

- (void)hideWeatherButtonImpl
{
    [UIView animateWithDuration:.25 animations:^{
        _weatherContoursButton.alpha = 0.0;
        _weatherLayersButton.alpha = 0.0;
    } completion:^(BOOL finished) {
        _weatherContoursButton.userInteractionEnabled = _weatherContoursButton.alpha > 0.0;
        _weatherLayersButton.userInteractionEnabled = _weatherLayersButton.alpha > 0.0;
    }];
}

- (UIStatusBarStyle) preferredStatusBarStyle
{
    if (_toolbarViewController && _toolbarViewController.view.alpha > 0.5)
        return [_toolbarViewController getPreferredStatusBarStyle];
    else
        return _settings.isAppMapNightMode ? UIStatusBarStyleLightContent : UIStatusBarStyleDarkContent;
}

- (void) setToolbar:(OAToolbarViewController *)toolbarController
{
    if (_toolbarViewController.view.superview)
        [_toolbarViewController.view removeFromSuperview];

    _toolbarViewController = toolbarController;
    _toolbarViewController.view.alpha = 1.;
    _toolbarViewController.view.userInteractionEnabled = YES;

    if (![self.view.subviews containsObject:_toolbarViewController.view])
        [self.view insertSubview:_toolbarViewController.view belowSubview:self.statusBarView];
}

- (void) removeToolbar
{
    if (_toolbarViewController)
        [_toolbarViewController.view removeFromSuperview];

    _toolbarViewController = nil;
    [self updateControlsLayout:YES];
}

- (void) setDownloadMapWidget:(OADownloadMapWidget *)widget
{
    if (_downloadMapWidget.superview)
    {
        [self.mapHudLayout removeWidget:_downloadMapWidget];
        [_downloadMapWidget removeFromSuperview];
    }

    _downloadMapWidget = widget;
    if (![self.view.subviews containsObject:_downloadMapWidget])
    {
        [self.view addSubview:_downloadMapWidget];
        [self.view insertSubview:_downloadMapWidget aboveSubview:_toolbarViewController.view];
        [self.mapHudLayout addWidget:_downloadMapWidget];
    }
}

- (void)setWeatherToolbarMapWidget:(OAWeatherToolbar *)widget navBar:(WeatherNavigationBarView *)navBar
{
    if (_weatherToolbar != widget)
        _weatherToolbar.hidden = YES;

    if (_weatherToolbar.superview)
        [_weatherToolbar removeFromSuperview];
    
    if (navBar.superview)
        [navBar removeFromSuperview];
    

    _weatherToolbar = widget;

    if (![_mapPanelViewController.view.subviews containsObject:_weatherToolbar])
        [_mapPanelViewController.view addSubview:_weatherToolbar];
    if (![_mapPanelViewController.view.subviews containsObject:navBar])
        [_mapPanelViewController.view addSubview:navBar];
}

- (void) updateControlsLayout:(BOOL)animated
{
    BOOL isToolbarVisible = _toolbarViewController && _toolbarViewController.view.superview;
    if (isToolbarVisible)
    {
        BOOL isAllowToolbarsVisible = (isToolbarVisible && ([_mapPanelViewController isTopToolbarSearchVisible] || [_mapPanelViewController isTopToolbarDiscountVisible]));
        if (isAllowToolbarsVisible)
            self.topWidgetsViewYConstraint.constant = _toolbarViewController.view.frame.size.height;
        else
            self.topWidgetsViewYConstraint.constant = 0.;
    }
    else
    {
        self.topWidgetsViewYConstraint.constant = 0.;
    }

    [self updateTopControlsVisibility:animated];
    [self updateBottomControlsVisibility:animated];
    [_floatingButtonsController updateViewVisibility];

    if (_downloadView)
        _downloadView.frame = [self getDownloadViewFrame];
    if (_routingProgressView)
        _routingProgressView.frame = [self getRoutingProgressViewFrame];

    _statusBarView.backgroundColor = [self getStatusBarBackgroundColor];
    [self updateBottomBarViewBackgroundColor];
    [self setNeedsStatusBarAppearanceUpdate];
}

- (void)updateBottomBarViewBackgroundColor
{
    BOOL useClearBackground = _settings.isCompactPanelsLayout;
    if (useClearBackground)
        _bottomBarView.backgroundColor = [UIColor clearColor];
    else
        _bottomBarView.backgroundColor =
            [WidgetPanelAppearanceResolver backgroundColorForPanel:WidgetsPanel.bottomPanel
                                                           appMode:_settings.applicationMode.get
                                                         nightMode:_settings.isAppMapNightMode];
}

- (void)updateWidgetPanelAppearanceColors
{
    _statusBarView.backgroundColor = [self getStatusBarBackgroundColor];
    [self updateBottomBarViewBackgroundColor];
    [self setNeedsStatusBarAppearanceUpdate];
}

- (void)updateBottomBarConstraints
{
    BOOL isLandscape = [OAUtilities isLandscape];
    CGFloat sideMargin = isLandscape ? -[OAUtilities getLeftMargin] : 0.0;
    self.bottomBarLeadingConstraint.constant = sideMargin + _baseBottomBarLeadingConstant;
    self.bottomBarTrailingConstraint.constant = sideMargin + _baseBottomBarTrailingConstant;
}

- (void)updateTopButtonsLayoutY
{
    OATargetPointType targetType = _mapPanelViewController.activeTargetType;
    BOOL isRouteTargetSelection = targetType == OATargetRouteStartSelection
        || targetType == OATargetRouteFinishSelection
        || targetType == OATargetRouteIntermediateSelection
        || targetType == OATargetHomeSelection
        || targetType == OATargetWorkSelection;
    BOOL hasSideToolbar = [OAUtilities isLandscape] && ![OAUtilities isIPad]
        && targetType != OATargetRoutePlanning
        && !isRouteTargetSelection
        && ![_mapPanelViewController isTopToolbarSearchVisible];
    BOOL contextMenuMode = self.contextMenuMode || _mapPanelViewController.suspendedPlanRouteController != nil;
    BOOL isTargetMode = _mapPanelViewController.activeTargetType == OATargetChangePosition;
    CGFloat baseMin = self.statusBarViewHeightConstraint.constant;
    CGFloat ctxToolbarH = 0.0;
    if (_mapPanelViewController.scrollableHudViewController)
        ctxToolbarH = [_mapPanelViewController.scrollableHudViewController getNavbarHeight];
    else if (isRouteTargetSelection || [_mapPanelViewController isTopToolbarActive])
        ctxToolbarH = [_mapPanelViewController getTargetToolbarHeight];
    
    BOOL isToolbarVisible = !_mapInfoController.weatherToolbarVisible && _toolbarViewController && _toolbarViewController.view.superview;
    BOOL isAllowToolbarsVisible = isToolbarVisible && ([_mapPanelViewController isTopToolbarSearchVisible] || [_mapPanelViewController isTopToolbarDiscountVisible]);
    CGFloat classicToolbarH = 0.0;
    if (isAllowToolbarsVisible)
        classicToolbarH = _toolbarViewController.view.frame.size.height;
    
    BOOL isBannerVisible = self.downloadMapWidget && [self.downloadMapWidget isVisible] && self.downloadMapWidget.alpha > 0.0;
    CGFloat bannerH = 0.0;
    if (isBannerVisible)
        bannerH = self.downloadMapWidget.frame.size.height + self.downloadMapWidget.shadowOffset;
    
    BOOL ignoreTopSidePanels = !hasSideToolbar && (contextMenuMode || isTargetMode || isAllowToolbarsVisible || (ctxToolbarH > baseMin));
    CGFloat extraTop = 0.0;
    if (!hasSideToolbar)
    {
        if (contextMenuMode || isTargetMode)
        {
            if (ctxToolbarH > baseMin)
                extraTop += ctxToolbarH - baseMin;
            if (isBannerVisible)
                extraTop += bannerH;
        }
        else if (isAllowToolbarsVisible)
        {
            extraTop += isBannerVisible ? bannerH : classicToolbarH;
        }
        else if (ctxToolbarH > baseMin)
        {
            extraTop += (ctxToolbarH - baseMin);
        }
    }
    
    if (self.mapHudLayout)
    {
        BOOL layoutChanged = _lastTopLayoutRef != self.mapHudLayout;
        BOOL needUpdate = !_isCacheValidForTop || layoutChanged || (ignoreTopSidePanels != _lastIgnoreAllPanels) || (extraTop != _lastExtraTop);
        if (needUpdate)
        {
            _isCacheValidForTop = YES;
            _lastTopLayoutRef = self.mapHudLayout;
            _lastIgnoreAllPanels = ignoreTopSidePanels;
            _lastExtraTop = extraTop;
            [self.mapHudLayout setExternalTopOverlay:extraTop ignorePanels:ignoreTopSidePanels];
        }
    }
}

- (BOOL)hasTopWidget
{
    return [_mapInfoController.topPanelController hasWidgets];
}

- (BOOL)hasBottomWidget
{
    return [_mapInfoController.bottomPanelController hasWidgets];
}

- (BOOL)hasLeftWidget
{
    return [_mapInfoController.leftPanelController hasWidgets];
}
- (BOOL)hasRightWidget
{
    return [_mapInfoController.rightPanelController hasWidgets];
}

- (void) updateBottomButtonsLayout
{
    BOOL isIpad = [OAUtilities isIPad];
    BOOL isLandscape = [OAUtilities isLandscape];
    BOOL contextMenu = self.contextMenuMode;
    OATargetPointType target = _mapPanelViewController.activeTargetType;
    BOOL isPlanRoute = target == OATargetRoutePlanning;
    BOOL hasScrollableHudVisible = _mapPanelViewController.scrollableHudViewController && _mapPanelViewController.scrollableHudViewController.view.superview;
    CGFloat viewHeight = 0.0;
    CGFloat toolbarHeight = 0.0;
    if (hasScrollableHudVisible)
    {
        OABaseScrollableHudViewController *scrollableHud = _mapPanelViewController.scrollableHudViewController;
        viewHeight = [self isSearchPlacesListVisible] ? [scrollableHud getViewHeight:EOADraggableMenuStateInitial] : [scrollableHud getViewHeight];
        toolbarHeight = [scrollableHud getToolbarHeight];
    }
    
    BOOL weatherVisible = _mapInfoController.weatherToolbarVisible;
    CGFloat bottomInset = self.view.safeAreaInsets.bottom;
    CGFloat extraBottom = 0.0;
    BOOL contextAffectsBottom = contextMenu && (!isLandscape || isPlanRoute);
    if (contextAffectsBottom && (!isIpad || isPlanRoute))
    {
        if (hasScrollableHudVisible)
        {
            extraBottom += MAX(0.f, viewHeight - bottomInset);
        }
        else
        {
            CGFloat targetH = [_mapPanelViewController getTargetMenuHeight];
            extraBottom += MAX(0.f, targetH - bottomInset);
        }
    }
    else if (!contextAffectsBottom && weatherVisible && !isLandscape)
    {
        extraBottom += MAX(0.f, self.weatherToolbar.frame.size.height - bottomInset);
    }
    
    BOOL ignoreBottomSidePanels = contextMenu || weatherVisible;
    BOOL layoutChanged = _lastBottomLayoutRef != self.mapHudLayout;
    BOOL needUpdate = !_isCacheValidForBottom || layoutChanged || (ignoreBottomSidePanels != _lastIgnoreBottomSidePanels) || (fabs(_lastExtraBottom - extraBottom) > 0.0);
    if (self.mapHudLayout && needUpdate)
    {
        _isCacheValidForBottom = YES;
        _lastBottomLayoutRef = self.mapHudLayout;
        _lastIgnoreBottomSidePanels = ignoreBottomSidePanels;
        _lastExtraBottom = extraBottom;
        [self.mapHudLayout setExternalBottomOverlay:extraBottom ignorePanels:ignoreBottomSidePanels];
    }
    if (self.mapHudLayout)
        [self resetToDefaultRulerLayout];
}

- (CGFloat) getHudMinTopOffset
{
    return self.statusBarViewHeightConstraint.constant;
}

- (CGFloat)hudTopOffset
{
    CGFloat contextMenuToolbarHeight = 0.;
    if (_mapPanelViewController.scrollableHudViewController)
        contextMenuToolbarHeight = [_mapPanelViewController.scrollableHudViewController getNavbarHeight];
    else if ([_mapPanelViewController isTopToolbarActive])
        contextMenuToolbarHeight = [_mapPanelViewController getTargetToolbarHeight];
    CGFloat offset = [self getHudMinTopOffset];
    if (![OAUtilities isLandscape] || [OAUtilities isIPad] || _mapPanelViewController.activeTargetType == OATargetRoutePlanning)
        offset = MAX(offset, contextMenuToolbarHeight);
    BOOL isToolbarAllowed = !_mapInfoController.weatherToolbarVisible;
    BOOL isToolbarVisible = isToolbarAllowed && _toolbarViewController && _toolbarViewController.view.superview;
    BOOL isTargetToHideVisible = _mapPanelViewController.activeTargetType == OATargetChangePosition;
    BOOL isTopWidgetsVisible = _mapInfoController.topPanelController && [_mapInfoController.topPanelController hasWidgets] && !isTargetToHideVisible;
    BOOL isLeftWidgetsVisible = _mapInfoController.leftPanelController && [_mapInfoController.leftPanelController hasWidgets];
    BOOL isMapDownloadVisible = [_downloadMapWidget isVisible] && _downloadMapWidget.alpha != 0;
    if (isMapDownloadVisible)
    {
        offset += _downloadMapWidget.frame.size.height + _downloadMapWidget.shadowOffset;
    }
    else if (!self.contextMenuMode && !_mapPanelViewController.suspendedPlanRouteController)
    {
        if (isTopWidgetsVisible && contextMenuToolbarHeight == 0. && !_settings.isCompactPanelsLayout)
            offset += self.topWidgetsViewHeightConstraint.constant;
        if (isToolbarVisible)
            offset += _toolbarViewController.view.frame.size.height;
        else if (isLeftWidgetsVisible)
            offset += self.leftWidgetsViewHeightConstraint.constant;
    }
    return offset;
}

- (CGFloat) getHudMinBottomOffset
{
    return self.bottomBarViewHeightConstraint.constant;
}

- (CGFloat) getHudBottomOffset
{
    CGFloat offset = [self getHudMinBottomOffset];
    BOOL isBottomWidgetsVisible = _mapInfoController.bottomPanelController && [_mapInfoController.bottomPanelController hasWidgets];
    CGFloat bottomWidgetsHeight = self.bottomWidgetsViewHeightConstraint.constant;
    
    if (isBottomWidgetsVisible)
        offset += bottomWidgetsHeight;

    return offset;
}

- (UIColor *) getStatusBarBackgroundColor
{
    BOOL isNight = _settings.isAppMapNightMode;
    UIColor *statusBarColor;
    if ([_mapPanelViewController isDashboardVisible])
        statusBarColor = UIColor.clearColor;
    else if (self.contextMenuMode && ![self isSearchPlacesListVisible])
        statusBarColor = isNight ? UIColor.clearColor : [UIColor colorWithWhite:1.0 alpha:0.5];
    else if (_downloadMapWidget.isVisible)
        statusBarColor = isNight ? UIColorFromRGB(nav_bar_night) : UIColorFromRGB(color_primary_table_background);
    else if (_toolbarViewController)
        statusBarColor = [_toolbarViewController getStatusBarColor];
    else if (_mapInfoController.topPanelController.hasLeadingMarkerBar)
        statusBarColor = UIColor.clearColor;
    else if (_mapInfoController.topPanelController && [_mapInfoController.topPanelController hasWidgets])
        statusBarColor = [WidgetPanelAppearanceResolver backgroundColorForPanel:WidgetsPanel.topPanel
                                                                        appMode:_settings.applicationMode.get
                                                                      nightMode:isNight];
    if (!statusBarColor)
        statusBarColor = isNight ? UIColor.blackColor : UIColor.whiteColor;
    return statusBarColor;
}

- (CGRect) getDownloadViewFrame
{
    CGFloat y = [self hudTopOffset] + kProgressViewTopMargin;
    UIView *topPanelView = _mapInfoController.topPanelController.viewIfLoaded;
    if ([_mapInfoController.topPanelController hasWidgets] && topPanelView.superview && !topPanelView.hidden && topPanelView.alpha > 0)
    {
        CGRect panelFrame = [topPanelView convertRect:topPanelView.bounds toView:self.view];
        y = MAX(y, CGRectGetMaxY(panelFrame) + kProgressViewTopMargin);
    }

    CGFloat leftMargin = self.view.safeAreaInsets.left + kButtonOffset;
    CGFloat rightMargin = self.view.safeAreaInsets.right + kButtonOffset;
    CGFloat availableWidth = CGRectGetWidth(self.view.bounds);
    CGRect frame = CGRectMake(leftMargin, y, MAX(0, availableWidth - leftMargin - rightMargin), 28.0);

    // Side panels may already be above the progress banner, including in Compact.
    // Only reserve horizontal space for views that actually overlap its row.
    UIView *leftPanelView = [_mapInfoController.leftPanelController hasWidgets] ? _mapInfoController.leftPanelController.viewIfLoaded : nil;
    UIView *rightPanelView = [_mapInfoController.rightPanelController hasWidgets] ? _mapInfoController.rightPanelController.viewIfLoaded : nil;
    NSMutableArray<UIView *> *viewsToAvoid = [NSMutableArray array];
    if (leftPanelView)
        [viewsToAvoid addObject:leftPanelView];
    if (rightPanelView)
        [viewsToAvoid addObject:rightPanelView];
    
    for (UIView *subview in self.view.subviews)
    {
        if ([subview isKindOfClass:OAHudButton.class])
            [viewsToAvoid addObject:subview];
    }
    
    for (UIView *view in viewsToAvoid)
    {
        if (!view.superview || view.hidden || view.alpha <= 0)
            continue;
        CGRect viewFrame = [view convertRect:view.bounds toView:self.view];
        if (!CGRectIntersectsRect(frame, viewFrame))
            continue;
        BOOL isOnRightSide = view == rightPanelView || (view != leftPanelView && [self.mapHudLayout isOnRightSide:viewFrame]);
        if (isOnRightSide)
            rightMargin = MAX(rightMargin, availableWidth - CGRectGetMinX(viewFrame) + kButtonOffset);
        else
            leftMargin = MAX(leftMargin, CGRectGetMaxX(viewFrame) + kButtonOffset);
    }

    return CGRectMake(leftMargin, y, MAX(0, availableWidth - leftMargin - rightMargin), frame.size.height);
}

- (CGRect) getRoutingProgressViewFrame
{
    CGFloat y;
    if (_downloadView)
        y = _downloadView.frame.origin.y + _downloadView.frame.size.height;
    else
        y = [self hudTopOffset];
    
    return CGRectMake(self.view.bounds.size.width / 2.0 - 50.0, y + kProgressViewTopMargin, 100.0, 20.0);
}

- (void)updateCurrentLocationAddress
{
    dispatch_async(_locationAddressQueue, ^{
        if (UIAccessibilityIsVoiceOverRunning())
        {
            CLLocation *currentLocation = _app.locationServices.lastKnownLocation;
            if (currentLocation)
            {
                if (!_previousLocation || [currentLocation distanceFromLocation:_previousLocation] > kDistanceMeters)
                {
                    _previousLocation = currentLocation;
                    uint64_t requestId;
                    @synchronized (self)
                    {
                        requestId = ++_locationAddressRequestId;
                    }
                    [OAReverseGeocoder.instance lookupAddressAtLat:currentLocation.coordinate.latitude
                                                               lon:currentLocation.coordinate.longitude
                                                          objectId:0
                                                        completion:^(NSString *positionAddress) {
                        @synchronized (self)
                        {
                            if (requestId == _locationAddressRequestId)
                                _mapModeButton.accessibilityValue = positionAddress.length > 0 ? positionAddress : OALocalizedString(@"shared_string_location_unknown");
                        }
                    }];
                }
            }
        }
    });
}

#pragma mark - debug

- (void) onDownloadTaskProgressChanged:(id<OAObservableProtocol>)observer withKey:(id)key andValue:(id)value
{
    id<OADownloadTask> task = key;
    
    // Skip all downloads that are not resources
    if (![task.key hasPrefix:@"resource:"])
        return;
    
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self.isViewLoaded || self.view.window == nil || _app.isInBackgroundOnDevice)
            return;
        
        if (!_downloadView)
        {
            self.downloadView = [[OADownloadProgressView alloc] initWithFrame:[self getDownloadViewFrame]];
            _downloadView.alpha = self.contextMenuMode ? 0. : 1.;
            _downloadView.autoresizingMask = UIViewAutoresizingFlexibleWidth;

            _downloadView.layer.cornerRadius = 5.0;
            [_downloadView.layer setShadowColor:[UIColor blackColor].CGColor];
            [_downloadView.layer setShadowOpacity:0.3];
            [_downloadView.layer setShadowRadius:2.0];
            [_downloadView.layer setShadowOffset:CGSizeMake(0.0, 0.0)];
            
            _downloadView.startStopButtonView.hidden = YES;
            CGRect frame = _downloadView.progressBarView.frame;
            frame.origin.y = 20.0;
            frame.size.width = _downloadView.frame.size.width - 16.0;
            _downloadView.progressBarView.frame = frame;

            frame = _downloadView.titleView.frame;
            frame.origin.y = 3.0;
            frame.size.width = _downloadView.frame.size.width - 16.0;
            _downloadView.titleView.frame = frame;
            
            [self.view insertSubview:self.downloadView aboveSubview:self.searchButton];
        }
        
        if (![_downloadView.titleView.text isEqualToString:task.title])
            [_downloadView setTitle: task.title];
        
        [self.downloadView setProgress:[value floatValue]];
        
    });
}

- (void) onDownloadTaskFinished:(id<OAObservableProtocol>)observer withKey:(id)key andValue:(id)value
{
    id<OADownloadTask> task = key;
    
    // Skip all downloads that are not resources
    if (![task.key hasPrefix:@"resource:"])
        return;
    
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self.isViewLoaded)
            return;
        
        OADownloadProgressView *download = self.downloadView;
        self.downloadView  = nil;
        if (_app.isInBackgroundOnDevice)
        {
            [download removeFromSuperview];
        }
        else
        {
            [UIView animateWithDuration:.3 animations:^{
                download.alpha = 0.0;
            } completion:^(BOOL finished) {
                [download removeFromSuperview];
            }];
        }
    });
}

- (BOOL)isSearchPlacesListVisible
{
    return [_mapPanelViewController.scrollableHudViewController isKindOfClass:SearchPlacesOnMapViewController.class];
}

- (BOOL)isTopControlsVisible
{
    return _hudButtonsVisible && ![_mapPanelViewController isTargetBackButtonVisible];
}

- (void) updateTopControlsVisibility:(BOOL)animated
{
    BOOL isDashboardVisible = [_mapPanelViewController isDashboardVisible];
    BOOL isRouteInfoVisible = [_mapPanelViewController isRouteInfoVisible];
    BOOL isWeatherToolbarVisible = _mapInfoController.weatherToolbarVisible;
    BOOL isScrollableHudVisible = _mapPanelViewController.scrollableHudViewController != nil || _mapPanelViewController.prevScrollableHudViewController != nil;
    BOOL isTopPanelVisible = _mapInfoController.topPanelController && [_mapInfoController.topPanelController hasWidgets];
    BOOL isLeftPanelVisible = [self hasLeftWidget];
    BOOL isRightPanelVisible = [self hasRightWidget];
    BOOL contextMenuMode = self.contextMenuMode && ![self isSearchPlacesListVisible];
    BOOL isPlanRouteFullscreen = _mapPanelViewController.activeTargetType == OATargetRoutePlanning
        && _mapPanelViewController.scrollableHudViewController
        && _mapPanelViewController.scrollableHudViewController.currentState == EOADraggableMenuStateFullScreen;
    BOOL isTargetToHideVisible = _mapPanelViewController.activeTargetType == OATargetGPX
        || _mapPanelViewController.activeTargetType == OATargetWeatherLayerSettings
        || _mapPanelViewController.activeTargetType == OATargetRouteLineAppearance
        || _mapPanelViewController.activeTargetType == OATargetTerrainParametersSettings
        || _mapPanelViewController.activeTargetType == OATargetMapModeParametersSettings
        || _mapPanelViewController.activeTargetType == OATargetRouteDetails
        || _mapPanelViewController.activeTargetType == OATargetRouteDetailsGraph
        || _mapPanelViewController.activeTargetType == OATargetProfileAppearanceIconSizeSettings
        || _mapPanelViewController.activeTargetType == OATargetWidgetPanelAppearanceSettings
        || isPlanRouteFullscreen;
    BOOL isInContextMenuVisible = contextMenuMode && !isTargetToHideVisible;
    BOOL isTargetBackButtonVisible = [_mapPanelViewController isTargetBackButtonVisible];
    BOOL isToolbarAllowed = !contextMenuMode && !isDashboardVisible && !isWeatherToolbarVisible;
    BOOL isToolbarVisible = isToolbarAllowed && _toolbarViewController && _toolbarViewController.view.superview;
    BOOL isAllowToolbarsVisible = (isToolbarVisible && ([_mapPanelViewController isTopToolbarSearchVisible] || [_mapPanelViewController isTopToolbarDiscountVisible]));
    BOOL isButtonsVisible = isToolbarVisible ? isAllowToolbarsVisible
        : (isInContextMenuVisible || (!isWeatherToolbarVisible && !isDashboardVisible && !isRouteInfoVisible && !isTargetToHideVisible));
    BOOL isPanelAllowed = isButtonsVisible && !contextMenuMode && !isScrollableHudVisible && _mapPanelViewController.activeTargetType != OATargetChangePosition;
    _hudButtonsVisible = isButtonsVisible;
    if (isRouteInfoVisible || contextMenuMode)
        _statusBarView.alpha = 0.;

    void (^mainBlock)(void) = ^{
        _statusBarView.alpha = !isRouteInfoVisible && !contextMenuMode && (isTopPanelVisible || isToolbarVisible) ? 1. : 0.;
        _mapSettingsButton.alpha = [self shouldShowConfigureMap] && isButtonsVisible && !isTargetBackButtonVisible ? 1. : 0.;
        BOOL showCompassButton = [self shouldShowCompass] && isButtonsVisible;
        _compassButton.alpha = showCompassButton ? 1. : 0.;
        if (showCompassButton)
            _compassButton.hidden = NO;

        _searchButton.alpha = [self shouldShowSearch] && isButtonsVisible && !isTargetBackButtonVisible ? 1. : 0.;
        _downloadView.alpha = isButtonsVisible && !contextMenuMode ? 1. : 0.;
        
        if (_toolbarViewController && _toolbarViewController.view.superview)
            _toolbarViewController.view.alpha = isToolbarAllowed ? 1. : 0.;
        if (self.mapInfoController.topPanelController.parentViewController == self)
        {
            self.mapInfoController.topPanelController.view.alpha = !isTopPanelVisible || !isPanelAllowed || isToolbarVisible ? 0. : 1.;
            [self.middleWidgetsView showShadow:self.mapInfoController.topPanelController.view.alpha == 1.];
        }
        if (self.mapInfoController.leftPanelController.parentViewController == self)
        {
            self.mapInfoController.leftPanelController.view.alpha = isWeatherToolbarVisible || !isLeftPanelVisible || !isPanelAllowed || isToolbarVisible ? 0. : 1.;
            [self.leftWidgetsView showShadow:self.mapInfoController.leftPanelController.view.alpha == 1.];
        }
        if (self.mapInfoController.rightPanelController.parentViewController == self)
        {
            self.mapInfoController.rightPanelController.view.alpha = isWeatherToolbarVisible ? 1. : !isRightPanelVisible || !isPanelAllowed || isToolbarVisible ? 0. : 1.;
            [self.rightWidgetsView showShadow:self.mapInfoController.rightPanelController.view.alpha == 1.];
        }
        if (self.downloadMapWidget)
            self.downloadMapWidget.alpha = isButtonsVisible ? 1. : 0.;
        
        [self updateTopButtonsLayoutY];

    };

    void (^completionBlock)(BOOL) = ^(BOOL finished) {

        _statusBarView.userInteractionEnabled = _statusBarView.alpha > 0.;
        _mapSettingsButton.userInteractionEnabled = _mapSettingsButton.alpha > 0.;
        _compassButton.userInteractionEnabled = _compassButton.alpha > 0.;
        _searchButton.userInteractionEnabled = _searchButton.alpha > 0.;
        _downloadView.userInteractionEnabled = _downloadView.alpha > 0.;

        if (self.mapInfoController.topPanelController.parentViewController == self)
            self.mapInfoController.topPanelController.view.userInteractionEnabled = self.mapInfoController.topPanelController.view.alpha > 0.;
        if (self.mapInfoController.leftPanelController.parentViewController == self)
            self.mapInfoController.leftPanelController.view.userInteractionEnabled = self.mapInfoController.leftPanelController.view.alpha > 0.;
        if (self.mapInfoController.rightPanelController.parentViewController == self)
            self.mapInfoController.rightPanelController.view.userInteractionEnabled = self.mapInfoController.rightPanelController.view.alpha > 0.;
        if (self.downloadMapWidget)
            self.downloadMapWidget.userInteractionEnabled = self.downloadMapWidget.alpha > 0.;

    };

    if (animated)
    {
        [UIView animateWithDuration:.3 animations:mainBlock completion:completionBlock];
    }
    else
    {
        mainBlock();
        completionBlock(YES);
    }
}

- (void) updateBottomControlsVisibility:(BOOL)animated
{
    BOOL isDashboardVisible = [_mapPanelViewController isDashboardVisible];
    BOOL isRouteInfoVisible = [_mapPanelViewController isRouteInfoVisible];
    BOOL isWeatherToolbarVisible = _mapInfoController.weatherToolbarVisible;
    BOOL isScrollableHudVisible = _mapPanelViewController.scrollableHudViewController != nil || _mapPanelViewController.prevScrollableHudViewController != nil;
    BOOL isScrollableHudAllowed = _mapPanelViewController.activeTargetType == OATargetMapModeParametersSettings;
    BOOL isTargetMultiMenuViewVisible = [_mapPanelViewController isTargetMultiMenuViewVisible];
    BOOL isBottomPanelVisible = _mapInfoController.bottomPanelController && [_mapInfoController.bottomPanelController hasWidgets];
    BOOL isPlanRouteFullscreen = _mapPanelViewController.activeTargetType == OATargetRoutePlanning
        && _mapPanelViewController.scrollableHudViewController
        && _mapPanelViewController.scrollableHudViewController.currentState == EOADraggableMenuStateFullScreen;
    BOOL isAllHidden = _mapPanelViewController.activeTargetType == OATargetRouteLineAppearance
        || _mapPanelViewController.activeTargetType == OATargetProfileAppearanceIconSizeSettings
        || _mapPanelViewController.activeTargetType == OATargetWidgetPanelAppearanceSettings
        || isPlanRouteFullscreen;
    BOOL isTargetToHideVisible = _mapPanelViewController.activeTargetType == OATargetChangePosition
        || _mapPanelViewController.activeTargetType == OATargetRouteLineAppearance;
    BOOL isToolbarAllowed = !self.contextMenuMode && !isDashboardVisible & !isTargetMultiMenuViewVisible && !isWeatherToolbarVisible;
    BOOL isToolbarVisible = isToolbarAllowed && _toolbarViewController && _toolbarViewController.view.superview;
    BOOL isAllowToolbarsVisible = isToolbarVisible;
    BOOL visible = isToolbarVisible ? isAllowToolbarsVisible
        : !self.contextMenuMode && !isWeatherToolbarVisible && !isScrollableHudVisible && !isDashboardVisible && !isRouteInfoVisible && !isTargetMultiMenuViewVisible && !isTargetToHideVisible;
    BOOL isZoomMapModeVisible = (!isDashboardVisible || isScrollableHudAllowed) && !isRouteInfoVisible && !isTargetMultiMenuViewVisible;

    void (^mainBlock)(void) = ^{

        _bottomBarView.alpha = visible && isBottomPanelVisible ? 1.0 : 0.0;
        BOOL optionsMenuButtonVisible = visible;
        _optionsMenuButton.alpha = [self shouldShowMenu] && optionsMenuButtonVisible ? 1. : 0.;
        BOOL zoomButtonsVisible = isToolbarVisible ? isAllowToolbarsVisible : (isZoomMapModeVisible && !isAllHidden);
        _zoomInButton.alpha = [self shouldShowZoomIn] && zoomButtonsVisible ? 1. : 0.;
        _zoomOutButton.alpha = [self shouldShowZoomOut] && zoomButtonsVisible ? 1. : 0.;
        BOOL mapModeButtonVisible = isToolbarVisible ? isAllowToolbarsVisible : (isZoomMapModeVisible && !isAllHidden);
        _mapModeButton.alpha = [self shouldShowMyLocation] && mapModeButtonVisible ? 1. : 0.;
        BOOL driveModeButtonVisible = visible;
        _driveModeButton.alpha = [self shouldShowNavigation] && driveModeButtonVisible ? 1. : 0.;
        _rulerLabel.alpha = (self.contextMenuMode && !isScrollableHudVisible) || isAllHidden || (isDashboardVisible && !isScrollableHudAllowed) ? 0. : 1.;

        if (self.mapInfoController.bottomPanelController.parentViewController == self)
            self.mapInfoController.bottomPanelController.view.alpha = visible && isBottomPanelVisible && (!isToolbarVisible || isAllowToolbarsVisible) ? 1. : 0.;
        [self updateBottomContolMarginsForHeight];
    };

    void (^completionBlock)(BOOL) = ^(BOOL finished) {

        _bottomBarView.userInteractionEnabled = _bottomBarView.alpha > 0.;
        _optionsMenuButton.userInteractionEnabled = _optionsMenuButton.alpha > 0.;
        _zoomInButton.userInteractionEnabled = _zoomInButton.alpha > 0.;
        _zoomOutButton.userInteractionEnabled = _zoomOutButton.alpha > 0.;
        _mapModeButton.userInteractionEnabled = _mapModeButton.alpha > 0.;
        _driveModeButton.userInteractionEnabled = _driveModeButton.alpha > 0.;

        if (self.mapInfoController.bottomPanelController.parentViewController == self)
            self.mapInfoController.bottomPanelController.view.userInteractionEnabled = self.mapInfoController.bottomPanelController.view.alpha > 0.;

    };

    if (animated)
    {
        [UIView animateWithDuration:.3 animations:mainBlock completion:completionBlock];
    }
    else
    {
        mainBlock();
        completionBlock(YES);
    }
}

- (void) updateBottomContolMarginsForHeight
{
    CGFloat bottomOffset = [self getBottomHudOffset];
    if ([OAUtilities isLandscape])
    {
        _weatherLayersButton.frame = CGRectMake(CGRectGetMaxX(_weatherToolbar.frame) + 20, bottomOffset - _weatherLayersButton.bounds.size.height, _weatherLayersButton.bounds.size.width, _weatherLayersButton.bounds.size.height);
        
        _weatherContoursButton.frame = CGRectMake(CGRectGetMaxX(_weatherToolbar.frame) + 20, CGRectGetMinY(_weatherLayersButton.frame) - 64, _weatherContoursButton.bounds.size.width, _weatherContoursButton.bounds.size.height);
    }
    else
    {
        _weatherLayersButton.frame = CGRectMake([self getExtraScreenOffset], bottomOffset - _weatherLayersButton.bounds.size.height - (_mapInfoController.weatherToolbarVisible ? 0. : (kButtonOffset + _optionsMenuButton.bounds.size.height)), _weatherLayersButton.bounds.size.width, _weatherLayersButton.bounds.size.height);
        
        _weatherContoursButton.frame = CGRectMake([self getExtraScreenOffset], bottomOffset - _weatherLayersButton.bounds.size.height - 64 - (_mapInfoController.weatherToolbarVisible ? 0. : (kButtonOffset + _optionsMenuButton.bounds.size.height)), _weatherContoursButton.bounds.size.width, _weatherContoursButton.bounds.size.height);
    }
    
    [self updateBottomButtonsLayout];
}

- (CGFloat) getBottomHudOffset
{
    BOOL isLandscape = [OAUtilities isLandscape];
    BOOL isScrollableHudVisible = _mapPanelViewController.scrollableHudViewController && _mapPanelViewController.scrollableHudViewController.view.superview;
    CGFloat bottomOffset = DeviceScreenHeight - kButtonOffset;
    BOOL isIPad = [OAUtilities isIPad];
    BOOL isPlanRoute = _mapPanelViewController.activeTargetType == OATargetRoutePlanning;
    BOOL isIPadAllowed = isPlanRoute;
    if (self.contextMenuMode && (!isLandscape || isIPadAllowed))
    {
        CGFloat contextMenuHeight = 0.;
        if (!isIPad || isIPadAllowed)
        {
            if (_mapPanelViewController.scrollableHudViewController && _mapPanelViewController.scrollableHudViewController.view.superview)
            {
                contextMenuHeight = [_mapPanelViewController.scrollableHudViewController getViewHeight];
            }
            else
            {
                contextMenuHeight = [_mapPanelViewController getTargetMenuHeight];
            }
        }
        bottomOffset -= contextMenuHeight;
    }
    else
    {
        if (_mapInfoController.weatherToolbarVisible && !isLandscape)
            bottomOffset -= self.weatherToolbar.frame.size.height;
        else if (self.contextMenuMode ? !isScrollableHudVisible : (_mapInfoController.bottomPanelController && [_mapInfoController.bottomPanelController hasWidgets]))
            bottomOffset -= self.contextMenuMode || isLandscape || [OAUtilities isIPad] ? [self getHudMinBottomOffset] : [self getHudBottomOffset];
        else
            bottomOffset -= [self getHudMinBottomOffset];
    }
    return bottomOffset;
}

- (void) onLastMapSourceChanged
{
    dispatch_async(dispatch_get_main_queue(), ^{
        if (![self isViewLoaded])
            return;
        
        [self updateMapSettingsButton];
        [self updateMapModeButton];
        [self updateCompassButton];
        [self updateMapButtonsVisibilityAndAppearance];
    });
}

- (void) updateMapSettingsButton
{
    OAApplicationMode *mode = [_settings.applicationMode get];
    UIImage *storedIconImage = [[[OAMapButtonsHelper sharedInstance] getConfigureMapButtonState] previewIcon];
    [_mapSettingsButton setImage:storedIconImage forState:UIControlStateNormal];
    _mapSettingsButton.tintColorDay = [mode getProfileColor];
    _mapSettingsButton.tintColorNight = [mode getProfileColor];
    [_mapSettingsButton updateColorsForPressedState:NO];
    [self updateMapSettingsButtonAccessibilityValue];
}

- (void) updateMapSettingsButtonAccessibilityValue
{
    NSString *stringKey = [_settings.applicationMode get].stringKey;
    
    if ([stringKey isEqualToString:@"default"])
        _mapSettingsButton.accessibilityValue = OALocalizedString(@"app_mode_default");
    else if ([stringKey isEqualToString:@"car"])
        _mapSettingsButton.accessibilityValue = OALocalizedString(@"app_mode_car");
    else if ([stringKey isEqualToString:@"bicycle"])
        _mapSettingsButton.accessibilityValue = OALocalizedString(@"app_mode_bicycle");
    else if ([stringKey isEqualToString:@"pedestrian"])
        _mapSettingsButton.accessibilityValue = OALocalizedString(@"app_mode_pedestrian");
    else if ([stringKey isEqualToString:@"public_transport"])
        _mapSettingsButton.accessibilityValue = OALocalizedString(@"poi_filter_public_transport");
    else if ([stringKey isEqualToString:@"aircraft"])
        _mapSettingsButton.accessibilityValue = OALocalizedString(@"app_mode_aircraft");
    else if ([stringKey isEqualToString:@"truck"])
        _mapSettingsButton.accessibilityValue = OALocalizedString(@"app_mode_truck");
    else if ([stringKey isEqualToString:@"motorcycle"])
        _mapSettingsButton.accessibilityValue = OALocalizedString(@"app_mode_motorcycle");
    else if ([stringKey isEqualToString:@"moped"])
        _mapSettingsButton.accessibilityValue = OALocalizedString(@"app_mode_moped");
    else if ([stringKey isEqualToString:@"boat"])
        _mapSettingsButton.accessibilityValue = OALocalizedString(@"app_mode_boat");
    else if ([stringKey isEqualToString:@"ski"])
        _mapSettingsButton.accessibilityValue = OALocalizedString(@"app_mode_skiing");
    else if ([stringKey isEqualToString:@"horse"])
        _mapSettingsButton.accessibilityValue = OALocalizedString(@"horseback_riding");
    else if ([stringKey isEqualToString:@"train"])
        _mapSettingsButton.accessibilityValue = OALocalizedString(@"app_mode_train");
    else
        _mapSettingsButton.accessibilityValue = OALocalizedString(@"profile_type_user_string");
}

- (void) enterContextMenuMode
{
    if (!self.contextMenuMode)
        self.contextMenuMode = YES;
    _statusBarView.alpha = 0.;
    _statusBarView.userInteractionEnabled = NO;
    _downloadView.alpha = 0.;
    _downloadView.userInteractionEnabled = NO;
    [self updateMapModeButton];
}

- (void) restoreFromContextMenuMode
{
    if (self.contextMenuMode)
    {
        self.contextMenuMode = NO;
        [self updateMapModeButton];
        [self updateControlsLayout:YES];
    }
}

- (void) onRoutingProgressChanged:(int)progress
{
    dispatch_async(dispatch_get_main_queue(), ^{
        
        if (!self.isViewLoaded || self.view.window == nil)
            return;
        
        if (!_routingProgressView)
        {
            _routingProgressView = [[OARoutingProgressView alloc] initWithFrame:[self getRoutingProgressViewFrame]];
            [self.view insertSubview:_routingProgressView aboveSubview:self.searchButton];
        }
        
        [_routingProgressView setProgress:(double)progress / 100.0];
    });
}

- (void) onRoutingProgressFinished
{
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self.isViewLoaded)
            return;
        
        OARoutingProgressView *progress = _routingProgressView;
        _routingProgressView  = nil;
        [UIView animateWithDuration:.3 animations:^{
            progress.alpha = 0.0;
        } completion:^(BOOL finished) {
            [progress removeFromSuperview];
        }];
    });
}

- (void) updateRouteButton:(BOOL)routePlanningMode followingMode:(BOOL)followingMode
{
    UIImage *navigationIconImage = [[[OAMapButtonsHelper sharedInstance] getNavigationModeButtonState] previewIcon];
    if (followingMode)
    {
        [_driveModeButton setImage:[navigationIconImage imageFlippedForRightToLeftLayoutDirection] forState:UIControlStateNormal];
        _driveModeButton.tintColorDay = [UIColor colorNamed:ACColorNameMapButtonIconColorActive].light;
        _driveModeButton.tintColorNight = [UIColor colorNamed:ACColorNameMapButtonIconColorActive].dark;
        _driveModeButton.accessibilityValue = OALocalizedString(@"simulate_in_progress");
    }
    else if (routePlanningMode)
    {
        [_driveModeButton setImage:[navigationIconImage imageFlippedForRightToLeftLayoutDirection] forState:UIControlStateNormal];
        _driveModeButton.tintColorDay = [UIColor colorNamed:ACColorNameMapButtonIconColorActive].light;
        _driveModeButton.tintColorNight = [UIColor colorNamed:ACColorNameMapButtonIconColorActive].dark;
        _driveModeButton.accessibilityValue = OALocalizedString(@"simulate_in_progress");
    }
    else
    {
        [_driveModeButton setImage:[navigationIconImage imageFlippedForRightToLeftLayoutDirection] forState:UIControlStateNormal];
        _driveModeButton.tintColorDay = [UIColor colorNamed:ACColorNameMapButtonIconColorDefault].light;
        _driveModeButton.tintColorNight = [UIColor colorNamed:ACColorNameMapButtonIconColorDefault].dark;
        _driveModeButton.accessibilityValue = nil;
    }

    [_driveModeButton updateColorsForPressedState:NO];
}

- (void) recreateAllControls
{
    [_mapInfoController recreateAllControls];
}

- (void) recreateControls
{
    [_mapInfoController recreateControls];
}

- (void) updateInfo
{
    [_mapInfoController updateInfo];
}

#pragma mark - OAMapInfoControllerProtocol

- (void)widgetsLayoutDidChange:(BOOL)animated
{
    NSTimeInterval now = CACurrentMediaTime();
    NSTimeInterval elapsed = now - _lastWidgetsUpdateTime;
    if (elapsed >= kWidgetsUpdateFrameInterval)
    {
        [self coalescedWidgetsUpdate:@(animated)];
    }
    else
    {
        NSTimeInterval delay = kWidgetsUpdateFrameInterval - elapsed;
        [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(coalescedWidgetsUpdate:) object:nil];
        [self performSelector:@selector(coalescedWidgetsUpdate:) withObject:@(animated) afterDelay:delay];
    }
}

- (void)coalescedWidgetsUpdate:(NSNumber *)animatedNumber
{
    _lastWidgetsUpdateTime = CACurrentMediaTime();
    [self.view layoutIfNeeded];
    [self updateControlsLayout:animatedNumber.boolValue];
    [_mapHudLayout updateButtons];
}

#pragma mark - UIGestureRecognizerDelegate

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldReceiveTouch:(UITouch *)touch
{
    return YES;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer
    shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)otherGestureRecognizer
{
    return YES;
}

@end
