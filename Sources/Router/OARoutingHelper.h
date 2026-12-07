//
//  OARoutingHelper.h
//  OsmAnd
//
//  Created by Alexey Kulish on 09/07/2017.
//  Copyright © 2017 OsmAnd. All rights reserved.
//

#import <Foundation/Foundation.h>
#import "OACommonTypes.h"

#import "OAResultMatcher.h"

@class OAWorldRegion, OAApplicationMode, OARouteCalculationResult, OARouteDirectionInfo, OAGPXRouteParamsBuilder, OAVoiceRouter, OANextDirectionInfo, OASGpxTrackAnalysis, OARouteCalculationParams, OARouteProvider, OARoutingEnvironment, OAObservable, OACurrentStreetName, OASGpxFile, OASKQuadRect;
@class OAGpxRouteApproximation, OALocationsHolder, OASGpxPoint, OASGpxRouteApproximation, NavigationSnapshot;

NS_ASSUME_NONNULL_BEGIN

@protocol OARouteInformationListener <NSObject>

@required
- (void) newRouteIsCalculated:(BOOL)newRoute;
- (void) routeWasUpdated;
- (void) routeWasCancelled;
- (void) routeWasFinished;
@optional
- (void)routeCalculationFailed;
- (void)newRouteHasMissingOrOutdatedMaps:(NSArray<OAWorldRegion *> *)missingMap
                            mapsToUpdate:(NSArray<OAWorldRegion *> *)mapsToUpdate
                     potentiallyUsedMaps:(NSArray<OAWorldRegion *> *)potentiallyUsedMaps;

@end

@protocol OARouteCalculationProgressCallback <NSObject>

@required
// set visibility
- (void) startProgress;
- (void) updateProgress:(int)progress;
- (void) requestPrivateAccessRouting;
- (void) finish;

@end

struct GpxPoint;
struct GpxRouteApproximation;

@interface OARoutingHelper : NSObject

@property (nonatomic, readonly) OARouteProvider *provider;
@property (nonatomic, readonly) OAVoiceRouter *voiceRouter;

+ (OARoutingHelper *)sharedInstance;

@property (readonly) OAObservable *routingModeChangedObservable;

- (void) setAppMode:(OAApplicationMode *)mode;
- (OAApplicationMode *) getAppMode;

- (OARouteProvider *) getRouteProvider;

- (BOOL) isFollowingMode;
- (nullable NSString *) getLastRouteCalcError;
- (nullable NSString *) getLastRouteCalcErrorShort;
- (void) setPauseNavigation:(BOOL) b;
- (BOOL) isPauseNavigation;
// Copies routing values under the router lock and calls completion on a background queue.
- (void)readNavigationSnapshotWithCompletion:(void (^)(NavigationSnapshot *snapshot))completion;
- (void) setFollowingMode:(BOOL)follow;
- (BOOL) isRoutePlanningMode;
- (void) setRoutePlanningMode:(BOOL)isRoutePlanningMode;
- (BOOL)isOnRoute;
- (BOOL) isRouteCalculated;
- (BOOL) isRouteBeingCalculated;
- (BOOL)isNavigationRouteBeingCalculated;
- (OAVoiceRouter *) getVoiceRouter;
+ (BOOL) isDeviatedFromRoute;
- (double) getRouteDeviation;
- (OANextDirectionInfo *) getNextRouteDirectionInfo:(OANextDirectionInfo *)info toSpeak:(BOOL)toSpeak;
- (OANextDirectionInfo *) getNextRouteDirectionInfoAfter:(OANextDirectionInfo *)previous to:(OANextDirectionInfo *)to toSpeak:(BOOL)toSpeak;
- (float) getCurrentMaxSpeed;
- (OACurrentStreetName *)getCurrentName:(OANextDirectionInfo *)next showNextTurn:(BOOL)showNextTurn;
- (OABBox) getBBox;

- (NSArray<CLLocation *> *) getCurrentCalculatedRoute;
- (OARouteCalculationResult *) getRoute;
- (void) setRoute:(OARouteCalculationResult *)route;
- (OASGpxTrackAnalysis *) getTrackAnalysis;
- (int) getLeftDistance;
- (int) getLeftDistanceNextIntermediate;
- (int)getLeftDistanceNextIntermediateWith:(int)intermediateIndexOffset;
- (long) getLeftTime;
- (long) getLeftTimeNextTurn;
- (long) getLeftTimeNextIntermediate;
- (long)getLeftTimeNextIntermediateWith:(int)intermediateIndexOffset;
- (NSArray<OARouteDirectionInfo *> *) getRouteDirections;
- (CLLocation *) getLocationFromRouteDirection:(OARouteDirectionInfo *)i;
- (nullable CLLocation *) getLastProjection;
- (nullable CLLocation *) getLastFixedLocation;
- (nullable OAGPXRouteParamsBuilder *) getCurrentGPXRoute;
- (void) setGpxParams:(nullable OAGPXRouteParamsBuilder *)params;
- (nullable CLLocation *) getFinalLocation;
- (int) calculateCurrentRoute:(CLLocation *)currentLocation posTolerance:(float)posTolerance routeNodes:(NSArray<CLLocation *> *)routeNodes currentRoute:(int)currentRoute updateAndNotify:(BOOL)updateAndNotify;

- (void) addListener:(id<OARouteInformationListener>)l;
- (BOOL) removeListener:(id<OARouteInformationListener>)lt;
- (void) addCalculationProgressCallback:(id<OARouteCalculationProgressCallback>)progressRoute;
- (void)removeCalculationProgressCallback:(id<OARouteCalculationProgressCallback>)callback;
- (void)routeCalculationFailed;

- (void)updateLocation:(CLLocation *)currentLocation;
- (CLLocation *) setCurrentLocation:(CLLocation *)currentLocation returnUpdatedLocation:(BOOL)returnUpdatedLocation;
- (void) setFinalAndCurrentLocation:(CLLocation *)finalLocation intermediatePoints:(NSArray<CLLocation *> *)intermediatePoints currentLocation:(CLLocation *)currentLocation;
- (void) clearCurrentRoute:(nullable CLLocation *)newFinalLocation newIntermediatePoints:(nullable NSArray<CLLocation *> *)newIntermediatePoints;
- (void) recalculateRouteDueToSettingsChange;
- (void) notifyIfRouteIsCalculated;
- (BOOL) isPublicTransportMode;
- (BOOL)hasCurrentMissingMaps;
- (NSInteger)getCurrentFastRoutingComplicationOrdinal;
- (void)attachCurrentMissingMapsToRouteCalculationResult:(OARouteCalculationResult *)result;
- (void) newRouteCalculated:(BOOL)newRoute;
- (void)newRouteHasMissingOrOutdatedMaps:(NSArray<OAWorldRegion *> *)missingMaps
                            mapsToUpdate:(NSArray<OAWorldRegion *> *)mapsToUpdate
                     potentiallyUsedMaps:(NSArray<OAWorldRegion *> *)potentiallyUsedMaps;

- (void) startRouteCalculationThread:(OARouteCalculationParams *)params paramsChanged:(BOOL)paramsChanged updateProgress:(BOOL)updateProgress;
- (void)stopRouteCalculation;
- (void)resumeNavigationAfterCarPlayReconnect;
- (void)onCarPlayConnectionStateChanged;

- (OARoutingEnvironment *) getRoutingEnvironment:(OAApplicationMode *)mode start:(CLLocation *)start end:(CLLocation *)end;

- (NSArray<OASGpxPoint *> *) generateSharedGpxPoints:(OARoutingEnvironment *)env
                                                gctx:(OASGpxRouteApproximation *)gctx
                                     locationsHolder:(OALocationsHolder *)locationsHolder;

- (OASGpxRouteApproximation *) calculateSharedGpxApproximation:(OARoutingEnvironment *)env
                                                          gctx:(OASGpxRouteApproximation *)gctx
                                                        points:(NSArray<OASGpxPoint *> *)points
                                         useExternalTimestamps:(BOOL)useExternalTimestamps
                                                 resultMatcher:(OAResultMatcher<OAGpxRouteApproximation *> *)resultMatcher;

- (OASGpxFile *) generateGPXFileWithRoute:(NSString *)name;

+ (void) applyApplicationSettings:(OARouteCalculationParams *) params  appMode:(OAApplicationMode *) mode;

+ (NSInteger) getGpsTolerance;
+ (double) getArrivalDistanceFactor;

+ (double) getDefaultAllowedDeviation:(OAApplicationMode *)mode posTolerance:(double)posTolerance;
+ (double) getPosTolerance:(double)accuracy;

- (double) getMaxAllowedProjectDist:(CLLocation *)location;
- (BOOL) isTunnelLocationSimulated:(CLLocation *)location;

@end

NS_ASSUME_NONNULL_END
