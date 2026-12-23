//
//  OAWaypointHelper.m
//  OsmAnd
//
//  Created by Alexey Kulish on 07/08/2017.
//  Copyright © 2017 OsmAnd. All rights reserved.
//

#import "OAWaypointHelper.h"
#import "OARouteCalculationResult.h"
#import "OAApplicationMode.h"
#import "OALocationPointWrapper.h"
#import "OALocationPoint.h"
#import "OALocationServices.h"
#import "OAAmenityLocationPoint.h"
#import "OATargetPointsHelper.h"
#import "OARTargetPoint.h"
#import "OARoutingHelper.h"
#import "OAAlarmInfo.h"
#import "OAVoiceRouter.h"
#import "OALocationPoint.h"
#import "OAMapUtils.h"
#import "OAFavoritesHelper.h"
#import "OsmAndApp.h"
#import "OAPOI.h"
#import "OAPOIFilter.h"
#import "OAPOIFiltersHelper.h"
#import "OAPOIUIFilter.h"
#import "OAAnnounceTimeDistances.h"
#import "OARouteDirectionInfo.h"
#import "OsmAndSharedWrapper.h"
#import "CLLocation+Extension.h"

#include <binaryRead.h>
#import "OACurrentPositionHelper.h"
#import "OAWorldRegion.h"
#include "PermisAPlusRules.hpp"

#define NOT_ANNOUNCED 0
#define ANNOUNCED_ONCE 1
#define ANNOUNCED_DONE 2

// don't annoy users by lots of announcements
#define APPROACH_POI_LIMIT 1
#define ANNOUNCE_POI_LIMIT 3
#define SAME_ALARM_INTERVAL 30//in seconds

@implementation OAWaypointHelper
{
    NSObject* _lock;
    
    int _searchDeviationRadius;
    int _poiSearchDeviationRadius;

    NSMutableArray<NSMutableArray<OALocationPointWrapper *> *> *_locationPoints;
    NSMapTable<id<OALocationPoint>, NSNumber *> *_locationPointsStates;
    NSMapTable<NSNumber *, OAAlarmInfo *> *_lastAnnouncedAlarms;
    NSMapTable<NSNumber *, NSNumber *> *_lastAnnouncedAlarmsTime;

    NSMutableArray<NSNumber *> *_pointsProgress;
    OARouteCalculationResult *_route;
    
    long _announcedAlarmTime;
    OAApplicationMode *_appMode;
}

+ (OAWaypointHelper *) sharedInstance
{
    static OAWaypointHelper *_sharedInstance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        _sharedInstance = [[OAWaypointHelper alloc] init];
    });
    return _sharedInstance;
}

+ (int) TARGETS { return 0; }

+ (int) WAYPOINTS { return 1; }

+ (int) POI { return 2; }

+ (int) FAVORITES { return 3; }

+ (int) ALARMS { return 4; }

+ (int) MAX { return 5; }

+ (int) ANY { return 6; }

+ (NSArray<NSNumber *> *) SEARCH_RADIUS_VALUES
{
    static NSArray<NSNumber *> *_array = @[@50, @100, @200, @500, @1000, @2000, @5000];
    return _array;
}

+ (double) DISTANCE_IGNORE_DOUBLE_SPEEDCAMS
{
    return 150.0;
}

+ (double) DISTANCE_IGNORE_DOUBLE_RAILWAYS
{
    return 50.0;
}
   
- (instancetype) init
{
    self = [super init];
    if (self)
    {
        _lock = [[NSObject alloc] init];

        _searchDeviationRadius = 500;
        _poiSearchDeviationRadius = 100;
        
        _locationPoints = [NSMutableArray array];
        _pointsProgress = [NSMutableArray array];
        _locationPointsStates = [NSMapTable strongToStrongObjectsMapTable];
        _lastAnnouncedAlarms = [NSMapTable strongToStrongObjectsMapTable];
        _lastAnnouncedAlarmsTime = [NSMapTable strongToStrongObjectsMapTable];
        _deletedPoints = [NSMutableArray array];
        
        _appMode = [OAAppSettings sharedManager].applicationMode.get;
        
    }
    return self;
}

- (NSArray<OALocationPointWrapper *> *) getWaypoints:(int)type
{
    if (type == LPW_TARGETS)
        return [self getTargets:[NSMutableArray array]];
    
    if (type >= _locationPoints.count)
        return @[];
    
    return _locationPoints[type];
}

+ (BOOL)isProbationaryModeEnabled
{
    if (![[NSUserDefaults standardUserDefaults] boolForKey:@"permisAPlusFrance"])
        return NO;
    OARoutingHelper *router = [OARoutingHelper sharedInstance];
    OAApplicationMode *mode = [router isFollowingMode] ? [router getAppMode] : [OAAppSettings sharedManager].applicationMode.get;
    return mode && [mode.stringKey isEqualToString:[OAApplicationMode CAR].stringKey];
}

- (nullable OAAlarmInfo *)probationaryLimitAtLocation:(nullable CLLocation *)location whenExceeded:(BOOL)whenExceeded
{
    // Do not infer a limit from a stale location, a missing speed or an unverified country.
    if (!location || [OAAppSettings sharedManager].speedSystem.get != KILOMETERS_PER_HOUR
        || !std::isfinite(location.speed) || location.speed < 0
        || !std::isfinite(location.speedAccuracy) || location.speedAccuracy < 0 || location.speedAccuracy > 2
        || !std::isfinite(location.horizontalAccuracy) || location.horizontalAccuracy <= 0 || location.horizontalAccuracy > 25
        || std::abs(location.timestamp.timeIntervalSinceNow) > 5)
        return nil;
    OAWorldRegion *region = [OsmAndApp.instance.worldRegion findAtLat:location.coordinate.latitude lon:location.coordinate.longitude];
    OAWorldRegion *country = [region countryRegion];
    if (![region.regionId isEqualToString:kFranceRegionId] && ![country.regionId isEqualToString:kFranceRegionId])
        return nil;

    auto road = [[OACurrentPositionHelper instance] getLastKnownRouteSegment:location];
    if (!road || [OACurrentPositionHelper getOrthogonalDistance:road loc:location] > 15)
        return nil;
    // Do not interpret explicit conditional, variable, or lane-specific restrictions.
    for (const char *tag : {"maxspeed:conditional", "maxspeed:forward:conditional", "maxspeed:backward:conditional",
                             "maxspeed:lanes", "maxspeed:lanes:forward", "maxspeed:lanes:backward", "maxspeed:variable"})
        if (!road->getValue(tag).empty()) return nil;

    const auto baseTag = road->getValue("maxspeed");
    const auto forwardTag = road->getValue("maxspeed:forward");
    const auto backwardTag = road->getValue("maxspeed:backward");
    const int forward = permis_a_plus::explicitKmh(forwardTag.empty() ? baseTag : forwardTag);
    const int backward = permis_a_plus::explicitKmh(backwardTag.empty() ? baseTag : backwardTag);
    const bool hasCourse = std::isfinite(location.course) && location.course >= 0 && location.course < 360
                           && location.courseAccuracy >= 0 && location.courseAccuracy <= 30 && location.speed >= 3;
    if (!hasCourse && (forward != backward || forward == 0)) return nil;
    const bool direction = hasCourse ? road->bearingVsRouteDirection(location.course) : true;
    const int posted = direction ? forward : backward;
    if (!posted) return nil;
    // Cross-check the explicit tag against the map engine's directional speed.
    const float mapSpeed = road->getMaximumSpeed(direction, [[OAApplicationMode CAR] getRouteTypeProfile]);
    if (!std::isfinite(mapSpeed) || std::abs(mapSpeed * 3.6 - posted) > 0.6)
        return nil;
    const auto threshold = permis_a_plus::estimate(posted, road->getHighway(), road->getValue("dual_carriageway"));
    if (!threshold.kmh || (whenExceeded && location.speed * 3.6 <= threshold.kmh))
        return nil;
    return [OAAlarmInfo createSpeedLimit:threshold.kmh coordinate:location.coordinate speedMetersPerSecond:threshold.kmh / 3.6f];
}

- (void) locationChanged:(CLLocation *)location
{
    [self announceVisibleLocations];
    // Independent of whether the speedometer/alarm widget is visible.
    // The existing navigation voice player is used, not a second audio session.
    OAVoiceRouter *router = [[OARoutingHelper sharedInstance] getVoiceRouter];
    if ([self.class isProbationaryModeEnabled])
    {
        OAAlarmInfo *limit = [self probationaryLimitAtLocation:location whenExceeded:NO];
        const int kmh = limit ? limit.intValue : 0;
        const float speed = location ? location.speed : -1;
        dispatch_async(dispatch_get_main_queue(), ^{
            [router announceProbationaryLimit:kmh speed:speed];
        });
    }
    else
    {
        dispatch_async(dispatch_get_main_queue(), ^{
            [router announceProbationaryLimit:0 speed:-1];
        });
    }
}

- (int) getRouteDistance:(OALocationPointWrapper *)point
{
    return [_route getDistanceToPoint:point.routeIndex];
}

- (BOOL) isPointPassed:(OALocationPointWrapper *)point
{
    return [_route isPointPassed:point.routeIndex];
}

- (BOOL) isAmenityNoPassed:(OAPOI *) a
{
    if (a)
    {
        NSMutableArray<OALocationPointWrapper *> *points = _locationPoints[[OAWaypointHelper POI]];
        for (OALocationPointWrapper *point in points)
        {
            if ([point.point  isKindOfClass:OAAmenityLocationPoint.class])
            {
                if ([a isEqual:((OAAmenityLocationPoint *) point.point).poi])
                    return ![self isPointPassed: point];
            }
        }
    }
    
    return NO;
}

- (NSMutableArray<OALocationPointWrapper *> *) getTargets:(NSMutableArray<OALocationPointWrapper *> *)points
{
    NSArray<OARTargetPoint *> *wts = [[OATargetPointsHelper sharedInstance] getIntermediatePointsWithTarget];
    for (int k = 0; k < (int)wts.count; k++)
    {
        int index = (int)wts.count - k - 1;
        OARTargetPoint *tp = wts[index];
        int routeIndex;
        if (!_route)
            routeIndex = k == 0 ? INT_MAX : index;
        else
            routeIndex = k == 0 ? (int)[_route getImmutableAllLocations].count - 1 : [_route getIndexOfIntermediate:k - 1];
        
        [points addObject:[[OALocationPointWrapper alloc] initWithRouteCalculationResult:_route type:LPW_TARGETS point:tp deviationDistance:0 routeIndex:routeIndex]];
    }
    return [[[points reverseObjectEnumerator] allObjects] mutableCopy];
}

- (void) commitPointsRemoval:(NSMutableArray<NSNumber *> *)checkedIntermediates
{
    int cnt = 0;
    for (int i = (int)checkedIntermediates.count - 1; i >= 0; i--)
    {
        if (![checkedIntermediates[i] boolValue])
            cnt++;
    }
    if (cnt > 0)
    {
        OATargetPointsHelper *targets = [OATargetPointsHelper sharedInstance];
        BOOL changeDestinationFlag = ![checkedIntermediates[checkedIntermediates.count - 1] boolValue];
        if (cnt == checkedIntermediates.count)
        { // there is no alternative destination if all points are to be
            // removed?
            [targets removeAllWayPoints:YES clearBackup:YES];
        }
        else
        {
            for (int i = (int)checkedIntermediates.count - 2; i >= 0; i--)
            { // skip the destination until a retained
                // waypoint is found
                if ([checkedIntermediates[i] boolValue] && changeDestinationFlag)
                { // Find a valid replacement for the
                    // destination
                    [targets makeWayPointDestination:cnt == 0 index:i];
                    changeDestinationFlag = false;
                }
                else if (![checkedIntermediates[i] boolValue])
                {
                    cnt--;
                    [targets removeWayPoint:cnt == 0 index:i];
                }
            }
        }
    }
}

- (void) removeVisibleLocationPoint:(OALocationPointWrapper *)lp
{
    if (lp.type < _locationPoints.count)
        [_locationPoints[lp.type] removeObject:lp];
}

- (void) removeVisibleLocationPoints:(NSMutableArray<OALocationPointWrapper *> *)points
{
    NSArray<OARTargetPoint *> *ps = [[OATargetPointsHelper sharedInstance] getIntermediatePointsWithTarget];
    NSMutableArray<NSNumber *> *checkedIntermediates = nil;
    for (OALocationPointWrapper *lp in points)
    {
        if (lp.type == LPW_TARGETS)
        {
            if (!checkedIntermediates)
            {
                checkedIntermediates = [NSMutableArray arrayWithCapacity:ps.count];
                for (int i = 0; i < ps.count; i++)
                     [checkedIntermediates addObject:@YES];
            }
            if (((OARTargetPoint *) lp.point).intermediate)
                checkedIntermediates[((OARTargetPoint *) lp.point).index] = @NO;
            else
                checkedIntermediates[ps.count - 1] = @NO;
        }
        else if (lp.type < _locationPoints.count)
        {
            [_locationPoints[lp.type] removeObject:lp];
        }
    }
    if (checkedIntermediates)
        [self commitPointsRemoval:checkedIntermediates];
}

- (nullable OALocationPointWrapper *) getMostImportantLocationPoint:(nullable NSMutableArray<OALocationPointWrapper *> *)list
{
    //Location lastProjection = app.getRoutingHelper().getLastProjection();
    if (list)
        [list removeAllObjects];
    
    OALocationPointWrapper *found = nil;
    OAAnnounceTimeDistances *atd = [[[OARoutingHelper sharedInstance] getVoiceRouter] getAnnounceTimeDistances];
    for (int type = 0; type < _locationPoints.count; type++)
    {
        if (type == LPW_ALARMS || type == LPW_TARGETS)
            continue;
        
        int kIterator = _pointsProgress[type].intValue;
        NSArray<OALocationPointWrapper *> *lp = _locationPoints[type];
        while (kIterator < lp.count)
        {
            OALocationPointWrapper *lwp = lp[kIterator];
            if (lp[kIterator].routeIndex < _route.currentRoute)
            {
                // skip
            }
            else
            {
                if ([atd isTurnStateActive:0 dist:[_route getDistanceToPoint:lwp.routeIndex] turnType:kStateLongPntApproach])
                {
                    if (!found || found.routeIndex < lwp.routeIndex)
                    {
                        found = lwp;
                        if (list)
                            [list addObject:lwp];
                    }
                }
                break;
            }
            kIterator++;
        }
    }
    return found;
}

+ (OAAlarmInfo *) createSpeedAlarm:(EOASpeedConstant)sc mxspeed:(float)mxspeed loc:(CLLocation *)loc delta:(float)delta
{
    OAAlarmInfo *speedAlarm = nil;
    if (mxspeed != 0 && loc && loc.speed >= 0 && mxspeed != 40.f/*NONE_MAX_SPEED*/)
    {
        // m/s > m/s + m/s
        if (loc.speed > mxspeed + delta)
        {
            int speed;
            if ([OASpeedConstant imperial:sc])
                speed = roundf(mxspeed * 3.6f / 1.6f); // mph
            else
                speed = roundf(mxspeed * 3.6f); // km/h
            speedAlarm = [OAAlarmInfo createSpeedLimit:speed coordinate:loc.coordinate speedMetersPerSecond:mxspeed];
        }
    }
    return speedAlarm;
}

- (nullable OAAlarmInfo *)getSpeedLimitAlarm:(EOASpeedConstant)constants
                                whenExceeded:(BOOL)whenExceeded
{
    if ([self.class isProbationaryModeEnabled])
        return [self probationaryLimitAtLocation:OsmAndApp.instance.locationServices.lastKnownLocation whenExceeded:whenExceeded];
    OARoutingHelper *routingHelper = [OARoutingHelper sharedInstance];
    CLLocation *lastProjection = [routingHelper getLastProjection];
    if (_route)
    {
        // m/s
        float maxSpeed = [_route getCurrentMaxSpeed:[_appMode getRouteTypeProfile]];
        // m/s
        float delta = whenExceeded
        ? [[OAAppSettings sharedManager].speedLimitExceedKmh get] / 3.6f
        : maxSpeed * -1;
        return [[self class] createSpeedAlarm:constants mxspeed:maxSpeed loc:lastProjection delta:delta];
    }
    return nil;
}

- (nullable OAAlarmInfo *)calculateSpeedLimitAlarm:(const std::shared_ptr<RouteDataObject>)object
                                         location:(nonnull CLLocation *)location
                                        constants:(EOASpeedConstant)constants
                                     whenExceeded:(BOOL)whenExceeded
{
    CLLocation *lastKnownLocation = OsmAndApp.instance.locationServices.lastKnownLocation;
    if (lastKnownLocation)
    {
        if ([self.class isProbationaryModeEnabled])
            return [self probationaryLimitAtLocation:lastKnownLocation whenExceeded:whenExceeded];
        // The direction argument has always been YES here: the call passed a location pointer where
        // a direction was expected, and a pointer that is there is true. Kept as it was.
        float maxSpeed = object->getMaximumSpeed(true, [_appMode getRouteTypeProfile]);
        return [self speedLimitAlarm:maxSpeed location:lastKnownLocation constants:constants whenExceeded:whenExceeded];
    }
    return nil;
}

- (nullable OAAlarmInfo *)calculateSpeedLimitAlarmForRouteRoad:(OASRouteDataObject *)object
                                                      location:(nonnull CLLocation *)location
                                                     constants:(EOASpeedConstant)constants
                                                  whenExceeded:(BOOL)whenExceeded
{
    CLLocation *lastKnownLocation = OsmAndApp.instance.locationServices.lastKnownLocation;
    if (lastKnownLocation)
    {
        if ([self.class isProbationaryModeEnabled])
            return [self probationaryLimitAtLocation:lastKnownLocation whenExceeded:whenExceeded];
        float maxSpeed = [object getMaximumSpeedDirection:YES profile:[_appMode getRouteTypeProfile]];
        return [self speedLimitAlarm:maxSpeed location:lastKnownLocation constants:constants whenExceeded:whenExceeded];
    }
    return nil;
}

- (nullable OAAlarmInfo *)speedLimitAlarm:(float)maxSpeed
                                 location:(nonnull CLLocation *)location
                                constants:(EOASpeedConstant)constants
                             whenExceeded:(BOOL)whenExceeded
{
    float delta = whenExceeded
    ? [[OAAppSettings sharedManager].speedLimitExceedKmh get] / 3.6f
    : maxSpeed * -1;
    return [[self class] createSpeedAlarm:constants mxspeed:maxSpeed loc:location delta:delta];
}

- (void) announceVisibleLocations
{
    @synchronized (_lock)
    {
        OARoutingHelper *routingHelper = [OARoutingHelper sharedInstance];
        CLLocation *lastKnownLocation = [routingHelper getLastProjection];
        if (lastKnownLocation && [routingHelper isFollowingMode])
        {
            for (int type = 0; type < (int)_locationPoints.count; type++)
            {
                int currentRoute = _route.currentRoute;
                NSMutableArray<OALocationPointWrapper *> *approachPoints = [NSMutableArray array];
                NSMutableArray<OALocationPointWrapper *> *announcePoints = [NSMutableArray array];
                NSMutableArray<OALocationPointWrapper *> *lp = _locationPoints[type];
                if (lp)
                {
                    int kIterator = _pointsProgress[type].intValue;
                    while (kIterator < lp.count && lp[kIterator].routeIndex < currentRoute)
                    {
                        if (type == LPW_ALARMS)
                        {
                            OAAlarmInfo *alarm = (OAAlarmInfo *) lp[kIterator].point;
                            if (alarm.lastLocationIndex >= currentRoute)
                                break;
                        }
                        kIterator++;
                    }
                    
                    OAVoiceRouter *voiceRouter = [self getVoiceRouter];
                    OAAnnounceTimeDistances *atd = [[[OARoutingHelper sharedInstance] getVoiceRouter] getAnnounceTimeDistances];
                    OARouteDirectionInfo *nextRoute = [voiceRouter getNextRouteDirection];
                    _pointsProgress[type] = @(kIterator);
                    float atdSpeed = [atd getSpeed:lastKnownLocation];
                    while (kIterator < lp.count)
                    {
                        OALocationPointWrapper *lwp = lp[kIterator];
                        if (lwp.announce)
                        {
                            if (![atd isTurnStateActive:atdSpeed
                                                   dist:[_route getDistanceToPoint:(lwp.routeIndex) / 2]
                                               turnType:kStateLongPntApproach])
                                break;
                            
                            id<OALocationPoint> point = lwp.point;
                            double d1 = MAX(0.0, [_route getDistanceToPoint:lastKnownLocation locationIndex:lwp.routeIndex] - lwp.deviationDistance);
                            NSNumber *state = [_locationPointsStates objectForKey:point];
                            if (state && state.intValue == ANNOUNCED_ONCE && announcePoints.count < ANNOUNCE_POI_LIMIT && [atd isTurnStateActive:atdSpeed dist:d1 turnType:kStateShortPntApproach])
                            {
                                [_locationPointsStates setObject:@(ANNOUNCED_DONE) forKey:point];
                                [announcePoints addObject:lwp];
                            }
                            else if (type != LPW_ALARMS && (!state || state.intValue == NOT_ANNOUNCED) && approachPoints.count < APPROACH_POI_LIMIT && [atd isTurnStateActive:atdSpeed dist: d1 turnType:kStateLongPntApproach])
                            {
                                [_locationPointsStates setObject:@(ANNOUNCED_ONCE) forKey:point];
                                [approachPoints addObject:lwp];
                            }
                            else if (type == LPW_ALARMS && (!state || state.intValue == NOT_ANNOUNCED))
                            {
                                OAAlarmInfo *alarm = (OAAlarmInfo *) point;
                                if ([self beforeTunnelEntrance:currentRoute alarm:alarm])
                                {
                                    kIterator++;
                                    continue;
                                }
                                EOAAlarmInfoType t = alarm.type;
                                int announceRadius;
                                BOOL filter = NO;
                                switch (t)
                                {
                                    case AIT_TRAFFIC_CALMING:
                                    case AIT_HAZARD:
                                        announceRadius = kStateShortAlarmAnnounce;
                                        filter = YES;
                                        break;
                                    case AIT_PEDESTRIAN:
                                        announceRadius = (nextRoute != nil
                                                          && [nextRoute.turnType isRoundAbout]
                                                          && kIterator != 0)
                                                          ? kStateShortAlarmAnnounce
                                                          : kStateLongAlarmAnnounce;
                                        break;
                                    default:
                                        announceRadius = kStateLongAlarmAnnounce;
                                        break;
                                }

                                BOOL proceed = [atd isTurnStateActive:atdSpeed dist:d1 turnType:announceRadius];
                                if (proceed && filter)
                                {
                                    OAAlarmInfo *lastAlarm = [_lastAnnouncedAlarms objectForKey:@(t)];
                                    if (lastAlarm)
                                    {
                                        double dist = [[[CLLocation alloc] initWithLatitude:lastAlarm.coordinate.latitude longitude:lastAlarm.coordinate.longitude] distanceFromLocation:[[CLLocation alloc] initWithLatitude:alarm.coordinate.latitude longitude:alarm.coordinate.longitude]];
                                        if ([atd isTurnStateActive:atdSpeed dist:dist turnType:kStateShortAlarmAnnounce])
                                        {
                                            [_locationPointsStates setObject:@(ANNOUNCED_DONE) forKey:point];
                                            proceed = NO;
                                        }
                                    }
                                    NSNumber * timeLastAlarm = [_lastAnnouncedAlarmsTime objectForKey:@(t)];
                                    if (timeLastAlarm && proceed)
                                    {
                                        NSTimeInterval ms = CACurrentMediaTime();
                                        if (ms - [timeLastAlarm doubleValue] < SAME_ALARM_INTERVAL)
                                        {
                                            [_locationPointsStates setObject:@(ANNOUNCED_ONCE) forKey:point];
                                            proceed = false;
                                        }
                                    }
                                    
                                }
                                if (proceed && approachPoints.count < APPROACH_POI_LIMIT)
                                {
                                    [_locationPointsStates setObject:@(ANNOUNCED_ONCE) forKey:point];
                                    [approachPoints addObject:lwp];
                                }
                            }
                        }
                        kIterator++;
                    }
                    if (announcePoints.count > 0)
                    {
                        if (type == LPW_WAYPOINTS)
                            [voiceRouter announceWaypoint:announcePoints];
                        else if (type == LPW_POI)
                            [voiceRouter announcePoi:announcePoints];
                        //else if (type == LPW_ALARMS)
                        // nothing to announce
                        else if (type == LPW_FAVORITES)
                            [voiceRouter announceFavorite:announcePoints];
                    }
                    if (approachPoints.count > 0)
                    {
                        if (type == LPW_WAYPOINTS)
                        {
                            [voiceRouter approachWaypoint:lastKnownLocation points:approachPoints];
                        }
                        else if (type == LPW_POI)
                        {
                            [voiceRouter approachPoi:lastKnownLocation points:approachPoints];
                        }
                        else if (type == LPW_ALARMS)
                        {
                            for (OALocationPointWrapper *pw in approachPoints)
                            {
                                OAAlarmInfo *alarm = (OAAlarmInfo *) pw.point;
                                [voiceRouter announceAlarm:[[OAAlarmInfo alloc] initWithType:alarm.type locationIndex:-1] speed:lastKnownLocation.speed];
                                [_lastAnnouncedAlarms setObject:alarm forKey:@(alarm.type)];
                                NSTimeInterval ms = CACurrentMediaTime();
                                [_lastAnnouncedAlarmsTime setObject:@(ms) forKey:@(alarm.type)];
                            }
                        }
                        else if (type == LPW_FAVORITES)
                        {
                            [voiceRouter approachFavorite:lastKnownLocation points:approachPoints];
                        }
                    }
                }
            }
        }
    }
}

- (BOOL) beforeTunnelEntrance:(int) currentRoute alarm:(OAAlarmInfo *)alarm
{
    return alarm.locationIndex > currentRoute && alarm.lastLocationIndex > currentRoute;
}

- (OAVoiceRouter *) getVoiceRouter
{
    return [[OARoutingHelper sharedInstance] getVoiceRouter];
}

- (OAAlarmInfo *) getMostImportantAlarm:(EOASpeedConstant)sc showCameras:(BOOL)showCameras
{
    CLLocation *lastProjection = [[OARoutingHelper sharedInstance] getLastProjection];
    float mxspeed = [_route getCurrentMaxSpeed:[_appMode getRouteTypeProfile]];
    float delta = [[OAAppSettings sharedManager].speedLimitExceedKmh get] / 3.6f;
    BOOL probationary = [self.class isProbationaryModeEnabled];
    OAAlarmInfo *speedAlarm = probationary
        ? [self probationaryLimitAtLocation:OsmAndApp.instance.locationServices.lastKnownLocation whenExceeded:YES]
        : [self.class createSpeedAlarm:sc mxspeed:mxspeed loc:lastProjection delta:delta];
    if (speedAlarm && !probationary)
        [[self getVoiceRouter] announceSpeedAlarm:speedAlarm.intValue speed:lastProjection.speed];
    
    OAAlarmInfo *mostImportant = speedAlarm;
    int mostPriority = speedAlarm ? [speedAlarm updateDistanceAndGetPriority:0 distance:0] : INT_MAX;
    if (LPW_ALARMS < _pointsProgress.count)
    {
        float speed = lastProjection && lastProjection.speed >= 0 ? lastProjection.speed : 0;
        OAAnnounceTimeDistances *atd = [[[OARoutingHelper sharedInstance] getVoiceRouter] getAnnounceTimeDistances];
        int kIterator = _pointsProgress[LPW_ALARMS].intValue;
        NSMutableArray<OALocationPointWrapper *> *lp = _locationPoints[LPW_ALARMS];
        while (kIterator < lp.count)
        {
            OAAlarmInfo *inf = (OAAlarmInfo *) lp[kIterator].point;
            int currentRoute = _route.currentRoute;
            // lastLocationIndex  == -1 is always < currentRoute
            if (inf.locationIndex <= currentRoute && inf.lastLocationIndex < currentRoute)
            {
                // skip already passed alarms
            }
            else
            {
                int distanceByRoute = 0;
                OARoutingHelper *routingHelper = [OARoutingHelper sharedInstance];
                CLLocation *lastKnownLocation = [routingHelper getLastProjection];
                if (inf.locationIndex < currentRoute)
                {
                    // update remaining length
                    inf.floatValue = [_route getDistanceToPoint:lastKnownLocation locationIndex:inf.lastLocationIndex];
                }
                else
                {
                    distanceByRoute = [_route getDistanceToPoint:lastKnownLocation locationIndex:inf.locationIndex - 1];
                }
                if (![atd isTurnStateActive:0 dist:distanceByRoute turnType:kStateLongPntApproach])
                    // break once first future alarm is far away as others will be also far away
                    break;

                float time = speed > 0 ? distanceByRoute / speed : INT_MAX;
                int priority = [inf updateDistanceAndGetPriority:time distance:distanceByRoute];
                if (priority < mostPriority && (showCameras || (inf.type != AIT_SPEED_CAMERA && inf.type != AIT_RED_LIGHT_CAMERA)))
                {
                    mostImportant = inf;
                    mostPriority = priority;
                }
            }
            kIterator++;
        }
    }
    return mostImportant;
}

- (NSMutableArray<OALocationPointWrapper *> *) clearAndGetArray:(NSMutableArray<NSMutableArray<OALocationPointWrapper *> *> *)array ind:(int)ind
{
    while (array.count <= ind)
        [array addObject:[NSMutableArray array]];

    [array[ind] removeAllObjects];
    return array[ind];
}

- (float) dist:(id<OALocationPoint>)l locations:(NSArray<CLLocation *> *)locations ind:(int *)ind devDirRight:(BOOL *)devDirRight
{
    float dist = FLT_MAX;
    // Special iterations because points stored by pairs!
    for (int i = 1; i < locations.count; i++)
    {
        double ld = [OAMapUtils getOrthogonalDistance:[[CLLocation alloc] initWithLatitude:[l getLatitude] longitude:[l getLongitude]] fromLocation:locations[i - 1] toLocation:locations[i]];
        if (ld < dist)
        {
            if (ind != nullptr)
                *ind = i;
            
            dist = (float) ld;
        }
    }
    
    if (ind != nullptr && dist < FLT_MAX)
    {
        int i = *ind;
        *devDirRight = [OAMapUtils rightSide:[l getLatitude] lon:[l getLongitude] aLat:locations[i-1].coordinate.latitude aLon:locations[i-1].coordinate.longitude bLat:locations[i].coordinate.latitude bLon:locations[i].coordinate.longitude];
    }
    
    return dist;
}

- (int) getSearchDeviationRadius:(int)type
{
    return type == LPW_POI ? _poiSearchDeviationRadius : _searchDeviationRadius;
}

- (void) setSearchDeviationRadius:(int)type radius:(int)radius
{
    if (type == LPW_POI)
        _poiSearchDeviationRadius = radius;
    else
        _searchDeviationRadius = radius;
}

- (void) findLocationPoints:(OARouteCalculationResult *)rt type:(int)type locationPoints:(NSMutableArray<OALocationPointWrapper *> *)locationPoints points:(NSArray<id<OALocationPoint>> *)points announce:(BOOL)announce
{
    NSArray<CLLocation *> *immutableAllLocations = [rt getImmutableAllLocations];
    int ind = 0;
    BOOL devDirRight = NO;
    for (id<OALocationPoint> p in points)
    {
        float dist = [self dist:p locations:immutableAllLocations ind:&ind devDirRight:&devDirRight];
        int rad = [self getSearchDeviationRadius:type];
        if (dist <= rad)
        {
            OALocationPointWrapper *lpw = [[OALocationPointWrapper alloc] initWithRouteCalculationResult:rt type:type point:p deviationDistance:dist routeIndex:ind];
            lpw.deviationDirectionRight = devDirRight;
            [lpw setAnnounce:announce];
            [locationPoints addObject:lpw];
        }
    }
}

- (void) sortList:(NSMutableArray<OALocationPointWrapper *> *)list
{
    [list sortUsingComparator:^NSComparisonResult(OALocationPointWrapper* olhs, OALocationPointWrapper* orhs)
    {
        int lhs = olhs.routeIndex;
        int rhs = orhs.routeIndex;
        if (lhs == rhs)
        {
            float lhsf = olhs.deviationDistance;
            float rhsf = orhs.deviationDistance;

            if (lhsf == rhsf)
                return NSOrderedSame;
            else
                return lhsf < rhsf ? NSOrderedAscending : NSOrderedDescending;
        }
        return lhs < rhs ? NSOrderedAscending : NSOrderedDescending;
    }];
}

- (void) calculateAlarms:(OARouteCalculationResult *)route array:(NSMutableArray<OALocationPointWrapper *> *)array mode:(OAApplicationMode *)mode
{
    OAAppSettings *settings = [OAAppSettings sharedManager];
    if (![settings.showScreenAlerts get:mode])
        return;

    OAAlarmInfo *prevSpeedCam = nil;
    OAAlarmInfo *prevRailway = nil;
    OAAlarmInfo *prevTram = nil;
    for (OAAlarmInfo *i in route.alarmInfo)
    {
        if (i.type == AIT_SPEED_CAMERA || i.type == AIT_RED_LIGHT_CAMERA)
        {
            if ([settings.showCameras get:mode] || [settings.speakCameras get:mode])
            {
                OALocationPointWrapper *lw = [[OALocationPointWrapper alloc] initWithRouteCalculationResult:route type:LPW_ALARMS point:i deviationDistance:0 routeIndex:i.locationIndex];
                // ignore double speed cams
                if (!prevSpeedCam || [[[CLLocation alloc] initWithLatitude:prevSpeedCam.coordinate.latitude longitude:prevSpeedCam.coordinate.longitude] distanceFromLocation:[[CLLocation alloc] initWithLatitude:i.coordinate.latitude longitude:i.coordinate.longitude]] >= [self.class DISTANCE_IGNORE_DOUBLE_SPEEDCAMS])
                {
                    [lw setAnnounce:[settings.speakCameras get:mode]];
                    [array addObject:lw];
                    prevSpeedCam = i;
                }
            }
        }
        else
        {
            if ([settings.showTrafficWarnings get:mode] || [settings.speakTrafficWarnings get:mode])
            {
                // ignore double railways and trams: one crossing often has several tracks
                if (i.type == AIT_RAILWAY)
                {
                    if (prevRailway && [OAMapUtils getDistance:prevRailway.coordinate second:i.coordinate] < [self.class DISTANCE_IGNORE_DOUBLE_RAILWAYS])
                        continue;
                    prevRailway = i;
                }
                else if (i.type == AIT_TRAM)
                {
                    if (prevTram && [OAMapUtils getDistance:prevTram.coordinate second:i.coordinate] < [self.class DISTANCE_IGNORE_DOUBLE_RAILWAYS])
                        continue;
                    prevTram = i;
                }
                OALocationPointWrapper *lw = [[OALocationPointWrapper alloc] initWithRouteCalculationResult:route type:LPW_ALARMS point:i deviationDistance:0 routeIndex:i.locationIndex];
                [lw setAnnounce:[settings.speakTrafficWarnings get:mode]];
                [array addObject:lw];
            }
        }
    }
}

- (void) calculatePoi:(OARouteCalculationResult *)route locationPoints:(NSMutableArray<OALocationPointWrapper *> *)locationPoints announcePOI:(BOOL)announcePOI
{
    OAPOIFiltersHelper *helper = [OAPOIFiltersHelper sharedInstance];
    if ([helper isShowingAnyPoi])
    {
        NSArray<CLLocation *> *locs = [route getImmutableAllLocations];
        NSMutableArray<OAPOI *> *amenities = [NSMutableArray array];
        for (OAPOIUIFilter *pf in [helper getSelectedPoiFilters])
            [amenities addObjectsFromArray:[pf searchAmenitiesOnThePath:locs poiSearchDeviationRadius:_poiSearchDeviationRadius]];

        for (OAPOI *a in amenities)
        {
            OAPOIRoutePoint *routePoint = a.routePoint;
            if (routePoint)
            {
                NSInteger i = [locs indexOfObject:routePoint.pointA];
                if (i >= 0)
                {
                    OALocationPointWrapper *lwp = [[OALocationPointWrapper alloc] initWithRouteCalculationResult:route type:LPW_POI point:[[OAAmenityLocationPoint alloc] initWithPoi:a] deviationDistance:routePoint.deviateDistance routeIndex:(int)i];
                    lwp.deviationDirectionRight = routePoint.deviationDirectionRight;
                    lwp.announce = announcePOI;
                    [locationPoints addObject:lwp];
                }
            }
        }
    }
}

- (void) recalculatePoints:(int)type
{
    [self recalculatePoints:_route type:type locationPoints:_locationPoints];
}

- (void) recalculatePoints:(OARouteCalculationResult *)route type:(int)type locationPoints:(NSMutableArray<NSMutableArray<OALocationPointWrapper *> *> *)locationPoints
{
    OAAppSettings *settings = [OAAppSettings sharedManager];
    BOOL all = type == -1;
    _appMode = settings.applicationMode.get;
    if (route && ![route isEmpty])
    {
        BOOL showWaypoints = settings.showGpxWpt.get; // global
        BOOL announceWaypoints = [settings.announceWpt get:_appMode]; // global
        
        if (route.appMode)
            _appMode = route.appMode;

        BOOL showPOI = [settings.showNearbyPoi get:_appMode];
        BOOL showFavorites = [settings.showNearbyFavorites get:_appMode];
        BOOL announceFavorites = [settings.announceNearbyFavorites get:_appMode];
        BOOL announcePOI = [settings.announceNearbyPoi get:_appMode];
        
        if (type == LPW_FAVORITES || all)
        {
            NSMutableArray<OALocationPointWrapper *> *array = [self clearAndGetArray:locationPoints ind:LPW_FAVORITES];
            if (showFavorites)
            {
                [self findLocationPoints:route type:LPW_FAVORITES locationPoints:array points:(NSArray<id<OALocationPoint>> *)[OAFavoritesHelper getVisibleFavoriteItems] announce:announceFavorites];
                [self sortList:array];
            }
        }
        if (type == LPW_ALARMS || all)
        {
            NSMutableArray<OALocationPointWrapper *> *array = [self clearAndGetArray:locationPoints ind:LPW_ALARMS];
            if (route.appMode)
            {
                [self calculateAlarms:route array:array mode:_appMode];
                [self sortList:array];
            }
        }
        if (type == LPW_WAYPOINTS || all)
        {
            NSMutableArray<OALocationPointWrapper *> *array = [self clearAndGetArray:locationPoints ind:LPW_WAYPOINTS];
            if (showWaypoints)
            {
                [self findLocationPoints:route type:LPW_WAYPOINTS locationPoints:array points:route.locationPoints announce:announceWaypoints];
                [self sortList:array];
            }
        }
        if (type == LPW_POI || all)
        {
            NSMutableArray<OALocationPointWrapper *> *array = [self clearAndGetArray:locationPoints ind:LPW_POI];
            if (showPOI)
            {
                [self calculatePoi:route locationPoints:array announcePOI:announcePOI];
                [self sortList:array];
            }
        }
        for (OALocationPointWrapper *lp in _deletedPoints)
        {
            if (lp.type < locationPoints.count)
                [locationPoints[lp.type] removeObject:lp];
        }
    }
}

- (void) enableWaypointType:(int)type enable:(BOOL)enable
{
    OAAppSettings *settings = [OAAppSettings sharedManager];
    //An item will be displayed in the Waypoint list if either "Show..." or "Announce..." is selected for it in the Navigation settings
    //Keep both "Show..." and "Announce..." Nav settings in sync when user changes what to display in the Waypoint list, as follows:
    if (type == LPW_ALARMS)
    {
        [settings.showTrafficWarnings set:enable mode:_appMode];
        [settings.speakTrafficWarnings set:enable mode:_appMode];
        [settings.showPedestrian set:enable mode:_appMode];
        [settings.speakPedestrian set:enable mode:_appMode];
        [settings.showTunnels set:enable mode:_appMode];
        [settings.speakTunnels set:enable mode:_appMode];
        //But do not implicitly change speed_cam settings here because of legal restrictions in some countries, so Nav settings must prevail
    }
    else if (type == LPW_POI)
    {
        [settings.showNearbyPoi set:enable mode:_appMode];
        [settings.announceNearbyPoi set:enable mode:_appMode];
    }
    else if (type == LPW_FAVORITES)
    {
        [settings.showNearbyFavorites set:enable mode:_appMode];
        [settings.announceNearbyFavorites set:enable mode:_appMode];
    }
    else if (type == LPW_WAYPOINTS)
    {
        [settings.showGpxWpt set:enable];
        [settings.announceWpt set:enable mode:_appMode];
    }
    [self recalculatePoints:_route type:type locationPoints:_locationPoints];
}

- (BOOL) isWaypointGroupVisible:(int)waypointType route:(OARouteCalculationResult *)route
{
    if (waypointType == LPW_ALARMS)
        return route && route.alarmInfo.count > 0;
    else if (waypointType == LPW_WAYPOINTS)
        return route && route.locationPoints.count > 0;
    
    return true;
}

- (BOOL) isTypeConfigurable:(int)waypointType
{
    return waypointType != LPW_TARGETS;
}

- (BOOL) isTypeVisible:(int)waypointType
{
    BOOL vis = [self isWaypointGroupVisible:waypointType route:_route];
    if (!vis)
        return false;
    
    return vis;
}

- (BOOL) isTypeEnabled:(int)type
{
    OAAppSettings *settings = [OAAppSettings sharedManager];
    if (type == LPW_ALARMS)
        return [settings.showScreenAlerts get] && [settings.showTrafficWarnings get:_appMode];
    else if (type == LPW_POI)
        return [settings.showNearbyPoi get:_appMode];
    else if (type == LPW_FAVORITES)
        return [settings.showNearbyFavorites get:_appMode];
    else if (type == LPW_WAYPOINTS)
        return settings.showGpxWpt.get;
    
    return true;
}


- (void) setLocationPoints:(NSMutableArray<NSMutableArray<OALocationPointWrapper *> *> *)locationPoints route:(OARouteCalculationResult *)route
{
    @synchronized (_lock)
    {
        _locationPoints = locationPoints;
        _locationPointsStates = [NSMapTable strongToStrongObjectsMapTable];
        _lastAnnouncedAlarms = [NSMapTable strongToStrongObjectsMapTable];
        _lastAnnouncedAlarmsTime = [NSMapTable strongToStrongObjectsMapTable];
        
        NSMutableArray *list = [NSMutableArray arrayWithCapacity:locationPoints.count];
        for (int i = 0; i < (int)locationPoints.count; i++)
            [list addObject:@0];
        
        _pointsProgress = list;
        _route = route;
    }
}

- (void) setNewRoute:(OARouteCalculationResult *)route
{
    NSMutableArray<NSMutableArray<OALocationPointWrapper *> *> *locationPoints = [NSMutableArray array];
    [self recalculatePoints:route type:-1 locationPoints:locationPoints];
    [self setLocationPoints:locationPoints route:route];
}

- (OAAlarmInfo *) calculateMostImportantAlarm:(const std::shared_ptr<RouteDataObject>)ro loc:(CLLocation *)loc mc:(EOAMetricsConstant)mc sc:(EOASpeedConstant)sc showCameras:(BOOL)showCameras
{
    OAAppSettings *settings = [OAAppSettings sharedManager];
    float mxspeed = ro->getMaximumSpeed(ro->bearingVsRouteDirection(loc.course), [_appMode getRouteTypeProfile]);
    float delta = [settings.speedLimitExceedKmh get] / 3.6f;
    BOOL probationary = [self.class isProbationaryModeEnabled];
    OAAlarmInfo *speedAlarm = probationary
        ? [self probationaryLimitAtLocation:loc whenExceeded:YES]
        : [self.class createSpeedAlarm:sc mxspeed:mxspeed loc:loc delta:delta];
    if (speedAlarm)
    {
        if (!probationary)
            [[self getVoiceRouter] announceSpeedAlarm:speedAlarm.intValue speed:loc.speed];
        return speedAlarm;
    }
    float speed = loc.speed >= 0 ? loc.speed : 0;
    for (int i = 0; i < ro->pointsX.size(); i++)
    {
        if (i >= ro->pointTypes.size())
            break;

        auto& pointTypes = ro->pointTypes[i];
        const auto& region = ro->region;
        if (!pointTypes.empty())
        {
            // the way can be long: show only the points ahead that route mode would show at this distance
            double distance, bearing;
            [OALocationServices computeDistanceAndBearing:loc.coordinate.latitude lon1:loc.coordinate.longitude lat2:get31LatitudeY(ro->pointsY[i]) lon2:get31LongitudeX(ro->pointsX[i]) distance:&distance initialBearing:&bearing];
            BOOL isBehind = [loc hasBearing] && ABS(degreesDiff(loc.course, bearing)) > 90;
            if (isBehind)
                continue;
            
            float time = speed > 0 ? distance / speed : INT_MAX;
            for (int r = 0; r < pointTypes.size(); r++)
            {
                // The road under the user still comes from the C++ library, so its rule is handed
                // over as the tag and value the alarm is decided by.
                auto& typeRule = region->quickGetEncodingRule(pointTypes[r]);
                OASRouteTypeRule *rule = [[OASRouteTypeRule alloc] initWithT:[NSString stringWithUTF8String:typeRule.getTag().c_str()]
                                                                           v:[NSString stringWithUTF8String:typeRule.getValue().c_str()]];
                OAAlarmInfo *info = [OAAlarmInfo createAlarmInfo:rule locInd:0 coordinate:loc.coordinate];
                if (info && [info updateDistanceAndGetPriority:time distance:distance] != INT_MAX)
                {
                    if ((info.type != AIT_SPEED_CAMERA && info.type != AIT_RED_LIGHT_CAMERA) || showCameras)
                    {
                        return info;
                    }
                }
            }
        }
    }
    return nil;
}

- (BOOL) isRouteCalculated
{
    return _route && ![_route isEmpty];
}

- (NSArray<OALocationPointWrapper *> *) getAllPoints
{
    NSMutableArray<OALocationPointWrapper *> *points = [NSMutableArray array];
    NSMutableArray<NSMutableArray<OALocationPointWrapper *> *> *local = _locationPoints;
    NSMutableArray<NSNumber *> *ps = _pointsProgress;
    for (int i = 0; i < local.count; i++)
    {
        NSMutableArray<OALocationPointWrapper *> *loc = local[i];
        if (ps[i].intValue < loc.count)
            [points addObjectsFromArray:[loc subarrayWithRange:NSMakeRange(ps[i].intValue, loc.count - ps[i].intValue)]];
        
    }
    [self getTargets:points];
    [self sortList:points];
    return points;
}

@end
