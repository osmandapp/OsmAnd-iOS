//
//  OASunriseSunsetWidgetState.h
//  OsmAnd Maps
//
//  Created by Dmitry Svetlichny on 13.03.2023.
//  Copyright © 2023 OsmAnd. All rights reserved.
//

#import "OAWidgetState.h"

NS_ASSUME_NONNULL_BEGIN

@class OACommonInteger, OAWidgetType, OACommonSunPositionMode, OACommonTwilightMode, OAApplicationMode;

@interface OASunriseSunsetWidgetState : OAWidgetState

@property (nonatomic, strong, nullable) NSString *customId;
@property (nonatomic, assign) BOOL lastIsDayTime;

- (instancetype)initWithWidgetType:(OAWidgetType *)widgetType
                          customId:(nullable NSString *)customId
                           appMode:(OAApplicationMode *)appMode
                      widgetParams:(nullable NSDictionary *)widgetParams;

- (OAWidgetType *)widgetType;
- (NSString *)getWidgetIconName;
- (OACommonInteger *)getPreference;
- (OACommonSunPositionMode *)getSunPositionPreference;
- (OACommonTwilightMode *)twilightPreference;
- (NSString *)twilightPrefId;
- (NSString *)getPrefId;

@end

NS_ASSUME_NONNULL_END
