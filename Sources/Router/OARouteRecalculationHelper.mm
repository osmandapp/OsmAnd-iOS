//
//  OARouteRecalculationHelper.m
//  OsmAnd Maps
//
//  Created by Alexey K on 10.12.2023.
//  Copyright © 2023 OsmAnd. All rights reserved.
//

#import "OARouteRecalculationHelper.h"
#import "OsmAndApp.h"
#import "OAAppSettings.h"
#import "OAApplicationMode.h"
#import "OARoutingHelper.h"
#import "OAVoiceRouter.h"
#import "OAWaypointHelper.h"
#import "OARouteProvider.h"
#import "OARouteCalculationParams.h"
#import "OANativeRoutingMemoryGuard.h"
#import "OARoutingHelperUtils.h"
#import "Localization.h"
#import "OAUtilities.h"
#import "OARootViewController.h"
#import "OAResourcesUIHelper.h"
#import "OACurrentPositionHelper.h"
#import "MissingMapsCalculator.h"
#import "OsmAndSharedWrapper.h"
#import "OsmAnd_Maps-Swift.h"
#import "OAMemoryLog.h"
#import <AFNetworking/AFNetworkReachabilityManager.h>

#define RECALCULATE_THRESHOLD_COUNT_CAUSING_FULL_RECALCULATE 3
#define RECALCULATE_THRESHOLD_CAUSING_FULL_RECALCULATE_INTERVAL 2 * 60
#define MAX_SUPPRESSED_RECALCULATION_PROMPT_TIME 15

@interface OARouteRecalculationTask : NSOperation

@property (nonatomic) OARouteCalculationParams *params;
@property (nonatomic, readonly) BOOL paramsChanged;

@property (nonatomic) NSString *routeCalcError;
@property (nonatomic) NSString *routeCalcErrorShort;
@property (nonatomic) int evalWaitInterval;

- (instancetype) initWithName:(NSString *)name params:(OARouteCalculationParams *)params paramsChanged:(BOOL)paramsChanged helper:(OARouteRecalculationHelper *)helper;

- (void) stopCalculation;

@end

@interface OARouteRecalculationHelper()

@property (atomic) BOOL memoryLimitExceeded; // the last navigation calculation was stopped by OANativeRoutingMemoryGuard

- (void) setNewRoute:(OARouteCalculationResult *)prevRoute res:(OARouteCalculationResult *)res start:(CLLocation *)start;

@end

@implementation OARouteRecalculationHelper
{
    OsmAndAppInstance _app;
    OAAppSettings *_settings;

    NSOperationQueue *_executor;
    NSMutableArray<OARouteRecalculationTask *> *_tasks;
    OARouteRecalculationTask *_lastTask;
    NSString *_lastRouteCalcErrorShort;

    NSMutableArray<id<OARouteCalculationProgressCallback>> *_calculationProgressCallbacks;

    NSTimeInterval _firstSuppressedRecalculationPromptTime;
    NSTimeInterval _lastSuppressedRecalculationPromptTime;
    BOOL _suppressedRecalculationPromptAnnounced;
}

- (instancetype) initWithRoutingHelper:(OARoutingHelper *)helper
{
    self = [super init];
    if (self) 
    {
        _app = [OsmAndApp instance];
        _settings = [OAAppSettings sharedManager];
        _routingHelper = helper;

        _executor = [[NSOperationQueue alloc] init];
        _executor.maxConcurrentOperationCount = 1;
        _tasks = [NSMutableArray array];

        _calculationProgressCallbacks = [NSMutableArray array];
    }
    return self;
}

- (void) addCalculationProgressCallback:(id<OARouteCalculationProgressCallback>)callback
{
    @synchronized (self) {
	    NSMutableArray<id<OARouteCalculationProgressCallback>> *calculationProgressCallbacks = [NSMutableArray arrayWithArray:_calculationProgressCallbacks];

        [calculationProgressCallbacks addObject:callback];
        _calculationProgressCallbacks = calculationProgressCallbacks;
    }
}

- (void)removeCalculationProgressCallback:(id<OARouteCalculationProgressCallback>)callback
{
    @synchronized (self) {
        NSMutableArray<id<OARouteCalculationProgressCallback>> *calculationProgressCallbacks = [NSMutableArray arrayWithArray:_calculationProgressCallbacks];
        [calculationProgressCallbacks removeObject:callback];
        _calculationProgressCallbacks = calculationProgressCallbacks;
    }
}

- (NSString *)lastRouteCalcErrorShort
{
    @synchronized (self)
    {
        return _lastRouteCalcErrorShort;
    }
}

- (BOOL) isRouteBeingCalculated
{
    @synchronized (self)
    {
        for (OARouteRecalculationTask *task in _tasks)
            if (!task.finished)
                return YES;

        return NO;
    }
}

- (BOOL)isNavigationRouteBeingCalculated
{
    @synchronized (self)
    {
        for (OARouteRecalculationTask *task in _tasks)
        {
            if (!task.finished && !task.cancelled && !task.params.resultListener
                && !task.params.inSnapToRoadMode && !task.params.inPublicTransportMode)
                return YES;
        }
        return NO;
    }
}

- (void) resetEvalWaitInterval
{
    _evalWaitInterval = 0;
    self.memoryLimitExceeded = NO;
}

- (void) setNewRoute:(OARouteCalculationResult *)prevRoute res:(OARouteCalculationResult *)res start:(CLLocation *)start
{
    BOOL newRoute = ![prevRoute isCalculated];
    if (_routingHelper.isFollowingMode)
    {
        if (_routingHelper.getLastFixedLocation)
            start = _routingHelper.getLastFixedLocation;

        // try remove false route-recalculated prompts by checking direction to second route node
        BOOL wrongMovementDirection = false;
        NSArray<CLLocation *> *routeNodes = [res getImmutableAllLocations];
        if (routeNodes && routeNodes.count > 0)
        {
            int newCurrentRoute = [OARoutingHelperUtils lookAheadFindMinOrthogonalDistance:start routeNodes:routeNodes currentRoute:res.currentRoute iterations:15];
            if (newCurrentRoute + 1 < routeNodes.count)
            {
                CLLocation *prev = [res getRouteLocationByDistance:-15];
                // This check is valid for Online/GPX services (offline routing is aware of route direction)
                wrongMovementDirection = [OARoutingHelperUtils checkWrongMovementDirection:start prevRouteLocation:prev nextRouteLocation:routeNodes[newCurrentRoute + 1]];
                // set/reset evalWaitInterval only if new route is in forward direction
                if (wrongMovementDirection)
                {
                    _evalWaitInterval = 3;
                }
                else
                {
                    _evalWaitInterval = MAX(3, _evalWaitInterval * 3 / 2);
                    _evalWaitInterval = MIN(_evalWaitInterval, 120);
                }
            }
        }
        // trigger voice prompt only if new route is in forward direction
        // If route is in wrong direction after one more setLocation it will be recalculated
        if (!wrongMovementDirection || newRoute)
        {
            _firstSuppressedRecalculationPromptTime = 0;
            [_routingHelper.voiceRouter newRouteIsCalculated:newRoute];
        }
        else if ([self shouldAnnounceSuppressedRecalculation])
        {
            [_routingHelper.voiceRouter newRouteIsCalculated:NO];
        }
    }

    [[OAWaypointHelper sharedInstance] setNewRoute:res];
    [_routingHelper newRouteCalculated:newRoute];
}

// engines unaware of the movement direction may keep returning routes that start backwards,
// announce such a recalculation once per deviation instead of never (OsmAnd#25544)
- (BOOL) shouldAnnounceSuppressedRecalculation
{
    NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
    if (_firstSuppressedRecalculationPromptTime == 0
        || now - _lastSuppressedRecalculationPromptTime > 4 * MAX_SUPPRESSED_RECALCULATION_PROMPT_TIME)
    {
        _firstSuppressedRecalculationPromptTime = now;
        _suppressedRecalculationPromptAnnounced = NO;
    }
    _lastSuppressedRecalculationPromptTime = now;
    if (!_suppressedRecalculationPromptAnnounced && now - _firstSuppressedRecalculationPromptTime > MAX_SUPPRESSED_RECALCULATION_PROMPT_TIME)
    {
        _suppressedRecalculationPromptAnnounced = YES;
        return YES;
    }
    return NO;
}

- (void) startRouteCalculationThread:(OARouteCalculationParams *)params paramsChanged:(BOOL)paramsChanged updateProgress:(BOOL)updateProgress
{
    @synchronized (self)
    {
        _settings.lastRoutingApplicationMode = _routingHelper.getAppMode;

        OARouteRecalculationTask *newTask = [[OARouteRecalculationTask alloc] initWithName:@"Calculating route" params:params paramsChanged:paramsChanged helper:self];
        _lastTask = newTask;
        [self startProgress:params];
        if (updateProgress)
            [self updateProgressWithDelay:params];

        __weak OARouteRecalculationTask *newTaskRef = newTask;
        __weak __typeof(self) weakSelf = self;
        [newTask setCompletionBlock:^{
            [OAMemoryLog.sharedInstance onRouteCalculated];
            OARouteRecalculationTask *newTask = newTaskRef;
            if (newTask)
            {
                @synchronized (weakSelf)
                {
                    [_tasks removeObject:newTask];
                    _evalWaitInterval = newTask.evalWaitInterval;
                    _lastRouteCalcError = newTask.routeCalcError;
                    _lastRouteCalcErrorShort = [newTask.routeCalcErrorShort copy];
                    _lastTimeEvaluatedRoute = [[NSDate date] timeIntervalSince1970];
                }
                if (!updateProgress)
                {
                    dispatch_async(dispatch_get_main_queue(), ^{
                        if (params.calculationProgressCallback || ![weakSelf isNavigationRouteBeingCalculated])
                            [weakSelf finishProgress:params];
                    });
                }
                if (newTask.routeCalcError.length > 0)
                    [weakSelf.routingHelper routeCalculationFailed];
                if (newTask.routeCalcErrorShort.length > 0)
                    [LiveActivityManager.shared refresh];
            }
        }];
        [_tasks addObject:newTask];
        [_executor addOperation:newTask];
    }
}

- (void) startProgress:(OARouteCalculationParams *) params
{
    if (params.calculationProgressCallback)
        [params.calculationProgressCallback startProgress];
    else
        for (id<OARouteCalculationProgressCallback> callback in _calculationProgressCallbacks)
            [callback startProgress];
}

- (void) finishProgress:(OARouteCalculationParams *) params
{
    if (params.calculationProgressCallback)
        [params.calculationProgressCallback finish];
    else
        for (id<OARouteCalculationProgressCallback> callback in _calculationProgressCallbacks)
            [callback finish];
}

- (void) updateProgressWithDelay:(OARouteCalculationParams *)params
{
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self updateProgressInUIThread:params];
    });
}

- (void) updateProgressInUIThread:(OARouteCalculationParams *)params
{
    NSArray<id<OARouteCalculationProgressCallback>> *callbacks = params.calculationProgressCallback
        ? @[params.calculationProgressCallback]
        : _calculationProgressCallbacks;

    BOOL isRouteBeingCalculated = callbacks.count > 0;
    for (id<OARouteCalculationProgressCallback> callback : callbacks)
        isRouteBeingCalculated &= [self updateProgress:callback params:params];

    if (isRouteBeingCalculated)
        [self updateProgressWithDelay:params];
}

- (BOOL) updateProgress:(id<OARouteCalculationProgressCallback> __nonnull)callback params:(OARouteCalculationParams *)params
{
    OASRouteCalculationProgress *calculationProgress = params.calculationProgress;
    if ([self isRouteBeingCalculated])
    {
        BOOL needUpdateProgress;
        @synchronized (self) {
            needUpdateProgress = _lastTask && _lastTask.params == params;
        }
        if (needUpdateProgress)
        {
            [callback updateProgress:[calculationProgress getLinearProgress]];
            if (calculationProgress.requestPrivateAccessRouting)
                [callback requestPrivateAccessRouting];

            return YES;
        }
    }
    else
    {
        if (calculationProgress.requestPrivateAccessRouting)
            [callback requestPrivateAccessRouting];

        [callback finish];
    }
    return NO;
}

- (void) recalculateRouteInBackground:(CLLocation *)start end:(CLLocation *)end intermediates:(NSArray<CLLocation *> *)intermediates gpxRoute:(OAGPXRouteParamsBuilder *)gpxRoute previousRoute:(OARouteCalculationResult *)previousRoute paramsChanged:(BOOL)paramsChanged onlyStartPointChanged:(BOOL)onlyStartPointChanged
{
    if (!start || !end)
        return;

    if (self.memoryLimitExceeded && onlyStartPointChanged)
        return; // the same route would be stopped again: wait for the target points or the settings to change

    if ((![self isRouteBeingCalculated] && [[NSDate date] timeIntervalSince1970] - _lastTimeEvaluatedRoute > _evalWaitInterval)
        || paramsChanged || !onlyStartPointChanged)
    {
        if ([[NSDate date] timeIntervalSince1970] - _lastTimeEvaluatedRoute < RECALCULATE_THRESHOLD_CAUSING_FULL_RECALCULATE_INTERVAL)
        {
            _recalculateCountInInterval ++;
        }
        
        OAApplicationMode *mode = _routingHelper.getAppMode;
        if (gpxRoute && (!gpxRoute.approximationParams || [gpxRoute.approximationParams getAppMode] != mode) && [_settings.detailedTrackGuidance get:mode] == EOATrackApproximationAutomatic)
        {
            OAGpxApproximationParams *approximationParams = [[OAGpxApproximationParams alloc] init];
            [approximationParams setAppMode:mode];
            [approximationParams setDistanceThreshold:[_settings.gpxApproximationDistance get:[_routingHelper getAppMode]]];
            [gpxRoute setApproximationParams:approximationParams];
        }
        else if (gpxRoute && gpxRoute.approximationParams && [_settings.detailedTrackGuidance get:mode] == EOATrackApproximationManual)
        {
            [gpxRoute setApproximationParams:nil];
        }

        OARouteCalculationParams *params = [[OARouteCalculationParams alloc] init];
        params.start = start;
        params.end = end;
        params.intermediates = intermediates;
        params.gpxRoute = gpxRoute == nil ? nil : [gpxRoute build:start];
        params.onlyStartPointChanged = onlyStartPointChanged;
        if (_recalculateCountInInterval < RECALCULATE_THRESHOLD_COUNT_CAUSING_FULL_RECALCULATE || (gpxRoute && OARoutingHelper.isDeviatedFromRoute))
        {
            params.previousToRecalculate = previousRoute;
        }
        else
        {
            _recalculateCountInInterval = 0;
        }

        params.leftSide = [OADrivingRegion isLeftHandDriving:[_settings.drivingRegion get:mode]];
        params.fast = [_settings.fastRouteMode get:mode];
        params.mode = mode;
        BOOL updateProgress = NO;
        if (params.mode.getRouterService == OSMAND)
        {
            params.calculationProgress = [[OASRouteCalculationProgress alloc] init];
            [self updateProgressWithDelay:params];
            updateProgress = YES;
        }
        [self startRouteCalculationThread:params paramsChanged:paramsChanged updateProgress:updateProgress];
    }
}

- (void) stopCalculationIfParamsNotChanged
{
    @synchronized (self) {
        for (OARouteRecalculationTask *task in _tasks)
            if (!task.paramsChanged)
                [task cancel];
    }
}

- (void) stopCalculation
{
    @synchronized (self) {
        for (OARouteRecalculationTask *task in _tasks)
            [task cancel];
    }
}

- (BOOL)hasCurrentMissingMaps
{
    return _lastTask != nil
        && _lastTask.params.calculationProgress != nil
        && [_lastTask.params.calculationProgress hasMixedOrMissingMaps];
}

- (NSInteger)getCurrentFastRoutingComplicationOrdinal
{
    return _lastTask != nil && _lastTask.params.calculationProgress != nil
        ? [[_lastTask.params.calculationProgress getFastRoutingStatus] ordinal]
        : -1;
}

- (void)attachCurrentMissingMapsToRouteCalculationResult:(OARouteCalculationResult *)result
{
    if (_lastTask != nil && _lastTask.params.missingMapsResult != nil)
    {
        MissingMapsCalculator *missingMapsCalculator = [MissingMapsCalculator new];
        [missingMapsCalculator attachResult:_lastTask.params.missingMapsResult toRouteCalculationResult:result];
    }
}

@end


@implementation OARouteRecalculationTask
{
    OsmAndAppInstance _app;
    OAAppSettings *_settings;
    OARoutingHelper *_routingHelper;
    OARouteRecalculationHelper *_recalcHelper;
}

- (instancetype)initWithName:(NSString *)name params:(OARouteCalculationParams *)params paramsChanged:(BOOL)paramsChanged helper:(OARouteRecalculationHelper *)helper
{
    self = [super init];
    if (self)
    {
        self.qualityOfService = NSQualityOfServiceUtility;

        self.name = name;
        _app = [OsmAndApp instance];
        _settings = [OAAppSettings sharedManager];
        _routingHelper = helper.routingHelper;
        _recalcHelper = helper;
        _params = params;
        _paramsChanged = paramsChanged;
        if (!params.calculationProgress)
            params.calculationProgress = [[OASRouteCalculationProgress alloc] init];
    }
    return self;
}

- (void) stopCalculation
{
    _params.calculationProgress.isCancelled = YES;
    [OANativeRoutingMemoryGuard clearMemoryLimitExceededForProgress:_params.calculationProgress];
}

- (void) cancel
{
    [super cancel];

    [self stopCalculation];
}

- (void) main
{
    _routeCalcError = nil;
    _routeCalcErrorShort = nil;
    OARouteCalculationResult *res = [_routingHelper.provider calculateRouteImpl:_params];
    BOOL memoryLimitExceeded = [OANativeRoutingMemoryGuard memoryLimitExceededForProgress:_params.calculationProgress];
    // the guard can set memoryLimitExceeded after a cancel cleared it, so a cancelled operation is checked too
    if (_params.calculationProgress.isCancelled && (self.isCancelled || !memoryLimitExceeded))
        return; // stopped by stopCalculation or the caller; a stop by OANativeRoutingMemoryGuard is an error to show
    // a nested part stopped by the guard can leave a calculated route without that part
    if (memoryLimitExceeded && [res isCalculated])
        res = [[OARouteCalculationResult alloc] initWithErrorMessage:OALocalizedString(@"route_calculation_out_of_memory")];

    BOOL onlineSourceWithoutInternet = ![res isCalculated] && [OARouteService isOnline:(EOARouteService)_params.mode.getRouterService] && !AFNetworkReachabilityManager.sharedManager.isReachable;
    if (onlineSourceWithoutInternet && _settings.gpxRouteCalcOsmandParts.get)
        if (_params.previousToRecalculate && [_params.previousToRecalculate isCalculated])
            res = [_routingHelper.provider recalculatePartOfflineRoute:res params:_params];

    OARouteCalculationResult *prev = _routingHelper.getRoute;
    @synchronized (_routingHelper)
    {
        if ([res isCalculated])
        {
            if (_params.resultListener)
                [_params.resultListener onRouteCalculated:res segment:_params.walkingRouteSegment start:_params.start end:_params.end];
            else
                [_routingHelper setRoute:res];
        }
        else
        {
            if (!_params.resultListener) // only the navigation route is recalculated on location updates
                _recalcHelper.memoryLimitExceeded = memoryLimitExceeded;
            _evalWaitInterval = MAX(3, _evalWaitInterval * 3 / 2); // for Issue #3899
            _evalWaitInterval = MIN(_evalWaitInterval, 120);
        }
    }
    if ([res isCalculated])
    {
        if (!_params.resultListener && !_routingHelper.isPublicTransportMode && !_params.inSnapToRoadMode)
            [_recalcHelper setNewRoute:prev res:res start:_params.start];
    }
    else if (onlineSourceWithoutInternet)
    {
        _routeCalcError = [NSString stringWithFormat:@"%@:\n%@", OALocalizedString(@"error_calculating_route"), OALocalizedString(@"internet_connection_required_for_online_route")];
        _routeCalcErrorShort = OALocalizedString(@"error_calculating_route");
        [self showMessage:_routeCalcError];
        if (!_params.inSnapToRoadMode && !_params.inPublicTransportMode)
        {
            [self configureNewRouteHasMissingOrOutdatedMaps:res];
        }
    }
    else
    {
        if (!_params.inSnapToRoadMode && !_params.inPublicTransportMode)
        {
            [self configureNewRouteHasMissingOrOutdatedMaps:res];
        }
       
        if (res.errorMessage)
        {
            _routeCalcError = [NSString stringWithFormat:@"%@:\n%@", OALocalizedString(@"error_calculating_route"), res.errorMessage];
            _routeCalcErrorShort = OALocalizedString(@"error_calculating_route");
            [self showMessage:_routeCalcError];
            if (memoryLimitExceeded)
            {
                NSString *message = res.errorMessage;
                dispatch_async(dispatch_get_main_queue(), ^{
                    [OAUtilities showToast:OALocalizedString(@"error_calculating_route") details:message duration:4 inView:OARootViewController.instance.view];
                });
            }
        }
        else
        {
            _routeCalcError = OALocalizedString(@"empty_route_calculated");
            _routeCalcErrorShort = OALocalizedString(@"empty_route_calculated");
            [self showMessage:_routeCalcError];
        }
        _settings.ignoreMissingMaps = NO;
    }
}

- (void)configureNewRouteHasMissingOrOutdatedMaps:(OARouteCalculationResult *)result
{
    if ((result.missingMaps.count == 0 && result.mapsToUpdate.count == 0)
        && _params.missingMapsResult != nil)
    {
        MissingMapsCalculator *missingMapsCalculator = [MissingMapsCalculator new];
        [missingMapsCalculator attachResult:_params.missingMapsResult toRouteCalculationResult:result];
    }
    if (result.missingMaps.count > 0 || result.mapsToUpdate.count > 0)
    {
        [_routingHelper setRoute:result];
        [_routingHelper newRouteHasMissingOrOutdatedMaps:result.missingMaps mapsToUpdate:result.mapsToUpdate potentiallyUsedMaps:result.potentiallyUsedMaps];
    }
}

- (void) showMessage:(NSString *)msg
{
    dispatch_async(dispatch_get_main_queue(), ^{
        // TODO toast
        // show message
    });
}

@end
