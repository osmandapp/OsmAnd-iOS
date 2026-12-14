//
//  OAQuickActionsSettingsItem.h
//  OsmAnd Maps
//
//  Created by Anna Bibyk on 19.11.2020.
//  Copyright © 2020 OsmAnd. All rights reserved.
//

#import "OASettingsItem.h"

NS_ASSUME_NONNULL_BEGIN

@class QuickActionButtonState, OAQuickAction;

@interface OAQuickActionsSettingsItem : OASettingsItem

- (nullable instancetype)initWithJson:(id)json error:(NSError * _Nullable *)error cancellationCheck:(BOOL (^ _Nullable)(void))cancellationCheck;
- (instancetype _Nonnull)initWithBaseItem:(OASettingsItem *)baseItem
                              buttonState:(QuickActionButtonState *)buttonState;

- (QuickActionButtonState *)getButtonState;
- (void)readItemsFromJson:(id)json error:(NSError * _Nullable *)error reader:(nullable OASettingsItemReader *)reader;
+ (void)parseParams:(NSString *)paramsString quickAction:(OAQuickAction *)quickAction;
+ (void)parseParamsWithKey:(NSString *)key params:(NSMutableDictionary *)params toString:(BOOL)toString;

@end

NS_ASSUME_NONNULL_END
