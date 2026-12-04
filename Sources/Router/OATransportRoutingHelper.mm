//
//  OATransportRoutingHelper.m
//  OsmAnd Maps
//
//  Created by Paul on 17.03.2020.
//  Copyright © 2020 OsmAnd. All rights reserved.
//

#import "OATransportRoutingHelper.h"
#import "OsmAndApp.h"
#import "OAApplicationMode.h"
#import "OARouteCalculationResult.h"
#import "OAAppSettings.h"
#import "OATransportRouteCalculationParams.h"
#import "OARouteCalculationParams.h"
#import "OsmAndSharedWrapper.h"
#import "Localization.h"
#import "OAWaypointHelper.h"
#import "QuadRect.h"
#import "OARouteProvider.h"
#import "OARootViewController.h"
#import "OAMapPanelViewController.h"
#import "OAMapViewController.h"
#import "OAMapLayers.h"
#import "OARouteLayer.h"

#include <OsmAndCore/Utilities.h>
#include <transportRoutingObjects.h>
#include <routingConfiguration.h>
#include <transportRoutingConfiguration.h>
#include <transportRoutePlanner.h>
#include <transportRoutingContext.h>

#define MAX_WALKING_CNT 5

@interface OAWalkingRouteSegment : NSObject

@property (nonatomic) std::shared_ptr<TransportRouteResultSegment> s1;
@property (nonatomic) std::shared_ptr<TransportRouteResultSegment> s2;

@property (nonatomic) CLLocation *start;
@property (nonatomic) BOOL startTransportStop;
@property (nonatomic) CLLocation *end;
@property (nonatomic) BOOL endTransportStop;

- (instancetype) initWithTransportRouteResultSegment:(std::shared_ptr<TransportRouteResultSegment>) s1 s2:(std::shared_ptr<TransportRouteResultSegment>) s2;
- (instancetype) initWithStartLocation:(CLLocation *) start segment:(std::shared_ptr<TransportRouteResultSegment>) s;
- (instancetype) initWithRouteResultSegment:(std::shared_ptr<TransportRouteResultSegment>)s end:(CLLocation *)end;

@end

@implementation OAWalkingRouteSegment

- (instancetype) initWithTransportRouteResultSegment:(std::shared_ptr<TransportRouteResultSegment>) s1 s2:(std::shared_ptr<TransportRouteResultSegment>) s2
{
    self = [super init];
    if (self) {
        _s1 = s1;
        _s2 = s2;

        _start = [[CLLocation alloc] initWithLatitude:s1->getEnd().lat longitude:s1->getEnd().lon];
        _end = [[CLLocation alloc] initWithLatitude:s2->getStart().lat longitude:s2->getStart().lon];
        
        _startTransportStop = YES;
        _endTransportStop = YES;
    }
    return self;
}

- (instancetype) initWithStartLocation:(CLLocation *) start segment:(std::shared_ptr<TransportRouteResultSegment>) s
{
    self = [super init];
    if (self) {
        _start = start;
        _s2 = s;
        _end = [[CLLocation alloc] initWithLatitude:_s2->getStart().lat longitude:_s2->getStart().lon];
        _endTransportStop = YES;
    }
    return self;
}

- (instancetype) initWithRouteResultSegment:(std::shared_ptr<TransportRouteResultSegment>)s end:(CLLocation *)end
{
    self = [super init];
    if (self) {
        _s1 = s;
        _end = end;
        _start = [[CLLocation alloc] initWithLatitude:_s1->getEnd().lat longitude:_s1->getEnd().lon];
        _startTransportStop = true;
    }
    return self;
}

@end

static NSArray<OAWalkingRouteSegment *> *collectWalkingSegments(const SHARED_PTR<TransportRouteResult>& route, CLLocation *start, CLLocation *end)
{
    NSMutableArray<OAWalkingRouteSegment *> *segments = [NSMutableArray array];
    SHARED_PTR<TransportRouteResultSegment> prevSegment = nullptr;
    for (const SHARED_PTR<TransportRouteResultSegment>& segment : route->segments)
    {
        CLLocation *segmentStart = prevSegment != nullptr ? [[CLLocation alloc] initWithLatitude:prevSegment->getEnd().lat longitude:prevSegment->getEnd().lon] : start;
        CLLocation *segmentEnd = [[CLLocation alloc] initWithLatitude:segment->getStart().lat longitude:segment->getStart().lon];
        if (segmentStart != nil && segmentEnd != nil)
        {
            if (prevSegment == nullptr || OsmAnd::Utilities::distance(OsmAnd::LatLon(segmentStart.coordinate.latitude, segmentStart.coordinate.longitude), OsmAnd::LatLon(segmentEnd.coordinate.latitude, segmentEnd.coordinate.longitude)) > 50)
            {
                if (prevSegment == nullptr)
                    [segments addObject:[[OAWalkingRouteSegment alloc] initWithStartLocation:segmentStart segment:segment]];
                else
                    [segments addObject:[[OAWalkingRouteSegment alloc] initWithTransportRouteResultSegment:prevSegment s2:segment]];
            }
        }
        prevSegment = segment;
    }
    if (prevSegment != nullptr)
        [segments addObject:[[OAWalkingRouteSegment alloc] initWithRouteResultSegment:prevSegment end:end]];
    return segments;
}

static OARouteCalculationParams *createWalkingRouteParams(OAWalkingRouteSegment *ws)
{
    OAApplicationMode *walkingMode = OAApplicationMode.PEDESTRIAN;
    OARouteCalculationParams *params = [[OARouteCalculationParams alloc] init];
    params.inPublicTransportMode = YES;
    params.start = [[CLLocation alloc] initWithLatitude:ws.start.coordinate.latitude longitude:ws.start.coordinate.longitude];
    params.end = [[CLLocation alloc] initWithLatitude:ws.end.coordinate.latitude longitude:ws.end.coordinate.longitude];
    params.startTransportStop = ws.startTransportStop;
    params.targetTransportStop = ws.endTransportStop;
    [OARoutingHelper applyApplicationSettings:params appMode:walkingMode];
    params.mode = walkingMode;
    params.calculationProgress = [[OASRouteCalculationProgress alloc] init];
    params.walkingRouteSegment = ws;
    return params;
}

// Takes the result of a walking segment calculated on route selection and keeps it out of the main route progress
@interface OAMissingWalkingSegmentListener : NSObject <OARouteCalculationProgressCallback, OARouteCalculationResultListener>

- (instancetype) initWithBlock:(void (^)(OARouteCalculationResult *route))onCalculated;

@end

@implementation OAMissingWalkingSegmentListener
{
    void (^_onCalculated)(OARouteCalculationResult *route);
}

- (instancetype) initWithBlock:(void (^)(OARouteCalculationResult *route))onCalculated
{
    self = [super init];
    if (self)
        _onCalculated = onCalculated;
    return self;
}

- (void) startProgress
{
}

- (void) updateProgress:(int)progress
{
}

- (void) requestPrivateAccessRouting
{
}

- (void) finish
{
}

- (void) onRouteCalculated:(OARouteCalculationResult *)route segment:(OAWalkingRouteSegment *)segment start:(CLLocation *)start end:(CLLocation *)end
{
    if (_onCalculated)
        _onCalculated(route);
}

@end

@implementation OATransportRouteResultSegment
- (instancetype) initWithSegment:(std::shared_ptr<TransportRouteResultSegment>)seg
{
    self = [super init];
    if (self) {
        _segment = seg;
    }
    return self;
}

- (BOOL)isEqual:(id)other
{
    if (other == self) {
        return YES;
    } else {
        OATransportRouteResultSegment *seg = other;
        return _segment == seg->_segment;
    }
}

- (NSUInteger)hash
{
    unsigned long long hash = 0;
    if (_segment == nullptr)
        return hash;
    
    if (_segment->getStart().x31 != -1 && _segment->getStart().y31 != -1)
        hash += (_segment->getStart().id);
    if (_segment->getEnd().x31 != -1 && _segment->getEnd().y31 != -1)
        hash += (_segment->getEnd().id);
    return hash^(hash >> 32);
}

@end

@interface OATransportRoutingHelper()

@property (nonatomic) std::vector<std::shared_ptr<TransportRouteResult>> routes;

@property (nonatomic) NSString *lastRouteCalcError;
@property (nonatomic) NSString *lastRouteCalcErrorShort;
@property (nonatomic) NSTimeInterval lastTimeEvaluatedRoute;

@property (nonatomic) NSMutableArray<id<OARouteInformationListener>> *listeners;

- (void) setNewRoute:(std::vector<SHARED_PTR<TransportRouteResult>>)res;
- (void) showMessage:(NSString *)msg;

@end

@interface OATransportRouteRecalculationTask : NSOperation <OARouteCalculationProgressCallback, OARouteCalculationResultListener>

@property (nonatomic) OATransportRouteCalculationParams *params;

@property (nonatomic) NSString *routeCalcError;
@property (nonatomic) NSString *routeCalcErrorShort;

@property (nonatomic) BOOL walkingSegmentsCalculated;

- (void) stopCalculation;

@end

@implementation OATransportRouteRecalculationTask
{
    OATransportRoutingHelper *_helper;
    OAAppSettings *_settings;
    OsmAndAppInstance _app;
    
    dispatch_queue_t _queue;
    NSMutableArray<OAWalkingRouteSegment *> *_walkingSegmentsToCalculate;
    NSMutableArray<OAWalkingRouteSegment *> *_walkingSegmentsFromCacheOnly;
    NSMapTable<NSArray<OATransportRouteResultSegment *> *, OARouteCalculationResult *> *_walkingRouteSegments;
    NSMutableDictionary<NSArray<CLLocation *> *, OARouteCalculationResult *> *_walkingRouteSegmentsCache;
    
    double _currentDistanceFromBegin;
}

- (instancetype)initWithName:(NSString *)name params:(OATransportRouteCalculationParams *)params helper:(OATransportRoutingHelper *)helper
{
    self = [super init];
    if (self)
    {
        self.qualityOfService = NSQualityOfServiceUtility;
        
        self.name = name;
        _app = [OsmAndApp instance];
        _helper = helper;
        _settings = [OAAppSettings sharedManager];
        _params = params;
        _queue = dispatch_queue_create("array_queue", DISPATCH_QUEUE_CONCURRENT);
        _walkingSegmentsToCalculate = [NSMutableArray new];
        _walkingSegmentsFromCacheOnly = [NSMutableArray new];
        _walkingRouteSegments = [NSMapTable strongToStrongObjectsMapTable];
        _walkingRouteSegmentsCache = [NSMutableDictionary dictionary];

        if (!params.calculationProgress)
        {
            params.calculationProgress = std::make_shared<RouteCalculationProgress>();
        }
    }
    return self;
}

- (void) stopCalculation
{
    _params.calculationProgress->cancelled = true;
}

- (void) cancel
{
    [super cancel];

    [self stopCalculation];
}

- (void) initNativeRouteFiles:(OATransportRouteCalculationParams *)params routeProvider:(OARouteProvider *)routeProvider
{
    int leftX = get31TileNumberX(params.start.coordinate.longitude);
    int rightX = leftX;
    int bottomY = get31TileNumberY(params.start.coordinate.latitude);
    int topY = bottomY;

    CLLocation *l = params.end;
    leftX = MIN(get31TileNumberX(l.coordinate.longitude), leftX);
    rightX = MAX(get31TileNumberX(l.coordinate.longitude), rightX);
    bottomY = MAX(get31TileNumberY(l.coordinate.latitude), bottomY);
    topY = MIN(get31TileNumberY(l.coordinate.latitude), topY);

    [routeProvider checkInitialized:15 leftX:leftX rightX:rightX bottomY:bottomY topY:topY];
}

- (vector<SHARED_PTR<TransportRouteResult>>) calculateRouteImpl:(OATransportRouteCalculationParams *)params
{
    MAP_STR_STR paramsRes;
    auto router = [_app getRouter:params.mode];
    string derivedProfile(params.mode.getDerivedProfile.UTF8String);
    auto paramsMap = router->getParameters(derivedProfile);
    for (auto it = paramsMap.begin(); it != paramsMap.end(); ++it)
    {
        std::string key = it->first;
        RoutingParameter pr = it->second;
        std::string vl;
        NSString *attrName = @(key.c_str());
        if (pr.type == RoutingParameterType::BOOLEAN)
        {
            OACommonBoolean *pref = [_settings getCustomRoutingBooleanProperty:attrName defaultValue:pr.defaultBoolean];
            BOOL b = [pref get:params.mode];
            vl = b ? "true" : "";
        }
        else // NUMERIC
        {
            NSString *defaultNumericAsString = @(pr.getDefaultString().c_str());
            OACommonString *pref = [_settings getCustomRoutingProperty:attrName defaultValue:defaultNumericAsString];
            NSString *s = [pref get:params.mode];
            if ([s doubleValue] != 0 || pr.defaultNumeric != 0)
            {
                vl = [s UTF8String];
            }
        }
        
        if (vl.length() > 0)
            paramsRes.insert(std::pair<string, string>(key, vl));
    }
    if (!derivedProfile.empty())
        paramsRes["profile_" + derivedProfile] = "true";
    params.params = paramsRes;
    
    OARouteProvider *routeProvider = OARoutingHelper.sharedInstance.getRouteProvider;
    vector<SHARED_PTR<TransportRouteResult>> __block res;
    [routeProvider runSyncWithNativeRouting:^{
        auto cfg = make_shared<TransportRoutingConfiguration>(router, params.params);
        const auto planner = unique_ptr<TransportRoutePlanner>(new TransportRoutePlanner());
        [self initNativeRouteFiles:params routeProvider:routeProvider];
        auto ctx = unique_ptr<TransportRoutingContext>(new TransportRoutingContext(cfg));
        ctx->startX = get31TileNumberX(params.start.coordinate.longitude);
        ctx->startY = get31TileNumberY(params.start.coordinate.latitude);
        ctx->targetX = get31TileNumberX(params.end.coordinate.longitude);
        ctx->targetY = get31TileNumberY(params.end.coordinate.latitude);
        ctx->calculationProgress = params.calculationProgress;
        planner->buildTransportRoute(ctx, res);
    }];

    return res;
}

- (OARouteCalculationParams *) getOrProcessWalkingRouteParams
{
    __block OARouteCalculationResult *cachedRoute;
    __block OAWalkingRouteSegment *walkingRouteSegment = nil;
    
    __block BOOL success = YES;
    dispatch_sync(_queue, ^{
        do {
            walkingRouteSegment = _walkingSegmentsToCalculate.firstObject;
            if (_walkingSegmentsToCalculate.count > 0)
                [_walkingSegmentsToCalculate removeObjectAtIndex:0];
            
            if (!walkingRouteSegment)
            {
                for (OAWalkingRouteSegment *ws in _walkingSegmentsFromCacheOnly)
                {
                    [self retrieveFromCache:ws];
                }
                [_walkingSegmentsFromCacheOnly removeAllObjects];
                _walkingSegmentsCalculated = YES;
                success = NO;
                break;
            }
            cachedRoute = [self retrieveFromCache:walkingRouteSegment];
        }
        while (cachedRoute);
    });
    if (!success)
        return nil;
    
    _currentDistanceFromBegin = _params.calculationProgress->distanceFromBegin + (walkingRouteSegment.s1 != nullptr ? walkingRouteSegment.s1->getTravelDist() : 0);
    OARouteCalculationParams *params = createWalkingRouteParams(walkingRouteSegment);
    params.calculationProgressCallback = self;
    params.resultListener = self;
    return params;
}

- (OARouteCalculationResult *) retrieveFromCache:(OAWalkingRouteSegment *)ws
{
    CLLocation *start = [[CLLocation alloc] initWithLatitude:ws.start.coordinate.latitude longitude:ws.start.coordinate.longitude];
    CLLocation *end = [[CLLocation alloc] initWithLatitude:ws.end.coordinate.latitude longitude:ws.end.coordinate.longitude];
    OARouteCalculationResult *cachedRoute = [self getRouteFromCache:start end:end];
    if (cachedRoute)
    {
        [_walkingRouteSegments setObject:cachedRoute forKey:@[[[OATransportRouteResultSegment alloc] initWithSegment:ws.s1], [[OATransportRouteResultSegment alloc] initWithSegment:ws.s2]]];
    }
    return cachedRoute;
}

- (OARouteCalculationResult *) getRouteFromCache:(CLLocation *)start end:(CLLocation *)end
{
    for (NSArray<CLLocation *> *key in _walkingRouteSegmentsCache.allKeys)
    {
        if (key.count > 1)
        {
            CLLocation *startLocation = key[0];
            CLLocation *endLocation = key[1];
            if ([OAUtilities isCoordEqual:startLocation.coordinate.latitude srcLon:startLocation.coordinate.longitude destLat:start.coordinate.latitude destLon:start.coordinate.longitude] &&
                [OAUtilities isCoordEqual:endLocation.coordinate.latitude srcLon:endLocation.coordinate.longitude destLat:end.coordinate.latitude destLon:end.coordinate.longitude])
            {
                return _walkingRouteSegmentsCache[key];
            }
        }
    }
    return nil;
}

- (void) calculateWalkingRoutes:(vector<SHARED_PTR<TransportRouteResult>>) routes
{
    _walkingSegmentsCalculated = NO;
    dispatch_sync(_queue, ^{
        [_walkingSegmentsToCalculate removeAllObjects];
    });
    
    [_walkingRouteSegments removeAllObjects];
    [_walkingRouteSegmentsCache removeAllObjects];
    if (routes.size() > 0)
    {
        for (int i = 0; i < routes.size(); i++)
        {
            BOOL cacheOnly = i >= MAX_WALKING_CNT;
            NSArray<OAWalkingRouteSegment *> *segments = collectWalkingSegments(routes[i], _params.start, _params.end);
            dispatch_sync(_queue, ^{
                if (cacheOnly)
                    [_walkingSegmentsFromCacheOnly addObjectsFromArray:segments];
                else
                    [_walkingSegmentsToCalculate addObjectsFromArray:segments];
            });
        }
        OARouteCalculationParams *walkingRouteParams = [self getOrProcessWalkingRouteParams];
        if (walkingRouteParams != nil)
        {
            [OARoutingHelper.sharedInstance startRouteCalculationThread:walkingRouteParams paramsChanged:YES updateProgress:YES];
            // wait until all segments calculated
            while (!_walkingSegmentsCalculated) {
                [NSThread sleepForTimeInterval:0.05];
                
                if (_params.calculationProgress->isCancelled())
                {
                    dispatch_sync(_queue, ^{
                        [_walkingSegmentsToCalculate removeAllObjects];
                    });
                    _walkingSegmentsCalculated = YES;
                }
            }
        }
    }
}

- (void) main
{
    NSString *error = nil;
    
    auto res = [self calculateRouteImpl:_params];
    if (res.size() != 0 && !_params.calculationProgress->isCancelled())
        [self calculateWalkingRoutes:res];

    if (_params.calculationProgress->isCancelled())
        return;

    @synchronized (_helper)
    {
        _helper.routes = res;
        
        _helper.walkingRouteSegments = _walkingRouteSegments;
        if (res.size() > 0)
        {
            if (_params.resultListener)
                [_params.resultListener onRouteCalculated:res];
        }
    }

    if (error)
    {
        _routeCalcError = [NSString stringWithFormat:@"%@:\n%@", OALocalizedString(@"error_calculating_route"), error];
        _routeCalcErrorShort = OALocalizedString(@"error_calculating_route");
    }
    else
    {
        _routeCalcError = OALocalizedString(@"empty_route_calculated");
    }
    [_helper setNewRoute:res];
}

#pragma mark - OARouteCalculationProgressCallback

- (void)startProgress
{
}

- (void)requestPrivateAccessRouting
{
}

- (void)updateProgress:(int)progress
{
    double p = max(_params.calculationProgress->distanceFromBegin,
            _params.calculationProgress->distanceFromEnd);

    _params.calculationProgress->distanceFromBegin =
            max(_params.calculationProgress->distanceFromBegin, (float)(_currentDistanceFromBegin + p));
}

- (void)finish
{
    if (_walkingSegmentsToCalculate.count == 0)
    {
        for (OAWalkingRouteSegment *ws in _walkingSegmentsFromCacheOnly)
        {
            [self retrieveFromCache:ws];
        }
        [_walkingSegmentsFromCacheOnly removeAllObjects];
        _walkingSegmentsCalculated = YES;
    }
    else
    {
        [self updateProgress:0];
        OARouteCalculationParams *walkingRouteParams = [self getOrProcessWalkingRouteParams];
        if (walkingRouteParams)
        {
            [OARoutingHelper.sharedInstance startRouteCalculationThread:walkingRouteParams paramsChanged:YES updateProgress:YES];
        }
    }
}

#pragma mark - OARouteCalculationResultListener

- (void)onRouteCalculated:(OARouteCalculationResult *)route segment:(OAWalkingRouteSegment *)segment start:(CLLocation *)start end:(CLLocation *)end
{
    if (segment)
    {
        _walkingRouteSegmentsCache[@[start, end]] = route;
        [_walkingRouteSegments setObject:route forKey:@[[[OATransportRouteResultSegment alloc] initWithSegment:segment.s1], [[OATransportRouteResultSegment alloc] initWithSegment:segment.s2]]];
    }
}

@end

@implementation OATransportRoutingHelper
{
    OsmAndAppInstance _app;
    OAAppSettings *_settings;
    
    NSOperationQueue *_executor;
    NSMutableArray<OATransportRouteRecalculationTask *> *_tasks;
    OATransportRouteRecalculationTask *_lastTask;

    NSMutableArray<id<OATransportRouteCalculationProgressCallback>> *_calculationProgressCallbacks;

    // walking segments calculated on route selection, see calculateMissingWalkingSegments
    NSMutableSet<NSArray<OATransportRouteResultSegment *> *> *_requestedWalkingSegments;
    NSMutableArray<OASRouteCalculationProgress *> *_walkingSegmentsProgress;
}

- (instancetype)init
{
    self = [super init];
    if (self)
    {
        _app = [OsmAndApp instance];
        _settings = [OAAppSettings sharedManager];

        _executor = [[NSOperationQueue alloc] init];
        _executor.maxConcurrentOperationCount = 1;
        _tasks = [NSMutableArray array];

        _listeners = [NSMutableArray array];
        _applicationMode = OAApplicationMode.PUBLIC_TRANSPORT;
        _calculationProgressCallbacks = [NSMutableArray new];
        _requestedWalkingSegments = [NSMutableSet set];
        _walkingSegmentsProgress = [NSMutableArray array];

        _currentRoute = -1;
    }
    return self;
}

+ (OATransportRoutingHelper *) sharedInstance
{
    static OATransportRoutingHelper *_sharedInstance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        _sharedInstance = [[OATransportRoutingHelper alloc] init];
    });
    return _sharedInstance;
}

- (SHARED_PTR<TransportRouteResult>) getActiveRoute
{
    return _routes.size() > _currentRoute && _currentRoute >= 0 ? _routes[_currentRoute] : nullptr;
}

- (SHARED_PTR<TransportRouteResult>) getCurrentRouteResult
{
    if (_currentRoute != -1 && _currentRoute < _routes.size())
    {
        return _routes[_currentRoute];
    }
    return nil;
}

- (std::vector<SHARED_PTR<TransportRouteResult>>) getRoutes
{
    return _routes;
}

- (OARouteCalculationResult *) getWalkingRouteSegment:(OATransportRouteResultSegment *)s1 s2:(OATransportRouteResultSegment *)s2
{
    if (_walkingRouteSegments)
    {
        return [_walkingRouteSegments objectForKey:@[s1, s2]];
    }
    return nil;
}

- (NSInteger) getWalkingTime:(vector<SHARED_PTR<TransportRouteResultSegment>>&) segments
{
    NSInteger res = 0;
    if (_walkingRouteSegments)
    {
        SHARED_PTR<TransportRouteResultSegment> prevSegment = nullptr;
        for (const auto& segment : segments)
        {
            OARouteCalculationResult *walkingRouteSegment = [self getWalkingRouteSegment:[[OATransportRouteResultSegment alloc] initWithSegment:prevSegment] s2:[[OATransportRouteResultSegment alloc] initWithSegment:segment]];
            if (walkingRouteSegment)
            {
                res += walkingRouteSegment.routingTime;
            }
            prevSegment = segment;
        }
        if (segments.size() > 0)
        {
            OARouteCalculationResult *walkingRouteSegment = [self getWalkingRouteSegment:[[OATransportRouteResultSegment alloc] initWithSegment:segments[segments.size() - 1]] s2:[[OATransportRouteResultSegment alloc] initWithSegment:nullptr]];
            if (walkingRouteSegment)
            {
                res += walkingRouteSegment.routingTime;
            }
        }
    }
    return res;
}

- (NSInteger) getWalkingDistance:(vector<SHARED_PTR<TransportRouteResultSegment>>&) segments
{
    NSInteger res = 0;
    if (_walkingRouteSegments)
    {
        SHARED_PTR<TransportRouteResultSegment> prevSegment = nullptr;
        for (const auto& segment : segments)
        {
            OARouteCalculationResult *walkingRouteSegment = [self getWalkingRouteSegment:[[OATransportRouteResultSegment alloc] initWithSegment:prevSegment] s2:[[OATransportRouteResultSegment alloc] initWithSegment:segment]];
            if (walkingRouteSegment)
            {
                res += walkingRouteSegment.getWholeDistance;
            }
            prevSegment = segment;
        }
        if (segments.size() > 0)
        {
            OARouteCalculationResult *walkingRouteSegment = [self getWalkingRouteSegment:[[OATransportRouteResultSegment alloc] initWithSegment:segments[segments.size() - 1]] s2:[[OATransportRouteResultSegment alloc] initWithSegment:nullptr]];
            if (walkingRouteSegment)
            {
                res += walkingRouteSegment.getWholeDistance;
            }
        }
    }
    return res;
}

- (void) setCurrentRoute:(NSInteger)currentRoute
{
    _currentRoute = currentRoute;
    [self calculateMissingWalkingSegments];
}

// Walking segments are calculated with the routes only for the first MAX_WALKING_CNT of them,
// the segments of the other routes are calculated when such a route is selected.
- (void) calculateMissingWalkingSegments
{
    NSMutableArray<OARouteCalculationParams *> *toCalculate = [NSMutableArray array];
    @synchronized (self)
    {
        auto route = [self getCurrentRouteResult];
        NSMapTable<NSArray<OATransportRouteResultSegment *> *, OARouteCalculationResult *> *calculated = _walkingRouteSegments;
        if (!route || !calculated || !_startLocation || !_endLocation)
            return;

        __weak OATransportRoutingHelper *weakSelf = self;
        for (OAWalkingRouteSegment *ws in collectWalkingSegments(route, _startLocation, _endLocation))
        {
            NSArray<OATransportRouteResultSegment *> *key = @[[[OATransportRouteResultSegment alloc] initWithSegment:ws.s1], [[OATransportRouteResultSegment alloc] initWithSegment:ws.s2]];
            if ([calculated objectForKey:key] || [_requestedWalkingSegments containsObject:key])
                continue;

            [_requestedWalkingSegments addObject:key];
            OARouteCalculationParams *params = createWalkingRouteParams(ws);
            OAMissingWalkingSegmentListener *listener = [[OAMissingWalkingSegmentListener alloc] initWithBlock:^(OARouteCalculationResult *res) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    [weakSelf addWalkingRouteSegment:res key:key];
                });
            }];
            params.calculationProgressCallback = listener;
            params.resultListener = listener;
            [_walkingSegmentsProgress addObject:params.calculationProgress];
            [toCalculate addObject:params];
        }
    }
    // outside of the lock: the routing helpers call this helper while holding their own locks
    for (OARouteCalculationParams *params in toCalculate)
        [OARoutingHelper.sharedInstance startRouteCalculationThread:params paramsChanged:YES updateProgress:YES];
}

- (void) addWalkingRouteSegment:(OARouteCalculationResult *)route key:(NSArray<OATransportRouteResultSegment *> *)key
{
    @synchronized (self)
    {
        // the key is forgotten when the routes are recalculated
        if (!_walkingRouteSegments || ![_requestedWalkingSegments containsObject:key])
            return;

        NSMapTable<NSArray<OATransportRouteResultSegment *> *, OARouteCalculationResult *> *segments = [_walkingRouteSegments copy];
        [segments setObject:route forKey:key];
        _walkingRouteSegments = segments;
    }
    [OARootViewController.instance.mapPanel.mapViewController.mapLayers.routeMapLayer refreshRoute];
}

- (NSString *) getLastRouteCalcError
{
    return _lastRouteCalcError;
}

- (void) addListener:(id<OARouteInformationListener>)l
{
    @synchronized (_listeners)
    {
        if (![_listeners containsObject:l])
            [_listeners addObject:l];
    }
}

- (BOOL) removeListener:(id<OARouteInformationListener>)lt
{
    @synchronized (_listeners)
    {
        BOOL result = NO;
        NSMutableArray<id<OARouteInformationListener>> *inactiveListeners = [NSMutableArray array];
        for (id<OARouteInformationListener> l in _listeners)
        {
            if (!l || lt == l)
            {
                [inactiveListeners addObject:l];
                result = YES;
            }
        }
        [_listeners removeObjectsInArray:inactiveListeners];
        
        return result;
    }
}

- (void) recalculateRouteDueToSettingsChange
{
    [self clearCurrentRoute:_endLocation];
    [self recalculateRouteInBackground:_startLocation endLocation:_endLocation];
}

- (void) recalculateRouteInBackground:(CLLocation *)start endLocation:(CLLocation *)end
{
    if (!start || !end)
        return;
    
    OATransportRouteCalculationParams *params = [[OATransportRouteCalculationParams alloc] init];
    params.start = start;
    params.end = end;
    params.mode = _applicationMode;
    params.type = OSMAND;
    params.calculationProgress = std::make_shared<RouteCalculationProgress>();
    
    double rd = OsmAnd::Utilities::distance(OsmAnd::LatLon(start.coordinate.longitude, start.coordinate.latitude), OsmAnd::LatLon(end.coordinate.longitude, end.coordinate.latitude));
    params.calculationProgress->totalEstimatedDistance = rd * 1.5;
    
    [self startRouteCalculationThread:params];
}

- (void) startRouteCalculationThread:(OATransportRouteCalculationParams *) params
{
    @synchronized (self)
    {
        _settings.lastRoutingApplicationMode = OARoutingHelper.sharedInstance.getAppMode;

        OATransportRouteRecalculationTask *newTask = [[OATransportRouteRecalculationTask alloc] initWithName:@"Calculating public transport route" params:params helper:self];
        _lastTask = newTask;
        [self startProgress:params];
        [self updateProgress:params];

        __weak OATransportRouteRecalculationTask *newTaskRef = newTask;
        [newTask setCompletionBlock:^{
            OATransportRouteRecalculationTask *newTask = newTaskRef;
            if (newTask)
            {
                [_tasks removeObject:newTask];
                _lastRouteCalcError = newTask.routeCalcError;
                _lastRouteCalcErrorShort = newTask.routeCalcErrorShort;
                _lastTimeEvaluatedRoute = [[NSDate date] timeIntervalSince1970];
            }
        }];
        [_tasks addObject:newTask];
        [_executor addOperation:newTask];
    }
}

- (void) addCalculationProgressCallback:(id<OATransportRouteCalculationProgressCallback>)callback
{
    [_calculationProgressCallbacks addObject:callback];
}

- (void) startProgress:(OATransportRouteCalculationParams *) params
{
    for (id<OATransportRouteCalculationProgressCallback> pr in _calculationProgressCallbacks)
        [pr start];

    [self setCurrentRoute:-1];
}

- (void) updateProgress:(OATransportRouteCalculationParams *) params
{
    if (_calculationProgressCallbacks && _calculationProgressCallbacks.count > 0)
    {
        __weak OATransportRoutingHelper *helperRef = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{

            auto calculationProgress = params.calculationProgress;
            if ([self isRouteBeingCalculated])
            {
                float pr = calculationProgress->getLinearProgress();
                for (id<OATransportRouteCalculationProgressCallback> progressRoute in _calculationProgressCallbacks)
                    [progressRoute updateProgress:(int) pr];
                
                OATransportRoutingHelper *helper = helperRef;
                if (helper && _lastTask && _lastTask.params == params)
                    [helper updateProgress:params];
            }
            else
            {
                for (id<OATransportRouteCalculationProgressCallback> progressRoute in _calculationProgressCallbacks)
                    [progressRoute finish];
            }
        });
    }
}

- (BOOL) isRouteBeingCalculated
{
    @synchronized (self)
    {
        for (OATransportRouteRecalculationTask *task in _tasks)
            if (!task.finished)
                return YES;

        return NO;
    }
}

- (void) stopCalculation
{
    @synchronized (self) {
        for (OATransportRouteRecalculationTask *task in _tasks)
            [task cancel];
        for (OASRouteCalculationProgress *progress in _walkingSegmentsProgress)
            progress.isCancelled = YES;
        [_walkingSegmentsProgress removeAllObjects];
        [_requestedWalkingSegments removeAllObjects];
    }
}

- (OABBox) getBBox
{
    double left = DBL_MAX;
    double top = DBL_MAX;
    double right = DBL_MAX;
    double bottom = DBL_MAX;
    if (![self isRouteBeingCalculated] && _routes.size() > 0 && _currentRoute != -1)
    {
        const auto& segments = _routes[_currentRoute]->segments;
        
        for (const auto& seg : segments)
        {
            vector<std::shared_ptr<Way>> list;
            seg->getGeometry(list);
            for (const auto& way : list)
            {
                for (const auto& node : way->nodes)
                {
                    if (left == DBL_MAX)
                    {
                        left = node.lon;
                        right = node.lon;
                        top = node.lat;
                        bottom = node.lat;
                    }
                    else
                    {
                        left = MIN(left, node.lon);
                        right = MAX(right, node.lon);
                        top = MAX(top, node.lat);
                        bottom = MIN(bottom, node.lat);
                    }
                }
            }
        }
    }
    OABBox result;
    result.bottom = bottom;
    result.top = top;
    result.left = left;
    result.right = right;
    return result;
}

- (void) setNewRoute:(std::vector<SHARED_PTR<TransportRouteResult>>)res
{
    dispatch_async(dispatch_get_main_queue(), ^{
        if (res.size() > 0)
             [self setCurrentRoute:0];

        for (id<OARouteInformationListener> listener in _listeners)
        {
            [listener newRouteIsCalculated:YES];
        }
        NSLog(@"Public transport routes calculated: %ld", res.size());
    });
}

- (void) setFinalAndCurrentLocation:(CLLocation *) finalLocation currentLocation:(CLLocation *)currentLocation
{
    @synchronized (self)
    {
        [self clearCurrentRoute:finalLocation];
        // to update route
        [self setCurrentLocation:currentLocation];
    }
}

- (void) clearCurrentRoute:(CLLocation *) newFinalLocation
{
    @synchronized (self)
    {
        _currentRoute = -1;
        _routes.clear();
        _walkingRouteSegments = nil;
        [OAWaypointHelper.sharedInstance setNewRoute:[[OARouteCalculationResult alloc] initWithErrorMessage:@""]];
        
        // Do not reset route twice (e.g. if not in the pulic transport mode)
        if (OARoutingHelper.sharedInstance.isPublicTransportMode)
        {
            dispatch_async(dispatch_get_main_queue(), ^{
                for (id<OARouteInformationListener> listener in _listeners)
                {
                    [listener routeWasCancelled];
                }
            });
        }

        _endLocation = newFinalLocation;
        [self stopCalculation];
    }
}

- (void) setCurrentLocation:(CLLocation *) currentLocation
{
    if (!_endLocation || !currentLocation)
        return;
    
    _startLocation = currentLocation;
    [self recalculateRouteInBackground:currentLocation endLocation:_endLocation];
}

- (void) showMessage:(NSString *)msg
{
    NSLog(@"Public Transport error: %@", msg);
}



@end
