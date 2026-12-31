//
//  OALocationServices.h
//  OsmAnd
//
//  Created by Alexey Pelykh on 2/25/14.
//  Copyright (c) 2014 OsmAnd. All rights reserved.
//

#import <Foundation/Foundation.h>
#import "OACommonTypes.h"

typedef NS_ENUM(NSUInteger, OALocationServicesStatus)
{
    OALocationServicesStatusInactive,
    OALocationServicesStatusActive,
    OALocationServicesStatusAuthorizing,
    OALocationServicesStatusSuspended
};

@class OALocationSimulation, OAObservable;

@interface OALocationServices : NSObject

- (null_unspecified instancetype)initWith:(null_unspecified OsmAndAppInstance)app;

@property (readonly) BOOL available;
@property (readonly) BOOL compassPresent;
@property (readonly) BOOL allowed;
@property (readonly) BOOL denied;
@property (readonly, null_unspecified) OAObservable *stateObservable;

@property (readonly) OALocationServicesStatus status;
@property (readonly, null_unspecified) OAObservable *statusObservable;

- (void) start;
- (void) stop;

@property (readonly, null_unspecified) CLLocation *lastKnownLocation;
/// Returns the current location only while its source and session remain valid.
/// Unlike lastKnownLocation, returns nil if a new location fix is required.
@property (readonly, nullable) CLLocation *currentLocation;
@property (readonly) CLLocationDirection lastKnownHeading;
@property (readonly) CLLocationDirection lastKnownMagneticHeading;
@property (readonly) CLLocationDegrees lastKnownDeclination;
@property (readonly, null_unspecified) OAObservable *updateLocationObserver;
@property (readonly, null_unspecified) OAObservable *updateHeadingObserver;
@property (readonly, null_unspecified) OAObservable *updateFirstTimeObserver;
@property (readonly, null_unspecified) OALocationSimulation *locationSimulation;
@property (readonly) BOOL externalProviderActive;

+ (void) showDeniedAlert;

- (CGFloat)radiusFromBearingToLocation:(null_unspecified CLLocation *)destinationLocation;
- (CGFloat)radiusFromBearingToLocation:(null_unspecified CLLocation *)destinationLocation sourceLocation:(null_unspecified CLLocation *)sourceLocation;
- (CGFloat) radiusFromBearingToLatitude:(double)latitude longitude:(double)longitude;
- (CGFloat)radiusFromBearingToLatitude:(double)latitude longitude:(double)longitude sourceLocation:(null_unspecified CLLocation *)sourceLocation;

+ (void)computeDistanceAndBearing:(double)lat1 lon1:(double)lon1 lat2:(double)lat2 lon2:(double)lon2 distance:(double * _Null_unspecified)distance initialBearing:(double * _Null_unspecified)initialBearing /*finalBearing:(double *)finalBearing*/;

+ (BOOL)isPointAccurateForRouting:(null_unspecified CLLocation *)loc;

- (void)setLocationFromSimulation:(null_unspecified CLLocation *)location;
- (void)setLocationFromExternalProvider:(null_unspecified CLLocation *)location;
- (void)resetLocationFromExternalProvider;
- (BOOL) isInLocationSimulation;
- (BOOL)isRouteAnimating;

- (void)resume;
- (void)suspend;
- (void)resumeForCarPlayIfSuspended;
- (void)suspendAfterCarPlayDisconnectIfIdle;

@end
