//
//  OATransportRoutingNullRouterTests.mm
//  OsmAnd MapsTests
//

#import <XCTest/XCTest.h>
#import <CoreLocation/CoreLocation.h>
#import "OATransportRoutingHelper.h"
#import "OATransportRouteCalculationParams.h"
#import "OAApplicationMode.h"
#import "OAAppSettings.h"
#import "OsmAndApp.h"

#include <routingConfiguration.h>
#include <routeCalculationProgress.h>

@interface NSOperation (OATransportRouteRecalculationTaskTesting)

- (instancetype)initWithName:(NSString *)name
                      params:(OATransportRouteCalculationParams *)params
                      helper:(OATransportRoutingHelper *)helper;
- (std::vector<SHARED_PTR<TransportRouteResult>>)calculateRouteImpl:(OATransportRouteCalculationParams *)params;
@property (nonatomic, readonly) NSString *routeCalcError;

@end

@interface _OATestTransportRouteListener : NSObject <OARouteInformationListener>

@property (nonatomic, copy) void (^onNewRouteCalculated)(BOOL newRoute);

@end

@implementation _OATestTransportRouteListener

- (void)newRouteIsCalculated:(BOOL)newRoute
{
    if (self.onNewRouteCalculated)
        self.onNewRouteCalculated(newRoute);
}

- (void)routeWasUpdated
{
}

- (void)routeWasCancelled
{
}

- (void)routeWasFinished
{
}

@end

@interface OATransportRoutingNullRouterTests : XCTestCase
@end

@implementation OATransportRoutingNullRouterTests
{
    BOOL _wasRoutingProfileSet;
    NSString *_savedRoutingProfile;
}

- (void)setUp
{
    [super setUp];

    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:180];
    while (![OsmAndApp instance].initialized && deadline.timeIntervalSinceNow > 0)
        [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
    XCTAssertTrue([OsmAndApp instance].initialized, @"OsmAndApp did not finish initializing");

    OACommonString *routingProfile = OAAppSettings.sharedManager.routingProfile;
    _wasRoutingProfileSet = [routingProfile isSetForMode:OAApplicationMode.PUBLIC_TRANSPORT];
    _savedRoutingProfile = [routingProfile get:OAApplicationMode.PUBLIC_TRANSPORT];
}

- (void)tearDown
{
    OACommonString *routingProfile = OAAppSettings.sharedManager.routingProfile;
    if (_wasRoutingProfileSet)
        [routingProfile set:_savedRoutingProfile mode:OAApplicationMode.PUBLIC_TRANSPORT];
    else
        [routingProfile resetModeToDefault:OAApplicationMode.PUBLIC_TRANSPORT];

    [super tearDown];
}

- (OATransportRouteCalculationParams *)makeParamsWithMode:(OAApplicationMode *)mode
{
    OATransportRouteCalculationParams *params = [[OATransportRouteCalculationParams alloc] init];
    params.start = [[CLLocation alloc] initWithLatitude:52.3702 longitude:4.8952];
    params.end = [[CLLocation alloc] initWithLatitude:52.3791 longitude:4.9003];
    params.mode = mode;
    params.type = OSMAND;
    params.calculationProgress = std::make_shared<RouteCalculationProgress>();
    return params;
}

- (NSOperation *)makeTaskWithParams:(OATransportRouteCalculationParams *)params helper:(OATransportRoutingHelper *)helper
{
    Class taskClass = NSClassFromString(@"OATransportRouteRecalculationTask");
    XCTAssertNotNil(taskClass);
    return [[taskClass alloc] initWithName:@"Test public transport route" params:params helper:helper];
}

- (void)testGetRouterHandlesNullBuilderNilModeAndUnknownProfile
{
    OsmAndAppInstance app = [OsmAndApp instance];
    auto defaultBuilder = app.defaultRoutingConfig;
    XCTAssertTrue(defaultBuilder != nullptr);

    std::shared_ptr<RoutingConfigurationBuilder> nullBuilder = nullptr;
    XCTAssertTrue([app getRouter:nullBuilder mode:OAApplicationMode.PUBLIC_TRANSPORT] == nullptr);
    XCTAssertTrue([app getRouter:defaultBuilder mode:nil] == nullptr);
    XCTAssertTrue([app getRouter:nil] == nullptr);

    [OAAppSettings.sharedManager.routingProfile set:@"STRAIGHT_LINE_MODE" mode:OAApplicationMode.PUBLIC_TRANSPORT];
    XCTAssertTrue([app getRouter:defaultBuilder mode:OAApplicationMode.PUBLIC_TRANSPORT] == nullptr);

    [OAAppSettings.sharedManager.routingProfile set:@"" mode:OAApplicationMode.PUBLIC_TRANSPORT];
    XCTAssertEqualObjects(OAApplicationMode.PUBLIC_TRANSPORT.getRoutingProfile, @"");
    XCTAssertTrue([app getRouter:defaultBuilder mode:OAApplicationMode.PUBLIC_TRANSPORT] == nullptr);

    [OAAppSettings.sharedManager.routingProfile set:@"public_transport" mode:OAApplicationMode.PUBLIC_TRANSPORT];
    XCTAssertTrue([app getRouter:defaultBuilder mode:OAApplicationMode.PUBLIC_TRANSPORT] != nullptr);
}

- (void)testCalculateRouteReturnsEmptyWhenRouterIsNull
{
    [OAAppSettings.sharedManager.routingProfile set:@"STRAIGHT_LINE_MODE" mode:OAApplicationMode.PUBLIC_TRANSPORT];
    XCTAssertTrue([[OsmAndApp instance] getRouter:OAApplicationMode.PUBLIC_TRANSPORT] == nullptr);

    OATransportRoutingHelper *helper = [[OATransportRoutingHelper alloc] init];
    OATransportRouteCalculationParams *params = [self makeParamsWithMode:OAApplicationMode.PUBLIC_TRANSPORT];
    NSOperation *task = [self makeTaskWithParams:params helper:helper];

    auto res = [task calculateRouteImpl:params];
    XCTAssertTrue(res.empty());
}

- (void)testCalculateRouteHandlesNilParamsAndMissingFields
{
    OATransportRoutingHelper *helper = [[OATransportRoutingHelper alloc] init];
    OATransportRouteCalculationParams *validParams = [self makeParamsWithMode:OAApplicationMode.PUBLIC_TRANSPORT];
    NSOperation *task = [self makeTaskWithParams:validParams helper:helper];

    XCTAssertTrue([task calculateRouteImpl:nil].empty());

    OATransportRouteCalculationParams *nilModeParams = [self makeParamsWithMode:nil];
    XCTAssertTrue([task calculateRouteImpl:nilModeParams].empty());

    OATransportRouteCalculationParams *nilEndpointsParams = [self makeParamsWithMode:OAApplicationMode.PUBLIC_TRANSPORT];
    nilEndpointsParams.start = nil;
    XCTAssertTrue([task calculateRouteImpl:nilEndpointsParams].empty());
}

- (void)testTaskMainCompletesAndNotifiesListenerWhenRouterIsNull
{
    [OAAppSettings.sharedManager.routingProfile set:@"STRAIGHT_LINE_MODE" mode:OAApplicationMode.PUBLIC_TRANSPORT];
    XCTAssertTrue([[OsmAndApp instance] getRouter:OAApplicationMode.PUBLIC_TRANSPORT] == nullptr);

    OATransportRoutingHelper *helper = [[OATransportRoutingHelper alloc] init];
    XCTestExpectation *listenerExpectation = [self expectationWithDescription:@"Listener notified for empty route"];

    _OATestTransportRouteListener *listener = [[_OATestTransportRouteListener alloc] init];
    listener.onNewRouteCalculated = ^(BOOL newRoute) {
        XCTAssertTrue(newRoute);
        [listenerExpectation fulfill];
    };
    [helper addListener:listener];

    OATransportRouteCalculationParams *params = [self makeParamsWithMode:OAApplicationMode.PUBLIC_TRANSPORT];
    NSOperation *task = [self makeTaskWithParams:params helper:helper];

    [task main];

    [self waitForExpectationsWithTimeout:5.0 handler:nil];
    [helper removeListener:listener];

    XCTAssertTrue([helper getRoutes].empty());
    XCTAssertEqual(helper.currentRoute, -1);
    XCTAssertTrue(task.routeCalcError.length > 0);
}

@end
