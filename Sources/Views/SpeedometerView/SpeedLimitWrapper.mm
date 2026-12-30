//
//  SpeedLimitWrapper.mm
//  OsmAnd Maps
//
//  Created by Oleksandr Panchenko on 21.05.2024.
//  Copyright © 2024 OsmAnd. All rights reserved.
//

#import "SpeedLimitWrapper.h"
#import "OsmAndApp.h"
#import "OALocationServices.h"
#import "OAWaypointHelper.h"
#import "OAAlarmInfo.h"
#import "OACurrentPositionHelper.h"
#import "OARoutingHelper.h"
#import "OARoutingHelper+cpp.h"
#import "OAOsmAndFormatter.h"
#import "OsmAndSharedWrapper.h"

#include "routeSegmentResult.h"

@implementation SpeedLimitData

- (instancetype)initWithValue:(int)value text:(nullable NSString *)text
{
    self = [super init];
    if (self)
    {
        _value = value;
        _text = [text copy];
    }
    return self;
}

@end

@implementation SpeedLimitWrapper
{
    OAAppSettings *_settings;
    OAWaypointHelper *_wh;
    OACurrentPositionHelper *_currentPositionHelper;
    OARoutingHelper *_routingHelper;
}

- (instancetype)init {
    self = [super init];
    if (self)
    {
        [self commonInit];
    }
    return self;
}

- (void)commonInit
{
    _settings = [OAAppSettings sharedManager];
    _wh = [OAWaypointHelper sharedInstance];
    _currentPositionHelper = [OACurrentPositionHelper instance];
    _routingHelper = [OARoutingHelper sharedInstance];
}

+ (BOOL)probationaryModeEnabled
{
    return [OAWaypointHelper isProbationaryModeEnabled];
}

- (SpeedLimitData *)speedLimitData
{
    OAAlarmInfo *alarm = [self speedLimitAlarm];
    if (!alarm)
        return [[SpeedLimitData alloc] initWithValue:-1 text:nil];

    if ([self.class probationaryModeEnabled])
        return [[SpeedLimitData alloc] initWithValue:alarm.intValue text:[NSString stringWithFormat:@"≈%d", alarm.intValue]];

    NSString *text = nil;
    if (alarm.floatValue > 0)
    {
        NSMutableArray<NSString *> *valueUnitArray = [NSMutableArray array];
        [OAOsmAndFormatter getFormattedSpeed:alarm.floatValue valueUnitArray:valueUnitArray];
        if (valueUnitArray.count > 0)
            text = valueUnitArray.firstObject;
    }

    return [[SpeedLimitData alloc] initWithValue:alarm.intValue text:text ?: [NSString stringWithFormat:@"%d", alarm.intValue]];
}

- (nullable OAAlarmInfo *)speedLimitAlarm
{
    if ([self.class probationaryModeEnabled])
        return [_wh probationaryLimitAtLocation:OsmAndApp.instance.locationServices.lastKnownLocation whenExceeded:NO];
    EOASpeedConstant speedFormat = [_settings.speedSystem get];
    BOOL whenExceeded = [_settings.showSpeedLimitWarning get] == EOASpeedLimitWarningStateWhenExceeded;
    
    OAAlarmInfo *alarm = [_wh getSpeedLimitAlarm:speedFormat whenExceeded:whenExceeded];
    if (!alarm)
    {
        CLLocation *lastKnownLocation = [OsmAndApp instance].locationServices.lastKnownLocation;
        if (lastKnownLocation)
        {
            OASRouteSegmentResult *current = _routingHelper.getCurrentSegmentResult;
            if (current)
            {
                alarm = [_wh calculateSpeedLimitAlarmForRouteRoad:[current getObject] location:lastKnownLocation constants:speedFormat whenExceeded:whenExceeded];
            }
            else
            {
                // The road under the user, when there is no route, still comes from the C++ library.
                const auto dataObject = [_currentPositionHelper getLastKnownRouteSegment:lastKnownLocation];
                if (dataObject)
                    alarm = [_wh calculateSpeedLimitAlarm:dataObject location:lastKnownLocation constants:speedFormat whenExceeded:whenExceeded];
            }
        }
    }
    if (alarm)
    {
        return alarm;
    }
    return nil;
}

@end
