//
//  OAPluginDetailsViewController.m
//  OsmAnd
//
//  Created by Alexey Kulish on 22/07/15.
//  Copyright (c) 2015 OsmAnd. All rights reserved.
//

#import "OAPluginDetailsViewController.h"
#import "OAUtilities.h"
#import "OAIAPHelper.h"
#import "OAProducts.h"
#import "Localization.h"
#import "OAPluginPopupViewController.h"
#import "OAPurchasesViewController.h"
#import <AFNetworking/AFNetworkReachabilityManager.h>
#import "OASizes.h"
#import "OARootViewController.h"
#import "OAChoosePlanHelper.h"
#import "OAPlugin.h"
#import "OAColors.h"
#import "OAOsmandDevelopmentViewController.h"
#import "OATripRecordingSettingsViewController.h"
#import "OAOsmEditingSettingsViewController.h"
#import "OAWeatherSettingsViewController.h"
#import "OAWikipediaSettingsViewController.h"
#import <SafariServices/SafariServices.h>
#import "OsmAnd_Maps-Swift.h"
#import "GeneratedAssetSymbols.h"
#import "OAPluginsHelper.h"
#import "OACustomPlugin.h"
#import "OAOnlinePlugin.h"

#define kPriceButtonTextInset 8.0
#define kPriceButtonMinTextWidth 80.0
#define kPriceButtonMinTextHeight 40.0
#define kPriceButtonRectBorder 15.0

typedef NS_ENUM(NSInteger, EOAPluginScreenType) {
    EOAPluginScreenTypeProduct = 0,
    EOAPluginScreenTypeCustomPlugin,
    EOAPluginScreenTypeOnlinePlugin
};

@interface OAPluginDetailsViewController () <UITextViewDelegate, SFSafariViewControllerDelegate, OAPluginInstallListener>

@end

@implementation OAPluginDetailsViewController
{
    OAIAPHelper *_iapHelper;
    OAPlugin *_plugin;
    EOAPluginScreenType _screenType;
    UIViewController *_settingsViewController;

    CALayer *_horizontalLineDesc;
}

#pragma mark - Initialization

- (instancetype) initWithProduct:(OAProduct *)product
{
    self = [super initWithNibName:@"OAPluginDetailsViewController" bundle:nil];
    if (self)
    {
        _product = product;
        _screenType = EOAPluginScreenTypeProduct;
        _settingsViewController = [self getSettingsViewController];
        [self commonInit];
    }
    return self;
}

- (instancetype) initWithCustomPlugin:(OACustomPlugin *)plugin
{
    self = [super initWithNibName:@"OAPluginDetailsViewController" bundle:nil];
    if (self)
    {
        _plugin = plugin;
        _screenType = EOAPluginScreenTypeCustomPlugin;
        [self commonInit];
    }
    return self;
}

- (instancetype) initWithOnlinePlugin:(OAOnlinePlugin *)plugin
{
    self = [super initWithNibName:@"OAPluginDetailsViewController" bundle:nil];
    if (self)
    {
        _plugin = plugin;
        _screenType = EOAPluginScreenTypeOnlinePlugin;
        [self commonInit];
    }
    return self;
}

- (void)commonInit
{
    _iapHelper = [OAIAPHelper sharedInstance];
}

- (void)registerNotifications
{
    [self addNotification:OAIAPProductPurchasedNotification selector:@selector(productPurchased:)];
    if (_screenType == EOAPluginScreenTypeProduct)
    {
        [self addNotification:OAIAPProductsRequestStateChangedNotification selector:@selector(productsRequested:)];
        [self addNotification:kReachabilityChangedNotification selector:@selector(productsRequested:)];
    }
    else
    {
        [self addNotification:OAIAPProductsRequestSucceedNotification selector:@selector(productsRequested:)];
    }
}

#pragma mark - Base UI

- (NSString *)getTitle
{
    return _plugin ? _plugin.getName : _product ? _product.localizedTitle : @"";
}

- (EOABaseNavbarColorScheme)getNavbarColorScheme;
{
    return EOABaseNavbarColorSchemeOrange;
}

- (NSArray<UIBarButtonItem *> *)getRightNavbarButtons
{
    if (_settingsViewController == nil)
    {
        return nil;
    }
    else
    {
        return @[[self createRightNavbarButton:nil
                                      iconName:ACImageNameIcNavbarSettings
                                        action:@selector(onRightNavbarButtonPressed)
                                          menu:nil]];
    }
}

#pragma mark - UIViewController

- (void) viewDidLoad
{
    [super viewDidLoad];

    _horizontalLineDesc = [CALayer layer];
    _horizontalLineDesc.backgroundColor = [[SeparatorAppearance color] CGColor];
    [self.detailsView.layer addSublayer:_horizontalLineDesc];
    
    self.priceButton.layer.cornerRadius = 4;
    self.priceButton.layer.masksToBounds = YES;
    
    self.buttonDeleteCustomPlugin.hidden = _screenType != EOAPluginScreenTypeCustomPlugin;
    self.buttonDeleteCustomPlugin.userInteractionEnabled = !self.buttonDeleteCustomPlugin.hidden;

    self.descTextView.delegate = self;
    self.descLabel.text = OALocalizedStringUp(@"shared_string_description");
    self.descLabel.font = [UIFont scaledSystemFontOfSize:13. weight:UIFontWeightSemibold];

    UIImage *screenshotImage;
    if (_screenType == EOAPluginScreenTypeProduct)
    {
        NSString *screenshotName = [_product productScreenshotName];
        if (screenshotName)
            screenshotImage = [UIImage imageNamed:screenshotName];
    }
    else if (_screenType == EOAPluginScreenTypeCustomPlugin || _screenType == EOAPluginScreenTypeOnlinePlugin)
    {
        screenshotImage = _plugin.getAssetResourceImage;
    }
    self.screenshot.image = screenshotImage;
    
    UIImage *logo;
    if (_screenType == EOAPluginScreenTypeProduct)
    {
        NSString *iconName = [_product productIconName];
        if (iconName)
        {
            logo = [UIImage templateImageNamed:iconName];
            self.icon.tintColor = UIColorFromRGB(plugin_icon_green);
        }
        self.icon.contentMode = UIViewContentModeCenter;
    }
    else if (_screenType == EOAPluginScreenTypeCustomPlugin || _screenType == EOAPluginScreenTypeOnlinePlugin)
    {
        logo = [_plugin getLogoResource];
        self.icon.contentMode = UIViewContentModeScaleAspectFit;
    }
    self.icon.image = logo;
    
    [self updatePurchaseButton];
    [self updateSettingsButtonState];
}

- (void)updateSettingsButtonState {
    NSArray *supportedIdentifiers = @[
        kInAppId_Addon_External_Sensors,
        kInAppId_Addon_Vehicle_Metrics,
        kInAppId_Addon_Ais_Tracker
    ];

    if ([supportedIdentifiers containsObject:_product.productIdentifier]) {
        BOOL isEnabled = _product.isPurchased && !_product.disabled;
        [self.navigationItem setRightBarButtonItemsIsEnabled:isEnabled tintColor:nil];
    }
}

- (void) viewWillAppear:(BOOL)animated
{
    [super viewWillAppear:animated];

    if (_screenType == EOAPluginScreenTypeProduct)
        [[OARootViewController instance] requestProductsWithProgress:NO reload:NO];
}

- (void) viewWillLayoutSubviews
{
    [super viewWillLayoutSubviews];
    
    CGFloat w;
    
    CGFloat navbarHeight = self.navigationController.navigationBar.frame.origin.y + self.navigationController.navigationBar.frame.size.height;
    if ([OAUtilities isPortrait])
    {
        w = DeviceScreenWidth;
        _screenshot.frame = CGRectMake(0.0, navbarHeight, w, 220.0);
        
        _detailsView.frame = CGRectMake(0.0, navbarHeight + _screenshot.frame.size.height, w, DeviceScreenHeight - _screenshot.frame.size.height - navbarHeight);
    }
    else
    {
        w = DeviceScreenWidth / 2.0;
        
        _screenshot.frame = CGRectMake(0.0, navbarHeight, w, DeviceScreenHeight - navbarHeight);
        
        _detailsView.frame = CGRectMake(w, navbarHeight, DeviceScreenWidth - w, DeviceScreenHeight - navbarHeight);
        
    }

    _priceButton.frame = CGRectMake(_detailsView.bounds.size.width - _detailsView.safeAreaInsets.right - _priceButton.frame.size.width - 15.0, 15.0, _priceButton.frame.size.width, _priceButton.frame.size.height);

    _buttonDeleteCustomPlugin.frame = CGRectMake(CGRectGetMinX(_priceButton.frame) - 16. - 30., CGRectGetMinY(_priceButton.frame) + 5.0, 30., 30.);

    CGFloat contentWidth = _detailsView.bounds.size.width - _detailsView.safeAreaInsets.left - _detailsView.safeAreaInsets.right;
    _descLabel.frame = CGRectMake(_detailsView.safeAreaInsets.left + 15.0, 85.0, contentWidth - 30.0, _descLabel.frame.size.height);
    _descTextView.frame = CGRectMake(_detailsView.safeAreaInsets.left + 10.0, 105.0, contentWidth - 20.0, _detailsView.frame.size.height - 105.0);

    _horizontalLineDesc.frame = CGRectMake(_detailsView.safeAreaInsets.left + 15.0, 70.0, contentWidth - 30.0, [SeparatorAppearance thicknessForView:self.view]);
}

- (BOOL)isRefreshingProductsOnline
{
    return AFNetworkReachabilityManager.sharedManager.isReachable && [_iapHelper isProductsRequestInProgress];
}

- (void) updatePurchaseButton
{
    NSString *desc = nil;
    NSAttributedString *attrDesc = nil;
    NSString *price;
    
    if (_screenType == EOAPluginScreenTypeProduct)
    {
        desc = _product.localizedDescriptionExt;
        if (!_product.free)
            price = [OALocalizedString(@"buy") uppercaseStringWithLocale:[NSLocale currentLocale]];
    }
    else if (_screenType == EOAPluginScreenTypeCustomPlugin || _screenType == EOAPluginScreenTypeOnlinePlugin)
    {
        attrDesc = [OAUtilities attributedStringFromHtmlString:_plugin.getDescription fontSize:17 textColor:[UIColor colorNamed:ACColorNameTextColorPrimary]];
    }

    [self applyLocalization];

    if (desc)
    {
        self.descTextView.text = desc;
    }
    else if (attrDesc)
    {
        self.descTextView.attributedText = attrDesc;
        self.descTextView.linkTextAttributes = @{NSForegroundColorAttributeName: [UIColor colorNamed:ACColorNameTextColorActive]};
    }
    
    BOOL purchased = NO;
    BOOL disabled = YES;
    
    if (_screenType == EOAPluginScreenTypeProduct)
    {
        purchased = [_product isPurchased];
        disabled = _product.disabled;
        self.priceButton.enabled = purchased || ![self isRefreshingProductsOnline];
    }
    else if (_screenType == EOAPluginScreenTypeCustomPlugin)
    {
        purchased = YES;
        disabled = ![_plugin isEnabled];
    }
    else if (_screenType == EOAPluginScreenTypeOnlinePlugin)
    {
        purchased = YES;
        disabled = NO;
    }

    if (_screenType == EOAPluginScreenTypeOnlinePlugin)
    {
        self.priceButton.layer.borderWidth = 0.0;
        self.priceButton.backgroundColor = [UIColor colorNamed:ACColorNameIconColorSelected];
        self.priceButton.tintColor = [UIColor whiteColor];
        [self.priceButton setTitle:OALocalizedString(@"shared_string_install") forState:UIControlStateNormal];
    }
    else if (purchased)
    {
        [self.priceButton setTitle:@"" forState:UIControlStateNormal];
        if (!disabled)
        {
            self.priceButton.layer.borderWidth = 0.0;
            self.priceButton.backgroundColor = [UIColor colorNamed:ACColorNameIconColorSelected];
            self.priceButton.tintColor = [UIColor whiteColor];
            [self.priceButton setImage:[UIImage imageNamed:ACImageNameIcCheckmarkBigEnable] forState:UIControlStateNormal];
        }
        else
        {
            self.priceButton.layer.borderWidth = 0.8;
            self.priceButton.layer.borderColor = [UIColor colorNamed:ACColorNameIconColorSelected].CGColor;
            self.priceButton.backgroundColor = [UIColor clearColor];
            self.priceButton.tintColor = [UIColor colorNamed:ACColorNameIconColorSelected];
            [self.priceButton setImage:[UIImage imageNamed:ACImageNameIcCheckmarkBigEnable] forState:UIControlStateNormal];
        }
    }
    else
    {
        self.priceButton.layer.borderWidth = 0.0;
        self.priceButton.backgroundColor = [UIColor colorNamed:ACColorNameIconColorSelected];
        self.priceButton.tintColor = [UIColor whiteColor];
        [self.priceButton setImage:nil forState:UIControlStateNormal];
        [self.priceButton setTitle:price forState:UIControlStateNormal];
    }
    
    [self.priceButton sizeToFit];
    CGSize priceSize = CGSizeMake(MAX(kPriceButtonMinTextWidth, self.priceButton.bounds.size.width + (!purchased ? kPriceButtonTextInset * 2.0 : 0.0)), kPriceButtonMinTextHeight);
    CGRect priceFrame = self.priceButton.frame;
    priceFrame.origin = CGPointMake(_detailsView.bounds.size.width - _detailsView.safeAreaInsets.right - priceSize.width - kPriceButtonRectBorder, 15.0);
    priceFrame.size = priceSize;
    self.priceButton.frame = priceFrame;
}

#pragma mark - UITextViewDelegate

- (BOOL)textView:(UITextView *)textView shouldInteractWithURL:(NSURL *)URL inRange:(NSRange)characterRange interaction:(UITextItemInteraction)interaction
{
    NSString *originalURLString = URL.absoluteString;
    NSString *localizedURLString = [originalURLString localizedURLIfAvailable];
    
    NSURL *localizedURL = [NSURL URLWithString:localizedURLString];
    if (!localizedURL) {
        localizedURL = URL;
    }
    
    SFSafariViewController *safariViewController = [[SFSafariViewController alloc] initWithURL:localizedURL];
    [self presentViewController:safariViewController animated:YES completion:nil];
    return NO;
}

#pragma mark - SFSafariViewControllerDelegate

- (void)safariViewControllerDidFinish:(SFSafariViewController *)controller
{
    [controller dismissViewControllerAnimated:YES completion:nil];
}

#pragma mark - Selectors

- (void)onRightNavbarButtonPressed
{
    if (_settingsViewController)
        [self showViewController:_settingsViewController];
}

- (void)productPurchased:(NSNotification *)notification
{
    dispatch_async(dispatch_get_main_queue(), ^{
        [self updatePurchaseButton];
        [self updateSettingsButtonState];
        [OAPluginPopupViewController showProductAlert:_product afterPurchase:YES];
    });
}

- (void)productsRequested:(NSNotification *)notification
{
    dispatch_async(dispatch_get_main_queue(), ^{
        [self updatePurchaseButton];
        [self updateSettingsButtonState];
    });
}

- (IBAction)deleteButtonClicked:(id)sender
{
    [OAPluginsHelper removeCustomPlugin:(OACustomPlugin *)_plugin];
    if (self.delegate)
        [self.delegate onCustomPluginDeleted];
    [self dismissViewController];
}

- (IBAction)priceButtonClicked:(id)sender
{
    if (_screenType == EOAPluginScreenTypeProduct)
    {
        BOOL purchased = [_product isPurchased];
        BOOL disabled = _product.disabled;
        if (purchased)
        {
            if (disabled)
            {
                [_iapHelper enableProduct:_product.productIdentifier];
                [OAPluginPopupViewController showProductAlert:_product afterPurchase:NO];
            }
            else
            {
                [_iapHelper disableProduct:_product.productIdentifier];
            }
            [self updatePurchaseButton];
            [self updateSettingsButtonState];
            
            return;
        }
        
        if (![self isRefreshingProductsOnline])
            [OAChoosePlanHelper showChoosePlanScreenWithProduct:_product navController:self.navigationController];
    }
    else if (_screenType == EOAPluginScreenTypeOnlinePlugin)
    {
        [_plugin install:self];
    }
    else
    {
        [OAPluginsHelper enablePlugin:_plugin enable:![_plugin isEnabled]];
        [self updatePurchaseButton];
        [self updateSettingsButtonState];
    }
}

#pragma mark - Aditions

- (UIViewController *) getSettingsViewController
{
    if ([_product isKindOfClass:OATrackRecordingProduct.class])
        return [[OATripRecordingSettingsViewController alloc] initWithSettingsType:kTripRecordingSettingsScreenGeneral applicationMode:[OAAppSettings sharedManager].applicationMode.get];
    else if ([_product isKindOfClass:OAOsmEditingProduct.class])
        return [[OAOsmEditingSettingsViewController alloc] init];
    else if ([_product isKindOfClass:OAWeatherProduct.class])
        return [[OAWeatherSettingsViewController alloc] initWithAppMode:[OAAppSettings sharedManager].applicationMode.get];
    else if ([_product isKindOfClass:OAOsmandDevelopmentProduct.class])
        return [[OAOsmandDevelopmentViewController alloc] init];
    else if ([_product isKindOfClass:OAWikiProduct.class])
        return [[OAWikipediaSettingsViewController alloc] initWithAppMode:[OAAppSettings sharedManager].applicationMode.get];
    else if ([_product isKindOfClass:OAExternalSensorsProduct.class])
        return [[UIStoryboard storyboardWithName:@"BLEExternalSensors" bundle:nil] instantiateViewControllerWithIdentifier:@"BLEExternalSensors"];
    else if ([_product isKindOfClass:OAVehicleMetricsProduct.class])
        return [[UIStoryboard storyboardWithName:@"VehicleMetricsSensors" bundle:nil] instantiateViewControllerWithIdentifier:@"VehicleMetricsSensors"];
    else if ([_product isKindOfClass:AisTrackerProduct.class])
        return [[OAPluginsHelper getPlugin:AisTrackerPlugin.class] getSettingsController];
    
    return nil;
}

#pragma mark - OAPluginInstallListener

- (void) onPluginInstall
{
    [self.navigationController popToRootViewControllerAnimated:YES];
}

@end
