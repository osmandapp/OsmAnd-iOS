//
//  OADiscountHelper.h
//  OsmAnd
//
//  Created by Alexey Kulish on 07/02/2017.
//  Copyright © 2017 OsmAnd. All rights reserved.
//

#import <Foundation/Foundation.h>
#import "OAIAPHelper.h"

extern NSNotificationName const OADiscountInfoUpdatedNotification;

@protocol OACondition <NSObject>

- (NSString *) getId;
- (BOOL) matches:(NSString *)value;

@end

@interface OAPurchaseCondition : NSObject<OACondition>

@property (nonatomic) OAIAPHelper *helper;

- (instancetype) initWithIAPHelper:(OAIAPHelper *)helper;

@end

@interface OANotPurchasedFeatureCondition : OAPurchaseCondition

@end

@interface OANotPurchasedSubscriptionCondition : OAPurchaseCondition

@end

@interface OAPurchasedSubscriptionCondition : OAPurchaseCondition

@end

@interface OANotPurchasedInAppPurchaseCondition : OAPurchaseCondition

@end

@interface OAPurchasedInAppPurchaseCondition : OAPurchaseCondition

@end

@interface OANotPurchasedPluginCondition : OAPurchaseCondition

@end

@interface OAPurchasedPluginCondition : OAPurchaseCondition

@end

@interface OADiscountHelper : NSObject

@property (nonatomic, readonly) NSString *currentSaleTitle;
@property (nonatomic, readonly) NSString *currentSaleDiscount;
@property (nonatomic, readonly) NSString *currentProSaleDiscount;
@property (nonatomic, readonly) NSString *currentUnlimitedMapDownloadsDiscount;
@property (nonatomic, readonly) NSString *currentSalePlan;
@property (nonatomic, readonly) BOOL shouldShowCurrentSaleInMenu;

+ (OADiscountHelper *)instance;

- (void)checkAndDisplay;
- (void)retryDeferredPresentation;
- (void)openCurrentSale;

@end
