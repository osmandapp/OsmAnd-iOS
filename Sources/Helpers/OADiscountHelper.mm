//
//  OADiscountHelper.m
//  OsmAnd
//
//  Created by Alexey Kulish on 07/02/2017.
//  Copyright © 2017 OsmAnd. All rights reserved.
//
//  OsmAnd/src/net/osmand/plus/helpers/DiscountHelper.java
//  git revision f5f971874f8bffbb6471d905f699874519957f4f

#import "OADiscountHelper.h"
#import <AFNetworking/AFNetworkReachabilityManager.h>
#import "OAAppSettings.h"
#import "OARoutingHelper.h"
#import "OARootViewController.h"
#import "OAMapPanelViewController.h"
#import "OAMapViewController.h"
#import "OAUtilities.h"
#import "OAPluginsViewController.h"
#import "OAPluginDetailsViewController.h"
#import "OAIAPHelper.h"
#import "OAProducts.h"
#import "OAManageResourcesViewController.h"
#import "OASearchUICore.h"
#import "OAQuickSearchHelper.h"
#import "OAQuickSearchListItem.h"
#import "OAPOIFiltersHelper.h"
#import "OAPOIFilter.h"
#import "OAPOIUIFilter.h"
#import "OAChoosePlanHelper.h"
#import "OAChoosePlanViewController.h"
#import "OAAppVersion.h"
#import "OAPOIType.h"
#import "OAPOICategory.h"
#import "OASearchResult.h"
#import "OsmAndApp.h"
#import "GeneratedAssetSymbols.h"
#import "OsmAnd_Maps-Swift.h"

static NSString * const URL = @"https://osmand.net/api/motd";
static NSString * const choosePlanRoute = @"show-choose-plan:";
static NSString * const unlimitedMapDownloadsURL = @"show-choose-plan:unlimited-map-downloads";
static NSString * const freeVersionSaleURL = @"show-choose-plan:free-version";
static NSString * const proSaleURL = @"show-choose-plan:osmand-pro";
static NSString * const mapsPlusSaleURL = @"show-choose-plan:osmand-maps-plus";
NSNotificationName const OADiscountInfoUpdatedNotification = @"OADiscountInfoUpdatedNotification";

static NSString * const FEATURE_PRO = @"pro";
static NSString * const FEATURE_MAPS = @"maps";
static NSString * const FEATURE_LIVE = @"live_maps";
static NSString * const FEATURE_CONTOURS = @"contours";
static NSString * const FEATURE_NAUTICAL = @"nautical";

@interface OADiscountNavigationController : UINavigationController
@end

@implementation OADiscountNavigationController

- (UIViewController *)childViewControllerForStatusBarHidden
{
    return self.topViewController;
}

@end

@implementation OAPurchaseCondition

@synthesize helper;

- (instancetype) initWithIAPHelper:(OAIAPHelper *)helper
{
    self = [super init];
    if (self)
    {
        self.helper = helper;
    }
    return self;
}

- (NSString *) getId
{
    return  @"";
}

- (BOOL) matches:(NSString *)value
{
    return NO;
}

@end

@implementation OANotPurchasedFeatureCondition

- (NSString *) getId
{
    return @"not_purchased_feature";
}

- (BOOL) matches:(NSString *)value
{
    if ([FEATURE_PRO isEqualToString:value])
        return !OAIAPHelper.isOsmAndProAvailable;
    else if ([FEATURE_MAPS isEqualToString:value])
        return !OAIAPHelper.isSubscribedToMaps && !OAIAPHelper.isFullVersionPurchased;
    else if ([FEATURE_LIVE isEqualToString:value])
        return !OAIAPHelper.isSubscribedToLiveUpdates;
    else if ([FEATURE_CONTOURS isEqualToString:value])
        return !OAIAPHelper.isContourLinesPurchased;
    else if ([FEATURE_NAUTICAL isEqualToString:value])
        return !OAIAPHelper.isDepthContoursPurchased;

    return NO;
}

@end

@implementation OANotPurchasedSubscriptionCondition

- (NSString *) getId
{
    return @"not_purchased_subscription";
}

- (BOOL) matches:(NSString *)value
{
    OASubscription *subscription = [self.helper.subscriptionList getSubscriptionByIdentifier:value];
    return !subscription || ![subscription isPurchased];
}

@end

@implementation OAPurchasedSubscriptionCondition

- (NSString *) getId
{
    return @"purchased_subscription";
}

- (BOOL) matches:(NSString *)value
{
    OASubscription *subscription = [self.helper.subscriptionList getSubscriptionByIdentifier:value];
    return subscription && [subscription isPurchased];
}

@end

@implementation OANotPurchasedPluginCondition

- (NSString *) getId
{
    return @"not_purchased_plugin";
}

- (BOOL) matches:(NSString *)value
{
    OAProduct *product = [self.helper product:value];
    return !product || ![product isPurchased];
}

@end

@implementation OAPurchasedPluginCondition

- (NSString *) getId
{
    return @"purchased_plugin";
}

- (BOOL) matches:(NSString *)value
{

    OAProduct *product = [self.helper product:value];
    return product && [product isPurchased];
}

@end

@implementation OANotPurchasedInAppPurchaseCondition

-(NSString *) getId
{
    return @"not_purchased_inapp";
}

- (BOOL) matches:(NSString *)value
{
    OAProduct *product = [self.helper product:value];
    return !product || ![product isPurchased];
}

@end

@implementation OAPurchasedInAppPurchaseCondition

- (NSString *) getId
{
    return @"purchased_inapp";
}

- (BOOL) matches:(NSString *)value
{
    OAProduct *product = [self.helper product:value];
    return product && [product isPurchased];
}

@end

@implementation OADiscountHelper
{
    NSTimeInterval _lastCheckTime;
    NSString *_title;
    NSString *_description;
    NSString *_textButtonTitle;
    NSString *_icon;
    NSString *_url;
    NSArray *_conditions;
    NSSet<OAProduct *> *_purchaseExclusions;
    UIColor *_backgroundColor;
    UIColor *_titleColor;
    UIColor *_descriptionColor;
    UIColor *_buttonTitleColor;

    OAProduct *_product;
    NSDate *_saleStart;
    NSDate *_saleEnd;
    int _saleId;
    int _maxTotalShow;
    int _showStartFrequency;
    double _showDayFrequency;
    NSUInteger _campaignGeneration;
    BOOL _shownThisSession;
    BOOL _testSaleShown;
    BOOL _didCheckAtStartup;
    BOOL _startupRequest;
    BOOL _presentationPending;
    BOOL _presentationDeferred;
    BOOL _testSaleLoaded;
    NSString *_currentSaleDiscount;
}

+ (OADiscountHelper *) instance
{
    static dispatch_once_t once;
    static OADiscountHelper * sharedInstance;
    dispatch_once(&once, ^{
        sharedInstance = [[self alloc] init];
    });
    return sharedInstance;
}

- (NSString *)simulatedSaleRoute
{
    OAAppSettings *settings = OAAppSettings.sharedManager;
    if (!settings.isSaleSimulationEnabled.get)
        return nil;
    return settings.simulateMapsPlusDiscount.get ? mapsPlusSaleURL : proSaleURL;
}

- (void)checkAndDisplay
{
    BOOL startup = !_didCheckAtStartup;
    _didCheckAtStartup = YES;
    NSString *testURL = self.simulatedSaleRoute;
    if (_testSaleLoaded && ![_url isEqualToString:testURL])
        [self clearTestSale];
    if ([self arePromotionsDisabled])
        return;
    [self retryDeferredPresentation];
    if (testURL)
    {
        [self loadTestSaleForURL:testURL];
        return;
    }
    NSTimeInterval currentTime = NSDate.date.timeIntervalSince1970;
    if (currentTime - _lastCheckTime < 60 * 60 * 24 || !AFNetworkReachabilityManager.sharedManager.isReachable)
        return;
    _startupRequest = startup;
    _lastCheckTime = currentTime;
    
    OsmAndAppInstance app = OsmAndApp.instance;
    NSString *url = [NSString stringWithFormat:@"%@?os=ios&version=%@&nd=%d&ns=%d&lang=%@",
                     URL, OAAppVersion.getVersion, app.getAppInstalledDays, app.getAppExecCount, app.getLanguageCode];
    NSArray<NSString *> *features = [self getFeatures];
    if (features.count > 0)
        url = [url stringByAppendingString:[NSString stringWithFormat:@"&features=%@", [features componentsJoinedByString:@","]]];

    NSString *aid = app.getUserIosId;
    if (aid.length > 0)
       url = [url stringByAppendingString:[NSString stringWithFormat:@"&aid=%@", aid]];
    
    NSURL *urlObj = [NSURL URLWithString:url];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:urlObj
                                                           cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                                       timeoutInterval:30.0];
    [request setHTTPMethod:@"GET"];
    [request addValue:@"OsmAndiOS" forHTTPHeaderField:@"User-Agent"];
    NSUInteger generation = _campaignGeneration;
    NSURLSessionDataTask *downloadTask = [[NSURLSession sharedSession] dataTaskWithRequest:request completionHandler:^(NSData * _Nullable data, NSURLResponse * _Nullable response, NSError * _Nullable error) {
        
        if (!error && data.length > 0 && [(NSHTTPURLResponse *)response statusCode] == 200)
        {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (generation != _campaignGeneration || _testSaleLoaded || OAAppSettings.sharedManager.isSaleSimulationEnabled.get)
                    return;
                [self processDiscountResponse:data];
                [self notifySaleChanged];
            });
        }
    }];
    
    [downloadTask resume];
}

- (void)retryDeferredPresentation
{
    if (_presentationDeferred)
        [self tryPresentSaleSheet];
}

- (void)loadTestSaleForURL:(NSString *)testURL
{
    if (_testSaleLoaded)
        return;
    _testSaleLoaded = YES;
    _testSaleShown = NO;
    NSDateFormatter *formatter = [NSDateFormatter new];
    formatter.locale = [[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"];
    formatter.dateFormat = @"dd-MM-yyyy HH:mm";
    NSDate *date = NSDate.date;
    NSDictionary *campaign = @{
        @"message" : @"First-year offer!",
        @"description" : @"Subscribe to the annual Maps+, Pro subscription with a 50% discount for the first year!",
        @"icon" : @"ic_action_gift",
        @"url" : testURL,
        @"discount" : @"-50%",
        @"start" : [formatter stringFromDate:[date dateByAddingTimeInterval:-60 * 60 * 24]],
        @"end" : [formatter stringFromDate:[date dateByAddingTimeInterval:60 * 60 * 24 * 30]],
        @"show_start_frequency" : @0,
        @"show_day_frequency" : @0,
        @"max_total_show" : @1000
    };
    [self processDiscountResponse:[NSJSONSerialization dataWithJSONObject:campaign options:0 error:nil]];
    [self notifySaleChanged];
}

- (void)clearTestSale
{
    _campaignGeneration++;
    _testSaleLoaded = NO;
    _presentationDeferred = NO;
    _saleStart = nil;
    _saleEnd = nil;
    _title = @"";
    _url = @"";
    _product = nil;
    _lastCheckTime = 0;
    [self notifySaleChanged];
}

- (NSArray<NSString *> *)getFeatures
{
    NSMutableArray<NSString *> *res = [NSMutableArray array];
    if (OAIAPHelper.isOsmAndProAvailable)
        [res addObject:FEATURE_PRO];
    if (OAIAPHelper.isSubscribedToMaps || OAIAPHelper.isFullVersionPurchased)
        [res addObject:FEATURE_MAPS];
    if (OAIAPHelper.isSubscribedToLiveUpdates)
        [res addObject:FEATURE_LIVE];
    if (OAIAPHelper.isContourLinesPurchased)
        [res addObject:FEATURE_CONTOURS];
    if (OAIAPHelper.isDepthContoursPurchased)
        [res addObject:FEATURE_NAUTICAL];
    
    return [res copy];
}

- (void)processDiscountResponse:(NSData *)data
{
    _campaignGeneration++;
    _presentationDeferred = NO;
    _saleStart = nil;
    NSDictionary *map = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![map isKindOfClass:NSDictionary.class]
        || ![map[@"start"] isKindOfClass:NSString.class] || ![map[@"end"] isKindOfClass:NSString.class])
        return;
    if ((map[@"show_start_frequency"] && ![map[@"show_start_frequency"] respondsToSelector:@selector(intValue)])
        || (map[@"show_day_frequency"] && ![map[@"show_day_frequency"] respondsToSelector:@selector(doubleValue)])
        || (map[@"max_total_show"] && ![map[@"max_total_show"] respondsToSelector:@selector(intValue)]))
        return;

    NSDateFormatter *formatter = [NSDateFormatter new];
    formatter.locale = [[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"];
    formatter.dateFormat = @"dd-MM-yyyy HH:mm";
    NSDate *start = [formatter dateFromString:map[@"start"]];
    NSDate *end = [formatter dateFromString:map[@"end"]];
    NSDate *date = NSDate.date;
    if (!start || !end || [date compare:start] == NSOrderedAscending || [date compare:end] != NSOrderedAscending
        || ![self matchesOneOfConditions:map[@"oneOfConditions"]])
        return;

    OAIAPHelper *helper = OAIAPHelper.sharedInstance;
    NSString *inAppId = [map[@"in_app"] isKindOfClass:NSString.class] ? map[@"in_app"] : nil;
    NSArray *purchasedInApps = [map[@"purchased_in_apps"] isKindOfClass:NSArray.class] ? map[@"purchased_in_apps"] : nil;
    OAProduct *product = nil;
    NSMutableSet<OAProduct *> *exclusions = [NSMutableSet set];
    for (OAProduct *item in helper.inApps)
    {
        if (inAppId.length > 0 && [item.productIdentifier hasSuffix:inAppId])
        {
            [exclusions addObject:item];
            product = item;
        }
        for (NSString *purchased in purchasedInApps)
            if ([purchased isKindOfClass:NSString.class] && [item.productIdentifier hasSuffix:purchased])
                [exclusions addObject:item];
    }
    _purchaseExclusions = [exclusions copy];
    if ([self hasExcludedPurchase])
        return;

    _title = [map[@"message"] isKindOfClass:NSString.class] ? map[@"message"] : @"";
    _description = [map[@"description"] isKindOfClass:NSString.class] ? map[@"description"] : @"";
    _url = [map[@"url"] isKindOfClass:NSString.class] ? map[@"url"] : @"";
    _icon = [map[@"icon"] isKindOfClass:NSString.class] ? map[@"icon"] : nil;
    _textButtonTitle = [map[@"button_title"] isKindOfClass:NSString.class] ? map[@"button_title"] : @"";
    _backgroundColor = [self colorForKey:@"bg_color" inCampaign:map];
    _titleColor = _backgroundColor ? [self colorForKey:@"title_color" inCampaign:map] : nil;
    _descriptionColor = _backgroundColor ? [self colorForKey:@"description_color" inCampaign:map] : nil;
    _buttonTitleColor = _backgroundColor ? [self colorForKey:@"button_title_color" inCampaign:map] : nil;
    _conditions = map[@"oneOfConditions"];
    _saleStart = start;
    _saleEnd = end;
    _saleId = [self getDiscountId:_title description:_description start:start end:end];
    _currentSaleDiscount = [map[@"discount"] isKindOfClass:NSString.class] ? map[@"discount"] : @"";
    _maxTotalShow = [map[@"max_total_show"] intValue];
    _showStartFrequency = [map[@"show_start_frequency"] intValue];
    _showDayFrequency = [map[@"show_day_frequency"] doubleValue];
    _product = _url.length > 0 ? product : nil;
    if ([_url isEqualToString:proSaleURL])
        _product = helper.proMonthly;
    else if ([_url isEqualToString:mapsPlusSaleURL] || [_url isEqualToString:freeVersionSaleURL])
        _product = helper.mapsAnnually;

    if (![self isDiscountAllowed])
        return;

    if (!_product)
    {
        [self tryPresentSaleSheet];
    }
    else
    {
        NSUInteger generation = _campaignGeneration;
        [helper requestProductsWithCompletionHandler:^(BOOL success) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (generation != _campaignGeneration)
                    return;
                [self notifySaleChanged];
                if (success || _testSaleLoaded)
                    [self tryPresentSaleSheet];
            });
        }];
    }
}

- (UIColor *)colorForKey:(NSString *)key inCampaign:(NSDictionary *)campaign
{
    NSString *value = campaign[key];
    if (![value isKindOfClass:NSString.class])
        return nil;
    if ([value hasPrefix:@"#"])
        value = [value substringFromIndex:1];
    else if ([value.lowercaseString hasPrefix:@"0x"])
        value = [value substringFromIndex:2];
    if (value.length != 3 && value.length != 6 && value.length != 8)
        return nil;
    if ([value rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdefABCDEF"].invertedSet].location != NSNotFound)
        return nil;
    if (value.length == 3)
        value = [NSString stringWithFormat:@"%1$C%1$C%2$C%2$C%3$C%3$C", [value characterAtIndex:0], [value characterAtIndex:1], [value characterAtIndex:2]];
    UIColor *color = [UIColor colorFromString:value];
    return CGColorGetAlpha(color.CGColor) == 1 ? color : nil;
}

- (BOOL)hasExcludedPurchase
{
    for (OAProduct *item in _purchaseExclusions)
        if (item.isPurchased)
            return YES;
    return NO;
}

- (BOOL)hasActiveSale
{
    NSDate *date = NSDate.date;
    NSString *testURL = self.simulatedSaleRoute;
    return (_testSaleLoaded ? [_url isEqualToString:testURL] : !testURL)
        && ![self arePromotionsDisabled] && _title.length > 0 && _saleStart && _saleEnd
        && [date compare:_saleStart] != NSOrderedAscending && [date compare:_saleEnd] == NSOrderedAscending
        && ![self hasExcludedPurchase] && [self matchesOneOfConditions:_conditions];
}

- (BOOL)hasPurchases
{
    if (OAIAPHelper.isPaidVersion || OAAppSettings.sharedManager.depthContoursPurchased.get)
        return YES;
    for (OAProduct *product in OAIAPHelper.sharedInstance.inAppsPaid)
        if (product.isPurchased)
            return YES;
    return NO;
}

- (BOOL)arePromotionsDisabled
{
    return OAAppSettings.sharedManager.settingDoNotShowPromotions.get && [self hasPurchases];
}

- (NSString *)currentSaleTitle
{
    return [self hasActiveSale] ? _title : @"";
}

- (NSString *)currentSaleDiscount
{
    if (![self hasActiveSale])
        return @"";
    return _currentSaleDiscount.length > 0 ? _currentSaleDiscount : [self offerDiscountForPlan:self.currentSalePlan];
}

- (NSString *)offerDiscountForPlan:(NSString *)plan
{
    OAIAPHelper *helper = OAIAPHelper.sharedInstance;
    NSArray<OAProduct *> *products;
    if ([plan isEqualToString:FEATURE_PRO])
        products = @[helper.proAnnually, helper.proMonthly];
    else if ([plan isEqualToString:FEATURE_MAPS])
        products = @[helper.mapsAnnually];
    else
        return @"";
    for (OAProduct *product in products)
    {
        OAProductDiscount *offer = product.eligibleDiscountOffer;
        if (offer.originalPrice.doubleValue > 0 && offer.paymentMode != OAProductDiscountPaymentModeFreeTrial
            && offer.discountPercent > 0)
            return offer.getDescriptionTitle;
    }
    return @"";
}

- (NSString *)currentProSaleDiscount
{
    return [self.currentSalePlan isEqualToString:FEATURE_PRO] ? self.currentSaleDiscount : @"";
}

- (BOOL)opensUnlimitedMapDownloads
{
    return [_url isEqualToString:choosePlanRoute] || [_url isEqualToString:unlimitedMapDownloadsURL];
}

- (NSString *)currentUnlimitedMapDownloadsDiscount
{
    if (![self hasActiveSale] || OAIAPHelper.isOsmAndProAvailable)
        return @"";
    if ([self opensUnlimitedMapDownloads] && !_product)
    {
        NSString *proDiscount = [self offerDiscountForPlan:FEATURE_PRO];
        if (proDiscount.length > 0)
            return proDiscount;
        return OAIAPHelper.isMapsPlusAvailable ? @"" : [self offerDiscountForPlan:FEATURE_MAPS];
    }
    NSString *plan = self.currentSalePlan;
    if ([plan isEqualToString:FEATURE_MAPS] && OAIAPHelper.isMapsPlusAvailable)
        return @"";
    return [self offerDiscountForPlan:plan];
}

- (void)notifySaleChanged
{
    [OARootViewController.instance updateLeftPanelMenu];
    [NSNotificationCenter.defaultCenter postNotificationName:OADiscountInfoUpdatedNotification object:self];
}

- (instancetype)init
{
    self = [super init];
    if (self)
    {
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(productsRequested) name:OAIAPProductsRequestSucceedNotification object:nil];
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(endStartup) name:UIApplicationDidEnterBackgroundNotification object:nil];
    }
    return self;
}

- (void)endStartup
{
    _didCheckAtStartup = YES;
    _startupRequest = NO;
}

- (void)productsRequested
{
    dispatch_async(dispatch_get_main_queue(), ^{
        [self notifySaleChanged];
    });
}

- (NSString *)currentSalePlan
{
    if ([_url isEqualToString:proSaleURL])
        return FEATURE_PRO;
    if ([_url isEqualToString:mapsPlusSaleURL] || [_url isEqualToString:freeVersionSaleURL])
        return FEATURE_MAPS;
    return @"";
}

- (BOOL)shouldShowCurrentSaleInMenu
{
    return _url.length > 0 && [self hasActiveSale] && ![self hasPurchases];
}

- (BOOL)isDiscountAllowed
{
    OAAppSettings *settings = OAAppSettings.sharedManager;
    BOOL hasPurchases = [self hasPurchases];
    BOOL canShowThisSession = _testSaleLoaded ? !_testSaleShown : (!_shownThisSession || hasPurchases);
    NSString *plan = self.currentSalePlan;
    BOOL purchased = (plan.length > 0 && OAIAPHelper.isOsmAndProAvailable)
        || ([plan isEqualToString:FEATURE_MAPS] && OAIAPHelper.isMapsPlusAvailable);
    return (_testSaleLoaded || _startupRequest || hasPurchases) && [self hasActiveSale] && [self isDiscountFrequencyAllowed]
        && canShowThisSession
        && !_presentationPending && (!purchased || _testSaleLoaded)
        && !settings.followTheRoute.get && !OARoutingHelper.sharedInstance.isFollowingMode
        && !UIApplication.sharedApplication.isCarPlayConnected;
}

- (BOOL)isDiscountFrequencyAllowed
{
    if (_testSaleLoaded)
        return YES;

    OAAppSettings *settings = OAAppSettings.sharedManager;
    BOOL changed = settings.discountId.get != _saleId;
    int totalShow = changed ? 0 : settings.discountTotalShow.get;
    int execCount = (int)[NSUserDefaults.standardUserDefaults integerForKey:kAppExecCounter];
    BOOL frequencyReached = changed
        || execCount - settings.discountShowNumberOfStarts.get >= _showStartFrequency
        || NSDate.date.timeIntervalSince1970 - settings.discountShowDatetime.get > 60 * 60 * 24 * _showDayFrequency;
    return totalShow < _maxTotalShow && frequencyReached;
}

- (BOOL)isMapReadyForDiscount
{
    OARootViewController *root = OARootViewController.instance;
    return root.view.window && root.navigationController.topViewController == root
        && !root.presentedViewController && !root.navigationController.presentedViewController;
}

- (void)recordDiscountShownForSaleId:(int)saleId testSale:(BOOL)testSale generation:(NSUInteger)generation
{
    if (testSale)
    {
        if (generation == _campaignGeneration)
            _testSaleShown = YES;
    }
    else
    {
        _shownThisSession = YES;
        OAAppSettings *settings = OAAppSettings.sharedManager;
        BOOL changed = settings.discountId.get != saleId;
        [settings.discountTotalShow set:changed ? 1 : settings.discountTotalShow.get + 1];
        [settings.discountId set:saleId];
        [settings.discountShowNumberOfStarts set:(int)[NSUserDefaults.standardUserDefaults integerForKey:kAppExecCounter]];
        [settings.discountShowDatetime set:NSDate.date.timeIntervalSince1970];
    }
    _presentationPending = NO;
}

- (BOOL) matchesOneOfConditions:(NSArray *)conditions
{
    if (!conditions || [conditions isKindOfClass:NSNull.class])
        return YES;
    if (![conditions isKindOfClass:NSArray.class])
        return NO;

    OAIAPHelper *helper = [OAIAPHelper sharedInstance];
    NSArray <id<OACondition>> *purchaseConditions = [NSArray arrayWithObjects:[[OAPurchasedPluginCondition alloc] initWithIAPHelper:helper],
        [[OANotPurchasedFeatureCondition alloc] initWithIAPHelper:helper],
        [[OANotPurchasedPluginCondition alloc] initWithIAPHelper:helper],
        [[OANotPurchasedSubscriptionCondition alloc] initWithIAPHelper:helper],
        [[OAPurchasedSubscriptionCondition alloc] initWithIAPHelper:helper],
        [[OANotPurchasedInAppPurchaseCondition alloc] initWithIAPHelper:helper],
        [[OAPurchasedInAppPurchaseCondition alloc] initWithIAPHelper:helper], nil];
    BOOL oneOfConditionsMatch = NO;
    for (NSDictionary *conditionDictionary in conditions)
    {
        if (![conditionDictionary isKindOfClass:NSDictionary.class])
            continue;
        NSArray *conditionsArray = conditionDictionary[@"condition"];
        if ([conditionsArray isKindOfClass:NSArray.class] && conditionsArray.count > 0)
        {
            BOOL conditionMatch = YES;
            for (NSDictionary *condition in conditionsArray)
            {
                conditionMatch = [self matchesCondition:purchaseConditions condition:condition];
                if (!conditionMatch)
                    break;
            }
            oneOfConditionsMatch |= conditionMatch;
        }
    }
    return oneOfConditionsMatch;
}

- (BOOL) matchesCondition:(NSArray<id<OACondition>> *)purchaseConditions condition:(NSDictionary *)condition
{
    if (![condition isKindOfClass:NSDictionary.class])
        return NO;
    for (id<OACondition> purchaseCondition : purchaseConditions)
    {
        NSString *value = [condition valueForKey:[purchaseCondition getId]];
        if ([value isKindOfClass:NSString.class] && value.length > 0)
            return [purchaseCondition matches:value];
    }
    return NO;
}

- (int) getDiscountId:(NSString *)message description:(NSString *)description start:(NSDate *)start end:(NSDate *)end
{
    NSUInteger prime = 31;
    NSUInteger result = 1;
    result = prime * result + (!message ? 0 : [message hash]);
    result = prime * result + (!start ? 0 : [start hash]);
    return (int)result;
}

- (void)tryPresentSaleSheet
{
    BOOL allowed = [self isDiscountAllowed];
    _presentationDeferred = allowed && ![self isMapReadyForDiscount];
    if (!allowed || _presentationDeferred)
        return;

    UIImage *icon = _icon ? [OAUtilities getTintableImageNamed:_icon] : [UIImage imageNamed:ACImageNameIcActionGift];
    if (!icon)
        icon = [UIImage imageNamed:ACImageNameIcActionGift];
    DiscountBottomSheetViewController *controller = [[DiscountBottomSheetViewController alloc]
        initWithSaleTitle:_title description:_description discount:self.currentSaleDiscount product:_product icon:icon buttonTitle:_textButtonTitle
        backgroundColor:_backgroundColor titleColor:_titleColor descriptionColor:_descriptionColor buttonTitleColor:_buttonTitleColor];
    if (_url.length > 0)
    {
        __weak __typeof(self) weakSelf = self;
        controller.onOpen = ^{
            [weakSelf openCurrentSale];
        };
    }
    UINavigationController *navigation = [[OADiscountNavigationController alloc] initWithRootViewController:controller];
    navigation.modalPresentationStyle = UIModalPresentationPageSheet;
    navigation.modalPresentationCapturesStatusBarAppearance = YES;
    UISheetPresentationController *sheet = navigation.sheetPresentationController;
    sheet.detents = @[UISheetPresentationControllerDetent.mediumDetent, UISheetPresentationControllerDetent.largeDetent];
    sheet.selectedDetentIdentifier = UISheetPresentationControllerDetentIdentifierLarge;
    sheet.prefersGrabberVisible = YES;
    sheet.preferredCornerRadius = 28;
    int saleId = _saleId;
    BOOL testSale = _testSaleLoaded;
    NSUInteger generation = _campaignGeneration;
    _presentationPending = YES;
    [OARootViewController.instance presentViewController:navigation animated:YES completion:^{
        [self recordDiscountShownForSaleId:saleId testSale:testSale generation:generation];
    }];
    if (!navigation.presentingViewController)
        _presentationPending = NO;
}

- (void)openCurrentSale
{
    if (_url.length == 0 || ![self hasActiveSale])
        return;

    UINavigationController *presenter = OARootViewController.instance.navigationController;
    if (self.currentSalePlan.length > 0 && _product)
    {
        OAChoosePlanViewController *controller = [[OAChoosePlanViewController alloc] initWithProduct:_product type:EOAChooseSubscription];
        UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:controller];
        navigation.navigationBarHidden = YES;
        [presenter presentViewController:navigation animated:YES completion:nil];
    }
    else if ([self opensUnlimitedMapDownloads])
    {
        [OAChoosePlanHelper showChoosePlanScreenWithFeature:OAFeature.UNLIMITED_MAP_DOWNLOADS navController:presenter];
    }
    else
    {
        [self openUrl];
    }
}

- (void) openUrl
{
    if (_url.length > 0)
    {
        if ([_url hasPrefix:@"in_app:"])
        {
            NSString *discountType = [_url substringFromIndex:7];
            if ([@"plugin" isEqualToString:discountType] && _product)
            {
                OAPluginDetailsViewController *pluginDetails = [[OAPluginDetailsViewController alloc] initWithProduct:_product];
                [[OARootViewController instance].navigationController pushViewController:pluginDetails animated:YES];

                //OAPluginsViewController *pluginsViewController = [[OAPluginsViewController alloc] init];
                //pluginsViewController.openFromCustomPlace = YES;
                //[[OARootViewController instance].navigationController pushViewController:pluginsViewController animated:YES];
            }
            else if ([@"map" isEqualToString:discountType])
            {
                OAManageResourcesViewController *resourcesViewController = [[UIStoryboard storyboardWithName:@"Resources" bundle:nil] instantiateInitialViewController];
                [[OARootViewController instance].navigationController pushViewController:resourcesViewController animated:YES];
            }
        }
        else if ([_url hasPrefix:@"osmand-search-query:"])
        {
            NSString *query = [_url substringFromIndex:[@"osmand-search-query:" length]];
            if ([query length] > 0)
            {
                OAMapPanelViewController *mapPanel = [OARootViewController instance].mapPanel;
                [mapPanel openSearch:OAQuickSearchType::REGULAR location:nil tabIndex:1 searchQuery:query object:nil];
            }
        }
        else if ([_url hasPrefix:@"osmand-show-poi:"])
        {
            NSString *names = [_url substringFromIndex:[@"osmand-show-poi:" length]];
            if ([names length] > 0) {
                NSMutableArray *objects = [NSMutableArray array];
                dispatch_group_t searches = dispatch_group_create();
                for (NSString *type in [names componentsSeparatedByString:@","])
                {
                    dispatch_group_enter(searches);
                    [[[OAQuickSearchHelper instance] getCore] shallowSearchAsync:OASearchAmenityTypesAPI.class text:type matcher:nil completion:^(OASearchResultCollection *res) {
                        for (OASearchResult *sr in [res getCurrentSearchResults])
                        {
                            if ([[sr.localeName lowerCase] isEqualToString:type])
                                [objects addObject:sr.object];
                        }
                        dispatch_group_leave(searches);
                    }];
                }
                dispatch_group_notify(searches, dispatch_get_main_queue(), ^{
                    OAPOIFiltersHelper *helper = [OAPOIFiltersHelper sharedInstance];
                    OAMapViewController* mapVC = [OARootViewController instance].mapPanel.mapViewController;
                    [helper clearSelectedPoiFilters];
                    for (NSObject *object in objects)
                    {
                        if ([object isKindOfClass:[OAPOIUIFilter class]])
                        {
                            [helper addSelectedPoiFilter:(OAPOIUIFilter *) object];
                        }
                        else if ([object isKindOfClass:[OAPOIFilter class]])
                        {
                            OAPOIFilter *poiFilter = (OAPOIFilter *) object;
                            OAPOIUIFilter *uiFilter = [[OAPOIUIFilter alloc] initWithBasePoiType:poiFilter idSuffix:@""];
                            [helper addSelectedPoiFilter:uiFilter];
                        }
                        else if ([object isKindOfClass:[OAPOIType class]])
                        {
                            OAPOIType *poiType = (OAPOIType *) object;
                            OAPOIUIFilter *uiFilter = [[OAPOIUIFilter alloc] initWithBasePoiType:poiType idSuffix:@""];
                            [helper addSelectedPoiFilter:uiFilter];
                        }
                        else if ([object isKindOfClass:[OAPOICategory class]])
                        {
                            OAPOICategory *poiCategory = (OAPOICategory *) object;
                            OAPOIUIFilter *uiFilter = [[OAPOIUIFilter alloc] initWithBasePoiType:poiCategory idSuffix:@""];
                            [helper addSelectedPoiFilter:uiFilter];
                        }
                    }
                    [mapVC updatePoiLayer];
                });
            }
        }
        else if ([_url hasPrefix:choosePlanRoute])
        {
            OAMapPanelViewController *mapPanel = [OARootViewController instance].mapPanel;
            NSString *featureSuffix = [_url substringFromIndex:[choosePlanRoute length]];
            if ([featureSuffix isEqualToString:@"free-version"] || [featureSuffix isEqualToString:@"osmand-maps-plus"])
                [OAChoosePlanHelper showChoosePlanScreenWithSuffix:@"maps.plus" navController:mapPanel.navigationController];
            else if ([featureSuffix isEqualToString:@"osmand-pro"])
                [OAChoosePlanHelper showChoosePlanScreenWithSuffix:@"" navController:mapPanel.navigationController];
            else if ([featureSuffix isEqualToString:@"sea-depth"])
                [OAChoosePlanHelper showChoosePlanScreenWithFeature:[OAFeature NAUTICAL] navController:mapPanel.navigationController];
            else if ([featureSuffix isEqualToString:@"hillshade"])
                [OAChoosePlanHelper showChoosePlanScreenWithFeature:[OAFeature TERRAIN] navController:mapPanel.navigationController];
            else if ([featureSuffix isEqualToString:@"wikipedia"])
                [OAChoosePlanHelper showChoosePlanScreenWithFeature:[OAFeature WIKIPEDIA] navController:mapPanel.navigationController];
            else if ([featureSuffix isEqualToString:@"wikivoyage"])
                [OAChoosePlanHelper showChoosePlanScreenWithFeature:[OAFeature WIKIVOYAGE] navController:mapPanel.navigationController];
            else if ([featureSuffix isEqualToString:@"osmand-cloud"])
                [OAChoosePlanHelper showChoosePlanScreenWithFeature:[OAFeature OSMAND_CLOUD] navController:mapPanel.navigationController];
            else if ([featureSuffix isEqualToString:@"advanced-widgets"])
                [OAChoosePlanHelper showChoosePlanScreenWithFeature:[OAFeature ADVANCED_WIDGETS] navController:mapPanel.navigationController];
            else if ([featureSuffix isEqualToString:@"hourly-map-updates"])
                [OAChoosePlanHelper showChoosePlanScreenWithFeature:[OAFeature HOURLY_MAP_UPDATES] navController:mapPanel.navigationController];
            else if ([featureSuffix isEqualToString:@"monthly-map-updates"])
                [OAChoosePlanHelper showChoosePlanScreenWithFeature:[OAFeature MONTHLY_MAP_UPDATES] navController:mapPanel.navigationController];
            else if ([featureSuffix isEqualToString:@"combined-wiki"])
                [OAChoosePlanHelper showChoosePlanScreenWithFeature:[OAFeature COMBINED_WIKI] navController:mapPanel.navigationController];
            else if ([featureSuffix isEqualToString:@"carplay"])
                [OAChoosePlanHelper showChoosePlanScreenWithFeature:[OAFeature CARPLAY] navController:mapPanel.navigationController];
            else if ([featureSuffix isEqualToString:@"weather"])
                [OAChoosePlanHelper showChoosePlanScreenWithFeature:[OAFeature WEATHER] navController:mapPanel.navigationController];
            else
                [OAChoosePlanHelper showChoosePlanScreenWithSuffix:featureSuffix navController:mapPanel.navigationController];
        }
        else
        {
            [OAUtilities callUrl:_url];
        }
    }
}

@end
