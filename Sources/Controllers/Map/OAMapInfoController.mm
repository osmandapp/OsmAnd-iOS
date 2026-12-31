//
//  OAMapInfoController.m
//  OsmAnd
//
//  Created by Alexey Kulish on 08/10/2017.
//  Copyright © 2017 OsmAnd. All rights reserved.
//

#import "OAMapInfoController.h"
#import "OAMapHudViewController.h"
#import "OsmAndApp.h"
#import "OALocationServices.h"
#import "OARootViewController.h"
#import "OAMapViewController.h"
#import "OAMapPanelViewController.h"
#import "OARoutingHelper.h"
#import "Localization.h"
#import "OAAutoObserverProxy.h"
#import "OAColors.h"
#import "OADayNightHelper.h"
#import "OASizes.h"
#import "OATextInfoWidget.h"
#import "OAMapWidgetRegistry.h"
#import "OAMapWidgetRegInfo.h"
#import "OAMapInfoWidgetsFactory.h"
#import "OANextTurnWidget.h"
#import "OALanesControl.h"
#import "OATopTextView.h"
#import "OAAlarmWidget.h"
#import "OARulerWidget.h"
#import "OATimeWidgetState.h"
#import "OABearingWidgetState.h"
#import "OACompassRulerWidgetState.h"
#import "OAToolbarViewController.h"
#import "OADownloadMapWidget.h"
#import "OAWeatherToolbar.h"
#import "OAWeatherPlugin.h"
#import "OACompassModeWidgetState.h"
#import "OAFloatingButtonsHudViewController.h"
#import "OAMapLayers.h"
#import "OAWeatherLayerSettingsViewController.h"
#import "OASunriseSunsetWidget.h"
#import "OASunriseSunsetWidgetState.h"
#import "OAAltitudeWidget.h"
#import "OAMapRendererView.h"
#import "OAApplicationMode.h"
#import "OAAppSettings.h"
#import "OsmAnd_Maps-Swift.h"
#import "GeneratedAssetSymbols.h"
#import "OAWeatherHelper.h"
#import "OAMapStyleSettings.h"
#import "OAObservable.h"
#import "OAIAPHelper.h"
#import "OsmAndSharedWrapper.h"

#define kWidgetsTopPadding 10.0
static const CGFloat kCompactPortraitPanelWidthRatio = 0.5;

@implementation OATextState
@end

@interface OAMapInfoController () <OAWeatherLayerSettingsDelegate, OAWidgetPanelDelegate>

@property (strong, nonatomic) IBOutlet NSLayoutConstraint *speedometerTopConstraint;
@property (strong, nonatomic) IBOutlet NSLayoutConstraint *speedometerLeftConstraint;
@property (strong, nonatomic) IBOutlet NSLayoutConstraint *speedometerHeightConstraint;

@end

@implementation OAMapInfoController
{
    OAMapHudViewController __weak *_mapHudViewController;

    OAMapWidgetRegistry *_mapWidgetRegistry;
    BOOL _expanded;
    BOOL _isBordersOfDownloadedMaps;
    OADownloadMapWidget *_downloadMapWidget;
    OAWeatherToolbar *_weatherToolbar;
    WeatherNavigationBarView *_weatherNavigationBarView;
    OAAlarmWidget *_alarmControl;
    OARulerWidget *_rulerControl;
    
    SpeedometerView *_speedometerView;

    OAAppSettings *_settings;
    OADayNightHelper *_dayNightHelper;
    OAAutoObserverProxy* _framePreparedObserver;
    OAAutoObserverProxy* _locationUpdateObserver;
    OAAutoObserverProxy* _headingUpdateObserver;
    OAAutoObserverProxy* _mapZoomObserver;
    OAAutoObserverProxy* _mapSourceUpdatedObserver;

    NSTimeInterval _lastUpdateTime;
    int _themeId;
    BOOL _customWidgetBackgroundAvailable;
    BOOL _updateInfoPending;
    ScreenLayoutMode _widgetsScreenLayoutMode;

    NSArray<OABaseWidgetView *> *_widgetsToUpdate;
    NSTimer *_framePreparedTimer;
    ShadowPathView *_topShadowContainerView;
    ShadowPathView *_bottomShadowContainerView;
}

- (void)configureShadowForWidget:(UIView *)view
                   containerView:(ShadowPathView *)containerView
                             top:(BOOL)top
{
    WidgetsPanel *panel = top ? WidgetsPanel.topPanel : WidgetsPanel.bottomPanel;
    if ([self isPanelBackgroundTransparent:panel])
        containerView.direction = ShadowPathDirectionClear;
    else
        containerView.direction = top ? ShadowPathDirectionBottom : ShadowPathDirectionTop;
    containerView.translatesAutoresizingMaskIntoConstraints = NO;
    [view insertSubview:containerView atIndex:0];
        
    [NSLayoutConstraint activateConstraints:@[
        [containerView.leftAnchor constraintEqualToAnchor:view.leftAnchor],
        [containerView.rightAnchor constraintEqualToAnchor:view.rightAnchor],
        [containerView.topAnchor constraintEqualToAnchor:view.topAnchor],
        [containerView.bottomAnchor constraintEqualToAnchor:view.bottomAnchor]
    ]];
}

- (void)updateLayout
{
    [self layoutWidgets];
    [self execOnDraw];
}

- (instancetype) initWithHudViewController:(OAMapHudViewController *)mapHudViewController
{
    self = [super init];
    if (self)
    {
        _settings = [OAAppSettings sharedManager];
        _dayNightHelper = [OADayNightHelper instance];

        _mapHudViewController = mapHudViewController;
        _topPanelController = [[OAWidgetPanelViewController alloc] initWithHorizontal:YES];
        _topPanelController.delegate = self;
        _topPanelController.specialPanelController = [[OAWidgetPanelViewController alloc] initWithHorizontal:YES special:YES];
        _topPanelController.specialPanelController.delegate = self;
        _leftPanelController = [[OAWidgetPanelViewController alloc] init];
        _leftPanelController.delegate = self;
        _bottomPanelController = [[OAWidgetPanelViewController alloc] initWithHorizontal:YES];
        _bottomPanelController.delegate = self;
        _rightPanelController = [[OAWidgetPanelViewController alloc] init];
        _rightPanelController.delegate = self;
        _mapHudViewController.view.clipsToBounds = NO;
        
        [mapHudViewController addChildViewController:_topPanelController];
        [mapHudViewController addChildViewController:_topPanelController.specialPanelController];
        [mapHudViewController addChildViewController:_leftPanelController];
        [mapHudViewController addChildViewController:_bottomPanelController];
        [mapHudViewController addChildViewController:_rightPanelController];

        [mapHudViewController.topWidgetsView addSubview:_topPanelController.view];
        [mapHudViewController.middleWidgetsView addSubview:_topPanelController.specialPanelController.view];
        [mapHudViewController.leftWidgetsView addSubview:_leftPanelController.view];
        [mapHudViewController.bottomWidgetsView addSubview:_bottomPanelController.view];
        [mapHudViewController.rightWidgetsView addSubview:_rightPanelController.view];

        _topPanelController.view.translatesAutoresizingMaskIntoConstraints = NO;
        _topPanelController.specialPanelController.view.translatesAutoresizingMaskIntoConstraints = NO;
        _leftPanelController.view.translatesAutoresizingMaskIntoConstraints = NO;
        _bottomPanelController.view.translatesAutoresizingMaskIntoConstraints = NO;
        _rightPanelController.view.translatesAutoresizingMaskIntoConstraints = NO;

        [NSLayoutConstraint activateConstraints:@[
            [_topPanelController.view.topAnchor constraintEqualToAnchor:mapHudViewController.topWidgetsView.topAnchor constant:0.],
            [_topPanelController.view.leftAnchor constraintEqualToAnchor:mapHudViewController.topWidgetsView.leftAnchor constant:0.],
            [_topPanelController.view.bottomAnchor constraintEqualToAnchor:mapHudViewController.topWidgetsView.bottomAnchor constant:0.],
            [_topPanelController.view.rightAnchor constraintEqualToAnchor:mapHudViewController.topWidgetsView.rightAnchor constant:0.],

            [_topPanelController.specialPanelController.view.topAnchor constraintEqualToAnchor:mapHudViewController.middleWidgetsView.topAnchor constant:0.],
            [_topPanelController.specialPanelController.view.leftAnchor constraintEqualToAnchor:mapHudViewController.middleWidgetsView.leftAnchor constant:0.],
            [_topPanelController.specialPanelController.view.bottomAnchor constraintEqualToAnchor:mapHudViewController.middleWidgetsView.bottomAnchor constant:0.],
            [_topPanelController.specialPanelController.view.rightAnchor constraintEqualToAnchor:mapHudViewController.middleWidgetsView.rightAnchor constant:0.],

            [_leftPanelController.view.topAnchor constraintEqualToAnchor:mapHudViewController.leftWidgetsView.topAnchor constant:0.],
            [_leftPanelController.view.leftAnchor constraintEqualToAnchor:mapHudViewController.leftWidgetsView.leftAnchor constant:0.],
            [_leftPanelController.view.bottomAnchor constraintEqualToAnchor:mapHudViewController.leftWidgetsView.bottomAnchor constant:0.],
            [_leftPanelController.view.rightAnchor constraintEqualToAnchor:mapHudViewController.leftWidgetsView.rightAnchor constant:0.],

            [_bottomPanelController.view.topAnchor constraintEqualToAnchor:mapHudViewController.bottomWidgetsView.topAnchor constant:0.],
            [_bottomPanelController.view.leftAnchor constraintEqualToAnchor:mapHudViewController.bottomWidgetsView.leftAnchor constant:0.],
            [_bottomPanelController.view.bottomAnchor constraintEqualToAnchor:mapHudViewController.bottomWidgetsView.bottomAnchor constant:0.],
            [_bottomPanelController.view.rightAnchor constraintEqualToAnchor:mapHudViewController.bottomWidgetsView.rightAnchor constant:0.],

            [_rightPanelController.view.topAnchor constraintEqualToAnchor:mapHudViewController.rightWidgetsView.topAnchor constant:0],
            [_rightPanelController.view.leftAnchor constraintEqualToAnchor:mapHudViewController.rightWidgetsView.leftAnchor constant:0],
            [_rightPanelController.view.bottomAnchor constraintEqualToAnchor:mapHudViewController.rightWidgetsView.bottomAnchor constant:0],
            [_rightPanelController.view.rightAnchor constraintEqualToAnchor:mapHudViewController.rightWidgetsView.rightAnchor constant:0]
        ]];

        [_topPanelController didMoveToParentViewController:mapHudViewController];
        [_topPanelController.specialPanelController didMoveToParentViewController:mapHudViewController];
        [_leftPanelController didMoveToParentViewController:mapHudViewController];
        [_bottomPanelController didMoveToParentViewController:mapHudViewController];
        [_rightPanelController didMoveToParentViewController:mapHudViewController];

        // for showing shadows
        _topPanelController.view.layer.masksToBounds = NO;
        _bottomPanelController.view.layer.masksToBounds = NO;

        _topShadowContainerView = [ShadowPathView new];
        [self configureShadowForWidget:_topPanelController.view containerView:_topShadowContainerView top:YES];
        _bottomShadowContainerView = [ShadowPathView new];
        [self configureShadowForWidget:_bottomPanelController.view containerView:_bottomShadowContainerView top:NO];

        _mapWidgetRegistry = [OAMapWidgetRegistry sharedInstance];
        _expanded = NO;
        _themeId = -1;
        _customWidgetBackgroundAvailable = [WidgetPanelAppearanceResolver isCustomBackgroundAvailable];

        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(onProductPurchased:)
                                                     name:OAIAPProductPurchasedNotification
                                                   object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(onProductsRestored:)
                                                     name:OAIAPProductsRestoredNotification
                                                   object:nil];

        [self registerAllControls];
        [self recreateControls];
        
        _framePreparedObserver = [[OAAutoObserverProxy alloc] initWith:self
                                                           withHandler:@selector(onMapRendererFramePrepared)
                                                            andObserve:[OARootViewController instance].mapPanel.mapViewController.framePreparedObservable];
        
        _locationUpdateObserver = [[OAAutoObserverProxy alloc] initWith:self
                                                            withHandler:@selector(onLocationUpdate)
                                                             andObserve:[OsmAndApp instance].locationServices.updateLocationObserver];
        _headingUpdateObserver = [[OAAutoObserverProxy alloc] initWith:self
                                                           withHandler:@selector(onLocationUpdate)
                                                            andObserve:[OsmAndApp instance].locationServices.updateHeadingObserver];

        _mapZoomObserver = [[OAAutoObserverProxy alloc] initWith:self
                                                     withHandler:@selector(onMapZoomChanged:withKey:andValue:)
                                                      andObserve:[OARootViewController instance].mapPanel.mapViewController.zoomObservable];
        
        _mapSourceUpdatedObserver = [[OAAutoObserverProxy alloc] initWith:self
                                                     withHandler:@selector(onMapSourceUpdated)
                                                      andObserve:[OARootViewController instance].mapPanel.mapViewController.mapSourceUpdatedObservable];
    }
    return self;
}

- (void)onProductPurchased:(NSNotification *)notification
{
    [self refreshPurchaseAppearance];
}

- (void)onProductsRestored:(NSNotification *)notification
{
    [self refreshPurchaseAppearance];
}

- (void)refreshPurchaseAppearance
{
    dispatch_async(dispatch_get_main_queue(), ^{
        BOOL available = [WidgetPanelAppearanceResolver isCustomBackgroundAvailable];
        if (_customWidgetBackgroundAvailable != available)
        {
            _customWidgetBackgroundAvailable = available;
            _themeId = -1;
            [self updateColorShadowsOfText];
        }
    });
}

- (void) updateRuler {
    dispatch_async(dispatch_get_main_queue(), ^{
        [_rulerControl updateInfo];
    });
}

- (void) execOnDraw
{
    _lastUpdateTime = CACurrentMediaTime();
    __weak OAMapInfoController *weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        [weakSelf onDraw];
    });
}

- (void) onMapRendererFramePrepared
{
    dispatch_async(dispatch_get_main_queue(), ^{
        if (_framePreparedTimer)
            [_framePreparedTimer invalidate];
        
        _framePreparedTimer = [NSTimer scheduledTimerWithTimeInterval:0.1 target:self selector:@selector(execOnDraw) userInfo:nil repeats:NO];
    });
    if (CACurrentMediaTime() - _lastUpdateTime > 1.0)
        [self execOnDraw];

    // Render the ruler more often
    [self updateRuler];
}

- (void) onRightWidgetSuperviewLayout
{
    [self execOnDraw];
}

- (void) onMapSourceUpdated
{
    [self execOnDraw];
    [self updateRuler];
}

- (void) onLocationUpdate
{
    [self updateCurrentLocationAddress];
    [self updateInfo];
}

- (void) onDraw
{
    [self updateColorShadowsOfText];
    [_mapWidgetRegistry updateInfo:[_settings.applicationMode get] expanded:_expanded];
    for (OABaseWidgetView *widget in _widgetsToUpdate)
    {
        [widget updateInfo];
    }
}

- (void) updateCurrentLocationAddress
{
    [_mapHudViewController updateCurrentLocationAddress];
}

- (void) updateInfo
{
    @synchronized (self)
    {
        if (_updateInfoPending)
            return;
        _updateInfoPending = YES;
    }

    __weak __typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        __strong __typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf)
            return;

        @synchronized (strongSelf)
        {
            strongSelf->_updateInfoPending = NO;
        }
        [strongSelf onDraw];
    });
}

- (void) updateColorShadowsOfText
{
    OARoutingHelper *routingHelper = [OARoutingHelper sharedInstance];
    
    BOOL nightMode = _settings.isAppMapNightMode;
    BOOL following = [routingHelper isFollowingMode];
    
    int calcThemeId = (nightMode ? 2 : 0) | (following ? 1 : 0);
    if (_themeId != calcThemeId) {
        _themeId = calcThemeId;
        OATextState *state = [self calculateTextState];
        for (OAMapWidgetInfo *widgetInfo in [_mapWidgetRegistry getAllWidgets])
        {
            [widgetInfo.widget updateColors:state];
        }
        OAApplicationMode *appMode = _settings.applicationMode.get;
        for (WidgetsPanel *panel in WidgetsPanel.values)
        {
            ResolvedWidgetPanelAppearance *appearance =
                [WidgetPanelAppearanceResolver resolveForPanel:panel appMode:appMode nightMode:nightMode];
            OATextState *panelState = [self calculateTextStateForAppearance:appearance baseState:state];
            for (OAMapWidgetInfo *widgetInfo in [_mapWidgetRegistry widgetsForPanel:panel])
            {
                [widgetInfo.widget updateColors:panelState];
                [widgetInfo.widget updatesSeparatorsColor:appearance.dividerColor];
                [self updateColors:panelState sideWidget:widgetInfo.widget];
            }
            [[self controllerForPanel:panel] applyAppearance:appearance];
        }
        [_mapHudViewController updateWidgetPanelAppearanceColors];
    }
}

- (void)configureLayerWidgets:(BOOL)hasTopWidgets
{
    if (hasTopWidgets) {
        CACornerMask maskedCorners = kCALayerMinXMaxYCorner | kCALayerMaxXMaxYCorner;
        [_rightPanelController.view.layer addWidgetLayerDecoratorWithMask:maskedCorners isNighTheme:_settings.isAppMapNightMode];
        [_leftPanelController.view.layer addWidgetLayerDecoratorWithMask:maskedCorners isNighTheme:_settings.isAppMapNightMode];
        if (_rightPanelController.pages.count > 1)
        {
            [self configureCornerRadiusForView:_rightPanelController.pageControl mask:kCALayerMaxXMaxYCorner | kCALayerMinXMaxYCorner];
            _rightPanelController.pageContainerView.layer.cornerRadius = 0;
        }
        else
            [self configureCornerRadiusForView:_rightPanelController.pageContainerView mask:kCALayerMaxXMaxYCorner | kCALayerMinXMaxYCorner];

        if (_leftPanelController.pages.count > 1)
        {
            [self configureCornerRadiusForView:_leftPanelController.pageControl mask:kCALayerMaxXMaxYCorner | kCALayerMinXMaxYCorner];
            _leftPanelController.pageContainerView.layer.cornerRadius = 0;
        }
        else
            [self configureCornerRadiusForView:_leftPanelController.pageContainerView mask:kCALayerMaxXMaxYCorner | kCALayerMinXMaxYCorner];

    }
    else
    {
        if (_settings.isCompactPanelsLayout)
        {
            CACornerMask maskedCorners = kCALayerMaxXMaxYCorner | kCALayerMaxXMinYCorner | kCALayerMinXMaxYCorner | kCALayerMinXMinYCorner;
            [_rightPanelController.view.layer addWidgetLayerDecoratorWithMask:maskedCorners isNighTheme:_settings.isAppMapNightMode];
            [_leftPanelController.view.layer addWidgetLayerDecoratorWithMask:maskedCorners isNighTheme:_settings.isAppMapNightMode];
            if (_rightPanelController.pages.count > 1)
            {
                [self configureCornerRadiusForView:_rightPanelController.pageControl mask:kCALayerMaxXMaxYCorner | kCALayerMinXMaxYCorner];
                [self configureCornerRadiusForView:_rightPanelController.pageContainerView mask:kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner];
            }
            else
                [self configureCornerRadiusForView:_rightPanelController.pageContainerView mask:maskedCorners];
  
            if (_leftPanelController.pages.count > 1)
            {
                [self configureCornerRadiusForView:_leftPanelController.pageControl mask:kCALayerMaxXMaxYCorner | kCALayerMinXMaxYCorner];
                [self configureCornerRadiusForView:_leftPanelController.pageContainerView mask:kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner];
            }
            else
                [self configureCornerRadiusForView:_leftPanelController.pageContainerView mask:maskedCorners];
        }
        else
        {
            [_rightPanelController.view.layer addWidgetLayerDecoratorWithMask:kCALayerMinXMaxYCorner | kCALayerMinXMinYCorner isNighTheme:_settings.isAppMapNightMode];
            if (_rightPanelController.pages.count > 1)
            {
                [self configureCornerRadiusForView:_rightPanelController.pageControl mask:kCALayerMinXMaxYCorner];
                [self configureCornerRadiusForView:_rightPanelController.pageContainerView mask:kCALayerMinXMinYCorner];
            }
            else
                [self configureCornerRadiusForView:_rightPanelController.pageContainerView mask:kCALayerMinXMaxYCorner | kCALayerMinXMinYCorner];
            
            [_leftPanelController.view.layer addWidgetLayerDecoratorWithMask:kCALayerMaxXMaxYCorner | kCALayerMaxXMinYCorner isNighTheme:_settings.isAppMapNightMode];
            if (_leftPanelController.pages.count > 1)
            {
                [self configureCornerRadiusForView:_leftPanelController.pageControl mask:kCALayerMaxXMaxYCorner];
                [self configureCornerRadiusForView:_leftPanelController.pageContainerView mask:kCALayerMaxXMinYCorner];
            }
            else
                [self configureCornerRadiusForView:_leftPanelController.pageContainerView mask:kCALayerMaxXMaxYCorner | kCALayerMaxXMinYCorner];
        }
    }
}

- (void)configureCornerRadiusForView:(UIView *)view
                                mask:(CACornerMask)mask
{
    view.layer.cornerRadius = 5;
    view.layer.maskedCorners = mask;
}

- (void)updateShadowView:(ShadowPathView *)view
               direction:(ShadowPathDirection)direction
                   panel:(WidgetsPanel *)panel
{
    view.direction = [self isPanelBackgroundTransparent:panel] ? ShadowPathDirectionClear : direction;
}

- (BOOL)isPanelBackgroundTransparent:(WidgetsPanel *)panel
{
    return [WidgetPanelAppearanceResolver isBackgroundTransparentForPanel:panel
                                                                   appMode:_settings.applicationMode.get];
}

- (void)viewWillTransition:(CGSize)size
{
    [self layoutWidgets];
    
    if (!_weatherNavigationBarView.isHidden && [OAUtilities isiOSAppOnMac])
    {
        CGRect weatherNavigationBarViewRect = _weatherNavigationBarView.frame;
        weatherNavigationBarViewRect.origin.x = 0;
        weatherNavigationBarViewRect.origin.y = 0;
        weatherNavigationBarViewRect.size.width = size.width;
        _weatherNavigationBarView.frame = weatherNavigationBarViewRect;
        
        CGRect weatherToolbarRect = _weatherToolbar.frame;
        weatherToolbarRect.size.width = _weatherNavigationBarView.frame.size.width;
        _weatherToolbar.frame = weatherToolbarRect;
    }
}

- (void) layoutWidgets
{
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(layoutWidgets) object:nil];
    BOOL hasTopWidgets = [_topPanelController hasWidgets];
    BOOL hasTopSpecialWidgets = [_topPanelController.specialPanelController hasWidgets];
    BOOL hasLeftWidgets = [_leftPanelController hasWidgets];
    BOOL hasBottomWidgets = [_bottomPanelController hasWidgets];
    BOOL hasRightWidgets = [_rightPanelController hasWidgets];
    [self configureLayerWidgets:hasTopWidgets];
    CGFloat _speedometerViewYPosition = 0.0;
    if (_speedometerView && _speedometerView.superview && !_speedometerView.hidden)
    {
        self.speedometerHeightConstraint.constant = _speedometerView.intrinsicContentSize.height;
        CGFloat optionsMenuButtonOffsetY = _mapHudViewController.optionsMenuButton.frame.origin.y;
        self.speedometerTopConstraint.constant = optionsMenuButtonOffsetY - _speedometerView.intrinsicContentSize.height - 16;
        // NOTE: when opened context menu optionsMenuButton.frame.origin.x has value -34. Perhaps, by this method, the 'menu' button is hidden from the screen.
        CGFloat optionsMenuButtonOffsetX = _mapHudViewController.optionsMenuButton.frame.origin.x;
        if (optionsMenuButtonOffsetX < 0)
            self.speedometerLeftConstraint.constant = _mapHudViewController.optionsMenuButton.frame.origin.x - _speedometerView.intrinsicContentSize.width;
        else
            self.speedometerLeftConstraint.constant = _mapHudViewController.optionsMenuButton.frame.origin.x;
        _speedometerViewYPosition = self.speedometerTopConstraint.constant;
    }
    
    if (_alarmControl && _alarmControl.superview && !_alarmControl.hidden)
    {
        CGFloat positionY = _speedometerViewYPosition != 0.0 ? _speedometerViewYPosition :  _mapHudViewController.optionsMenuButton.frame.origin.y;
        _alarmControl.center = CGPointMake(_alarmControl.bounds.size.width / 2 + [OAUtilities getLeftMargin] + 6, positionY - _alarmControl.bounds.size.height / 2);
    }

    if (_rulerControl && _rulerControl.superview && !_rulerControl.hidden)
    {
        CGRect superFrame = _rulerControl.superview.frame;
        _rulerControl.frame = CGRectMake(superFrame.origin.x, superFrame.origin.y, superFrame.size.width, superFrame.size.height);
        _rulerControl.center = _rulerControl.superview.center;
    }

    CGSize leftSize = CGSizeZero;
    CGFloat leftPageControlHeight = 0.0;
    CGFloat leftPanelWidth = 0.0;
    if (hasLeftWidgets)
    {
        leftSize = [_leftPanelController calculateContentSize];
        leftPageControlHeight = _leftPanelController.pages.count > 1 ? 16 : 0;
        leftPanelWidth = leftSize.width + (_leftPanelController.view.layer.borderWidth * 2);
    }

    CGSize rightSize = CGSizeZero;
    CGFloat rightPageControlHeight = 0.0;
    CGFloat rightPanelWidth = 0.0;
    if (hasRightWidgets)
    {
        rightSize = [_rightPanelController calculateContentSize];
        rightPageControlHeight = _rightPanelController.pages.count > 1 ? 16 : 0;
        rightPanelWidth = rightSize.width + (_rightPanelController.view.layer.borderWidth * 2);
    }

    CGSize topSize = hasTopWidgets ? [_topPanelController calculateContentSize] : CGSizeZero;
    CGSize bottomSize = hasBottomWidgets ? [_bottomPanelController calculateContentSize] : CGSizeZero;

    BOOL isCompactPanelsLayout = _settings.isCompactPanelsLayout;
    BOOL isPortrait = ![[OAScreenOrientationHelper sharedInstance] isLandscapeForWidgetLayout];
    // Device orientation does not describe the window layout of an iPad app running on Mac.
    BOOL isCompactPortrait = isCompactPanelsLayout && isPortrait && ![OAUtilities isiOSAppOnMac];
    UIEdgeInsets safeInsets = _mapHudViewController.view.safeAreaInsets;
    CGFloat availableWidth = MAX(0., CGRectGetWidth(_mapHudViewController.view.bounds) - safeInsets.left - safeInsets.right);
    if (availableWidth <= 0)
        availableWidth = DeviceScreenWidth;
    CGFloat topPanelWidth;
    CGFloat bottomPanelWidth;
    CGFloat topPanelCenterX = 0.0;
    if (isCompactPortrait)
    {
        CGFloat defaultPanelWidth = availableWidth * kCompactPortraitPanelWidthRatio;
        CGFloat centeredMargin = (availableWidth - defaultPanelWidth) / 2;
        CGFloat defaultMargin = [OASButtonPositionSize companion].DEF_MARGIN_DP;
        CGFloat panelsMargin = defaultMargin * 2;
        CGFloat topButtonsMargin = (ButtonAppearanceParams.smallSize + defaultMargin * 4) * 2;
        CGFloat bottomButtonsMargin = (ButtonAppearanceParams.bigSize + defaultMargin * 4) * 2;
        CGFloat topLeftMargin = MAX(centeredMargin, topButtonsMargin);
        if (leftPanelWidth > 0)
            topLeftMargin = MAX(topLeftMargin, leftPanelWidth + panelsMargin);

        CGFloat topRightMargin = centeredMargin;
        if (rightPanelWidth > 0)
            topRightMargin = MAX(topRightMargin, rightPanelWidth + panelsMargin);

        CGFloat bottomHorizontalMargin = MAX(centeredMargin, bottomButtonsMargin);
        // Keep Compact geometry even when a crowded widget row needs to compress.
        topPanelWidth = MAX(0, availableWidth - topLeftMargin - topRightMargin);
        topPanelCenterX = (topLeftMargin - topRightMargin) / 2;
        bottomPanelWidth = MAX(0, availableWidth - bottomHorizontalMargin * 2);
    }
    else
    {
        CGFloat horizontalPanelWidth = isCompactPanelsLayout
            ? MIN(kInfoViewLandscapeWidthPad, availableWidth) : availableWidth;
        topPanelWidth = horizontalPanelWidth;
        bottomPanelWidth = horizontalPanelWidth;
    }
    _mapHudViewController.topWidgetsViewCenterXConstraint.constant = topPanelCenterX;
    _mapHudViewController.topWidgetsViewWidthConstraint.constant = topPanelWidth;

    if ((hasTopWidgets || hasTopSpecialWidgets) && _lastUpdateTime == 0)
        [[OARootViewController instance].mapPanel updateToolbar];

    if (hasTopWidgets)
    {
        _mapHudViewController.topWidgetsViewHeightConstraint.constant = topSize.height;
        _mapHudViewController.topWidgetsView.layer.masksToBounds = NO;
        
        [self updateShadowView:_topShadowContainerView
                     direction:ShadowPathDirectionBottom
                         panel:WidgetsPanel.topPanel];
    }
    else
    {
        _mapHudViewController.topWidgetsViewHeightConstraint.constant = 0.;
        _mapHudViewController.topWidgetsView.layer.masksToBounds = YES;
    }

    if (hasTopSpecialWidgets)
    {
        _mapHudViewController.middleWidgetsViewYConstraint.constant = kWidgetsTopPadding;
        CGSize specialPanelSize = [_topPanelController.specialPanelController calculateContentSize];
        _mapHudViewController.middleWidgetsViewWidthConstraint.constant = specialPanelSize.width;
        _mapHudViewController.middleWidgetsViewHeightConstraint.constant = specialPanelSize.height;
    }
    else
    {
        _mapHudViewController.middleWidgetsViewHeightConstraint.constant = 0.;
    }

    if (hasLeftWidgets)
    {
        _mapHudViewController.leftWidgetsViewHeightConstraint.constant = leftSize.height + leftPageControlHeight + (_leftPanelController.view.layer.borderWidth * 2);
        _mapHudViewController.leftWidgetsViewWidthConstraint.constant = leftPanelWidth;
    }
    else
    {
        _mapHudViewController.leftWidgetsViewHeightConstraint.constant = 0.;
        _mapHudViewController.leftWidgetsViewWidthConstraint.constant = 0.;
    }

    _mapHudViewController.bottomWidgetsViewWidthConstraint.constant = bottomPanelWidth;
    if (hasBottomWidgets)
    {
        _mapHudViewController.bottomWidgetsViewHeightConstraint.constant = bottomSize.height;
        _mapHudViewController.bottomWidgetsView.layer.masksToBounds = NO;
        
        [self updateShadowView:_bottomShadowContainerView
                     direction:ShadowPathDirectionTop
                         panel:WidgetsPanel.bottomPanel];
    }
    else
    {
        _mapHudViewController.bottomWidgetsViewHeightConstraint.constant = 0;
        _mapHudViewController.bottomWidgetsView.layer.masksToBounds = YES;
    }
    
    OAMapPanelViewController *mapPanel = [OARootViewController instance].mapPanel;
    if (!UIApplication.sharedApplication.isAnyCarPlaySceneActive
        && ![mapPanel.scrollableHudViewController shouldIgnoreTopBottomOffsets]
        && ![mapPanel.suspendedPlanRouteController shouldIgnoreTopBottomOffsets])
    {
        OAMapRendererView *mapView = mapPanel.mapViewController.mapView;
        CGFloat topOffset = _mapHudViewController.topWidgetsViewHeightConstraint.constant;
        CGFloat bottomOffset = _mapHudViewController.bottomWidgetsViewHeightConstraint.constant;
        if (topOffset > 0)
            topOffset += _mapHudViewController.statusBarViewHeightConstraint.constant;
        if (bottomOffset > 0)
            bottomOffset += _mapHudViewController.bottomBarViewHeightConstraint.constant;
        
        // map render in CarPlay shouldn't take into account topOffset and bottomOffset, which are used in the main app for (top/bottom widget, context menu, etc.). For _renderer->setMapTarget"
        [mapView setTopOffsetOfViewSize:topOffset bottomOffset:bottomOffset];
    }
   
    if (hasRightWidgets)
    {
        _mapHudViewController.rightWidgetsViewHeightConstraint.constant = rightSize.height + rightPageControlHeight + (_rightPanelController.view.layer.borderWidth * 2);
        _mapHudViewController.rightWidgetsViewWidthConstraint.constant = rightPanelWidth;
    }
    else
    {
        _mapHudViewController.rightWidgetsViewHeightConstraint.constant = 0.;
        _mapHudViewController.rightWidgetsViewWidthConstraint.constant = 0.;
    }

    CGFloat leftRightWidgetsViewTopConstraintConstant = hasTopWidgets ? 1 : 0;
    if (isCompactPortrait)
    {
        leftRightWidgetsViewTopConstraintConstant = _mapHudViewController.topWidgetsViewHeightConstraint.constant > 0
            ? -_mapHudViewController.topWidgetsViewHeightConstraint.constant + kWidgetsTopPadding
            : kWidgetsTopPadding;
    }
    else if (isCompactPanelsLayout)
    {
        if (hasLeftWidgets)
        {
            leftRightWidgetsViewTopConstraintConstant = _mapHudViewController.topWidgetsViewHeightConstraint.constant > 0 ? -_mapHudViewController.topWidgetsViewHeightConstraint.constant : kWidgetsTopPadding;
        } else
        {
            leftRightWidgetsViewTopConstraintConstant = -_mapHudViewController.topWidgetsViewHeightConstraint.constant + 16;
        }
    }
    
    _mapHudViewController.leftWidgetsViewTopConstraint.constant =
    _mapHudViewController.rightWidgetsViewTopConstraint.constant = leftRightWidgetsViewTopConstraintConstant;

    if (_weatherToolbar && _weatherToolbar.superview)
        [self updateWeatherToolbarVisible];

    [self.delegate widgetsLayoutDidChange:YES];
    [_mapWidgetRegistry notifyWidgetsPanelsDidLayout];
}

- (void)updateWeatherToolbarVisible
{
    if (_weatherToolbarVisible && (_weatherToolbar.hidden || _weatherToolbar.frame.origin.y != [OAWeatherToolbar calculateY]))
        [self showWeatherToolbar];
    else if (!_weatherToolbarVisible && !_weatherToolbar.hidden && _weatherToolbar.frame.origin.y != [OAWeatherToolbar calculateYOutScreen])
        [self hideWeatherToolbar];
}

- (void)showWeatherToolbar
{
    OAMapPanelViewController *mapPanel = [OARootViewController instance].mapPanel;
    if (_weatherToolbar.hidden && !mapPanel.hudViewController.weatherToolbar.needsSettingsForToolbar)
    {
        mapPanel.mapViewController.mapLayers.weatherDate = [NSDate date];
        [_weatherToolbar resetHandlersData];
    }

    mapPanel.hudViewController.weatherToolbar.needsSettingsForToolbar = NO;
    [mapPanel.weatherToolbarStateChangeObservable notifyEvent];
    
    [[OAWeatherHelper sharedInstance] updateWeatherSource];

    if (_weatherToolbar.hidden)
    {
        [_weatherToolbar moveOutOfScreen];
        _weatherToolbar.hidden = NO;
        _weatherNavigationBarView.hidden = NO;
        CGFloat top = [OAUtilities isLandscape] ? [OAUtilities getTopMargin] : 44 + [OAUtilities getTopMargin];
        _weatherNavigationBarView.frame = CGRectMake(0, 0, _weatherToolbar.frame.size.width, top);
        [_mapHudViewController updateWeatherButtonVisibility];
    }

    _isBordersOfDownloadedMaps = [_settings.mapSettingShowBordersOfDownloadedMaps get];
    if (_isBordersOfDownloadedMaps)
    {
        [_settings.mapSettingShowBordersOfDownloadedMaps set:NO];
        [[[OsmAndApp instance] mapSettingsChangeObservable] notifyEvent];
    }

    [UIView animateWithDuration:.3 animations:^{
        [_weatherToolbar moveToScreen];
        [mapPanel targetUpdateControlsLayout:NO customStatusBarStyle:UIStatusBarStyleDefault];
        [_mapHudViewController.floatingButtonsController updateViewVisibility];
        [self recreateControls];
    }];
    _weatherNavigationBarView.frame = CGRectMake(0, 0, _weatherToolbar.frame.size.width, 44 + [OAUtilities getTopMargin]);
}

- (void)showWeatherDataSourceViewController {
    auto weatherDataSourceViewController = [WeatherDataSourceViewController new];
    UINavigationController *navigationController = [[GroupedSheetNavigationController alloc] initWithRootViewController:weatherDataSourceViewController];
    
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

- (void)hideWeatherToolbar
{
    OAMapPanelViewController *mapPanel = [OARootViewController instance].mapPanel;
    BOOL needsSettingsForToolbar = mapPanel.hudViewController.weatherToolbar.needsSettingsForToolbar;
    if (!needsSettingsForToolbar)
    {
        [_weatherToolbar stopAnimation];
        [(OAWeatherPlugin *) [OAPluginsHelper getPlugin:OAWeatherPlugin.class] setForecastDate:nil forAnimation:NO resetPeriod:NO];
        [mapPanel targetUpdateControlsLayout:NO customStatusBarStyle:UIStatusBarStyleDefault];
    }
    [mapPanel.weatherToolbarStateChangeObservable notifyEvent];

    if (_isBordersOfDownloadedMaps)
    {
        [_settings.mapSettingShowBordersOfDownloadedMaps set:YES];
        [[[OsmAndApp instance] mapSettingsChangeObservable] notifyEvent];
    }

    _weatherToolbar.hidden = YES;
    _weatherNavigationBarView.hidden = YES;
    [_mapHudViewController updateWeatherButtonVisibility];
    
    [UIView animateWithDuration:.3 animations: ^{
        [_weatherToolbar moveOutOfScreen];
    }                completion:^(BOOL finished) {
        if (needsSettingsForToolbar)
        {
            OAWeatherLayerSettingsViewController *weatherLayerSettingsViewController =
            [[OAWeatherLayerSettingsViewController alloc] initWithLayerType:(EOAWeatherLayerType) _weatherToolbar.selectedLayerIndex];
            weatherLayerSettingsViewController.delegate = self;
            [mapPanel showScrollableHudViewController:weatherLayerSettingsViewController];
        }
    }];
    [_mapHudViewController.floatingButtonsController updateViewVisibility];
    [self recreateControls];
}

- (void) recreateAllControls
{
    [_mapWidgetRegistry clearWidgets];
    [self registerAllControls];
    //[_mapWidgetRegistry reorderWidgets];
    [self recreateControls:NO];
    
    // After import, widgets on the top and bottom panels may have different sizes
    // (from a different application mode), since these panels already contained widgets of other sizes.
    // We will normalize them to a single size: all widgets will adopt the size
    // that occurs most frequently in the row.
    [WidgetUtils applyMostFrequentStyleForPagedWidgetsWithAppMode:[[OAAppSettings sharedManager].applicationMode get]
                                                      filterModes:KWidgetModeAvailable | kWidgetModeEnabled | kWidgetModeMatchingPanels panels:@[WidgetsPanel.topPanel, WidgetsPanel.bottomPanel]];
}

- (void) recreateControls
{
    [self recreateControls:YES];
}

- (void)updateWidgetsInfo
{
    [_mapWidgetRegistry updateWidgetsInfo:[[OAAppSettings sharedManager].applicationMode get]];
}

- (void)updateWidgetsForScreenLayout
{
    if (_widgetsScreenLayoutMode != [ScreenLayoutModeWrapper currentForAppMode:_settings.applicationMode.get])
        [self recreateControls];
}

- (void) recreateControls:(BOOL)registerWidgets
{
    if (registerWidgets)
        [_mapWidgetRegistry registerAllControls];

    OAApplicationMode *appMode = _settings.applicationMode.get;
    _widgetsScreenLayoutMode = [ScreenLayoutModeWrapper currentForAppMode:appMode];

    [_mapHudViewController setDownloadMapWidget:_downloadMapWidget];
    [_mapHudViewController setWeatherToolbarMapWidget:_weatherToolbar navBar:_weatherNavigationBarView];

    [_rulerControl removeFromSuperview];
    [[OARootViewController instance].mapPanel.mapViewController.view insertSubview:_rulerControl atIndex:0];
    [self updateRuler];

    [_alarmControl removeFromSuperview];
    _alarmControl.delegate = self;
    [_mapHudViewController.view addSubview:_alarmControl];
    
    [_speedometerView removeFromSuperview];
    _speedometerView.delegate = self;
    
    [_mapHudViewController.view addSubview:_speedometerView];
    if (!self.speedometerHeightConstraint)
    {
        self.speedometerHeightConstraint = [_speedometerView.heightAnchor constraintEqualToConstant:[_speedometerView getCurrentSpeedViewMaxHeightWidth]];
        self.speedometerHeightConstraint.active = YES;
    }

    if (!self.speedometerLeftConstraint)
    {
    self.speedometerLeftConstraint = [_speedometerView.leftAnchor constraintEqualToAnchor:_mapHudViewController.view.leftAnchor constant:16];
    }
    self.speedometerLeftConstraint.active = YES;
    if (!self.speedometerTopConstraint)
    {
        self.speedometerTopConstraint = [_speedometerView.topAnchor constraintEqualToAnchor:_mapHudViewController.view.topAnchor];
    }
    self.speedometerTopConstraint.active = YES;
    [_speedometerView configure];

    [self updateWidgetsInfo];

    [self recreateWidgetsPanel:_topPanelController panel:WidgetsPanel.topPanel appMode:appMode];
    [self recreateWidgetsPanel:_bottomPanelController panel:WidgetsPanel.bottomPanel appMode:appMode];
    [self recreateWidgetsPanel:_leftPanelController panel:WidgetsPanel.leftPanel appMode:appMode];
    [self recreateWidgetsPanel:_rightPanelController panel:WidgetsPanel.rightPanel appMode:appMode];

    _themeId = -1;
    [self updateColorShadowsOfText];
    [self layoutWidgets];
}

- (void)recreateTopWidgetsPanel
{
    OAApplicationMode *appMode = [[OAAppSettings sharedManager].applicationMode get];
    [_mapWidgetRegistry updateWidgetsInfo:appMode];
    [self recreateWidgetsPanel:_topPanelController panel:WidgetsPanel.topPanel appMode:appMode];
}

- (void)recreateWidgetsPanel:(WidgetsPanel *)panel
{
    OAApplicationMode *appMode = [[OAAppSettings sharedManager].applicationMode get];
    [self recreateWidgetsPanel:[self controllerForPanel:panel] panel:panel appMode:appMode];
}

- (void)recreateWidgetsPanel:(OAWidgetPanelViewController *)container panel:(WidgetsPanel *)panel appMode:(OAApplicationMode *)appMode
{
    if (container)
    {
        [container clearWidgets];
        // Set panel overrides before updateWidgetPages builds each widget's layout.
        [container prepareAppearanceModesForPanel:panel appMode:appMode];
        [_mapWidgetRegistry populateControlsContainer:container mode:appMode widgetPanel:panel];
        [container updateWidgetSizes];
    }
}

- (void) expandClicked:(id)sender
{
    _expanded = !_expanded;
    [self recreateControls];
}

- (OATextState *) calculateTextState
{
    OARoutingHelper *routingHelper = [OARoutingHelper sharedInstance];

    BOOL nightMode = _settings.isAppMapNightMode;
    BOOL following = [routingHelper isFollowingMode];
    OATextState *ts = [[OATextState alloc] init];
    ts.textBold = following;
    ts.night = nightMode;
    
    UIUserInterfaceStyle style = nightMode ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
    UITraitCollection *traitCollection = [UITraitCollection traitCollectionWithUserInterfaceStyle:style];
    
    UIColor *textColor = [[UIColor colorNamed:ACColorNameWidgetValueColor] resolvedColorWithTraitCollection:traitCollection];
    UIColor *unitColor = [[UIColor colorNamed:ACColorNameWidgetUnitsColor] resolvedColorWithTraitCollection:traitCollection];
    UIColor *titleColor = [[UIColor colorNamed:ACColorNameWidgetLabelColor] resolvedColorWithTraitCollection:traitCollection];
    UIColor *dividerColor = [[UIColor colorNamed:ACColorNameWidgetSeparatorColor] resolvedColorWithTraitCollection:traitCollection];
    
    ts.textColor = textColor;
    ts.unitColor = unitColor;
    ts.titleColor = titleColor;
    ts.dividerColor = dividerColor;
    
    // Night shadowColor always use widgettext_shadow_night, same as widget background color for non-transparent
    ts.textOutlineColor = nightMode ? [UIColor blackColor] : [UIColor whiteColor];
    ts.textOutlineWidth = 0;
    
    ts.leftColor = [[UIColor colorNamed:ACColorNameWidgetBgColor] resolvedColorWithTraitCollection:traitCollection];
    
    return ts;
}

- (OATextState *)calculateTextStateForAppearance:(ResolvedWidgetPanelAppearance *)appearance
                                       baseState:(OATextState *)baseState
{
    OATextState *state = [[OATextState alloc] init];
    state.textBold = baseState.textBold;
    state.night = baseState.night;
    state.textColor = appearance.primaryTextColor;
    state.unitColor = appearance.secondaryTextColor;
    state.titleColor = appearance.secondaryTextColor;
    state.dividerColor = appearance.dividerColor;
    state.textOutlineColor = appearance.textOutlineColor;
    state.textOutlineWidth = appearance.textOutlineWidth;
    state.leftColor = appearance.backgroundColor;
    return state;
}

- (void)applyTextState:(OATextState *)textState
             toWidgets:(NSArray<OABaseWidgetView *> *)widgets
{
    for (OABaseWidgetView *widget in widgets)
    {
        [widget updateColors:textState];
        [widget updatesSeparatorsColor:textState.dividerColor];
        [self updateColors:textState sideWidget:widget];
    }
}

- (OAWidgetPanelViewController *)controllerForPanel:(WidgetsPanel *)panel
{
    if (panel == WidgetsPanel.leftPanel)
        return _leftPanelController;
    if (panel == WidgetsPanel.rightPanel)
        return _rightPanelController;
    if (panel == WidgetsPanel.topPanel)
        return _topPanelController;
    return _bottomPanelController;
}

- (void) updateColors:(OATextState *)state sideWidget:(OABaseWidgetView *)sideWidget
{
    if ([sideWidget isKindOfClass:OATextInfoWidget.class])
    {
        OATextInfoWidget *widget = (OATextInfoWidget *) sideWidget;
        widget.backgroundColor = state.leftColor;
        [widget setNightMode:state.night];
        [widget updateTextWitState:state];
        [widget updateIcon];
    }
}

- (void) removeSideWidget:(OATextInfoWidget *)widget
{
    [_mapWidgetRegistry removeSideWidgetInternal:widget];
}

- (void) registerAllControls
{
    NSMutableArray<OABaseWidgetView *> *widgetsToUpdate = [NSMutableArray array];
    
    if (_alarmControl)
        [_alarmControl removeFromSuperview];

    _alarmControl = [[OAAlarmWidget alloc] init];
    _alarmControl.delegate = self;
    [widgetsToUpdate addObject:_alarmControl];
    
    if (_speedometerView)
    {
        [_speedometerView removeFromSuperview];
        [NSLayoutConstraint deactivateConstraints:@[self.speedometerHeightConstraint, self.speedometerTopConstraint, self.speedometerLeftConstraint]];
        self.speedometerHeightConstraint = nil;
        self.speedometerTopConstraint = nil;
        self.speedometerLeftConstraint = nil;
    }
    
    _speedometerView = [SpeedometerView initView];
    __weak OAMapInfoController *weakSelf = self;
    _speedometerView.didChangeIsVisible = ^{
        [weakSelf layoutWidgets];
    };
    _speedometerView.translatesAutoresizingMaskIntoConstraints = NO;
    _speedometerView.hidden = YES;
    _speedometerView.delegate = self;
    [widgetsToUpdate addObject:_speedometerView];

    _downloadMapWidget = [[OADownloadMapWidget alloc] init];
    _downloadMapWidget.accessibilityIdentifier = @"download_map_widget";
    _downloadMapWidget.delegate = self;
    [widgetsToUpdate addObject:_downloadMapWidget];

    _weatherToolbar = [[OAWeatherToolbar alloc] init];
    _weatherNavigationBarView = [WeatherNavigationBarView initView];
    _weatherNavigationBarView.title = OALocalizedString(@"shared_string_weather");
    _weatherNavigationBarView.onLeftButtonAction = ^{
        OAMapPanelViewController *mapPanel = [OARootViewController instance].mapPanel;
        [mapPanel.hudViewController changeWeatherToolbarVisible];
    };
    _weatherNavigationBarView.onRightButtonAction = ^{
        [weakSelf showWeatherDataSourceViewController];
    };
    _weatherNavigationBarView.hidden = YES;
    _weatherToolbar.delegate = self;
    [widgetsToUpdate addObject:_weatherToolbar];

    _widgetsToUpdate = widgetsToUpdate;

    if (_rulerControl)
        [_rulerControl removeFromSuperview];

    _rulerControl = [[OARulerWidget alloc] init];

    [_mapWidgetRegistry registerAllControls];
    _themeId = -1;
    [self updateColorShadowsOfText];
}

- (void) onMapZoomChanged:(id)observable withKey:(id)key andValue:(id)value
{
    [self updateRuler];
}

- (void)onFrameAnimatorsUpdated
{
    if (_weatherToolbar && !_weatherToolbar.hidden)
        [_weatherToolbar onFrameAnimatorsUpdated];
}

#pragma mark - OAWidgetListener

- (void) widgetChanged:(OABaseWidgetView *)widget
{
    if (widget.isTopText || widget.isTextInfo)
    {
        [self layoutWidgets];
    }
    else if ([widget isKindOfClass:[SpeedometerView class]])
    {
        [_speedometerView configure];
        [self layoutWidgets];
    }
    [[UIApplication sharedApplication].carPlaySceneDelegate widgetChanged:widget];
}

- (void) widgetVisibilityChanged:(OABaseWidgetView *)widget visible:(BOOL)visible
{
    [self layoutWidgets];
}

- (void) widgetClicked:(OABaseWidgetView *)widget
{
    if (!widget.isTopText)
    {
        dispatch_async(dispatch_get_main_queue(), ^{
            [_mapWidgetRegistry updateInfo:_settings.applicationMode.get expanded:_expanded];
        });
    }
}

#pragma mark - OAWeatherLayerSettingsDelegate

- (void)onDoneWeatherLayerSettings:(BOOL)show
{
    if (show)
        [_mapHudViewController changeWeatherToolbarVisible];
}

// MARK: OAWidgetPanelDelegate

- (void)onPanelSizeChanged
{
    // Finish the current UIKit layout pass before recalculating widget constraints.
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(layoutWidgets) object:nil];

    [self performSelector:@selector(layoutWidgets)
               withObject:nil
               afterDelay:0
                  inModes:@[NSRunLoopCommonModes]];
}

@end
