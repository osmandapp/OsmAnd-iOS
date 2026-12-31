//
//  OANavRouteLineColorAction.h
//  OsmAnd
//
//  Copyright © 2026 OsmAnd. All rights reserved.
//

#import "OASwitchableAction.h"

NS_ASSUME_NONNULL_BEGIN

@interface OANavRouteLineColorAction : OASwitchableAction

+ (NSArray<NSDictionary *> *)availableItems;

- (nullable NSDictionary *)getColoringItem:(NSString *)key;

@end

NS_ASSUME_NONNULL_END
