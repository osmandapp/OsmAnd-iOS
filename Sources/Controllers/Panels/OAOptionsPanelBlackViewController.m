//
//  OAOptionsPanelBlackViewController.m
//  OsmAnd
//
//  Created by Anton Rogachevskiy on 04.11.14.
//  Copyright (c) 2014 OsmAnd. All rights reserved.
//

#import "OAOptionsPanelBlackViewController.h"
#import "OAMapSettingsViewController.h"
#import "OAMainSettingsViewController.h"
#import "Localization.h"
#import "OAUtilities.h"
#import "OAObservable.h"
#import "OAAppData.h"
#import "OAHelpViewController.h"
#import "OAPluginsViewController.h"
#import "OsmAnd_Maps-Swift.h"
#import "OAMapHudViewController.h"
#import "OAMapPanelViewController.h"
#import "OAMapViewController.h"
#import "OANavigationController.h"
#import "OAWeatherPlugin.h"
#import "OAAutoObserverProxy.h"
#import "GeneratedAssetSymbols.h"
#import "OAPluginsHelper.h"
#import "OADiscountHelper.h"

#import "InitialRoutePlanningBottomSheetViewController.h"

#import <JASidePanelController.h>
#import <UIViewController+JASidePanel.h>

#import "OARootViewController.h"
#import "OAAnalyticsHelper.h"

#import "OACloudAccountLoginViewController.h"
#import "OACloudAccountCreateViewController.h"
#import "OACloudAccountVerificationViewController.h"

@interface OAOptionsPanelBlackViewController () <UINavigationControllerDelegate>

@property (weak, nonatomic) IBOutlet CancelableScrollView *scrollView;
@property (weak, nonatomic) IBOutlet UIButton *menuButtonMaps;
@property (weak, nonatomic) IBOutlet UIButton *menuButtonMyData;
@property (weak, nonatomic) IBOutlet UIButton *menuButtonMyWaypoints;
@property (weak, nonatomic) IBOutlet UIButton *menuButtonNavigation;
@property (weak, nonatomic) IBOutlet UIButton *menuButtonPlanRoute;
@property (weak, nonatomic) IBOutlet UIButton *menuButtonWeather;
@property (weak, nonatomic) IBOutlet UIButton *menuButtonSettings;
@property (weak, nonatomic) IBOutlet UIButton *menuButtonMapsAndResources;
@property (weak, nonatomic) IBOutlet UIButton *menuButtonConfigureScreen;
@property (weak, nonatomic) IBOutlet UIButton *menuButtonHelp;
@property (weak, nonatomic) IBOutlet UIButton *menuButtonPlugins;
@property (weak, nonatomic) IBOutlet UIButton *menuButtonTravelGuides;
@property (weak, nonatomic) IBOutlet UIButton *menuButtonExternalSensors;
@property (strong, nonatomic) UIButton *menuButtonStarMap;

@end

@implementation OAOptionsPanelBlackViewController
{
    CALayer *_menuButtonMapsDiv;
    CALayer *_menuButtonMyDataDiv;
    CALayer *_menuButtonMyWaypointsDiv;
    CALayer *_menuButtonNavigationDiv;
    CALayer *_menuButtonPlanRouteDiv;
    CALayer *_menuButtonWeatherDiv;
    CALayer *_menuButtonConfigureScreenDiv;
    CALayer *_menuButtonSettingsDiv;
    CALayer *_menuButtonPluginsDiv;
    CALayer *_menuButtonMapsAndResourcesDiv;
    CALayer *_menuButtonTravelGuidesDiv;
    CALayer *_menuButtonExternalSensorsDiv;
    CALayer *_menuButtonStarMapDiv;

    NSArray<CALayer *> *_menuButtonDivArray;
    NSArray<UIButton *> *_menuButtonsArray;

    OAAutoObserverProxy *_weatherChangeObserver;
    UIButton *_menuButtonSale;
    SaleBadgeLabel *_saleBadge;
}

- (void) viewWillLayoutSubviews
{
    [super viewWillLayoutSubviews];
    
    [self updateLayout];
}

- (void) viewWillAppear:(BOOL)animated
{
    [super viewWillAppear:animated];
    [self updateLayout];
    _weatherChangeObserver = [[OAAutoObserverProxy alloc] initWith:self
                                                       withHandler:@selector(onWeatherChanged)
                                                        andObserve:[OsmAndApp instance].data.weatherChangeObservable];
}

- (void)viewWillDisappear:(BOOL)animated
{
    [super viewWillDisappear:animated];

    if (_weatherChangeObserver)
    {
        [_weatherChangeObserver detach];
        _weatherChangeObserver = nil;
    }
}

- (void)dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self name:OAPluginsHelperPluginStateChangedNotification object:nil];
}

- (void)onWeatherChanged
{
    dispatch_async(dispatch_get_main_queue(), ^{
        [self updateLayout];
    });
}

- (void)onPluginsChanged:(NSNotification *)notification
{
    dispatch_async(dispatch_get_main_queue(), ^{
        [self updateLayout];
    });
}

- (void)updateMenu
{
    [self updateLayout];
}

- (void) updateLayout
{
    if (!self.isViewLoaded)
        return;

    CGFloat topY = MAX(self.view.safeAreaInsets.top, self.view.window.safeAreaInsets.top);
    CGFloat buttonHeight = 50.0;
    CGFloat width = kDrawerWidth;
    BOOL isWeatherPluginEnabled = [[OAPluginsHelper getPlugin:OAWeatherPlugin.class] isEnabled];
    BOOL isAstronomyPluginEnabled = [[OAPluginsHelper getPlugin:AstronomyPlugin.class] isEnabled];

    if (isWeatherPluginEnabled)
        _menuButtonWeatherDiv.hidden = NO;
    else
        _menuButtonPlanRouteDiv.hidden = NO;

    if (isAstronomyPluginEnabled)
        _menuButtonStarMapDiv.hidden = NO;
    
    BOOL isExternalSensorsPluginEnabled = [[OAPluginsHelper getPlugin:OAExternalSensorsPlugin.class] isEnabled];
    
    if (isExternalSensorsPluginEnabled)
        _menuButtonExternalSensors.hidden = NO;
    else
        _menuButtonTravelGuidesDiv.hidden = NO;
    
    NSMutableArray<UIButton *> *topButtons = [NSMutableArray arrayWithObjects:
                                              self.menuButtonMaps,
                                              self.menuButtonMyData,
                                              self.menuButtonMyWaypoints,
                                              self.menuButtonMapsAndResources,
                                              self.menuButtonTravelGuides,
                                              self.menuButtonNavigation,
                                              self.menuButtonPlanRoute,
                                              nil
                                             ];
    if (isWeatherPluginEnabled)
    {
        self.menuButtonWeather.hidden = NO;
        [topButtons addObject:self.menuButtonWeather];
    }
    else
    {
        self.menuButtonWeather.hidden = YES;
    }

    if (isAstronomyPluginEnabled)
    {
        self.menuButtonStarMap.hidden = NO;
        [topButtons addObject:self.menuButtonStarMap];
    }
    else
    {
        self.menuButtonStarMap.hidden = YES;
    }
    
    if (isExternalSensorsPluginEnabled)
    {
        self.menuButtonExternalSensors.hidden = NO;
        [topButtons addObject:self.menuButtonExternalSensors];
    }
    else
    {
        self.menuButtonExternalSensors.hidden = YES;
    }
    
    OADiscountHelper *discount = OADiscountHelper.instance;
    _menuButtonSale.hidden = !discount.shouldShowCurrentSaleInMenu;
    if (!_menuButtonSale.hidden)
    {
        [_menuButtonSale setTitle:discount.currentSaleTitle forState:UIControlStateNormal];
        [_menuButtonSale setImage:[UIImage imageNamed:[discount.currentSalePlan isEqualToString:@"pro"]
                                  ? ACImageNameIcCustomOsmandProLogoColored : ACImageNameIcCustomOsmandMapsPlus]
                        forState:UIControlStateNormal];
        _saleBadge.text = discount.currentSaleDiscount;
        _saleBadge.hidden = discount.currentSaleDiscount.length == 0;
        [_saleBadge sizeToFit];
        [topButtons insertObject:_menuButtonSale atIndex:0];
    }

    NSArray<UIButton *> *bottomButtons = [self bottomButtons];
    
    CALayer *bottomDiv = isExternalSensorsPluginEnabled ? _menuButtonExternalSensorsDiv : (isAstronomyPluginEnabled ? _menuButtonStarMapDiv : (isWeatherPluginEnabled ? _menuButtonWeatherDiv : _menuButtonPlanRouteDiv));
    
    CGFloat topButtonsHeight = 0;
    for (UIButton *button in topButtons)
    {
        [self adjustButtonInsets:button];
        CGFloat height = buttonHeight;
        if (button == _menuButtonSale)
        {
            UIButtonConfiguration *configuration = button.configuration;
            CGFloat titleWidth = MAX(1, width - configuration.contentInsets.leading - configuration.contentInsets.trailing
                                     - button.currentImage.size.width - configuration.imagePadding);
            CGSize titleSize = [OAUtilities calculateTextBounds:button.currentTitle width:titleWidth font:button.titleLabel.font];
            height = MAX(height, ceil(titleSize.height) + 24);
            height = MAX(height, _saleBadge.bounds.size.height + 24);
        }
        button.frame = CGRectMake(0, topButtonsHeight, width, height);
        topButtonsHeight += height;
    }
    CGFloat buttonsHeight = topButtonsHeight + buttonHeight * bottomButtons.count;

    CGFloat scrollHeight = self.view.bounds.size.height - topY;

    self.scrollView.frame = CGRectMake(0.0, topY, width, scrollHeight);
    self.scrollView.contentSize = CGSizeMake(width, buttonsHeight < scrollHeight ? scrollHeight : buttonsHeight);
    if (buttonsHeight < scrollHeight)
    {
        CGFloat lastIndex = (CGFloat) bottomButtons.count - 1;
        CGFloat bottomMargin = [OAUtilities getBottomMargin];
        for (NSInteger i = 0; i <= lastIndex; i++)
        {
            UIButton *btn = bottomButtons[i];
            BOOL lastButton = i == lastIndex;
            btn.frame = CGRectMake(0, scrollHeight - buttonHeight * (bottomButtons.count - i) - bottomMargin, width, buttonHeight + (lastButton ? bottomMargin : 0.0));
            [self adjustButtonInsets:btn];
            if (lastButton)
                [self adjustContentBy:bottomMargin btn:btn];
        }
        bottomDiv.hidden = NO;
    }
    else
    {
        CGFloat lastIndex = bottomButtons.count - 1;
        for (NSInteger i = 0; i <= lastIndex; i++)
        {
            UIButton *btn = bottomButtons[i];
            btn.frame = CGRectMake(0, topButtonsHeight + buttonHeight * i, width, buttonHeight);
            [self adjustButtonInsets:btn];
            if (i == lastIndex)
                [self adjustContentBy:0.0 btn:btn];
        }
        bottomDiv.hidden = YES;
    }
    
    CGSize badgeSize = _saleBadge.bounds.size;
    _saleBadge.frame = CGRectMake([self.scrollView isDirectionRTL] ? 16 : width - badgeSize.width - 16,
                                 (_menuButtonSale.bounds.size.height - badgeSize.height) / 2,
                                 badgeSize.width, badgeSize.height);

    CGFloat divX = ([self.scrollView isDirectionRTL]) ? 0 : 60.0;
    CGFloat divY = 49.5;
    CGFloat divW = width - 60;
    CGFloat divH = [SeparatorAppearance thicknessForView:self.view];
    
    for (CALayer *item in _menuButtonDivArray)
    {
        item.frame = CGRectMake(divX, divY, divW, divH);
    }
}

- (NSArray *)bottomButtons
{
    return @[
        self.menuButtonConfigureScreen,
        self.menuButtonPlugins,
        self.menuButtonSettings,
        self.menuButtonHelp
    ];
}

- (void)applyingAppTheme
{
    UIColor *divColor = [SeparatorAppearance color];
    for (CALayer *item in _menuButtonDivArray) {
        item.backgroundColor = divColor.CGColor;
    }
    
    for (UIButton *button in _menuButtonsArray) {
        [button setTintColor:[UIColor colorNamed:ACColorNameIconColorDefault]];
    }
}

- (void)adjustButtonInsets:(UIButton *)btn
{
    UIButtonConfiguration *config = btn.configuration;
    NSDirectionalEdgeInsets contentInsets = config.contentInsets;
    CGFloat leftSafeInset = MAX(self.view.safeAreaInsets.left,
            MAX(self.parentViewController.view.safeAreaInsets.left, self.view.window.safeAreaInsets.left));
    
    if ([btn isDirectionRTL])
    {
        btn.contentHorizontalAlignment = UIControlContentHorizontalAlignmentRight;
        contentInsets.leading = 10;
        contentInsets.trailing = leftSafeInset;
    }
    else
    {
        btn.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
        contentInsets.leading = leftSafeInset + 10;
        contentInsets.trailing = 0;
    }
    
    if (btn == _menuButtonSale && !_saleBadge.hidden)
        contentInsets.trailing = _saleBadge.bounds.size.width + 24;
    config.contentInsets = contentInsets;
    btn.configuration = config;
}

- (void)adjustContentBy:(CGFloat)bottomMargin btn:(UIButton *)btn {
    UIButtonConfiguration *config = btn.configuration;
    NSDirectionalEdgeInsets contentInsets = config.contentInsets;
    contentInsets.bottom = bottomMargin + contentInsets.top;
    config.contentInsets = contentInsets;
    btn.configuration = config;
}

- (UIButton *)createMenuButtonWithAction:(SEL)action
{
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    button.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
    button.contentVerticalAlignment = UIControlContentVerticalAlignmentCenter;
    button.titleLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
    button.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleBottomMargin;
    [button setTitleColor:[UIColor colorNamed:ACColorNameTextColorPrimary] forState:UIControlStateNormal];
    [button setTitleColor:[UIColor colorNamed:ACColorNameTextColorSecondary] forState:UIControlStateHighlighted];
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

- (void) viewDidLoad
{
    [super viewDidLoad];

    self.scrollView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    self.navigationController.delegate = self;
    _menuButtonSale = [self createMenuButtonWithAction:@selector(saleButtonClicked)];
    [self.scrollView addSubview:_menuButtonSale];
    _saleBadge = [SaleBadgeLabel new];
    [_menuButtonSale addSubview:_saleBadge];
    self.menuButtonStarMap = [self createMenuButtonWithAction:@selector(starMapButtonClicked:)];
    [self.scrollView addSubview:self.menuButtonStarMap];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(onPluginsChanged:)
                                                 name:OAPluginsHelperPluginStateChangedNotification
                                               object:nil];

    _menuButtonMapsDiv = [[CALayer alloc] init];
    _menuButtonMyDataDiv = [[CALayer alloc] init];
    _menuButtonMyWaypointsDiv = [[CALayer alloc] init];
    _menuButtonNavigationDiv = [[CALayer alloc] init];
    _menuButtonPlanRouteDiv = [[CALayer alloc] init];
    _menuButtonWeatherDiv = [[CALayer alloc] init];
    _menuButtonMapsAndResourcesDiv = [[CALayer alloc] init];
    _menuButtonConfigureScreenDiv = [[CALayer alloc] init];
    _menuButtonSettingsDiv = [[CALayer alloc] init];
    _menuButtonPluginsDiv = [[CALayer alloc] init];
    _menuButtonTravelGuidesDiv = [[CALayer alloc] init];
    _menuButtonExternalSensorsDiv = [[CALayer alloc] init];
    _menuButtonStarMapDiv = [[CALayer alloc] init];
    
    _menuButtonDivArray = @[_menuButtonMapsDiv,
                            _menuButtonMyDataDiv,
                            _menuButtonMyWaypointsDiv,
                            _menuButtonNavigationDiv,
                            _menuButtonPlanRouteDiv,
                            _menuButtonWeatherDiv,
                            _menuButtonMapsAndResourcesDiv,
                            _menuButtonConfigureScreenDiv,
                            _menuButtonSettingsDiv,
                            _menuButtonPluginsDiv,
                            _menuButtonTravelGuidesDiv,
                            _menuButtonExternalSensorsDiv,
                            _menuButtonStarMapDiv];
    
    _menuButtonsArray = @[_menuButtonSale,
                            _menuButtonMaps,
                            _menuButtonMyData,
                            _menuButtonMyWaypoints,
                            _menuButtonMapsAndResources,
                            _menuButtonConfigureScreen,
                            _menuButtonSettings,
                            _menuButtonHelp,
                            _menuButtonNavigation,
                            _menuButtonPlanRoute,
                            _menuButtonWeather,
                            _menuButtonPlugins,
                            _menuButtonTravelGuides,
                            _menuButtonExternalSensors,
                            _menuButtonStarMap];
    
    [_menuButtonMaps setTitle:OALocalizedString(@"configure_map") forState:UIControlStateNormal];
    [_menuButtonMyData setTitle:OALocalizedString(@"shared_string_my_places") forState:UIControlStateNormal];
    [_menuButtonMyWaypoints setTitle:OALocalizedString(@"map_markers") forState:UIControlStateNormal];
    [_menuButtonMapsAndResources setTitle:OALocalizedString(@"res_mapsres") forState:UIControlStateNormal];
    [_menuButtonConfigureScreen setTitle:OALocalizedString(@"layer_map_appearance") forState:UIControlStateNormal];
    [_menuButtonSettings setTitle:OALocalizedString(@"shared_string_settings") forState:UIControlStateNormal];
    [_menuButtonHelp setTitle:OALocalizedString(@"shared_string_help") forState:UIControlStateNormal];
    [_menuButtonNavigation setTitle:OALocalizedString(@"shared_string_navigation") forState:UIControlStateNormal];
    [_menuButtonPlanRoute setTitle:OALocalizedString(@"plan_route") forState:UIControlStateNormal];
    [_menuButtonWeather setTitle:OALocalizedString(@"shared_string_weather") forState:UIControlStateNormal];
    [_menuButtonPlugins setTitle:OALocalizedString(@"plugins_menu_group") forState:UIControlStateNormal];
    [_menuButtonTravelGuides setTitle:OALocalizedString(@"travel_guides_beta") forState:UIControlStateNormal];
    [_menuButtonExternalSensors setTitle:OALocalizedString(@"external_sensors_plugin_name") forState:UIControlStateNormal];
    [_menuButtonStarMap setTitle:OALocalizedString(@"star_map") forState:UIControlStateNormal];
    
    for (UIButton *button in _menuButtonsArray) {
        button.titleLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
        button.titleLabel.adjustsFontForContentSizeCategory = YES;
        [button setTitleColor:[UIColor colorNamed:ACColorNameTextColorPrimary] forState:UIControlStateHighlighted];
    }

    [_menuButtonMaps.layer addSublayer:_menuButtonMapsDiv];
    [_menuButtonMyData.layer addSublayer:_menuButtonMyDataDiv];
    [_menuButtonMyWaypoints.layer addSublayer:_menuButtonMyWaypointsDiv];
    [_menuButtonMapsAndResources.layer addSublayer:_menuButtonMapsAndResourcesDiv];
    [_menuButtonNavigation.layer addSublayer:_menuButtonNavigationDiv];
    [_menuButtonConfigureScreen.layer addSublayer:_menuButtonConfigureScreenDiv];
    [_menuButtonSettings.layer addSublayer:_menuButtonSettingsDiv];
    [_menuButtonPlanRoute.layer addSublayer:_menuButtonPlanRouteDiv];
    [_menuButtonWeather.layer addSublayer:_menuButtonWeatherDiv];
    [_menuButtonPlugins.layer addSublayer:_menuButtonPluginsDiv];
    [_menuButtonTravelGuides.layer addSublayer:_menuButtonTravelGuidesDiv];
    [_menuButtonExternalSensors.layer addSublayer:_menuButtonExternalSensorsDiv];
    [_menuButtonStarMap.layer addSublayer:_menuButtonStarMapDiv];
    
    [_menuButtonMaps setImage:[UIImage imageNamed:ACImageNameLeftMenuIconMap] forState:UIControlStateNormal];
    [_menuButtonMyData setImage:[UIImage imageNamed:ACImageNameLeftMenuIconMyPlaces] forState:UIControlStateNormal];
    [_menuButtonMyWaypoints setImage:[UIImage imageNamed:ACImageNameLeftMenuIconWaypoints] forState:UIControlStateNormal];
    [_menuButtonMapsAndResources setImage:[UIImage imageNamed:ACImageNameLeftMenuIconDownloadMap] forState:UIControlStateNormal];
    [_menuButtonConfigureScreen setImage:[UIImage imageNamed:ACImageNameLeftMenuConfigureScreen] forState:UIControlStateNormal];
    [_menuButtonSettings setImage:[UIImage imageNamed:ACImageNameLeftMenuIconSettings] forState:UIControlStateNormal];
    [_menuButtonHelp setImage:[UIImage imageNamed:ACImageNameLeftMenuIconAbout] forState:UIControlStateNormal];
    [_menuButtonNavigation setImage:[UIImage imageNamed:ACImageNameLeftMenuIconNavigation] forState:UIControlStateNormal];
    [_menuButtonPlanRoute setImage:[UIImage imageNamed:ACImageNameIcCustomRoutes] forState:UIControlStateNormal];
    [_menuButtonWeather setImage:[UIImage imageNamed:ACImageNameLeftMenuIconUmbrella] forState:UIControlStateNormal];
    [_menuButtonPlugins setImage:[UIImage imageNamed:ACImageNameLeftMenuIconPlugins] forState:UIControlStateNormal];
    [_menuButtonTravelGuides setImage:[UIImage imageNamed:ACImageNameIcCustomBackpack] forState:UIControlStateNormal];
    [_menuButtonExternalSensors setImage:[UIImage imageNamed:ACImageNameIcCustomSensor] forState:UIControlStateNormal];
    [_menuButtonStarMap setImage:[UIImage imageNamed:ACImageNameIcCustomTelescope] forState:UIControlStateNormal];
    
    [self applyingAppTheme];
    
    [self applyTableCellHighlightStyleToButtons];
}

- (void)applyTableCellHighlightStyleToButtons
{
    NSArray *buttons = [self bottomButtons];
    
    for (UIButton *button in _menuButtonsArray)
    {
        BOOL isBottom = [buttons containsObject:button];
        UIButtonConfiguration *config = [UIButtonConfiguration plainButtonConfiguration];
        config.imagePadding = 19;
        config.titleLineBreakMode = button == _menuButtonSale ? NSLineBreakByWordWrapping : NSLineBreakByTruncatingMiddle;
        
        button.configuration = config;
        button.titleLabel.numberOfLines = button == _menuButtonSale ? 0 : 1;
        button.configurationUpdateHandler = ^(UIButton *button) {
            UIButtonConfiguration *updatedConfig = button.configuration;
            UIBackgroundConfiguration *backgroundConfig = [UIBackgroundConfiguration listPlainCellConfiguration];
            
            if (button.isHighlighted)
            {
                backgroundConfig.backgroundColor = [UIColor colorNamed:ACColorNameSideMenuBGColorTap];
                updatedConfig.baseForegroundColor = [UIColor colorNamed:ACColorNameIconColorActive];
            }
            else
            {
                backgroundConfig.backgroundColor = isBottom ? button.backgroundColor : [UIColor colorNamed:ACColorNameGroupBg];
                updatedConfig.baseForegroundColor = [UIColor colorNamed:ACColorNameIconColorDefault];
            }
            updatedConfig.background = backgroundConfig;
            button.configuration = updatedConfig;
        };
    }
}

- (void) didReceiveMemoryWarning
{
    [super didReceiveMemoryWarning];
    // Dispose of any resources that can be recreated.
}

- (void)saleButtonClicked
{
    [self.sidePanelController toggleLeftPanel:self];
    [OADiscountHelper.instance openCurrentSale];
}

- (IBAction) mapsButtonClicked:(id)sender
{
    [self.sidePanelController toggleLeftPanel:self];
    [[OARootViewController instance].mapPanel mapSettingsButtonClick:sender];
}

- (IBAction) myDataButtonClicked:(id)sender
{
    [OAAnalyticsHelper logEvent:@"my_places_open"];
    [[OARootViewController instance].navigationController pushViewController:[[MyPlacesContainerViewController alloc] init] animated:YES];
}

- (IBAction) myDestinationsButtonClicked:(id)sender
{
    [self.sidePanelController toggleLeftPanel:self];
    [[OARootViewController instance].mapPanel showDestinations];
}

- (IBAction) navigationButtonClicked:(id)sender
{
    [self.sidePanelController toggleLeftPanel:self];
    [[OARootViewController instance].mapPanel onNavigationClick:NO];
}

- (IBAction)planRouteButtonClicked:(id)sender
{
    [self.sidePanelController toggleLeftPanel:self];
    InitialRoutePlanningBottomSheetViewController *bottomSheet = [[InitialRoutePlanningBottomSheetViewController alloc] init];
    [bottomSheet presentInViewController:OARootViewController.instance.mapPanel.mapViewController];
}

- (IBAction)weatherButtonClicked:(id)sender
{
    [self.sidePanelController toggleLeftPanel:self];
    [[OARootViewController instance].mapPanel.hudViewController changeWeatherToolbarVisible];
}

- (IBAction)starMapButtonClicked:(id)sender
{
    [self.sidePanelController toggleLeftPanel:self];
    AstronomyPlugin *plugin = (AstronomyPlugin *)[OAPluginsHelper getEnabledPlugin:AstronomyPlugin.class];
    [plugin showStarMap];
}

- (IBAction) configureScreenButtonClicked:(id)sender
{
    [self.sidePanelController toggleLeftPanel:self];
    [[OARootViewController instance].mapPanel showConfigureScreen];
}

- (IBAction) settingsButtonClicked:(id)sender
{
    [OAAnalyticsHelper logEvent:@"settings_open"];

    OAMainSettingsViewController* settingsViewController = [[OAMainSettingsViewController alloc] init];
    [self.navigationController pushViewController:settingsViewController animated:YES];
}

- (IBAction) mapsAndResourcesButtonClicked:(id)sender
{
    [OAAnalyticsHelper logEvent:@"download_maps_open"];

    OASuperViewController* resourcesViewController = [[UIStoryboard storyboardWithName:@"Resources" bundle:nil] instantiateInitialViewController];
    [self.navigationController pushViewController:resourcesViewController animated:YES];
}

- (IBAction)pluginsButtonClicked:(id)sender
{
    OAPluginsViewController *pluginsVC = [[OAPluginsViewController alloc] init];
    [self.navigationController pushViewController:pluginsVC animated:YES];
}

- (IBAction) helpButtonClicked:(id)sender
{
    [OAAnalyticsHelper logEvent:@"help_open"];
    OAHelpViewController *helpViewController = [[OAHelpViewController alloc] init];
    [self.navigationController pushViewController:helpViewController animated:YES];
}

- (IBAction) travelGuidesButtonClicked:(id)sender
{
    [self.sidePanelController toggleLeftPanel:self];
    [[OARootViewController instance].mapPanel showTravelGuides];
}

- (IBAction)externalSensorsButtonClicked:(id)sender
{
    [self.navigationController pushViewController:[[UIStoryboard storyboardWithName:@"BLEExternalSensors" bundle:nil] instantiateViewControllerWithIdentifier:@"BLEExternalSensors"] animated:YES];
}

- (UIStatusBarStyle) preferredStatusBarStyle
{
    return UIStatusBarStyleDefault;
}

- (BOOL) prefersStatusBarHidden
{
    return NO;
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection
{
    [super traitCollectionDidChange:previousTraitCollection];

    [self applyingAppTheme];
}

- (void) navigationController:(UINavigationController *)navigationController didShowViewController:(UIViewController *)viewController animated:(BOOL)animated
{
    [[OARootViewController instance] closeMenuAndPanelsAnimated:NO];
}

@end
