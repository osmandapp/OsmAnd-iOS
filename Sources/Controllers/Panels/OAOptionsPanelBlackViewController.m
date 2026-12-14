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
#import "OAAppSettings.h"
#import "OAMonitoringPlugin.h"
#import "OABackupHelper.h"
#import "OACloudBackupViewController.h"
#import "OACloudIntroductionViewController.h"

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
@property (strong, nonatomic) UIButton *menuButtonSearch;
@property (strong, nonatomic) UIButton *menuButtonTripRecording;
@property (strong, nonatomic) UIButton *menuButtonFavorites;
@property (strong, nonatomic) UIButton *menuButtonTracks;
@property (strong, nonatomic) UIButton *menuButtonOsmEdits;
@property (strong, nonatomic) UIButton *menuButtonCloud;

@end

@implementation OAOptionsPanelBlackViewController
{
    NSArray<CALayer *> *_menuButtonDivArray;
    NSArray<UIButton *> *_menuButtonsArray;

    NSDictionary<NSString *, UIButton *> *_menuButtonsById;
    NSMapTable<UIButton *, CALayer *> *_menuButtonDivs;
    NSArray<UIButton *> *_bottomButtons;

    OAAutoObserverProxy *_weatherChangeObserver;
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

    // Order and visibility come from the profile's "drawer_items" preference (same as Android).
    // Items above the divider are listed from the top, items below it are pinned to the bottom.
    DrawerMenuItemsSettings *drawerSettings = [DrawerMenuItemsSettings settingsFor:[[OAAppSettings sharedManager].applicationMode get]];
    NSArray<UIButton *> *topButtons = [self buttonsForIds:[drawerSettings topIds]];
    NSArray<UIButton *> *bottomButtons = [self buttonsForIds:[drawerSettings bottomIds]];
    _bottomButtons = bottomButtons;

    for (UIButton *button in _menuButtonsArray)
    {
        button.hidden = ![topButtons containsObject:button] && ![bottomButtons containsObject:button];
        [_menuButtonDivs objectForKey:button].hidden = NO;
    }
    if (bottomButtons.lastObject)
        [_menuButtonDivs objectForKey:bottomButtons.lastObject].hidden = YES;
    CALayer *bottomDiv = topButtons.lastObject ? [_menuButtonDivs objectForKey:topButtons.lastObject] : nil;

    NSInteger buttonsCount = topButtons.count + bottomButtons.count;
    CGFloat buttonsHeight = buttonHeight * buttonsCount;

    CGFloat scrollHeight = self.view.bounds.size.height - topY;

    self.scrollView.frame = CGRectMake(0.0, topY, width, scrollHeight);
    self.scrollView.contentSize = CGSizeMake(width, buttonsHeight < scrollHeight ? scrollHeight : buttonsHeight);
    if (buttonsHeight < scrollHeight)
    {
        for (NSInteger i = 0; i < topButtons.count; i++)
        {
            UIButton *btn = topButtons[i];
            btn.frame = CGRectMake(0, buttonHeight * i, width, buttonHeight);
            [self adjustButtonInsets:btn];
        }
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
        NSArray *buttons = [topButtons arrayByAddingObjectsFromArray:bottomButtons];
        CGFloat lastIndex = buttons.count - 1;
        for (NSInteger i = 0; i <= lastIndex; i++)
        {
            UIButton *btn = buttons[i];
            btn.frame = CGRectMake(0, buttonHeight * i, width, buttonHeight);
            [self adjustButtonInsets:btn];
            if (i == lastIndex)
                [self adjustContentBy:0.0 btn:btn];
        }
        if (bottomButtons.count > 0)
            bottomDiv.hidden = YES;
    }
    
    CGFloat divX = ([self.scrollView isDirectionRTL]) ? 0 : 60.0;
    CGFloat divY = 49.5;
    CGFloat divW = width - 60;
    CGFloat divH = [SeparatorAppearance thicknessForView:self.view];
    
    for (CALayer *item in _menuButtonDivArray)
    {
        item.frame = CGRectMake(divX, divY, divW, divH);
    }

    for (UIButton *button in _menuButtonsArray)
        [button setNeedsUpdateConfiguration];
}

- (NSArray<UIButton *> *)buttonsForIds:(NSArray<NSString *> *)ids
{
    NSMutableArray<UIButton *> *buttons = [NSMutableArray array];
    for (NSString *itemId in ids)
    {
        UIButton *button = _menuButtonsById[itemId];
        if (button)
            [buttons addObject:button];
    }
    return buttons;
}

- (BOOL)isBottomButton:(UIButton *)button
{
    return [_bottomButtons containsObject:button];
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
    self.menuButtonStarMap = [self createMenuButtonWithAction:@selector(starMapButtonClicked:)];
    [self.scrollView addSubview:self.menuButtonStarMap];
    self.menuButtonSearch = [self createMenuButtonWithAction:@selector(searchButtonClicked:)];
    [self.scrollView addSubview:self.menuButtonSearch];
    self.menuButtonTripRecording = [self createMenuButtonWithAction:@selector(tripRecordingButtonClicked:)];
    [self.scrollView addSubview:self.menuButtonTripRecording];
    self.menuButtonFavorites = [self createMenuButtonWithAction:@selector(favoritesButtonClicked:)];
    [self.scrollView addSubview:self.menuButtonFavorites];
    self.menuButtonTracks = [self createMenuButtonWithAction:@selector(tracksButtonClicked:)];
    [self.scrollView addSubview:self.menuButtonTracks];
    self.menuButtonOsmEdits = [self createMenuButtonWithAction:@selector(osmEditsButtonClicked:)];
    [self.scrollView addSubview:self.menuButtonOsmEdits];
    self.menuButtonCloud = [self createMenuButtonWithAction:@selector(cloudButtonClicked:)];
    [self.scrollView addSubview:self.menuButtonCloud];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(onPluginsChanged:)
                                                 name:OAPluginsHelperPluginStateChangedNotification
                                               object:nil];

    _menuButtonsById = @{
        DrawerMenuItemsSettings.configureMapId : _menuButtonMaps,
        DrawerMenuItemsSettings.myPlacesId : _menuButtonMyData,
        DrawerMenuItemsSettings.favoritesId : _menuButtonFavorites,
        DrawerMenuItemsSettings.tracksId : _menuButtonTracks,
        DrawerMenuItemsSettings.osmEditsId : _menuButtonOsmEdits,
        DrawerMenuItemsSettings.mapMarkersId : _menuButtonMyWaypoints,
        DrawerMenuItemsSettings.searchId : _menuButtonSearch,
        DrawerMenuItemsSettings.downloadMapsId : _menuButtonMapsAndResources,
        DrawerMenuItemsSettings.travelGuidesId : _menuButtonTravelGuides,
        DrawerMenuItemsSettings.directionsId : _menuButtonNavigation,
        DrawerMenuItemsSettings.measureDistanceId : _menuButtonPlanRoute,
        DrawerMenuItemsSettings.tripRecordingId : _menuButtonTripRecording,
        DrawerMenuItemsSettings.weatherForecastId : _menuButtonWeather,
        DrawerMenuItemsSettings.starMapId : _menuButtonStarMap,
        DrawerMenuItemsSettings.antPlusId : _menuButtonExternalSensors,
        DrawerMenuItemsSettings.backupRestoreId : _menuButtonCloud,
        DrawerMenuItemsSettings.configureScreenId : _menuButtonConfigureScreen,
        DrawerMenuItemsSettings.pluginsId : _menuButtonPlugins,
        DrawerMenuItemsSettings.settingsId : _menuButtonSettings,
        DrawerMenuItemsSettings.helpId : _menuButtonHelp
    };

    NSMutableArray<UIButton *> *buttons = [NSMutableArray array];
    NSMutableArray<CALayer *> *divs = [NSMutableArray array];
    _menuButtonDivs = [NSMapTable strongToStrongObjectsMapTable];
    for (NSString *itemId in _menuButtonsById)
    {
        UIButton *button = _menuButtonsById[itemId];
        DrawerMenuItem *item = [DrawerMenuItemsSettings itemFor:itemId];
        [button setTitle:item.title forState:UIControlStateNormal];
        [button setImage:[UIImage templateImageNamed:item.iconName] forState:UIControlStateNormal];
        button.titleLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
        button.titleLabel.adjustsFontForContentSizeCategory = YES;
        [button setTitleColor:[UIColor colorNamed:ACColorNameTextColorPrimary] forState:UIControlStateHighlighted];

        CALayer *div = [[CALayer alloc] init];
        [button.layer addSublayer:div];
        [_menuButtonDivs setObject:div forKey:button];
        [buttons addObject:button];
        [divs addObject:div];
    }
    _menuButtonsArray = buttons;
    _menuButtonDivArray = divs;

    [self applyingAppTheme];
    
    [self applyTableCellHighlightStyleToButtons];
}

- (void)applyTableCellHighlightStyleToButtons
{
    __weak __typeof(self) weakSelf = self;
    for (UIButton *button in _menuButtonsArray)
    {
        UIButtonConfiguration *config = [UIButtonConfiguration plainButtonConfiguration];
        config.imagePadding = 19;
        config.titleLineBreakMode = NSLineBreakByTruncatingMiddle;
        
        button.configuration = config;
        button.configurationUpdateHandler = ^(UIButton *button) {
            BOOL isBottom = [weakSelf isBottomButton:button];
            UIButtonConfiguration *updatedConfig = button.configuration;
            UIBackgroundConfiguration *backgroundConfig = [UIBackgroundConfiguration listPlainCellConfiguration];
            
            if (button.isHighlighted)
            {
                backgroundConfig.backgroundColor = [UIColor colorNamed:ACColorNameSideMenuBGColorTap];
                updatedConfig.baseForegroundColor = [UIColor colorNamed:ACColorNameIconColorActive];
            }
            else
            {
                backgroundConfig.backgroundColor = [UIColor colorNamed:isBottom ? ACColorNameViewBg : ACColorNameGroupBg];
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

- (void)searchButtonClicked:(id)sender
{
    [self.sidePanelController toggleLeftPanel:self];
    [[OARootViewController instance].mapPanel openSearch];
}

- (void)tripRecordingButtonClicked:(id)sender
{
    [self.sidePanelController toggleLeftPanel:self];
    OAMonitoringPlugin *plugin = (OAMonitoringPlugin *)[OAPluginsHelper getEnabledPlugin:OAMonitoringPlugin.class];
    [plugin showTripRecordingDialog];
}

- (void)favoritesButtonClicked:(id)sender
{
    [self openMyPlacesTab:TabFavorites];
}

- (void)tracksButtonClicked:(id)sender
{
    [self openMyPlacesTab:TabTracks];
}

- (void)osmEditsButtonClicked:(id)sender
{
    [self openMyPlacesTab:TabOsm];
}

- (void)openMyPlacesTab:(enum Tab)tab
{
    MyPlacesContainerViewController *myPlaces = [[MyPlacesContainerViewController alloc] init];
    [myPlaces loadViewIfNeeded];
    myPlaces.selectedTab = tab;
    [[OARootViewController instance].navigationController pushViewController:myPlaces animated:YES];
}

- (void)cloudButtonClicked:(id)sender
{
    UIViewController *vc;
    if (OABackupHelper.sharedInstance.isRegistered)
        vc = [[OACloudBackupViewController alloc] init];
    else
        vc = [[OACloudIntroductionViewController alloc] init];
    [self.navigationController pushViewController:vc animated:YES];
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
