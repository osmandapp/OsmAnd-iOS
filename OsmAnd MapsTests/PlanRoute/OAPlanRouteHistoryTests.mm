#import <XCTest/XCTest.h>
#import <CoreLocation/CoreLocation.h>
#import <OsmAndShared/OsmAndShared.h>
#import "OAApplicationMode.h"
#import "OAMeasurementEditingContext.h"
#import "OAMeasurementCommandManager.h"
#import "OAMeasurementToolLayer.h"
#import "OAPlanRouteEditingBridge.h"
#import "OAClearPointsCommand.h"
#import "OAAddPointCommand.h"
#import "OARoadSegmentData.h"
#import "OARemovePointCommand.h"
#import "OARemovePointsCommand.h"
#import "OASplitPointsCommand.h"
#import "OAReversePointsCommand.h"
#import "OAJoinPointsCommand.h"
#import "OAPlanningPopupBaseViewController.h"
#import "OsmAndSharedWrapper.h"
#import "OAGpxData.h"
#import "OARouteImporter.h"
#import "OAUtilities.h"
#import "Localization.h"
#import "OsmAnd_Maps-Swift.h"

@protocol PlanRouteHistoryPointData <NSObject>
@property (nonatomic, readonly) double distanceFromPrevious;
@property (nonatomic, readonly) BOOL isStart;
@end

@protocol PlanRouteHistoryGroupData <NSObject>
@property (nonatomic, readonly) OAApplicationMode *appMode;
@property (nonatomic, readonly) double distance;
@property (nonatomic, readonly) NSArray<id<PlanRouteHistoryPointData>> *points;
@property (nonatomic, readonly) NSArray<NSNumber *> *profilePointIndexes;
@end

@protocol PlanRouteHistorySegmentData <NSObject>
@property (nonatomic, readonly) double distance;
@property (nonatomic, readonly) NSArray<id<PlanRouteHistoryGroupData>> *groups;
@property (nonatomic, readonly) BOOL hasGapAfter;
@property (nonatomic, readonly) double gapDistance;
@end

@interface OAMeasurementToolLayer (HistoryTesting)
- (void)drawRouteSegments;
- (void)drawBeforeAfterPath:(const OsmAnd::PointI &)center;
@end

@interface OAMeasurementEditingContext (RouteCalculationTesting)
- (NSArray<OAWptPtPair *> *)getPointsToCalculate;
@end

@interface OAPlanRouteEditingBridge (HistoryTouchTesting)
- (void)onTouch:(CLLocationCoordinate2D)coordinate longPress:(BOOL)longPress;
- (void)onContinueSnapApproximation:(OAPlanningPopupBaseViewController *)approximationController;
- (void)onCancelSnapApproximation:(BOOL)hasApproximationStarted;
- (void)onApplyGpxApproximation;
- (void)onPopupDismissed;
- (double)routeDistanceFrom:(OASWptPt *)from to:(OASWptPt *)to;
@end

@interface OAPlanRouteEditingBridge (PoiGroupAppearanceTesting)
- (BOOL)executePoiStateCommandWithBeforeState:(PlanRoutePoiStateSnapshot *)beforeState operation:(BOOL (^)(void))operation;
- (BOOL)performChangePoiGroupAppearanceForName:(NSString *)groupName appearance:(WaypointsGroupAppearance *)appearance;
@end

@interface OAPlanRouteHistoryLayer : OAMeasurementToolLayer
@end

@interface OAPlanRouteHistoryContext : OAMeasurementEditingContext
@end

@implementation OAPlanRouteHistoryContext
- (void)scheduleRouteCalculateIfNotEmpty {}
@end

@implementation OAPlanRouteHistoryLayer
- (BOOL)updateLayer { return YES; }
- (void)resetLayer {}
- (void)moveMapToPoint:(NSInteger)position {}
@end

@interface OAPlanRouteHistoryBridge : OAPlanRouteEditingBridge
@property (nonatomic) OAPlanRouteHistoryLayer *testLayer;
@property (nonatomic) NSArray<NSNumber *> *testLegDistances;
@end

@implementation OAPlanRouteHistoryBridge
- (OAMeasurementToolLayer *)layer { return self.testLayer; }
- (double)routeDistanceFrom:(OASWptPt *)from to:(OASWptPt *)to
{
    NSUInteger index = [self.testLayer.editingCtx.getPoints indexOfObject:to];
    if (index > 0 && index <= self.testLegDistances.count)
        return self.testLegDistances[index - 1].doubleValue;
    return [super routeDistanceFrom:from to:to];
}
@end

@interface OAPlanRouteHistoryTests : XCTestCase
@property (nonatomic) OAMeasurementEditingContext *context;
@property (nonatomic) OAPlanRouteHistoryLayer *layer;
@property (nonatomic) OAPlanRouteHistoryBridge *bridge;
@property (nonatomic) NSArray<OASWptPt *> *original;
@end

@implementation OAPlanRouteHistoryTests

- (void)setUp
{
    [super setUp];
    self.context = [[OAPlanRouteHistoryContext alloc] init];
    self.layer = [[OAPlanRouteHistoryLayer alloc] init];
    self.layer.editingCtx = self.context;
    self.bridge = [[OAPlanRouteHistoryBridge alloc] init];
    self.bridge.testLayer = self.layer;
    NSMutableArray *points = [NSMutableArray array];
    for (NSInteger i = 0; i < 8; i++)
    {
        OASWptPt *point = [[OASWptPt alloc] init];
        point.lat = 50 + i * 0.001;
        point.lon = 20 + i * 0.002;
        [points addObject:point];
    }
    self.original = points;
    [self.context addPoints:points];
}

- (NSArray<NSNumber *> *)latitudes:(NSArray<OASWptPt *> *)points
{
    NSMutableArray *result = [NSMutableArray array];
    for (OASWptPt *point in points)
        [result addObject:@(point.lat)];
    return result;
}

- (void)assertFinishedPoints:(NSArray<NSNumber *> *)expected
{
    XCTAssertEqualObjects([self latitudes:self.context.getAllPoints], expected);
    XCTAssertEqualObjects([self latitudes:self.context.getPoints], expected);
    XCTAssertEqual(self.context.getAfterPoints.count, 0);
}

- (void)addPointNumber:(NSInteger)number
{
    CLLocation *location = [[CLLocation alloc] initWithLatitude:51 + number * 0.001 longitude:21];
    XCTAssertTrue([self.context.commandManager execute:[[OAAddPointCommand alloc] initWithLayer:self.layer coordinate:location]]);
}

- (NSArray<NSString *> *)profiles:(NSArray<OASWptPt *> *)points
{
    NSMutableArray *result = [NSMutableArray array];
    for (OASWptPt *point in points)
        [result addObject:point.getProfileType ?: @""];
    return result;
}

- (void)testMovingGapOrCrossingSegmentBoundaryDoesNotCreateHistory
{
    [self.original[3] setGap];
    [self.context updateSegmentsForSnap];
    NSArray *expected = [self latitudes:self.original];
    for (NSArray<NSNumber *> *move in @[@[@3, @1], @[@0, @3], @[@0, @4], @[@4, @2], @[@-1, @2], @[@0, @99]])
    {
        [self.bridge movePointFrom:move[0].integerValue to:move[1].integerValue];
        [self assertFinishedPoints:expected];
        XCTAssertFalse(self.context.commandManager.canUndo);
        XCTAssertEqual(self.segments.count, 2);
    }
}

- (void)prepareTenPointRoute
{
    NSMutableArray<OASWptPt *> *points = [NSMutableArray array];
    for (NSInteger index = 0; index < 10; index++)
    {
        OASWptPt *point = [[OASWptPt alloc] init];
        point.lat = 50 + index * 0.001;
        point.lon = 20 + index * 0.002;
        if (index >= 4)
            [point setProfileTypeProfileType:OAApplicationMode.BICYCLE.stringKey];
        [points addObject:point];
    }
    [self.context setPoints:points];
    self.context.appMode = OAApplicationMode.BICYCLE;
}

- (void)testMovingBetweenProfileGroupsOrTheirBoundariesDoesNotCreateHistory
{
    [self prepareTenPointRoute];
    NSArray *original = [self latitudes:self.context.getPoints];
    NSArray *profiles = [self profiles:self.context.getPoints];
    for (NSArray<NSNumber *> *move in @[@[@2, @7], @[@7, @2], @[@3, @5], @[@5, @3], @[@4, @1], @[@1, @4]])
    {
        [self.bridge movePointFrom:move[0].integerValue to:move[1].integerValue];
        [self assertFinishedPoints:original];
        XCTAssertEqualObjects([self profiles:self.context.getPoints], profiles);
        XCTAssertFalse(self.context.commandManager.canUndo);
        XCTAssertEqual(self.segments.firstObject.groups.count, 2);
    }
}

- (void)testMovingBetweenSeparateGroupsWithSameProfileIsRejected
{
    [self prepareTenPointRoute];
    [self.context.getPoints[7] removeProfileType];
    [self.context.getPoints[8] removeProfileType];
    [self.context.getPoints[9] removeProfileType];
    NSArray *original = [self latitudes:self.context.getPoints];
    [self.bridge movePointFrom:2 to:8];
    [self assertFinishedPoints:original];
    XCTAssertFalse(self.context.commandManager.canUndo);
    XCTAssertEqual(self.segments.firstObject.groups.count, 3);
}

- (void)testReorderWithinGroupPreservesBoundariesAndUndoRedo
{
    [self prepareTenPointRoute];
    NSArray *profiles = [self profiles:self.context.getPoints];
    NSArray *latitudes = [self latitudes:self.context.getPoints];
    for (NSArray<NSNumber *> *move in @[@[@1, @3], @[@3, @1], @[@6, @8], @[@8, @6], @[@9, @6]])
    {
        [self.bridge movePointFrom:move[0].integerValue to:move[1].integerValue];
        NSArray *reordered = [self latitudes:self.context.getPoints];
        XCTAssertNotEqualObjects(reordered, latitudes);
        XCTAssertEqualObjects([self profiles:self.context.getPoints], profiles);
        XCTAssertEqual(self.segments.firstObject.groups.count, 2);
        XCTAssertEqual(self.segments.firstObject.groups[0].points.count, 5);
        XCTAssertEqual(self.segments.firstObject.groups[1].points.count, 5);
        for (NSInteger cycle = 0; cycle < 2; cycle++)
        {
            [self.bridge undo];
            [self assertFinishedPoints:latitudes];
            [self.bridge redo];
            [self assertFinishedPoints:reordered];
            XCTAssertEqualObjects([self profiles:self.context.getPoints], profiles);
        }
        [self.bridge undo];
    }
}

- (void)testMovingDifferentContinuationProfilePreservesRedo
{
    [self prepareTenPointRoute];
    [self.context.getPoints.lastObject setProfileTypeProfileType:OAApplicationMode.PEDESTRIAN.stringKey];
    self.context.appMode = OAApplicationMode.PEDESTRIAN;
    [self.bridge movePointFrom:6 to:7];
    [self.bridge undo];
    NSArray *original = [self latitudes:self.context.getPoints];
    for (NSArray<NSNumber *> *move in @[@[@9, @7], @[@7, @9], @[@2, @7]])
    {
        [self.bridge movePointFrom:move[0].integerValue to:move[1].integerValue];
        [self assertFinishedPoints:original];
        XCTAssertFalse(self.context.commandManager.canUndo);
        XCTAssertTrue(self.context.commandManager.canRedo);
        XCTAssertEqualObjects(self.context.getPoints.lastObject.getProfileType, OAApplicationMode.PEDESTRIAN.stringKey);
        XCTAssertEqual(self.context.appMode, OAApplicationMode.PEDESTRIAN);
    }
}

- (void)testSortKeepsGapEndpointAndNeighbourSegmentInPlace
{
    self.original[1].lat = 51;
    self.original[2].lat = 50.0001;
    self.original[3].lat = 50.00001;
    [self.original[3] setGap];
    [self.context updateSegmentsForSnap];
    NSArray *original = [self latitudes:self.context.getPoints];
    [self.bridge sortSegmentDoorToDoorWithPointIndexes:@[@0, @1, @2, @3]];
    XCTAssertEqual(self.context.getPoints[1], self.original[2]);
    XCTAssertEqual(self.context.getPoints[3], self.original[3]);
    XCTAssertEqual(self.context.getPoints[4], self.original[4]);
    XCTAssertEqual(self.segments.count, 2);
    [self.bridge undo];
    [self assertFinishedPoints:original];
    [self.bridge redo];
    XCTAssertEqual(self.context.getPoints[3], self.original[3]);
}

- (void)verifySortWithProfiles:(NSArray<NSString *> *)profiles
                    latitudes:(NSArray<NSNumber *> *)latitudes
                 pointIndexes:(NSArray<NSNumber *> *)pointIndexes
                expectedOrder:(NSArray<NSNumber *> *)expectedOrder
{
    NSMutableArray<OASWptPt *> *points = [NSMutableArray array];
    NSMutableArray<OASWptPt *> *expected = [NSMutableArray array];
    for (NSInteger index = 0; index < profiles.count; index++)
    {
        OASWptPt *point = [[OASWptPt alloc] init];
        point.lat = latitudes[index].doubleValue;
        point.lon = 20;
        if ([profiles[index] isEqualToString:@"gap"])
            [point setGap];
        else
            [point setProfileTypeProfileType:profiles[index]];
        [points addObject:point];
    }
    for (NSNumber *index in expectedOrder)
        [expected addObject:points[index.integerValue]];
    [self.context setPoints:points];
    NSArray *originalProfiles = [self profiles:points];
    [self.bridge sortSegmentDoorToDoorWithPointIndexes:pointIndexes];
    XCTAssertEqualObjects(self.context.getPoints, expected);
    XCTAssertEqualObjects([self profiles:self.context.getPoints], originalProfiles);
    for (NSInteger cycle = 0; cycle < 2; cycle++)
    {
        for (NSInteger step = 0; step < points.count && self.context.commandManager.canUndo; step++)
        {
            [self.bridge undo];
            XCTAssertEqualObjects([self profiles:self.context.getPoints], originalProfiles);
        }
        XCTAssertFalse(self.context.commandManager.canUndo);
        XCTAssertEqualObjects(self.context.getPoints, points);
        for (NSInteger step = 0; step < points.count && self.context.commandManager.canRedo; step++)
        {
            [self.bridge redo];
            XCTAssertEqualObjects([self profiles:self.context.getPoints], originalProfiles);
        }
        XCTAssertFalse(self.context.commandManager.canRedo);
        XCTAssertEqualObjects(self.context.getPoints, expected);
    }
}

- (void)testSortWithinProfileGroupsKeepsTransitionsAndDifferentNextProfile
{
    [self verifySortWithProfiles:@[@"", @"", @"", @"", @"bicycle", @"bicycle", @"bicycle", @"bicycle", @"bicycle", @"pedestrian"]
                      latitudes:@[@50, @50.03, @50.02, @50.01, @50.04, @50.07, @50.06, @50.05, @50.08, @50.00001]
                   pointIndexes:@[@0, @1, @2, @3, @4, @5, @6, @7, @8, @9]
                  expectedOrder:@[@0, @3, @2, @1, @4, @7, @6, @5, @8, @9]];
    XCTAssertEqual(self.segments.firstObject.groups.count, 2);
}

- (void)testSortDoesNotCombineSeparateGroupsWithTheSameProfile
{
    [self verifySortWithProfiles:@[@"", @"", @"", @"bicycle", @"bicycle", @"bicycle", @"", @"", @"", @""]
                      latitudes:@[@50, @50.02, @50.01, @50.03, @50.05, @50.04, @50.06, @50.00001, @50.00002, @50.00003]
                   pointIndexes:@[@0, @1, @2, @3, @4, @5, @6, @7, @8, @9]
                  expectedOrder:@[@0, @2, @1, @3, @5, @4, @6, @9, @8, @7]];
    XCTAssertEqual(self.segments.firstObject.groups.count, 3);
}

- (void)testSortSelectedGroupKeepsItsFirstPointAndOtherGroups
{
    [self verifySortWithProfiles:@[@"", @"", @"", @"", @"bicycle", @"bicycle", @"bicycle", @"bicycle", @"bicycle", @"pedestrian"]
                      latitudes:@[@50, @50.03, @50.02, @50.01, @50.04, @50.05, @50.08, @50.07, @50.06, @50.050001]
                   pointIndexes:@[@5, @6, @7, @8, @9]
                  expectedOrder:@[@0, @1, @2, @3, @4, @5, @8, @7, @6, @9]];
}

- (void)testSortMixedProfileSegmentKeepsGapAndNeighbourSegment
{
    [self verifySortWithProfiles:@[@"", @"", @"", @"bicycle", @"bicycle", @"bicycle", @"gap", @"pedestrian", @"pedestrian", @"pedestrian"]
                      latitudes:@[@50, @50.02, @50.01, @50.03, @50.05, @50.04, @50.00001, @50.00002, @50.00003, @50.00004]
                   pointIndexes:@[@0, @1, @2, @3, @4, @5, @6]
                  expectedOrder:@[@0, @2, @1, @3, @5, @4, @6, @7, @8, @9]];
    XCTAssertEqual(self.segments.count, 2);
    XCTAssertEqual(self.segments.firstObject.groups.count, 2);
    XCTAssertTrue(self.context.getPoints[6].isGap);
}

- (void)testSortSingleProfileCanMoveDestinationWithMatchingNextProfile
{
    [self verifySortWithProfiles:@[@"bicycle", @"bicycle", @"bicycle", @"bicycle"]
                      latitudes:@[@50, @50.03, @50.02, @50.01]
                   pointIndexes:@[@0, @1, @2, @3]
                  expectedOrder:@[@0, @3, @2, @1]];
}

- (void)testSortInvalidRangesAndFixedGroupsPreservesRedo
{
    [self prepareTenPointRoute];
    [self.bridge movePointFrom:1 to:2];
    [self.bridge undo];
    NSArray *original = [self latitudes:self.context.getPoints];
    for (NSArray<NSNumber *> *indexes in @[@[], @[@0, @1], @[@-1, @0, @1], @[@0, @2, @3], @[@7, @8, @99], @[@3, @4, @5]])
    {
        [self.bridge sortSegmentDoorToDoorWithPointIndexes:indexes];
        [self assertFinishedPoints:original];
        XCTAssertFalse(self.context.commandManager.canUndo);
        XCTAssertTrue(self.context.commandManager.canRedo);
    }
}

- (void)verifyMenuInsertionBefore:(BOOL)before index:(NSInteger)index gap:(BOOL)gap
{
    [self prepareThreeProfileRoute];
    if (gap)
        [self.original[2] setGap];
    [self.context updateSegmentsForSnap];
    NSArray *original = [self latitudes:self.context.getPoints];
    NSArray *originalProfiles = [self profiles:self.context.getPoints];
    NSInteger insertionIndex = before ? index : index + 1;
    OASWptPt *source = self.context.getPoints[index];
    if (before && index > 0 && !self.context.getPoints[index - 1].isGap)
        source = self.context.getPoints[index - 1];
    NSString *expectedProfile = source.getProfileType ?: @"";
    if (before)
        [self.bridge addPointBeforeIndex:index];
    else
        [self.bridge addPointAfterIndex:index];
    [self addPointNumber:0];
    [self.bridge cancelPointEdit];
    NSArray *inserted = [self latitudes:self.context.getPoints];
    NSArray *insertedProfiles = [self profiles:self.context.getPoints];
    XCTAssertEqual(inserted.count, original.count + 1);
    XCTAssertEqualObjects(insertedProfiles[insertionIndex], expectedProfile);
    if (gap)
        XCTAssertEqual(self.segments.count, 2);
    for (NSInteger cycle = 0; cycle < 2; cycle++)
    {
        [self.bridge undo];
        [self assertFinishedPoints:original];
        XCTAssertEqualObjects([self profiles:self.context.getPoints], originalProfiles);
        [self.bridge redo];
        [self assertFinishedPoints:inserted];
        XCTAssertEqualObjects([self profiles:self.context.getPoints], insertedProfiles);
    }
    [self.bridge undo];
}

- (void)testAddBeforeAndAfterAtEveryMixedProfileBoundarySupportsRepeatedHistory
{
    for (NSInteger index = 0; index < 6; index++)
    {
        [self verifyMenuInsertionBefore:YES index:index gap:NO];
        [self verifyMenuInsertionBefore:NO index:index gap:NO];
    }
}

- (void)testAddBeforeAndAfterGapEndpointsPreservesSegmentsAndHistory
{
    for (NSInteger index = 2; index <= 3; index++)
    {
        [self verifyMenuInsertionBefore:YES index:index gap:YES];
        [self verifyMenuInsertionBefore:NO index:index gap:YES];
    }
}

- (void)testAddAfterSinglePointSegmentMovesOnlyItsGap
{
    [self.original[0] setGap];
    [self.context updateSegmentsForSnap];
    [self.bridge addPointAfterIndex:0];
    [self addPointNumber:0];
    [self.bridge cancelPointEdit];
    XCTAssertFalse(self.context.getPoints[0].isGap);
    XCTAssertTrue(self.context.getPoints[1].isGap);
    XCTAssertEqual(self.segments.count, 2);
    [self.bridge undo];
    XCTAssertTrue(self.context.getPoints[0].isGap);
    [self.bridge redo];
    XCTAssertFalse(self.context.getPoints[0].isGap);
    XCTAssertTrue(self.context.getPoints[1].isGap);
    XCTAssertEqual(self.segments.count, 2);
}

- (void)testCancellingMenuInsertionWithoutAddingPreservesProfilesAndHistory
{
    [self prepareThreeProfileRoute];
    NSArray *original = [self latitudes:self.context.getPoints];
    NSArray *profiles = [self profiles:self.context.getPoints];
    [self.bridge addPointBeforeIndex:1];
    [self.bridge cancelPointEdit];
    [self.bridge addPointAfterIndex:2];
    [self.bridge cancelPointEdit];
    [self assertFinishedPoints:original];
    XCTAssertEqualObjects([self profiles:self.context.getPoints], profiles);
    XCTAssertFalse(self.context.commandManager.canUndo);
}

- (void)testTrimAtMixedProfileAndGapBoundariesPreservesRemainingLegTypes
{
    for (NSInteger before = 0; before <= 1; before++)
    {
        for (NSInteger index = 0; index < 6; index++)
        {
            [self prepareThreeProfileRoute];
            [self.original[2] setGap];
            [self.context updateSegmentsForSnap];
            NSArray *original = [self latitudes:self.context.getPoints];
            NSArray *profiles = [self profiles:self.context.getPoints];
            NSRange range = before ? NSMakeRange(index, 6 - index) : NSMakeRange(0, index + 1);
            NSArray *expected = [original subarrayWithRange:range];
            NSArray *expectedProfiles = [profiles subarrayWithRange:range];
            if (before)
                [self.bridge trimBeforeIndex:index];
            else
                [self.bridge trimAfterIndex:index];
            for (NSInteger cycle = 0; cycle < 2; cycle++)
            {
                [self assertFinishedPoints:expected];
                XCTAssertEqualObjects([self profiles:self.context.getPoints], expectedProfiles);
                for (id<PlanRouteHistorySegmentData> segment in self.segments)
                {
                    double sum = 0;
                    for (id<PlanRouteHistoryGroupData> group in segment.groups)
                        sum += group.distance;
                    XCTAssertEqualWithAccuracy(sum, segment.distance, 0.001);
                }
                [self.bridge undo];
                [self assertFinishedPoints:original];
                XCTAssertEqualObjects([self profiles:self.context.getPoints], profiles);
                [self.bridge redo];
            }
            [self.bridge undo];
        }
    }
}

- (void)testTrimAfterSynchronizesContinuationWithRemainingEndpointAndHistory
{
    for (OAApplicationMode *mode in @[OAApplicationMode.DEFAULT, OAApplicationMode.BICYCLE])
    {
        [self prepareThreeProfileRoute];
        self.context.appMode = OAApplicationMode.PEDESTRIAN;
        if (mode == OAApplicationMode.DEFAULT)
            [self.original[0] removeProfileType];
        else
            [self.original[0] setProfileTypeProfileType:mode.stringKey];
        [self.bridge trimAfterIndex:0];
        for (NSInteger cycle = 0; cycle < 2; cycle++)
        {
            XCTAssertEqual(self.context.getPointsCount, 1);
            XCTAssertEqualObjects(self.context.appMode.stringKey, mode.stringKey);
            [self addPointNumber:0];
            XCTAssertEqualObjects([OAApplicationMode valueOfStringKey:self.context.getPoints.lastObject.getProfileType
                                                                 def:OAApplicationMode.DEFAULT].stringKey, mode.stringKey);
            [self.bridge undo];
            [self.bridge undo];
            XCTAssertEqualObjects(self.context.appMode.stringKey, OAApplicationMode.PEDESTRIAN.stringKey);
            XCTAssertEqual(self.context.getPointsCount, 6);
            [self.bridge redo];
        }
        [self.bridge undo];
    }
}

- (void)testTrimAfterGapPreservesPendingContinuationMode
{
    [self prepareThreeProfileRoute];
    [self.original[2] setGap];
    self.context.appMode = OAApplicationMode.PEDESTRIAN;
    [self.bridge trimAfterIndex:2];
    XCTAssertTrue(self.context.getPoints.lastObject.isGap);
    XCTAssertEqualObjects(self.context.appMode.stringKey, OAApplicationMode.PEDESTRIAN.stringKey);
    [self.bridge undo];
    [self.bridge redo];
    XCTAssertTrue(self.context.getPoints.lastObject.isGap);
    XCTAssertEqualObjects(self.context.appMode.stringKey, OAApplicationMode.PEDESTRIAN.stringKey);
}

- (void)testChangingWholeSegmentPreservesNeighbourSegmentAndGap
{
    [self prepareThreeProfileRoute];
    [self.original[2] setGap];
    [self.context updateSegmentsForSnap];
    NSArray *profiles = [self profiles:self.context.getPoints];
    [self.bridge applyMode:OAApplicationMode.PEDESTRIAN pointIndexes:@[@0, @1, @2]];
    XCTAssertEqualObjects(self.original[0].getProfileType, OAApplicationMode.PEDESTRIAN.stringKey);
    XCTAssertEqualObjects(self.original[1].getProfileType, OAApplicationMode.PEDESTRIAN.stringKey);
    XCTAssertTrue(self.original[2].isGap);
    XCTAssertEqualObjects([[self profiles:self.context.getPoints] subarrayWithRange:NSMakeRange(3, 3)],
                          [profiles subarrayWithRange:NSMakeRange(3, 3)]);
    [self.bridge undo];
    XCTAssertEqualObjects([self profiles:self.context.getPoints], profiles);
    [self.bridge redo];
    XCTAssertTrue(self.original[2].isGap);
    XCTAssertEqual(self.segments.count, 2);
}

- (void)testContinueWithDifferentProfilePreservesExistingLegs
{
    NSArray<OASWptPt *> *points = @[self.original[0], self.original[1]];
    OAWptPtPair *pair = [OAWptPtPair pairWithFirst:points[0] second:points[1]];
    OARoadSegmentData *geometry = [[OARoadSegmentData alloc] initWithAppMode:OAApplicationMode.DEFAULT
                                                                   start:points[0] end:points[1] points:points segments:{}];
    self.context.roadSegmentData[pair] = geometry;
    [self.bridge applyMode:OAApplicationMode.BICYCLE pointIndex:7 wholeRoute:NO];
    for (NSInteger index = 0; index < 7; index++)
        XCTAssertFalse(self.original[index].hasProfile);
    XCTAssertEqualObjects(self.original.lastObject.getProfileType, OAApplicationMode.BICYCLE.stringKey);
    XCTAssertEqual(self.context.roadSegmentData[pair], geometry);
    XCTAssertFalse(self.bridge.isCalculatingRoute);
    [self addPointNumber:0];
    XCTAssertEqualObjects(self.context.getPoints.lastObject.getProfileType, OAApplicationMode.BICYCLE.stringKey);
    [self.bridge undo];
    [self.bridge undo];
    XCTAssertFalse(self.context.getPoints.lastObject.hasProfile);
    XCTAssertEqual(self.context.appMode, OAApplicationMode.DEFAULT);
    XCTAssertEqual(self.context.roadSegmentData[pair], geometry);
    [self.bridge redo];
    [self.bridge redo];
    XCTAssertEqualObjects(self.context.getPoints.lastObject.getProfileType, OAApplicationMode.BICYCLE.stringKey);
}

- (NSArray<id<PlanRouteHistorySegmentData>> *)segments
{
    return (NSArray *)[self.bridge buildSegments];
}

- (void)prepareThreeProfileRoute
{
    [self.context setPoints:[self.original subarrayWithRange:NSMakeRange(0, 6)]];
    for (OASWptPt *point in self.context.getPoints)
        [point removeProfileType];
    [self.original[1] setProfileTypeProfileType:OAApplicationMode.BICYCLE.stringKey];
    [self.original[2] setProfileTypeProfileType:OAApplicationMode.BICYCLE.stringKey];
    [self.original[3] setProfileTypeProfileType:OAApplicationMode.PEDESTRIAN.stringKey];
    [self.original[4] setProfileTypeProfileType:OAApplicationMode.PEDESTRIAN.stringKey];
    [self.original[5] setProfileTypeProfileType:OAApplicationMode.CAR.stringKey];
    self.context.appMode = OAApplicationMode.CAR;
    self.bridge.testLegDistances = @[@175, @368, @1200, @600, @900];
}

- (void)testProfileGroupsUseIncomingLegsAndExcludeFutureProfile
{
    [self prepareThreeProfileRoute];
    id<PlanRouteHistorySegmentData> segment = self.segments.firstObject;
    XCTAssertEqual(segment.groups.count, 3);
    id<PlanRouteHistoryGroupData> straight = segment.groups[0];
    id<PlanRouteHistoryGroupData> cycling = segment.groups[1];
    id<PlanRouteHistoryGroupData> walking = segment.groups[2];
    XCTAssertNil(straight.appMode);
    XCTAssertEqual(cycling.appMode, OAApplicationMode.BICYCLE);
    XCTAssertEqual(walking.appMode, OAApplicationMode.PEDESTRIAN);
    XCTAssertEqualObjects([straight.points valueForKey:@"globalIndex"], (@[@0, @1]));
    XCTAssertEqualObjects([cycling.points valueForKey:@"globalIndex"], (@[@2, @3]));
    XCTAssertEqualObjects([walking.points valueForKey:@"globalIndex"], (@[@4, @5]));
    XCTAssertEqualObjects(straight.profilePointIndexes, @[@0]);
    XCTAssertEqualObjects(cycling.profilePointIndexes, (@[@1, @2]));
    XCTAssertEqualObjects(walking.profilePointIndexes, (@[@3, @4]));
    XCTAssertEqualWithAccuracy(straight.distance, 175, 0.001);
    XCTAssertEqualWithAccuracy(cycling.distance, 1568, 0.001);
    XCTAssertEqualWithAccuracy(walking.distance, 1500, 0.001);
    XCTAssertEqualWithAccuracy(segment.distance, 3243, 0.001);
    XCTAssertEqualWithAccuracy(straight.distance + cycling.distance + walking.distance, segment.distance, 0.001);
}

- (void)testTwoProfileRouteKeepsBoundaryPointInStraightSection
{
    [self prepareThreeProfileRoute];
    [self.context setPoints:[self.original subarrayWithRange:NSMakeRange(0, 4)]];
    self.bridge.testLegDistances = @[@175, @368, @2887];
    id<PlanRouteHistorySegmentData> segment = self.segments.firstObject;
    XCTAssertEqual(segment.groups.count, 2);
    XCTAssertEqualObjects([segment.groups[0].points valueForKey:@"globalIndex"], (@[@0, @1]));
    XCTAssertEqualWithAccuracy(segment.groups[0].distance, 175, 0.001);
    XCTAssertEqualWithAccuracy(segment.groups[1].distance, 3255, 0.001);
    XCTAssertEqualWithAccuracy(segment.distance, 3430, 0.001);
}

- (void)testGapStartsNewGroupingAndExcludesDisconnectedLeg
{
    [self prepareThreeProfileRoute];
    [self.original[2] setGap];
    NSArray<id<PlanRouteHistorySegmentData>> *segments = self.segments;
    XCTAssertEqual(segments.count, 2);
    XCTAssertEqual(segments[0].groups.count, 2);
    XCTAssertEqualObjects([segments[0].groups.lastObject.points valueForKey:@"globalIndex"], @[@2]);
    XCTAssertEqualObjects(segments[0].groups.lastObject.profilePointIndexes, @[@1]);
    XCTAssertEqualWithAccuracy(segments[0].distance, 543, 0.001);
    XCTAssertTrue(segments[0].hasGapAfter);
    XCTAssertGreaterThan(segments[0].gapDistance, 0);
    XCTAssertEqual(segments[1].groups.count, 1);
    XCTAssertEqualObjects([segments[1].groups[0].points valueForKey:@"globalIndex"], (@[@3, @4, @5]));
    XCTAssertTrue(segments[1].groups[0].points.firstObject.isStart);
    XCTAssertEqualWithAccuracy(segments[1].groups[0].points.firstObject.distanceFromPrevious, 0, 0.001);
    XCTAssertEqualWithAccuracy(segments[1].distance, 1500, 0.001);
}

- (void)testContinueChangesOnlyFutureProfileUntilPointIsAdded
{
    [self prepareThreeProfileRoute];
    [self.bridge applyMode:OAApplicationMode.BICYCLE pointIndex:5 wholeRoute:NO];
    id<PlanRouteHistorySegmentData> segment = self.segments.firstObject;
    XCTAssertEqual(segment.groups.count, 3);
    XCTAssertEqual(segment.groups.lastObject.appMode, OAApplicationMode.PEDESTRIAN);
    XCTAssertEqualObjects([segment.groups.lastObject.points valueForKey:@"globalIndex"], (@[@4, @5]));
    XCTAssertEqualWithAccuracy(segment.distance, 3243, 0.001);
    [self addPointNumber:0];
    id<PlanRouteHistoryGroupData> nextGroup = self.segments.firstObject.groups.lastObject;
    XCTAssertEqual(self.segments.firstObject.groups.count, 4);
    XCTAssertEqual(nextGroup.appMode, OAApplicationMode.BICYCLE);
    XCTAssertEqualObjects([nextGroup.points valueForKey:@"globalIndex"], @[@6]);
    XCTAssertGreaterThan(nextGroup.distance, 0);
}

- (void)testChangingMiddleGroupPreservesNeighbourGeometryAndSupportsUndoRedo
{
    [self prepareThreeProfileRoute];
    for (NSInteger index = 0; index < 5; index++)
        [self cacheRouteForPair:[OAWptPtPair pairWithFirst:self.original[index] second:self.original[index + 1]]
                          mode:[OAApplicationMode valueOfStringKey:self.original[index].getProfileType def:OAApplicationMode.DEFAULT]];
    NSDictionary<OAWptPtPair *, OARoadSegmentData *> *geometry = [self.context.roadSegmentData copy];
    id<PlanRouteHistoryGroupData> cycling = self.segments.firstObject.groups[1];
    [self.bridge applyMode:OAApplicationMode.CAR pointIndexes:cycling.profilePointIndexes];
    XCTAssertFalse(self.original[0].hasProfile);
    XCTAssertEqualObjects(self.original[1].getProfileType, OAApplicationMode.CAR.stringKey);
    XCTAssertEqualObjects(self.original[2].getProfileType, OAApplicationMode.CAR.stringKey);
    XCTAssertEqualObjects(self.original[3].getProfileType, OAApplicationMode.PEDESTRIAN.stringKey);
    XCTAssertEqualObjects(self.original[4].getProfileType, OAApplicationMode.PEDESTRIAN.stringKey);
    for (NSNumber *indexNumber in @[@0, @3, @4])
    {
        NSInteger index = indexNumber.integerValue;
        OAWptPtPair *pair = [OAWptPtPair pairWithFirst:self.original[index] second:self.original[index + 1]];
        XCTAssertEqual(self.context.roadSegmentData[pair], geometry[pair]);
    }
    XCTAssertNil(self.context.roadSegmentData[[OAWptPtPair pairWithFirst:self.original[1] second:self.original[2]]]);
    XCTAssertNil(self.context.roadSegmentData[[OAWptPtPair pairWithFirst:self.original[2] second:self.original[3]]]);
    [self.bridge undo];
    XCTAssertEqualObjects(self.original[1].getProfileType, OAApplicationMode.BICYCLE.stringKey);
    XCTAssertEqualObjects(self.original[2].getProfileType, OAApplicationMode.BICYCLE.stringKey);
    XCTAssertEqualObjects(self.context.roadSegmentData, geometry);
    [self.bridge redo];
    XCTAssertEqualObjects(self.original[1].getProfileType, OAApplicationMode.CAR.stringKey);
    XCTAssertEqualObjects(self.original[2].getProfileType, OAApplicationMode.CAR.stringKey);
}

- (void)testChangingLastGroupUpdatesMatchingProfileForNextPoint
{
    [self prepareThreeProfileRoute];
    [self.original[5] setProfileTypeProfileType:OAApplicationMode.PEDESTRIAN.stringKey];
    self.context.appMode = OAApplicationMode.PEDESTRIAN;
    id<PlanRouteHistoryGroupData> walking = self.segments.firstObject.groups.lastObject;
    XCTAssertEqualObjects(walking.profilePointIndexes, (@[@3, @4, @5]));
    [self.bridge applyMode:OAApplicationMode.BICYCLE pointIndexes:walking.profilePointIndexes];
    XCTAssertEqualObjects(self.original[3].getProfileType, OAApplicationMode.BICYCLE.stringKey);
    XCTAssertEqualObjects(self.original[4].getProfileType, OAApplicationMode.BICYCLE.stringKey);
    XCTAssertEqualObjects(self.original[5].getProfileType, OAApplicationMode.BICYCLE.stringKey);
    XCTAssertEqual(self.context.appMode, OAApplicationMode.BICYCLE);
    [self addPointNumber:0];
    XCTAssertEqualObjects(self.context.getPoints.lastObject.getProfileType, OAApplicationMode.BICYCLE.stringKey);
}

- (void)verifyDistinctContinuation:(OAApplicationMode *)continuationMode wholeSegment:(BOOL)wholeSegment fromIndex:(NSInteger)fromIndex
{
    [self.context setPoints:[self.original subarrayWithRange:NSMakeRange(0, 4)]];
    for (OASWptPt *point in self.context.getPoints)
        [point setProfileTypeProfileType:OAApplicationMode.BICYCLE.stringKey];
    if (wholeSegment)
        [self.original[0] removeProfileType];
    self.context.appMode = OAApplicationMode.BICYCLE;
    [self.bridge applyMode:continuationMode pointIndex:3 wholeRoute:NO];
    NSArray *originalProfiles = [self profiles:self.context.getPoints];
    id<PlanRouteHistorySegmentData> segment = self.segments.lastObject;
    NSMutableArray<NSNumber *> *indexes = [NSMutableArray array];
    for (id<PlanRouteHistoryGroupData> group in segment.groups)
    {
        if (wholeSegment || group == segment.groups.lastObject)
        {
            for (NSNumber *index in group.profilePointIndexes)
            {
                if (index.integerValue >= fromIndex)
                    [indexes addObject:index];
            }
        }
    }
    XCTAssertFalse([indexes containsObject:@3]);
    [self.bridge applyMode:OAApplicationMode.CAR pointIndexes:indexes];
    for (NSNumber *index in indexes)
        XCTAssertEqualObjects(self.context.getPoints[index.integerValue].getProfileType, OAApplicationMode.CAR.stringKey);
    if (fromIndex > 0)
        XCTAssertEqualObjects(self.context.getPoints.firstObject.getProfileType, OAApplicationMode.BICYCLE.stringKey);
    XCTAssertEqual(self.context.appMode, continuationMode);
    NSArray *changedProfiles = [self profiles:self.context.getPoints];
    XCTAssertEqualObjects(changedProfiles.lastObject, originalProfiles.lastObject);
    for (NSInteger cycle = 0; cycle < 2; cycle++)
    {
        [self.bridge undo];
        XCTAssertEqualObjects([self profiles:self.context.getPoints], originalProfiles);
        XCTAssertEqual(self.context.appMode, continuationMode);
        [self.bridge redo];
        XCTAssertEqualObjects([self profiles:self.context.getPoints], changedProfiles);
        XCTAssertEqual(self.context.appMode, continuationMode);
    }
    [self addPointNumber:0];
    XCTAssertEqualObjects([self profiles:self.context.getPoints].lastObject, originalProfiles.lastObject);
    XCTAssertEqualObjects([self profiles:self.context.getPoints][3], originalProfiles.lastObject);
    XCTAssertEqual(self.segments.lastObject.groups.lastObject.appMode, continuationMode == OAApplicationMode.DEFAULT ? nil : continuationMode);
    [self.bridge undo];
    [self.bridge undo];
    XCTAssertEqualObjects([self profiles:self.context.getPoints], originalProfiles);
    XCTAssertEqual(self.context.appMode, continuationMode);
}

- (void)testChangingLastGroupPreservesDistinctContinuationAndHistory
{
    [self verifyDistinctContinuation:OAApplicationMode.PEDESTRIAN wholeSegment:NO fromIndex:0];
}

- (void)testChangingLastGroupPreservesStraightContinuationAndHistory
{
    [self verifyDistinctContinuation:OAApplicationMode.DEFAULT wholeSegment:NO fromIndex:0];
}

- (void)testChangingWholeSegmentPreservesDistinctContinuationAndHistory
{
    [self verifyDistinctContinuation:OAApplicationMode.PEDESTRIAN wholeSegment:YES fromIndex:0];
}

- (void)testChangingWholeSegmentPreservesStraightContinuationAndHistory
{
    [self verifyDistinctContinuation:OAApplicationMode.DEFAULT wholeSegment:YES fromIndex:0];
}

- (void)testChangingTypeAfterPointPreservesDistinctContinuationAndHistory
{
    [self verifyDistinctContinuation:OAApplicationMode.PEDESTRIAN wholeSegment:NO fromIndex:1];
}

- (void)testChangingTypeAfterPointPreservesStraightContinuationAndHistory
{
    [self verifyDistinctContinuation:OAApplicationMode.DEFAULT wholeSegment:NO fromIndex:1];
}

- (void)testSinglePointAndPendingGapDoNotCreateFutureProfileGroups
{
    [self.context setPoints:@[self.original[0]]];
    [self.bridge applyMode:OAApplicationMode.BICYCLE pointIndex:0 wholeRoute:NO];
    id<PlanRouteHistoryGroupData> group = self.segments.firstObject.groups.firstObject;
    XCTAssertEqual(group.points.count, 1);
    XCTAssertEqualObjects(group.profilePointIndexes, @[@0]);
    [self prepareThreeProfileRoute];
    [self.original[5] setGap];
    id<PlanRouteHistorySegmentData> segment = self.segments.firstObject;
    XCTAssertEqual(segment.groups.count, 3);
    XCTAssertEqualObjects(segment.groups.lastObject.profilePointIndexes, (@[@3, @4]));
    XCTAssertEqualWithAccuracy(segment.groups.lastObject.distance, 1500, 0.001);
}

- (void)testStraightPairsAreQueuedAfterRoutedPairCompletes
{
    XCTAssertEqual(self.context.getPointsToCalculate.count, 0);
    [self.original[6] setProfileTypeProfileType:OAApplicationMode.PEDESTRIAN.stringKey];
    NSArray<OASWptPt *> *routedPoints = @[self.original[6], self.original[7]];
    OAWptPtPair *routedPair = [OAWptPtPair pairWithFirst:routedPoints[0] second:routedPoints[1]];
    XCTAssertEqualObjects(self.context.getPointsToCalculate, @[routedPair]);
    self.context.roadSegmentData[routedPair] = [[OARoadSegmentData alloc] initWithAppMode:OAApplicationMode.PEDESTRIAN
                                                                                start:routedPair.first end:routedPair.second
                                                                               points:routedPoints segments:@[]];
    NSArray<OAWptPtPair *> *pendingPairs = self.context.getPointsToCalculate;
    NSMutableArray<OAWptPtPair *> *expectedPairs = [NSMutableArray array];
    for (NSInteger index = 0; index < 6; index++)
        [expectedPairs addObject:[OAWptPtPair pairWithFirst:self.original[index] second:self.original[index + 1]]];
    XCTAssertEqualObjects(pendingPairs, expectedPairs);
}

- (void)testMixedRouteDoesNotQueueGapPair
{
    [self.original[3] setGap];
    NSArray<OASWptPt *> *routedPoints = @[self.original[0], self.original[1]];
    OAWptPtPair *routedPair = [OAWptPtPair pairWithFirst:routedPoints[0] second:routedPoints[1]];
    self.context.roadSegmentData[routedPair] = [[OARoadSegmentData alloc] initWithAppMode:OAApplicationMode.PEDESTRIAN
                                                                                start:routedPair.first end:routedPair.second
                                                                               points:routedPoints segments:@[]];
    NSArray<OAWptPtPair *> *pendingPairs = self.context.getPointsToCalculate;
    XCTAssertEqual(pendingPairs.count, 2);
    XCTAssertFalse([pendingPairs containsObject:[OAWptPtPair pairWithFirst:self.original[3] second:self.original[4]]]);
    XCTAssertTrue([pendingPairs containsObject:[OAWptPtPair pairWithFirst:self.original[2] second:self.original[3]]]);
}

- (void)testUnusedRouteDataDoesNotQueueStraightPairs
{
    NSArray<OASWptPt *> *unusedPoints = @[self.original[0], self.original[7]];
    OAWptPtPair *unusedPair = [OAWptPtPair pairWithFirst:unusedPoints[0] second:unusedPoints[1]];
    self.context.roadSegmentData[unusedPair] = [[OARoadSegmentData alloc] initWithAppMode:OAApplicationMode.PEDESTRIAN
                                                                                start:unusedPair.first end:unusedPair.second
                                                                               points:unusedPoints segments:@[]];
    XCTAssertEqual(self.context.getPointsToCalculate.count, 0);
}

- (void)testWholeTrackStraightModeUndoRedoRestoresCalculationQueue
{
    [self.original[6] setProfileTypeProfileType:OAApplicationMode.PEDESTRIAN.stringKey];
    NSArray<OASWptPt *> *routedPoints = @[self.original[6], self.original[7]];
    OAWptPtPair *routedPair = [OAWptPtPair pairWithFirst:routedPoints[0] second:routedPoints[1]];
    self.context.roadSegmentData[routedPair] = [[OARoadSegmentData alloc] initWithAppMode:OAApplicationMode.PEDESTRIAN
                                                                                start:routedPair.first end:routedPair.second
                                                                               points:routedPoints segments:@[]];
    XCTAssertEqual(self.context.getPointsToCalculate.count, 6);
    [self.bridge applyMode:OAApplicationMode.DEFAULT pointIndex:0 wholeRoute:YES];
    XCTAssertEqual(self.context.getPointsToCalculate.count, 0);
    [self.bridge undo];
    XCTAssertEqual(self.context.getPointsToCalculate.count, 6);
    [self.bridge redo];
    XCTAssertEqual(self.context.getPointsToCalculate.count, 0);
}

- (void)cacheRouteForPair:(OAWptPtPair *)pair mode:(OAApplicationMode *)mode
{
    NSArray<OASWptPt *> *points = @[pair.first, pair.second];
    NSArray<OASKLatLon *> *coordinates = @[
        [[OASKLatLon alloc] initWithLatitude:pair.first.lat longitude:pair.first.lon],
        [[OASKLatLon alloc] initWithLatitude:pair.second.lat longitude:pair.second.lon]
    ];
    OASRouteSegmentResult *segment = [OASRoutePlannerFrontEnd.companion generateStraightLineSegmentAverageSpeed:[mode defaultSpeed]
                                                                                                         points:coordinates];
    self.context.roadSegmentData[pair] = [[OARoadSegmentData alloc] initWithAppMode:mode
                                                                          start:pair.first end:pair.second
                                                                         points:points segments:@[segment]];
}

- (void)testMixedSegmentExportContainsStraightAndRoutedLegs
{
    NSArray<OASWptPt *> *points = [self.original subarrayWithRange:NSMakeRange(0, 3)];
    [self.context setPoints:points];
    [points[1] setProfileTypeProfileType:OAApplicationMode.PEDESTRIAN.stringKey];
    [self cacheRouteForPair:[OAWptPtPair pairWithFirst:points[1] second:points[2]] mode:OAApplicationMode.PEDESTRIAN];
    NSArray<OAWptPtPair *> *pendingPairs = self.context.getPointsToCalculate;
    XCTAssertEqualObjects(pendingPairs, (@[[OAWptPtPair pairWithFirst:points[0] second:points[1]]]));
    for (OAWptPtPair *pair in pendingPairs)
        [self cacheRouteForPair:pair mode:OAApplicationMode.DEFAULT];

    OASGpxFile *gpx = [self.context exportGpx:@"mixed-route-test"];
    XCTAssertEqual(gpx.tracks.firstObject.segments.count, 1);
    OASTrkSegment *segment = gpx.tracks.firstObject.segments.firstObject;
    XCTAssertEqual(segment.points.count, 4);
    XCTAssertEqual(segment.routeSegments.count, 2);
    XCTAssertEqualObjects([self latitudes:segment.points], (@[@(points[0].lat), @(points[1].lat), @(points[1].lat), @(points[2].lat)]));
    for (OASWptPt *point in points)
    {
        XCTAssertGreaterThanOrEqual(point.getTrkPtIndex, 0);
        XCTAssertLessThan(point.getTrkPtIndex, segment.points.count);
    }
}

- (double)exportedDistance:(OASGpxFile *)gpx
{
    double distance = 0;
    for (OASTrack *track in gpx.tracks)
    {
        for (OASTrkSegment *segment in track.segments)
        {
            for (NSInteger index = 1; index < segment.points.count; index++)
            {
                OASWptPt *first = segment.points[index - 1];
                OASWptPt *second = segment.points[index];
                distance += [OASKMapUtils.shared getEllipsoidDistanceLat1:first.lat lon1:first.lon lat2:second.lat lon2:second.lon];
            }
        }
    }
    return distance;
}

- (void)testRouteDistanceExcludesExplicitGapsInEveryApplicationMode
{
    [self.original[3] setGap];
    double expected = [self exportedDistance:[self.context exportGpx:@"gap-distance"]];
    for (OAApplicationMode *mode in @[OAApplicationMode.DEFAULT, OAApplicationMode.PEDESTRIAN, OAApplicationMode.BICYCLE, OAApplicationMode.CAR])
    {
        self.context.appMode = mode;
        XCTAssertEqualWithAccuracy(self.context.getRouteDistance, expected, 0.001, @"%@", mode.stringKey);
    }
}

- (void)testRouteDistanceIgnoresCachedGeometryAcrossGap
{
    [self.original[3] setGap];
    double expected = [self exportedDistance:[self.context exportGpx:@"cached-gap-distance"]];
    [self cacheRouteForPair:[OAWptPtPair pairWithFirst:self.original[3] second:self.original[4]] mode:OAApplicationMode.PEDESTRIAN];
    XCTAssertEqualWithAccuracy(self.context.getRouteDistance, expected, 0.001);
}

- (void)testRouteDistanceIncludesIncomingLegAtGapEndpoint
{
    [self.context setPoints:[self.original subarrayWithRange:NSMakeRange(0, 3)]];
    [self.original[2] setGap];
    double expected = [self exportedDistance:[self.context exportGpx:@"incoming-gap-distance"]];
    [self cacheRouteForPair:[OAWptPtPair pairWithFirst:self.original[1] second:self.original[2]] mode:OAApplicationMode.PEDESTRIAN];
    XCTAssertGreaterThan(expected, 0);
    XCTAssertEqualWithAccuracy(self.context.getRouteDistance, expected, 0.001);
}

- (void)testRouteDistanceHandlesConsecutiveGapsAndSinglePointSegments
{
    [self.original[0] setGap];
    [self.original[1] setGap];
    [self.original[4] setGap];
    [self.original[7] setGap];
    OASGpxFile *gpx = [self.context exportGpx:@"multiple-gap-distance"];
    XCTAssertEqual(gpx.tracks.firstObject.segments.count, 4);
    XCTAssertEqualWithAccuracy(self.context.getRouteDistance, [self exportedDistance:gpx], 0.001);
}

- (void)testRouteDistanceExcludesGapsInBothSidesOfEditingSplit
{
    [self.original[1] setGap];
    [self.original[5] setGap];
    double expected = [self exportedDistance:[self.context exportGpx:@"editing-gap-distance"]];
    expected -= [OASKMapUtils.shared getEllipsoidDistanceLat1:self.original[3].lat lon1:self.original[3].lon
                                                       lat2:self.original[4].lat lon2:self.original[4].lon];
    [self.context splitSegments:4];
    self.context.appMode = OAApplicationMode.PEDESTRIAN;
    XCTAssertEqualWithAccuracy(self.context.getRouteDistance, expected, 0.001);
}

- (void)testMixedRouteDistanceMatchesExportWithAndWithoutGap
{
    for (BOOL gap : {NO, YES})
    {
        for (NSInteger routedStart : {0, 2})
        {
            [self.context.roadSegmentData removeAllObjects];
            for (OASWptPt *point in self.original)
                [point removeProfileType];
            [self.context setPoints:[self.original subarrayWithRange:NSMakeRange(0, 4)]];
            if (gap)
                [self.original[1] setGap];
            [self.original[routedStart] setProfileTypeProfileType:OAApplicationMode.PEDESTRIAN.stringKey];
            [self cacheRouteForPair:[OAWptPtPair pairWithFirst:self.original[routedStart] second:self.original[routedStart + 1]] mode:OAApplicationMode.PEDESTRIAN];
            for (OAWptPtPair *pair in self.context.getPointsToCalculate)
                [self cacheRouteForPair:pair mode:OAApplicationMode.DEFAULT];
            self.context.appMode = OAApplicationMode.PEDESTRIAN;
            OASGpxFile *gpx = [self.context exportGpx:@"mixed-gap-distance"];
            XCTAssertEqual(gpx.tracks.firstObject.segments.count, gap ? 2 : 1);
            XCTAssertEqualWithAccuracy(self.context.getRouteDistance, [self exportedDistance:gpx], 0.001);
        }
    }
}

- (void)testRouteDistanceRestoresGapOnUndoRedo
{
    [self.context setPoints:[self.original subarrayWithRange:NSMakeRange(0, 4)]];
    double connectedDistance = self.context.getRouteDistance;
    double gapDistance = [OASKMapUtils.shared getEllipsoidDistanceLat1:self.original[1].lat lon1:self.original[1].lon
                                                               lat2:self.original[2].lat lon2:self.original[2].lon];
    self.context.selectedPointPosition = 1;
    [self.context.commandManager execute:[[OASplitPointsCommand alloc] initWithLayer:self.layer after:YES]];
    for (NSInteger cycle = 0; cycle < 3; cycle++)
    {
        XCTAssertTrue(self.context.getPoints[1].isGap);
        XCTAssertEqualWithAccuracy(self.context.getRouteDistance, connectedDistance - gapDistance, 0.001);
        [self.bridge undo];
        XCTAssertFalse(self.context.getPoints[1].isGap);
        XCTAssertEqualWithAccuracy(self.context.getRouteDistance, connectedDistance, 0.001);
        [self.bridge redo];
    }
}

- (void)testRouteDistanceMatchesHorizontalAnalysisWithElevationAndEmptyRoute
{
    [self.context setPoints:@[]];
    XCTAssertEqual(self.context.getRouteDistance, 0);
    [self.context setPoints:@[self.original[0]]];
    XCTAssertEqual(self.context.getRouteDistance, 0);
    [self.context setPoints:@[self.original[0], self.original[1]]];
    self.original[0].ele = 100;
    self.original[1].ele = 200;
    double horizontal = [OASKMapUtils.shared getEllipsoidDistanceLat1:self.original[0].lat lon1:self.original[0].lon
                                                              lat2:self.original[1].lat lon2:self.original[1].lon];
    for (NSInteger cycle = 0; cycle < 3; cycle++)
    {
        XCTAssertEqualWithAccuracy(self.context.getRouteDistance, horizontal, 0.001);
        OASGpxFile *gpx = [self.context exportGpx:@"elevation-distance"];
        XCTAssertEqualWithAccuracy([gpx getAnalysisFileTimestamp:0].totalDistance, horizontal, 0.01);
        XCTAssertEqualWithAccuracy(gpx.tracks.firstObject.segments.firstObject.points.firstObject.ele, 100, 0.001);
        XCTAssertEqualWithAccuracy(gpx.tracks.firstObject.segments.firstObject.points.lastObject.ele, 200, 0.001);
        OAMeasurementEditingContext *reopened = [[OAPlanRouteHistoryContext alloc] init];
        reopened.gpxData = [[OAGpxData alloc] initWithFile:gpx];
        [reopened addPoints];
        self.context = reopened;
        OAWptPtPair *pair = [OAWptPtPair pairWithFirst:reopened.getPoints.firstObject second:reopened.getPoints.lastObject];
        [self cacheRouteForPair:pair mode:OAApplicationMode.DEFAULT];
    }
}

- (void)testWalkingThenStraightWithUnmatchedEndpointSurvivesRepeatedExport
{
    [self verifyUnmatchedEndpointRoundTripWithFollowingWalking:NO];
}

- (OASRouteSegmentResult *)roadFrom:(OASWptPt *)start to:(OASWptPt *)end highway:(NSString *)highway
{
    NSArray<OASKLatLon *> *points = @[
        [[OASKLatLon alloc] initWithLatitude:start.lat longitude:start.lon],
        [[OASKLatLon alloc] initWithLatitude:end.lat longitude:end.lon]
    ];
    OASRouteSegmentResult *segment = [OASRoutePlannerFrontEnd.companion generateStraightLineSegmentAverageSpeed:1.1 points:points];
    [segment.getObject.region doInitRouteEncodingRuleId:0 tags:@"highway" val:highway];
    return segment;
}

- (void)verifyRoadRecordsOnDiskWithPoints:(NSArray<OASWptPt *> *)points highways:(NSArray<NSString *> *)highways
{
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSUUID.UUID.UUIDString stringByAppendingPathExtension:@"gpx"]];
    [self addTeardownBlock:^{
        [NSFileManager.defaultManager removeItemAtPath:path error:nil];
    }];
    OASKFile *file = [[OASKFile alloc] initWithFilePath:path];
    for (NSInteger cycle = 0; cycle < 3; cycle++)
    {
        OASGpxFile *exported = [self.context exportGpx:@"road-record-round-trip"];
        XCTAssertNil([OASGpxUtilities.shared writeGpxFileFile:file gpxFile:exported]);
        OASGpxFile *loaded = [OASGpxUtilities.shared loadGpxFileFile:file];
        XCTAssertNil(loaded.error);
        OASTrkSegment *track = loaded.tracks.firstObject.segments.firstObject;
        XCTAssertEqualObjects([self coordinates:track.points], [self coordinates:points]);
        NSArray<OASRouteSegmentResult *> *records = [[[OARouteImporter alloc] initWithGpxFile:loaded] importRoute];
        XCTAssertEqual(records.count, highways.count);
        XCTAssertEqual(track.routeSegments.count, highways.count);
        for (NSInteger index = 0; index < MIN(records.count, highways.count); index++)
        {
            OASRouteSegmentResult *record = records[index];
            XCTAssertEqualObjects(record.getObject.getHighway, highways[index], @"cycle %ld record %ld", (long)cycle, (long)index);
            XCTAssertEqual(track.routeSegments[index].startTrackPointIndex.integerValue, index);
            XCTAssertEqualWithAccuracy(record.getStartPoint.latitude, points[index].lat, 0.000001);
            XCTAssertEqualWithAccuracy(record.getStartPoint.longitude, points[index].lon, 0.000001);
            XCTAssertEqualWithAccuracy(record.getEndPoint.latitude, points[index + 1].lat, 0.000001);
            XCTAssertEqualWithAccuracy(record.getEndPoint.longitude, points[index + 1].lon, 0.000001);
        }
        OAMeasurementEditingContext *reopened = [[OAPlanRouteHistoryContext alloc] init];
        reopened.gpxData = [[OAGpxData alloc] initWithFile:loaded];
        [reopened addPoints];
        self.context = reopened;
    }
}

- (void)testOffRoadApproachPrecedesFootwayRecordOnDisk
{
    OASWptPt *start = self.original[0];
    OASWptPt *roadStart = self.original[1];
    OASWptPt *end = self.original[2];
    [start setProfileTypeProfileType:OAApplicationMode.PEDESTRIAN.stringKey];
    [self.context setPoints:@[start, end]];
    OAWptPtPair *pair = [OAWptPtPair pairWithFirst:start second:end];
    self.context.roadSegmentData[pair] = [[OARoadSegmentData alloc] initWithAppMode:OAApplicationMode.PEDESTRIAN
                                                                          start:start end:end
                                                                         points:@[start, roadStart, end]
                                                                       segments:@[[self roadFrom:roadStart to:end highway:@"footway"]]];
    [self verifyRoadRecordsOnDiskWithPoints:@[start, roadStart, end] highways:@[@"highway_unmatched", @"footway"]];
}

- (void)testFinalPairRetainsBothRoadRecordsOnDisk
{
    OASWptPt *start = self.original[0];
    OASWptPt *middle = self.original[1];
    OASWptPt *end = self.original[2];
    [start setProfileTypeProfileType:OAApplicationMode.PEDESTRIAN.stringKey];
    [self.context setPoints:@[start, end]];
    OAWptPtPair *pair = [OAWptPtPair pairWithFirst:start second:end];
    self.context.roadSegmentData[pair] = [[OARoadSegmentData alloc] initWithAppMode:OAApplicationMode.PEDESTRIAN
                                                                          start:start end:end
                                                                         points:@[start, middle, end]
                                                                       segments:@[[self roadFrom:start to:middle highway:@"residential"],
                                                                                  [self roadFrom:middle to:end highway:@"footway"]]];
    [self verifyRoadRecordsOnDiskWithPoints:@[start, middle, end] highways:@[@"residential", @"footway"]];
}

- (void)testOffRoadApproachAndEndingSurroundFootwayRecordOnDisk
{
    NSArray<OASWptPt *> *points = [self.original subarrayWithRange:NSMakeRange(0, 4)];
    [points.firstObject setProfileTypeProfileType:OAApplicationMode.PEDESTRIAN.stringKey];
    [self.context setPoints:@[points.firstObject, points.lastObject]];
    OAWptPtPair *pair = [OAWptPtPair pairWithFirst:points.firstObject second:points.lastObject];
    self.context.roadSegmentData[pair] = [[OARoadSegmentData alloc] initWithAppMode:OAApplicationMode.PEDESTRIAN
                                                                          start:pair.first end:pair.second points:points
                                                                       segments:@[[self roadFrom:points[1] to:points[2] highway:@"footway"]]];
    [self verifyRoadRecordsOnDiskWithPoints:points highways:@[@"highway_unmatched", @"footway", @"highway_unmatched"]];
}

- (void)testUnmatchedGeometryBetweenRoadRecordsOnDisk
{
    NSArray<OASWptPt *> *points = [self.original subarrayWithRange:NSMakeRange(0, 4)];
    [points.firstObject setProfileTypeProfileType:OAApplicationMode.PEDESTRIAN.stringKey];
    [self.context setPoints:@[points.firstObject, points.lastObject]];
    OAWptPtPair *pair = [OAWptPtPair pairWithFirst:points.firstObject second:points.lastObject];
    self.context.roadSegmentData[pair] = [[OARoadSegmentData alloc] initWithAppMode:OAApplicationMode.PEDESTRIAN
                                                                          start:pair.first end:pair.second points:points
                                                                       segments:@[[self roadFrom:points[0] to:points[1] highway:@"residential"],
                                                                                  [self roadFrom:points[2] to:points[3] highway:@"footway"]]];
    [self verifyRoadRecordsOnDiskWithPoints:points highways:@[@"residential", @"highway_unmatched", @"footway"]];
}

- (void)testReversedFootwayRecordFollowsOffRoadApproachOnDisk
{
    NSArray<OASWptPt *> *points = [self.original subarrayWithRange:NSMakeRange(0, 3)];
    [points.firstObject setProfileTypeProfileType:OAApplicationMode.PEDESTRIAN.stringKey];
    [self.context setPoints:@[points.firstObject, points.lastObject]];
    OASRouteSegmentResult *road = [self roadFrom:points[2] to:points[1] highway:@"footway"];
    [road setStartPointIndexStartPointIndex:1];
    [road setEndPointIndexEndPointIndex:0];
    OAWptPtPair *pair = [OAWptPtPair pairWithFirst:points.firstObject second:points.lastObject];
    self.context.roadSegmentData[pair] = [[OARoadSegmentData alloc] initWithAppMode:OAApplicationMode.PEDESTRIAN
                                                                          start:pair.first end:pair.second points:points segments:@[road]];
    [self verifyRoadRecordsOnDiskWithPoints:points highways:@[@"highway_unmatched", @"footway"]];
}

- (void)testWalkingThenStraightThenWalkingPreservesImportedSegmentBoundaries
{
    [self verifyUnmatchedEndpointRoundTripWithFollowingWalking:YES];
}

- (NSArray<NSArray<NSNumber *> *> *)coordinates:(NSArray<OASWptPt *> *)points
{
    NSMutableArray *coordinates = [NSMutableArray arrayWithCapacity:points.count];
    for (OASWptPt *point in points)
        [coordinates addObject:@[@(point.lat), @(point.lon)]];
    return coordinates;
}

- (void)verifyUnmatchedEndpointRoundTripWithFollowingWalking:(BOOL)followingWalking
{
    OASWptPt *start = self.original[0];
    OASWptPt *roadEnd = self.original[1];
    OASWptPt *destination = self.original[2];
    OASWptPt *straightEnd = self.original[3];
    [start setProfileTypeProfileType:OAApplicationMode.PEDESTRIAN.stringKey];
    [self.context setPoints:@[start, destination, straightEnd]];
    OAWptPtPair *walkingPair = [OAWptPtPair pairWithFirst:start second:destination];
    NSArray<OASKLatLon *> *roadCoordinates = @[
        [[OASKLatLon alloc] initWithLatitude:start.lat longitude:start.lon],
        [[OASKLatLon alloc] initWithLatitude:roadEnd.lat longitude:roadEnd.lon]
    ];
    OASRouteSegmentResult *road = [OASRoutePlannerFrontEnd.companion generateStraightLineSegmentAverageSpeed:1.1 points:roadCoordinates];
    self.context.roadSegmentData[walkingPair] = [[OARoadSegmentData alloc] initWithAppMode:OAApplicationMode.PEDESTRIAN
                                                                                  start:start end:destination
                                                                                 points:@[start, roadEnd, destination] segments:@[road]];
    [self cacheRouteForPair:[OAWptPtPair pairWithFirst:destination second:straightEnd] mode:OAApplicationMode.DEFAULT];
    NSMutableArray<OASWptPt *> *expectedPoints = [@[start, roadEnd, destination, destination, straightEnd] mutableCopy];
    NSMutableArray<NSNumber *> *expectedStarts = [@[@0, @1, @3] mutableCopy];
    if (followingWalking)
    {
        OASWptPt *walkingEnd = self.original[4];
        [straightEnd setProfileTypeProfileType:OAApplicationMode.PEDESTRIAN.stringKey];
        [self.context setPoints:@[start, destination, straightEnd, walkingEnd]];
        [self cacheRouteForPair:[OAWptPtPair pairWithFirst:straightEnd second:walkingEnd] mode:OAApplicationMode.PEDESTRIAN];
        [expectedPoints addObjectsFromArray:@[straightEnd, walkingEnd]];
        [expectedStarts addObject:@5];
    }
    OASGpxFile *gpx = [self.context exportGpx:@"walking-straight-round-trip"];
    NSArray *expectedCoordinates = [self coordinates:expectedPoints];
    double expectedDistance = self.context.getRouteDistance;
    for (NSInteger cycle = 0; cycle < 3; cycle++)
    {
        OASTrkSegment *track = gpx.tracks.firstObject.segments.firstObject;
        XCTAssertEqualObjects([self coordinates:track.points], expectedCoordinates);
        XCTAssertEqual(track.routeSegments.count, expectedStarts.count);
        NSArray<OASRouteSegmentResult *> *imported = [[[OARouteImporter alloc] initWithGpxFile:gpx] importRoute];
        XCTAssertEqual(imported.count, expectedStarts.count);
        for (NSInteger index = 0; index < MIN(imported.count, expectedStarts.count); index++)
        {
            NSInteger startIndex = expectedStarts[index].integerValue;
            XCTAssertEqual(track.routeSegments[index].startTrackPointIndex.integerValue, startIndex);
            OASRouteSegmentResult *segment = imported[index];
            XCTAssertEqual(abs([segment getEndPointIndex] - [segment getStartPointIndex]), 1);
            OASKLatLon *first = [segment getStartPoint];
            OASKLatLon *last = [segment getEndPoint];
            XCTAssertEqualWithAccuracy(first.latitude, expectedPoints[startIndex].lat, 0.000001);
            XCTAssertEqualWithAccuracy(first.longitude, expectedPoints[startIndex].lon, 0.000001);
            XCTAssertEqualWithAccuracy(last.latitude, expectedPoints[startIndex + 1].lat, 0.000001);
            XCTAssertEqualWithAccuracy(last.longitude, expectedPoints[startIndex + 1].lon, 0.000001);
        }
        OAMeasurementEditingContext *reopened = [[OAPlanRouteHistoryContext alloc] init];
        reopened.gpxData = [[OAGpxData alloc] initWithFile:gpx];
        [reopened addPoints];
        XCTAssertEqualWithAccuracy(reopened.getRouteDistance, expectedDistance, 0.001);
        gpx = [reopened exportGpx:@"walking-straight-round-trip"];
        XCTAssertEqualObjects([self coordinates:gpx.tracks.firstObject.segments.firstObject.points], expectedCoordinates);
        XCTAssertEqualWithAccuracy([self exportedDistance:gpx], expectedDistance, 0.001);
    }
}

- (void)testCachedGeometryWithoutRoutingMetadataSurvivesRepeatedExport
{
    [self.context setPoints:@[self.original[0], self.original[2]]];
    OAWptPtPair *pair = [OAWptPtPair pairWithFirst:self.original[0] second:self.original[2]];
    self.context.roadSegmentData[pair] = [[OARoadSegmentData alloc] initWithAppMode:OAApplicationMode.PEDESTRIAN
                                                                          start:pair.first end:pair.second
                                                                         points:@[self.original[0], self.original[1], self.original[2]] segments:@[]];
    NSArray *expected = [self coordinates:[self.original subarrayWithRange:NSMakeRange(0, 3)]];
    double expectedDistance = self.context.getRouteDistance;
    for (NSInteger cycle = 0; cycle < 3; cycle++)
    {
        OASGpxFile *gpx = [self.context exportGpx:@"geometry-without-metadata"];
        XCTAssertEqualObjects([self coordinates:gpx.tracks.firstObject.segments.firstObject.points], expected);
        XCTAssertEqualWithAccuracy([self exportedDistance:gpx], expectedDistance, 0.001);
        OAMeasurementEditingContext *reopened = [[OAPlanRouteHistoryContext alloc] init];
        reopened.gpxData = [[OAGpxData alloc] initWithFile:gpx];
        [reopened addPoints];
        XCTAssertEqualWithAccuracy(reopened.getRouteDistance, expectedDistance, 0.001);
        self.context = reopened;
    }
}

- (void)testPartialCachePreservesUncachedLegsBeforeAndAfterCachedGeometry
{
    for (NSInteger cachedIndex = 0; cachedIndex < 3; cachedIndex++)
    {
        [self.context.roadSegmentData removeAllObjects];
        NSArray<OASWptPt *> *points = @[self.original[0], self.original[2], self.original[4], self.original[6]];
        [self.context setPoints:points];
        OAWptPtPair *pair = [OAWptPtPair pairWithFirst:points[cachedIndex] second:points[cachedIndex + 1]];
        self.context.roadSegmentData[pair] = [[OARoadSegmentData alloc] initWithAppMode:OAApplicationMode.PEDESTRIAN
                                                                              start:pair.first end:pair.second
                                                                             points:@[pair.first, self.original[cachedIndex * 2 + 1], pair.second] segments:@[]];
        NSMutableArray *expected = [NSMutableArray array];
        for (NSInteger index = 0; index < 3; index++)
        {
            [expected addObject:points[index]];
            if (index == cachedIndex)
                [expected addObject:self.original[index * 2 + 1]];
            [expected addObject:points[index + 1]];
        }
        OASGpxFile *gpx = [self.context exportGpx:@"partial-cache"];
        XCTAssertEqualObjects([self coordinates:gpx.tracks.firstObject.segments.firstObject.points], [self coordinates:expected]);
        XCTAssertEqualWithAccuracy([self exportedDistance:gpx], self.context.getRouteDistance, 0.001);
        OAMeasurementEditingContext *reopened = [[OAPlanRouteHistoryContext alloc] init];
        reopened.gpxData = [[OAGpxData alloc] initWithFile:gpx];
        [reopened addPoints];
        XCTAssertEqual(reopened.getPoints.count, points.count);
        XCTAssertEqualWithAccuracy(reopened.getRouteDistance, self.context.getRouteDistance, 0.001);
        XCTAssertEqualObjects([self coordinates:[reopened exportGpx:@"partial-cache-reopened"].tracks.firstObject.segments.firstObject.points], [self coordinates:expected]);
    }
}

- (void)testInvalidImportedRoutingMetadataRetainsUsableGeometry
{
    [self.context setPoints:@[self.original[0], self.original[2]]];
    OAWptPtPair *pair = [OAWptPtPair pairWithFirst:self.original[0] second:self.original[2]];
    self.context.roadSegmentData[pair] = [[OARoadSegmentData alloc] initWithAppMode:OAApplicationMode.PEDESTRIAN
                                                                          start:pair.first end:pair.second
                                                                         points:@[self.original[0], self.original[1], self.original[2]] segments:@[]];
    OASGpxFile *gpx = [self.context exportGpx:@"invalid-routing-metadata"];
    OASTrkSegment *segment = gpx.tracks.firstObject.segments.firstObject;
    XCTAssertEqual(segment.routeSegments.count, 1);
    segment.routeSegments.firstObject.length = @"999";
    OAMeasurementEditingContext *reopened = [[OAPlanRouteHistoryContext alloc] init];
    reopened.gpxData = [[OAGpxData alloc] initWithFile:gpx];
    [reopened addPoints];
    XCTAssertEqual(reopened.orderedRoadSegmentData.count, 1);
    XCTAssertEqual(reopened.orderedRoadSegmentData.firstObject.segments.count, 0);
    OASGpxFile *resaved = [reopened exportGpx:@"invalid-routing-metadata-resaved"];
    XCTAssertEqualObjects([self coordinates:resaved.tracks.firstObject.segments.firstObject.points], [self coordinates:segment.points]);
}

- (void)testCachedGeometryRangeExportKeepsEndpointIndexInsideTrack
{
    [self.context setPoints:[self.original subarrayWithRange:NSMakeRange(0, 3)]];
    [self cacheRouteForPair:[OAWptPtPair pairWithFirst:self.original[0] second:self.original[1]] mode:OAApplicationMode.PEDESTRIAN];
    [self.original[0] setTrkPtIndexIndex:7];
    [self.original[1] setTrkPtIndexIndex:9];
    OASGpxFile *gpx = [self.context exportGpx:@"cached-range" startPointIndex:0 endPointIndex:1];
    NSArray *expectedCoordinates = [self coordinates:@[self.original[0], self.original[1]]];
    XCTAssertEqualObjects([self coordinates:gpx.tracks.firstObject.segments.firstObject.points], expectedCoordinates);
    NSArray<OASWptPt *> *routePoints = [gpx getRoutePointsRouteIndex:0];
    XCTAssertEqual(routePoints.count, 2);
    XCTAssertEqual(routePoints.firstObject.getTrkPtIndex, 0);
    XCTAssertEqual(routePoints.lastObject.getTrkPtIndex, 1);
    XCTAssertEqual(self.original[0].getTrkPtIndex, 7);
    XCTAssertEqual(self.original[1].getTrkPtIndex, 9);
}

- (void)testRouteDistanceMatchesSavedTrackAnalysis
{
    [self.original[3] setGap];
    [self cacheRouteForPair:[OAWptPtPair pairWithFirst:self.original[5] second:self.original[6]] mode:OAApplicationMode.PEDESTRIAN];
    for (OAWptPtPair *pair in self.context.getPointsToCalculate)
        [self cacheRouteForPair:pair mode:OAApplicationMode.DEFAULT];
    OASGpxFile *gpx = [self.context exportGpx:@"saved-analysis-distance"];
    XCTAssertEqualWithAccuracy(self.context.getRouteDistance, [gpx getAnalysisFileTimestamp:0].totalDistance, 0.01);
}

- (void)testIndependentRecordedSegmentPreservesMetadataOnExport
{
    NSArray<OASWptPt *> *points = [self.original subarrayWithRange:NSMakeRange(0, 4)];
    [self.context setPoints:points];
    for (NSInteger routedSegmentIndex = 0; routedSegmentIndex < 2; routedSegmentIndex++)
    {
        [self.context.roadSegmentData removeAllObjects];
        for (OASWptPt *point in points)
            [point removeProfileType];
        [points[1] setGap];
        NSInteger routedStart = routedSegmentIndex * 2;
        NSInteger recordedStart = (1 - routedSegmentIndex) * 2;
        [points[routedStart] setProfileTypeProfileType:OAApplicationMode.PEDESTRIAN.stringKey];
        points[recordedStart].time = 1700000000000;
        points[recordedStart + 1].time = 1700000060000;
        points[recordedStart].speed = 1.5;
        points[recordedStart + 1].speed = 2.5;
        [self cacheRouteForPair:[OAWptPtPair pairWithFirst:points[routedStart] second:points[routedStart + 1]] mode:OAApplicationMode.PEDESTRIAN];
        XCTAssertEqual(self.context.getPointsToCalculate.count, 0);

        OASGpxFile *gpx = [self.context exportGpx:@"recorded-segment-test"];
        XCTAssertEqual(gpx.tracks.firstObject.segments.count, 2);
        OASTrkSegment *recordedSegment = gpx.tracks.firstObject.segments[1 - routedSegmentIndex];
        XCTAssertEqual(recordedSegment.points.count, 2);
        XCTAssertEqual(recordedSegment.points.firstObject.time, 1700000000000);
        XCTAssertEqual(recordedSegment.points.lastObject.time, 1700000060000);
        XCTAssertEqualWithAccuracy(recordedSegment.points.firstObject.speed, 1.5, DBL_EPSILON);
        XCTAssertEqualWithAccuracy(recordedSegment.points.lastObject.speed, 2.5, DBL_EPSILON);
        XCTAssertEqualObjects([self latitudes:recordedSegment.points], [self latitudes:[points subarrayWithRange:NSMakeRange(recordedStart, 2)]]);
    }
}

- (void)testStartNewSegmentProfileAndGapShareOneHistoryEntry
{
    [self.bridge startNewSegmentWithMode:OAApplicationMode.BICYCLE];
    XCTAssertTrue(self.context.getPoints.lastObject.isGap);
    XCTAssertEqual(self.context.appMode, OAApplicationMode.BICYCLE);
    for (NSInteger cycle = 0; cycle < 3; cycle++)
    {
        [self.bridge undo];
        XCTAssertFalse(self.context.getPoints.lastObject.isGap);
        XCTAssertEqual(self.context.appMode, OAApplicationMode.DEFAULT);
        XCTAssertFalse(self.context.commandManager.canUndo);
        [self.bridge redo];
        XCTAssertTrue(self.context.getPoints.lastObject.isGap);
        XCTAssertEqual(self.context.appMode, OAApplicationMode.BICYCLE);
    }
    [self addPointNumber:0];
    [self addPointNumber:1];
    XCTAssertTrue(self.context.getPoints[7].isGap);
    XCTAssertEqualObjects(self.context.getPoints[8].getProfileType, OAApplicationMode.BICYCLE.stringKey);
    XCTAssertEqualObjects(self.context.getPoints[9].getProfileType, OAApplicationMode.BICYCLE.stringKey);
    [self.bridge undo];
    [self.bridge undo];
    [self.bridge undo];
    XCTAssertFalse(self.context.getPoints.lastObject.isGap);
    XCTAssertEqual(self.context.appMode, OAApplicationMode.DEFAULT);
    [self.bridge redo];
    [self.bridge redo];
    [self.bridge redo];
    XCTAssertTrue(self.context.getPoints[7].isGap);
    XCTAssertEqualObjects(self.context.getPoints.lastObject.getProfileType, OAApplicationMode.BICYCLE.stringKey);
}

- (void)testNewSegmentRejectsAlreadyPendingSegment
{
    [self.bridge startNewSegmentWithMode:OAApplicationMode.BICYCLE];
    XCTAssertFalse(self.bridge.isAddNewSegmentAllowed);
    [self.bridge startNewSegmentWithMode:OAApplicationMode.CAR];
    XCTAssertEqual(self.context.appMode, OAApplicationMode.BICYCLE);
    [self.bridge undo];
    XCTAssertFalse(self.context.getPoints.lastObject.isGap);
    XCTAssertFalse(self.context.commandManager.canUndo);
    XCTAssertTrue(self.bridge.isAddNewSegmentAllowed);
}

- (void)testContinuePendingSegmentPreservesGap
{
    [self.bridge startNewSegmentWithMode:OAApplicationMode.BICYCLE];
    [self.bridge applyMode:OAApplicationMode.DEFAULT pointIndex:7 wholeRoute:NO];
    XCTAssertTrue(self.context.getPoints.lastObject.isGap);
    XCTAssertEqual(self.context.appMode, OAApplicationMode.DEFAULT);
    [self.bridge undo];
    XCTAssertTrue(self.context.getPoints.lastObject.isGap);
    XCTAssertEqual(self.context.appMode, OAApplicationMode.BICYCLE);
    [self.bridge redo];
    [self addPointNumber:0];
    XCTAssertTrue(self.context.getPoints[7].isGap);
    XCTAssertFalse(self.context.getPoints.lastObject.hasProfile);
}

- (void)testSingleRouteTypeOnlyChangesSelectedSegment
{
    [self.original[1] setProfileTypeProfileType:OAApplicationMode.BICYCLE.stringKey];
    [self.original[3] setGap];
    [self.original[4] setProfileTypeProfileType:OAApplicationMode.CAR.stringKey];
    [self.context updateSegmentsForSnap];
    [self.bridge applyMode:OAApplicationMode.DEFAULT pointIndexes:@[@0, @1, @2, @3]];
    XCTAssertFalse(self.original[1].hasProfile);
    XCTAssertTrue(self.original[3].isGap);
    XCTAssertEqualObjects(self.original[4].getProfileType, OAApplicationMode.CAR.stringKey);
    [self.bridge undo];
    XCTAssertEqualObjects(self.original[1].getProfileType, OAApplicationMode.BICYCLE.stringKey);
    XCTAssertFalse(self.context.commandManager.canUndo);
    [self.bridge redo];
    XCTAssertFalse(self.original[1].hasProfile);
    XCTAssertTrue(self.original[3].isGap);
}

- (void)testNewSegmentRejectsEmptyAndSinglePointTrack
{
    [self.context clearPoints];
    [self.context updateSegmentsForSnap];
    [self.bridge startNewSegmentWithMode:OAApplicationMode.BICYCLE];
    XCTAssertFalse(self.context.commandManager.canUndo);
    [self.context addPoint:self.original.firstObject];
    [self.bridge startNewSegmentWithMode:OAApplicationMode.BICYCLE];
    XCTAssertFalse(self.context.commandManager.canUndo);
    XCTAssertFalse(self.context.getPoints.lastObject.isGap);
}

- (void)testChangingEarlierSegmentPreservesPendingSegmentProfile
{
    [self.original[3] setGap];
    [self.context updateSegmentsForSnap];
    [self.bridge startNewSegmentWithMode:OAApplicationMode.BICYCLE];
    [self.bridge applyMode:OAApplicationMode.DEFAULT pointIndexes:@[@0, @1, @2, @3]];
    XCTAssertTrue(self.context.getPoints.lastObject.isGap);
    XCTAssertEqual(self.context.appMode, OAApplicationMode.BICYCLE);
    [self.bridge undo];
    XCTAssertEqual(self.context.appMode, OAApplicationMode.BICYCLE);
    [self.bridge redo];
    [self addPointNumber:0];
    XCTAssertEqualObjects(self.context.getPoints.lastObject.getProfileType, OAApplicationMode.BICYCLE.stringKey);
}

- (void)verifyEditingBeforePendingSegmentWithPointIndexes:(NSArray<NSNumber *> *)pointIndexes
{
    for (NSInteger index = 4; index < self.original.count; index++)
        [self.original[index] setProfileTypeProfileType:OAApplicationMode.PEDESTRIAN.stringKey];
    [self.context updateSegmentsForSnap];
    [self.bridge startNewSegmentWithMode:OAApplicationMode.BICYCLE];
    [self.bridge applyMode:OAApplicationMode.CAR pointIndexes:pointIndexes];
    XCTAssertTrue(self.original.lastObject.isGap);
    XCTAssertEqual(self.context.appMode, OAApplicationMode.BICYCLE);
    for (NSNumber *indexNumber in pointIndexes)
    {
        NSInteger index = indexNumber.integerValue;
        if (index < 7)
            XCTAssertEqualObjects(self.original[index].getProfileType, OAApplicationMode.CAR.stringKey);
    }
    for (NSInteger cycle = 0; cycle < 3; cycle++)
    {
        [self.bridge undo];
        XCTAssertTrue(self.original.lastObject.isGap);
        XCTAssertEqual(self.context.appMode, OAApplicationMode.BICYCLE);
        for (NSInteger index = 0; index < 4; index++)
            XCTAssertFalse(self.original[index].hasProfile);
        for (NSInteger index = 4; index < 7; index++)
            XCTAssertEqualObjects(self.original[index].getProfileType, OAApplicationMode.PEDESTRIAN.stringKey);
        [self.bridge redo];
        XCTAssertTrue(self.original.lastObject.isGap);
        XCTAssertEqual(self.context.appMode, OAApplicationMode.BICYCLE);
        XCTAssertEqualObjects(self.original[6].getProfileType, OAApplicationMode.CAR.stringKey);
    }
    [self addPointNumber:0];
    [self addPointNumber:1];
    XCTAssertTrue(self.context.getPoints[7].isGap);
    XCTAssertEqualObjects(self.context.getPoints[8].getProfileType, OAApplicationMode.BICYCLE.stringKey);
    XCTAssertEqualObjects(self.context.getPoints[9].getProfileType, OAApplicationMode.BICYCLE.stringKey);
}

- (void)testChangingLastSectionPreservesPendingSegmentProfile
{
    [self verifyEditingBeforePendingSegmentWithPointIndexes:@[@4, @5, @6, @7]];
    for (NSInteger index = 0; index < 4; index++)
        XCTAssertFalse(self.original[index].hasProfile);
}

- (void)testChangingLastWholeSegmentPreservesPendingSegmentProfile
{
    [self verifyEditingBeforePendingSegmentWithPointIndexes:@[@0, @1, @2, @3, @4, @5, @6, @7]];
}

- (void)testChangingExistingLegPreservesPendingSegmentProfile
{
    [self.bridge startNewSegmentWithMode:OAApplicationMode.BICYCLE];
    [self.bridge applyMode:OAApplicationMode.CAR pointIndex:5 wholeRoute:NO];
    XCTAssertEqualObjects(self.original[5].getProfileType, OAApplicationMode.CAR.stringKey);
    XCTAssertEqual(self.context.appMode, OAApplicationMode.BICYCLE);
    [self.bridge undo];
    XCTAssertFalse(self.original[5].hasProfile);
    XCTAssertEqual(self.context.appMode, OAApplicationMode.BICYCLE);
    [self.bridge redo];
    XCTAssertEqual(self.context.appMode, OAApplicationMode.BICYCLE);
    [self addPointNumber:0];
    XCTAssertTrue(self.context.getPoints[7].isGap);
    XCTAssertEqualObjects(self.context.getPoints.lastObject.getProfileType, OAApplicationMode.BICYCLE.stringKey);
}

- (void)testChangingWholeRouteUpdatesPendingSegmentProfile
{
    [self.bridge startNewSegmentWithMode:OAApplicationMode.BICYCLE];
    [self.bridge applyMode:OAApplicationMode.CAR pointIndex:0 wholeRoute:YES];
    XCTAssertTrue(self.original.lastObject.isGap);
    XCTAssertEqual(self.context.appMode, OAApplicationMode.CAR);
    for (NSInteger index = 0; index < 7; index++)
        XCTAssertEqualObjects(self.original[index].getProfileType, OAApplicationMode.CAR.stringKey);
    [self.bridge undo];
    XCTAssertTrue(self.original.lastObject.isGap);
    XCTAssertEqual(self.context.appMode, OAApplicationMode.BICYCLE);
    for (NSInteger index = 0; index < 7; index++)
        XCTAssertFalse(self.original[index].hasProfile);
    [self.bridge redo];
    XCTAssertEqual(self.context.appMode, OAApplicationMode.CAR);
    [self addPointNumber:0];
    XCTAssertTrue(self.context.getPoints[7].isGap);
    XCTAssertEqualObjects(self.context.getPoints.lastObject.getProfileType, OAApplicationMode.CAR.stringKey);
}

- (void)testTrimBeforeRedoMatchesInitialExecution
{
    [self.bridge trimBeforeIndex:4];
    NSArray *expected = [self latitudes:self.context.getAllPoints];
    [self.bridge undo];
    [self assertFinishedPoints:[self latitudes:self.original]];
    [self.bridge redo];
    [self assertFinishedPoints:expected];
}

- (void)testTrimAfterRedoMatchesInitialExecution
{
    [self.bridge trimAfterIndex:3];
    NSArray *expected = [self latitudes:self.context.getAllPoints];
    for (NSInteger i = 0; i < 3; i++)
    {
        [self.bridge undo];
        [self assertFinishedPoints:[self latitudes:self.original]];
        [self.bridge redo];
        [self assertFinishedPoints:expected];
    }
}

- (void)verifyTrimAddHistoryWithCount:(NSInteger)count
{
    [self.bridge trimBeforeIndex:4];
    NSArray *trimmed = [self latitudes:self.context.getAllPoints];
    for (NSInteger i = 0; i < count; i++)
        [self addPointNumber:i];
    NSArray *added = [self latitudes:self.context.getAllPoints];
    for (NSInteger i = 0; i < count + 1; i++)
        [self.bridge undo];
    [self assertFinishedPoints:[self latitudes:self.original]];
    for (NSInteger i = 0; i < count + 1; i++)
        [self.bridge redo];
    [self assertFinishedPoints:added];
    XCTAssertNoThrow([self.bridge undo]);
    if (count == 1)
        [self assertFinishedPoints:trimmed];
}

- (void)testTrimAddRedoThenUndoOnePoint
{
    [self verifyTrimAddHistoryWithCount:1];
}

- (void)testTrimAddRedoThenUndoThreePoints
{
    [self verifyTrimAddHistoryWithCount:3];
}

- (void)testTwoTrimsRepeatedHistoryPreservesSecondSnapshot
{
    [self.bridge trimBeforeIndex:2];
    NSArray *first = [self latitudes:self.context.getAllPoints];
    [self.bridge trimBeforeIndex:2];
    NSArray *second = [self latitudes:self.context.getAllPoints];
    [self.bridge undo];
    [self assertFinishedPoints:first];
    [self.bridge undo];
    [self.bridge redo];
    [self.bridge redo];
    [self.bridge undo];
    [self assertFinishedPoints:first];
    XCTAssertNoThrow([self.bridge redo]);
    [self assertFinishedPoints:second];
}

- (void)testTrimDuringSplitPreservesAllPointsForUndo
{
    [self.context splitSegments:4];
    [self.bridge trimBeforeIndex:2];
    [self.bridge undo];
    XCTAssertEqualObjects([self latitudes:self.context.getAllPoints], [self latitudes:self.original]);
}

- (void)testRoadGeometrySurvivesTrimUndoAndRepeatedCycles
{
    NSArray<OASWptPt *> *points = @[self.original[0], self.original[1]];
    OAWptPtPair *pair = [OAWptPtPair pairWithFirst:points[0] second:points[1]];
    OARoadSegmentData *data = [[OARoadSegmentData alloc] initWithAppMode:OAApplicationMode.DEFAULT
                                                               start:points[0] end:points[1] points:points segments:{}];
    self.context.roadSegmentData[pair] = data;
    [self.bridge trimBeforeIndex:4];
    for (NSInteger i = 0; i < 3; i++)
    {
        [self.bridge undo];
        XCTAssertEqual(self.context.roadSegmentData.count, 1);
        XCTAssertEqualObjects([self latitudes:self.context.roadSegmentData[pair].gpxPoints], [self latitudes:points]);
        [self.bridge redo];
    }
}

- (void)testClearAllUndoRestoresRoadGeometry
{
    NSArray<OASWptPt *> *points = @[self.original[0], self.original[1]];
    OAWptPtPair *pair = [OAWptPtPair pairWithFirst:points[0] second:points[1]];
    self.context.roadSegmentData[pair] = [[OARoadSegmentData alloc] initWithAppMode:OAApplicationMode.DEFAULT
                                                                          start:points[0] end:points[1] points:points segments:{}];
    [self.bridge clearAllPoints];
    [self.bridge undo];
    XCTAssertNotNil(self.context.roadSegmentData[pair]);
    [self assertFinishedPoints:[self latitudes:self.original]];
}

- (void)testExportAfterRedoTrimContainsRemainingTrack
{
    [self.bridge trimBeforeIndex:4];
    [self.bridge undo];
    [self.bridge redo];
    OASGpxFile *gpx = [self.context exportGpx:@"history-test"];
    XCTAssertNotNil(gpx);
    XCTAssertTrue(gpx.hasTrkPt);
}

- (void)testNewActionAfterUndoClearsRedo
{
    [self addPointNumber:0];
    [self.bridge undo];
    XCTAssertTrue(self.context.commandManager.canRedo);
    [self addPointNumber:1];
    XCTAssertFalse(self.context.commandManager.canRedo);
    [self.bridge undo];
    [self assertFinishedPoints:[self latitudes:self.original]];
}

- (void)testOrdinaryInsertionKeepsSuffixUntilFinished
{
    [self.context splitSegments:3];
    self.context.addPointMode = EOAAddPointModeBefore;
    [self addPointNumber:0];
    [self addPointNumber:1];
    XCTAssertEqual(self.context.getAfterPoints.count, 5);
    [self.bridge cancelPointEdit];
    NSMutableArray *expected = [[self latitudes:[self.original subarrayWithRange:NSMakeRange(0, 3)]] mutableCopy];
    [expected addObjectsFromArray:@[@51, @(51 + 0.001)]];
    [expected addObjectsFromArray:[self latitudes:[self.original subarrayWithRange:NSMakeRange(3, 5)]]];
    [self assertFinishedPoints:expected];
}

- (void)testRendererRemovesLinesAfterJoiningEditingHalves
{
    OAMeasurementToolLayer *renderLayer = [[OAMeasurementToolLayer alloc] init];
    renderLayer.editingCtx = self.context;
    [renderLayer prepareRouteLinesForTesting];
    [self.context splitSegments:4];
    [renderLayer drawRouteSegments];
    XCTAssertEqual(renderLayer.routeLineCountForTesting, 2);
    [self.context splitSegments:8];
    [renderLayer drawRouteSegments];
    XCTAssertEqual(renderLayer.routeLineCountForTesting, 1);
    [self.context clearSegments];
    [renderLayer drawRouteSegments];
    XCTAssertEqual(renderLayer.routeLineCountForTesting, 0);
}

- (void)testDeletingGapEndpointUndoRestoresOnlyOriginalGap
{
    [self.original[3] setGap];
    [self.context updateSegmentsForSnap];
    [self.bridge deletePointAtIndex:3];
    [self.bridge undo];
    XCTAssertFalse(self.context.getPoints[2].isGap);
    XCTAssertTrue(self.context.getPoints[3].isGap);
    [self assertFinishedPoints:[self latitudes:self.original]];
}

- (void)verifyDeletionHistoryWithOriginalPoints:(NSArray<NSNumber *> *)originalPoints
                                      profiles:(NSArray<NSString *> *)originalProfiles
                                       appMode:(OAApplicationMode *)originalMode
{
    NSArray *deletedPoints = [self latitudes:self.context.getPoints];
    NSArray *deletedProfiles = [self profiles:self.context.getPoints];
    OAApplicationMode *deletedMode = self.context.appMode;
    for (NSInteger cycle = 0; cycle < 3; cycle++)
    {
        [self.bridge undo];
        [self assertFinishedPoints:originalPoints];
        XCTAssertEqualObjects([self profiles:self.context.getPoints], originalProfiles);
        XCTAssertEqual(self.context.appMode, originalMode);
        XCTAssertFalse(self.context.commandManager.canUndo);
        [self.bridge redo];
        [self assertFinishedPoints:deletedPoints];
        XCTAssertEqualObjects([self profiles:self.context.getPoints], deletedProfiles);
        XCTAssertEqual(self.context.appMode, deletedMode);
    }
}

- (void)testDeletingMiddleProfileGroupExtendsPreviousGroup
{
    [self prepareThreeProfileRoute];
    NSArray *originalPoints = [self latitudes:self.context.getPoints];
    NSArray *originalProfiles = [self profiles:self.context.getPoints];
    [self.bridge deleteSegmentWithPointIndexes:@[@2, @3]];
    [self assertFinishedPoints:@[originalPoints[0], originalPoints[1], originalPoints[4], originalPoints[5]]];
    XCTAssertEqualObjects([self profiles:self.context.getPoints], (@[@"", @"", OAApplicationMode.PEDESTRIAN.stringKey, OAApplicationMode.CAR.stringKey]));
    XCTAssertEqual(self.segments.firstObject.groups.count, 2);
    XCTAssertNil(self.segments.firstObject.groups[0].appMode);
    XCTAssertEqual(self.segments.firstObject.groups[0].points.count, 3);
    XCTAssertEqual(self.segments.firstObject.groups[1].appMode, OAApplicationMode.PEDESTRIAN);
    XCTAssertEqual(self.context.appMode, OAApplicationMode.CAR);
    [self verifyDeletionHistoryWithOriginalPoints:originalPoints profiles:originalProfiles appMode:OAApplicationMode.CAR];
}

- (void)testDeletingLastProfileGroupUpdatesContinuationAndHistory
{
    [self prepareThreeProfileRoute];
    NSArray *originalPoints = [self latitudes:self.context.getPoints];
    NSArray *originalProfiles = [self profiles:self.context.getPoints];
    [self.bridge deleteSegmentWithPointIndexes:@[@4, @5]];
    [self assertFinishedPoints:[originalPoints subarrayWithRange:NSMakeRange(0, 4)]];
    XCTAssertEqualObjects([self profiles:self.context.getPoints], (@[@"", OAApplicationMode.BICYCLE.stringKey, OAApplicationMode.BICYCLE.stringKey, OAApplicationMode.BICYCLE.stringKey]));
    XCTAssertEqual(self.segments.firstObject.groups.count, 2);
    XCTAssertEqual(self.context.appMode, OAApplicationMode.BICYCLE);
    [self verifyDeletionHistoryWithOriginalPoints:originalPoints profiles:originalProfiles appMode:OAApplicationMode.CAR];
    [self addPointNumber:0];
    XCTAssertEqualObjects(self.context.getPoints.lastObject.getProfileType, OAApplicationMode.BICYCLE.stringKey);
    XCTAssertEqual(self.segments.firstObject.groups.lastObject.appMode, OAApplicationMode.BICYCLE);
}

- (void)testDeletingFirstProfileGroupPreservesFollowingLegs
{
    [self prepareThreeProfileRoute];
    NSArray *originalPoints = [self latitudes:self.context.getPoints];
    NSArray *originalProfiles = [self profiles:self.context.getPoints];
    [self.bridge deleteSegmentWithPointIndexes:@[@0, @1]];
    [self assertFinishedPoints:[originalPoints subarrayWithRange:NSMakeRange(2, 4)]];
    XCTAssertEqualObjects([self profiles:self.context.getPoints], [originalProfiles subarrayWithRange:NSMakeRange(2, 4)]);
    XCTAssertEqual(self.segments.firstObject.groups.firstObject.appMode, OAApplicationMode.BICYCLE);
    XCTAssertEqual(self.context.appMode, OAApplicationMode.CAR);
    [self verifyDeletionHistoryWithOriginalPoints:originalPoints profiles:originalProfiles appMode:OAApplicationMode.CAR];
}

- (void)testDeletingPointsWithoutGroupModePreservesBoundaryProfile
{
    [self prepareThreeProfileRoute];
    NSArray *originalPoints = [self latitudes:self.context.getPoints];
    NSArray *originalProfiles = [self profiles:self.context.getPoints];
    OARemovePointsCommand *command = [[OARemovePointsCommand alloc] initWithLayer:self.layer positions:@[@2, @3]];
    XCTAssertTrue([self.context.commandManager execute:command]);
    XCTAssertEqualObjects(self.context.getPoints[1].getProfileType, OAApplicationMode.BICYCLE.stringKey);
    XCTAssertEqual(self.segments.firstObject.groups.count, 3);
    [self verifyDeletionHistoryWithOriginalPoints:originalPoints profiles:originalProfiles appMode:OAApplicationMode.CAR];
}

- (void)testDeletingPartialLastGroupSynchronizesContinuation
{
    [self prepareThreeProfileRoute];
    NSArray *originalPoints = [self latitudes:self.context.getPoints];
    NSArray *originalProfiles = [self profiles:self.context.getPoints];
    [self.bridge deleteSegmentWithPointIndexes:@[@5]];
    XCTAssertEqualObjects(self.context.getPoints.lastObject.getProfileType, OAApplicationMode.PEDESTRIAN.stringKey);
    XCTAssertEqual(self.context.appMode, OAApplicationMode.PEDESTRIAN);
    [self verifyDeletionHistoryWithOriginalPoints:originalPoints profiles:originalProfiles appMode:OAApplicationMode.CAR];
    [self addPointNumber:0];
    XCTAssertEqualObjects(self.context.getPoints.lastObject.getProfileType, OAApplicationMode.PEDESTRIAN.stringKey);
}

- (void)testDeletingLastSegmentAfterGapPreservesContinuationAndHistory
{
    [self prepareThreeProfileRoute];
    [self.original[3] setGap];
    NSArray *originalPoints = [self latitudes:self.context.getPoints];
    NSArray *originalProfiles = [self profiles:self.context.getPoints];
    [self.bridge deleteSegmentWithPointIndexes:@[@4, @5]];
    XCTAssertTrue(self.context.getPoints.lastObject.isGap);
    XCTAssertEqual(self.context.appMode, OAApplicationMode.CAR);
    [self verifyDeletionHistoryWithOriginalPoints:originalPoints profiles:originalProfiles appMode:OAApplicationMode.CAR];
    [self addPointNumber:0];
    XCTAssertEqualObjects(self.context.getPoints.lastObject.getProfileType, OAApplicationMode.CAR.stringKey);
    XCTAssertEqual(self.segments.count, 2);
}

- (void)testDeletingSingleLegProfileGroupRemovesItsType
{
    [self prepareThreeProfileRoute];
    [self.original[2] setProfileTypeProfileType:OAApplicationMode.PEDESTRIAN.stringKey];
    NSArray *originalPoints = [self latitudes:self.context.getPoints];
    NSArray *originalProfiles = [self profiles:self.context.getPoints];
    [self.bridge deleteSegmentWithPointIndexes:@[@2]];
    XCTAssertFalse(self.context.getPoints[1].hasProfile);
    XCTAssertEqual(self.segments.firstObject.groups.count, 2);
    XCTAssertNil(self.segments.firstObject.groups.firstObject.appMode);
    XCTAssertEqual(self.segments.firstObject.groups.lastObject.appMode, OAApplicationMode.PEDESTRIAN);
    [self verifyDeletionHistoryWithOriginalPoints:originalPoints profiles:originalProfiles appMode:OAApplicationMode.CAR];
}

- (void)testDeletingPointInsideSectionPreservesPreviousOutgoingType
{
    [self prepareThreeProfileRoute];
    NSArray *originalPoints = [self latitudes:self.context.getPoints];
    NSArray *originalProfiles = [self profiles:self.context.getPoints];
    [self.bridge deletePointAtIndex:2];
    XCTAssertEqualObjects(self.context.getPoints[1].getProfileType, OAApplicationMode.BICYCLE.stringKey);
    XCTAssertEqual(self.segments.firstObject.groups.count, 3);
    XCTAssertEqual(self.context.appMode, OAApplicationMode.CAR);
    [self verifyDeletionHistoryWithOriginalPoints:originalPoints profiles:originalProfiles appMode:OAApplicationMode.CAR];
}

- (void)testDeletingProfileGroupEndingAtGapPreservesSegments
{
    [self prepareThreeProfileRoute];
    [self.original[3] setGap];
    NSArray *originalPoints = [self latitudes:self.context.getPoints];
    NSArray *originalProfiles = [self profiles:self.context.getPoints];
    [self.bridge deleteSegmentWithPointIndexes:@[@2, @3]];
    XCTAssertTrue(self.context.getPoints[1].isGap);
    XCTAssertEqual(self.segments.count, 2);
    XCTAssertEqual(self.segments.lastObject.groups.firstObject.appMode, OAApplicationMode.PEDESTRIAN);
    XCTAssertEqual(self.context.appMode, OAApplicationMode.CAR);
    [self verifyDeletionHistoryWithOriginalPoints:originalPoints profiles:originalProfiles appMode:OAApplicationMode.CAR];
}

- (void)testDeletingFirstProfileGroupAfterGapKeepsPreviousSegment
{
    [self prepareThreeProfileRoute];
    [self.original[1] setGap];
    NSArray *originalPoints = [self latitudes:self.context.getPoints];
    NSArray *originalProfiles = [self profiles:self.context.getPoints];
    [self.bridge deleteSegmentWithPointIndexes:@[@2, @3]];
    XCTAssertTrue(self.context.getPoints[1].isGap);
    XCTAssertFalse(self.context.getPoints[0].hasProfile);
    XCTAssertEqual(self.segments.count, 2);
    XCTAssertEqualObjects(self.context.getPoints[2].getProfileType, OAApplicationMode.PEDESTRIAN.stringKey);
    [self verifyDeletionHistoryWithOriginalPoints:originalPoints profiles:originalProfiles appMode:OAApplicationMode.CAR];
}

- (void)testDeletingDestinationSynchronizesContinuationAndHistory
{
    for (OAApplicationMode *mode in @[OAApplicationMode.DEFAULT, OAApplicationMode.BICYCLE])
    {
        [self prepareThreeProfileRoute];
        [self.context setPoints:[self.original subarrayWithRange:NSMakeRange(0, 3)]];
        if (mode == OAApplicationMode.DEFAULT)
            [self.original[1] removeProfileType];
        else
            [self.original[1] setProfileTypeProfileType:mode.stringKey];
        [self.original[2] setProfileTypeProfileType:OAApplicationMode.CAR.stringKey];
        NSArray *originalPoints = [self latitudes:self.context.getPoints];
        NSArray *originalProfiles = [self profiles:self.context.getPoints];
        [self.bridge deletePointAtIndex:2];
        XCTAssertEqual(self.context.appMode, mode);
        [self verifyDeletionHistoryWithOriginalPoints:originalPoints profiles:originalProfiles appMode:OAApplicationMode.CAR];
        [self addPointNumber:0];
        XCTAssertEqual([OAApplicationMode valueOfStringKey:self.context.getPoints.lastObject.getProfileType def:OAApplicationMode.DEFAULT], mode);
        [self.bridge undo];
        [self.bridge undo];
    }
}

- (void)testDeletingDestinationAfterGapPreservesPendingContinuation
{
    [self prepareThreeProfileRoute];
    [self.context setPoints:[self.original subarrayWithRange:NSMakeRange(0, 3)]];
    [self.original[1] setGap];
    [self.original[2] setProfileTypeProfileType:OAApplicationMode.CAR.stringKey];
    NSArray *originalPoints = [self latitudes:self.context.getPoints];
    NSArray *originalProfiles = [self profiles:self.context.getPoints];
    [self.bridge deletePointAtIndex:2];
    XCTAssertTrue(self.context.getPoints.lastObject.isGap);
    XCTAssertEqual(self.context.appMode, OAApplicationMode.CAR);
    [self verifyDeletionHistoryWithOriginalPoints:originalPoints profiles:originalProfiles appMode:OAApplicationMode.CAR];
    [self addPointNumber:0];
    XCTAssertEqualObjects(self.context.getPoints.lastObject.getProfileType, OAApplicationMode.CAR.stringKey);
    XCTAssertEqual(self.segments.count, 2);
}

- (void)testDeletingAllPointsPreservesContinuation
{
    for (BOOL batch : {NO, YES})
    {
        [self prepareThreeProfileRoute];
        [self.context setPoints:@[self.original[5]]];
        NSArray *originalPoints = [self latitudes:self.context.getPoints];
        NSArray *originalProfiles = [self profiles:self.context.getPoints];
        if (batch)
            [self.bridge deleteSegmentWithPointIndexes:@[@0]];
        else
            [self.bridge deletePointAtIndex:0];
        XCTAssertEqual(self.context.getPointsCount, 0);
        XCTAssertEqual(self.context.appMode, OAApplicationMode.CAR);
        [self verifyDeletionHistoryWithOriginalPoints:originalPoints profiles:originalProfiles appMode:OAApplicationMode.CAR];
        [self addPointNumber:0];
        XCTAssertEqualObjects(self.context.getPoints.lastObject.getProfileType, OAApplicationMode.CAR.stringKey);
        [self.bridge undo];
        [self.bridge undo];
    }
}

- (void)testDeletingFirstSegmentIsOneUndoStep
{
    [self.original[3] setGap];
    [self.context updateSegmentsForSnap];
    [self.bridge deleteSegmentWithPointIndexes:@[@0, @1, @2, @3]];
    [self assertFinishedPoints:[self latitudes:[self.original subarrayWithRange:NSMakeRange(4, 4)]]];
    for (OASWptPt *point in self.context.getPoints)
        XCTAssertFalse(point.isGap);
    [self.bridge undo];
    XCTAssertFalse(self.context.commandManager.canUndo);
    [self assertFinishedPoints:[self latitudes:self.original]];
    for (NSInteger index = 0; index < self.original.count; index++)
        XCTAssertEqual(self.context.getPoints[index].isGap, index == 3);
}

- (void)testDeletingLastSegmentIsOneUndoStep
{
    [self.original[3] setGap];
    [self.context updateSegmentsForSnap];
    [self.bridge deleteSegmentWithPointIndexes:@[@4, @5, @6, @7]];
    [self assertFinishedPoints:[self latitudes:[self.original subarrayWithRange:NSMakeRange(0, 4)]]];
    XCTAssertTrue(self.context.getPoints[3].isGap);
    [self.bridge undo];
    XCTAssertFalse(self.context.commandManager.canUndo);
    [self assertFinishedPoints:[self latitudes:self.original]];
    [self.bridge redo];
    [self assertFinishedPoints:[self latitudes:[self.original subarrayWithRange:NSMakeRange(0, 4)]]];
}

- (void)testSplitDuringInsertionUndoDoesNotLoseSuffix
{
    [self.context splitSegments:4];
    self.context.selectedPointPosition = 1;
    XCTAssertTrue([self.context.commandManager execute:[[OASplitPointsCommand alloc] initWithLayer:self.layer after:YES]]);
    [self.context splitSegments:self.context.getAllPoints.count];
    [self.bridge undo];
    XCTAssertEqualObjects([self latitudes:self.context.getAllPoints], [self latitudes:self.original]);
}

- (void)testInvalidTrimDoesNotChangePointsOrHistory
{
    NSArray *expected = [self latitudes:self.context.getAllPoints];
    XCTAssertNoThrow([self.bridge trimBeforeIndex:99]);
    XCTAssertEqualObjects([self latitudes:self.context.getAllPoints], expected);
    XCTAssertFalse(self.context.commandManager.canUndo);
}

- (void)verifyTrimAtIndex:(NSInteger)index before:(BOOL)before
{
    NSArray *expectedPoints = before
        ? [self.original subarrayWithRange:NSMakeRange(index, self.original.count - index)]
        : [self.original subarrayWithRange:NSMakeRange(0, index + 1)];
    if (before)
        [self.bridge trimBeforeIndex:index];
    else
        [self.bridge trimAfterIndex:index];
    [self assertFinishedPoints:[self latitudes:expectedPoints]];
    [self.bridge undo];
    [self assertFinishedPoints:[self latitudes:self.original]];
    [self.bridge redo];
    [self assertFinishedPoints:[self latitudes:expectedPoints]];
}

- (void)testTrimBeforeFirstPointKeepsWholeTrack
{
    [self verifyTrimAtIndex:0 before:YES];
}

- (void)testTrimBeforeLastPointKeepsOnePoint
{
    [self verifyTrimAtIndex:7 before:YES];
}

- (void)testTrimAfterFirstPointKeepsOnePoint
{
    [self verifyTrimAtIndex:0 before:NO];
}

- (void)testTrimAfterLastPointKeepsWholeTrack
{
    [self verifyTrimAtIndex:7 before:NO];
}

- (void)testRejectedTrimPreservesRedoAndChangeCounter
{
    [self addPointNumber:0];
    [self.bridge undo];
    XCTAssertFalse(self.context.hasChanges);
    XCTAssertNoThrow([self.bridge trimAfterIndex:-1]);
    [self assertFinishedPoints:[self latitudes:self.original]];
    XCTAssertFalse(self.context.commandManager.canUndo);
    XCTAssertTrue(self.context.commandManager.canRedo);
    XCTAssertFalse(self.context.hasChanges);
}

- (void)testMapTapDuringMoveDoesNotCreateHistoryEntry
{
    [self.bridge selectPointAtIndex:2];
    OASWptPt *movingPoint = self.context.originalPointToMove;
    [self.bridge onTouch:CLLocationCoordinate2DMake(50.0051, 20.0101) longPress:NO];
    XCTAssertEqual(self.context.getBeforePoints.count, 2);
    XCTAssertEqual(self.context.getAfterPoints.count, 5);
    XCTAssertEqual(self.context.originalPointToMove, movingPoint);
    XCTAssertFalse(self.context.commandManager.canUndo);
    XCTAssertFalse(self.context.hasChanges);
    [self.bridge cancelPointEdit];
    [self assertFinishedPoints:[self latitudes:self.original]];
    [self.bridge undo];
    [self.bridge redo];
    [self assertFinishedPoints:[self latitudes:self.original]];
}

- (void)testMapTapDuringInsertionDoesNotCommitPoint
{
    [self.bridge addPointAfterIndex:2];
    [self.bridge onTouch:CLLocationCoordinate2DMake(50.0051, 20.0101) longPress:NO];
    XCTAssertEqual(self.context.getBeforePoints.count, 3);
    XCTAssertEqual(self.context.getAfterPoints.count, 5);
    XCTAssertFalse(self.context.commandManager.canUndo);
    [self.bridge cancelPointEdit];
    [self assertFinishedPoints:[self latitudes:self.original]];
}

- (void)testMapTapAfterMoveCancelStillAddsPoint
{
    [self.bridge selectPointAtIndex:2];
    [self.bridge cancelPointEdit];
    [self.bridge onTouch:CLLocationCoordinate2DMake(51, 21) longPress:NO];
    XCTAssertEqual(self.context.getPointsCount, 9);
    XCTAssertEqualWithAccuracy(self.context.getPoints.lastObject.lat, 51, DBL_EPSILON);
    XCTAssertTrue(self.context.commandManager.canUndo);
    [self.bridge undo];
    [self assertFinishedPoints:[self latitudes:self.original]];
}

- (void)assertApproximationBlocksMapTaps
{
    NSArray *expected = [self latitudes:self.context.getAllPoints];
    BOOL canUndo = self.context.commandManager.canUndo;
    BOOL canRedo = self.context.commandManager.canRedo;
    BOOL hasChanges = self.context.hasChanges;
    NSInteger selectedPoint = self.context.selectedPointPosition;
    EOAAddPointMode addPointMode = self.context.addPointMode;
    NSInteger beforeCount = self.context.getBeforePoints.count;
    NSInteger afterCount = self.context.getAfterPoints.count;
    self.bridge.onChange = ^{ XCTFail(@"Blocked input must not publish a change"); };
    for (NSInteger i = 0; i < 3; i++)
    {
        [self.bridge onTouch:CLLocationCoordinate2DMake(51, 21) longPress:NO];
        [self.bridge onTouch:CLLocationCoordinate2DMake(50, 20) longPress:NO];
        [self.bridge onTouch:CLLocationCoordinate2DMake(51, 21) longPress:YES];
    }
    self.bridge.onChange = nil;
    XCTAssertEqualObjects([self latitudes:self.context.getAllPoints], expected);
    XCTAssertEqual(self.context.commandManager.canUndo, canUndo);
    XCTAssertEqual(self.context.commandManager.canRedo, canRedo);
    XCTAssertEqual(self.context.hasChanges, hasChanges);
    XCTAssertEqual(self.context.selectedPointPosition, selectedPoint);
    XCTAssertEqual(self.context.addPointMode, addPointMode);
    XCTAssertEqual(self.context.getBeforePoints.count, beforeCount);
    XCTAssertEqual(self.context.getAfterPoints.count, afterCount);
    XCTAssertNil(self.layer.pressPointLocation);
}

- (void)testApproximationSessionRequiresRoutePoints
{
    [self.context clearSegments];
    XCTAssertNil([self.bridge beginApproximationSession]);
    XCTAssertFalse(self.context.approximationSessionActive);
    [self.bridge onTouch:CLLocationCoordinate2DMake(51, 21) longPress:NO];
    XCTAssertEqual(self.context.getPointsCount, 1);
}

- (void)testApproximationWarningBlocksMapTapsAndPreservesRedo
{
    [self addPointNumber:0];
    [self.bridge undo];
    XCTAssertTrue(self.context.commandManager.canRedo);
    XCTAssertNotNil([self.bridge beginApproximationSession]);
    [self assertApproximationBlocksMapTaps];
    [self.bridge onCancelSnapApproximation:NO];
    [self.bridge onPopupDismissed];
    [self.bridge redo];
    XCTAssertEqual(self.context.getPointsCount, 9);
}

- (void)testApproximationCalculationAndPreviewBlockMapTaps
{
    XCTAssertNotNil([self.bridge beginApproximationSession]);
    [self.bridge onContinueSnapApproximation:[[OAPlanningPopupBaseViewController alloc] init]];
    [self assertApproximationBlocksMapTaps];
    self.context.approximationMode = YES;
    [self assertApproximationBlocksMapTaps];
    [self.bridge onApplyGpxApproximation];
    [self.bridge onTouch:CLLocationCoordinate2DMake(51, 21) longPress:NO];
    XCTAssertEqual(self.context.getPointsCount, 9);
    XCTAssertTrue(self.context.commandManager.canUndo);
    [self.bridge undo];
    [self assertFinishedPoints:[self latitudes:self.original]];
}

- (void)testApproximationCancelBeforePreviewPreservesPreviousEditAndAllowsAdding
{
    [self addPointNumber:0];
    XCTAssertNotNil([self.bridge beginApproximationSession]);
    [self.bridge onContinueSnapApproximation:[[OAPlanningPopupBaseViewController alloc] init]];
    [self.bridge onCancelSnapApproximation:NO];
    [self.bridge onPopupDismissed];
    XCTAssertEqual(self.context.getPointsCount, 9);
    [self.bridge onTouch:CLLocationCoordinate2DMake(52, 22) longPress:NO];
    XCTAssertEqual(self.context.getPointsCount, 10);
    [self.bridge undo];
    [self.bridge undo];
    [self assertFinishedPoints:[self latitudes:self.original]];
}

- (void)testApproximationHidesCenterLineAndRestoresItWithoutMapMovement
{
    OAMeasurementToolLayer *renderLayer = [[OAMeasurementToolLayer alloc] init];
    renderLayer.editingCtx = self.context;
    [renderLayer prepareRouteLinesForTesting];
    [renderLayer drawRouteSegments];
    NSUInteger routeLineCount = renderLayer.routeLineCountForTesting;
    XCTAssertGreaterThan(routeLineCount, 0);
    OsmAnd::PointI center(1000000, 1000000);
    [renderLayer drawBeforeAfterPath:center];
    XCTAssertEqual(renderLayer.centerLineCountForTesting, 1);

    for (NSInteger cycle = 0; cycle < 3; cycle++)
    {
        XCTAssertNotNil([self.bridge beginApproximationSession]);
        XCTAssertTrue(self.context.approximationSessionActive);
        [renderLayer drawBeforeAfterPath:center];
        XCTAssertEqual(renderLayer.centerLineCountForTesting, 0);
        [self.bridge onContinueSnapApproximation:[[OAPlanningPopupBaseViewController alloc] init]];
        [renderLayer drawBeforeAfterPath:OsmAnd::PointI(2000000, 2000000)];
        XCTAssertEqual(renderLayer.centerLineCountForTesting, 0);
        XCTAssertEqual(renderLayer.routeLineCountForTesting, routeLineCount);

        if (cycle == 0)
            [self.bridge onApplyGpxApproximation];
        else if (cycle == 1)
        {
            [self.bridge onCancelSnapApproximation:NO];
            [self.bridge onPopupDismissed];
        }
        else
            [self.bridge onPopupDismissed];
        XCTAssertFalse(self.context.approximationSessionActive);
        [renderLayer drawBeforeAfterPath:center];
        XCTAssertEqual(renderLayer.centerLineCountForTesting, 1);
        XCTAssertEqual(renderLayer.routeLineCountForTesting, routeLineCount);
    }
}

- (void)verifyRoadGeometryHistoryForCommand:(OAMeasurementModeCommand *)command
{
    NSArray<OASWptPt *> *points = @[self.original[0], self.original[1]];
    OAWptPtPair *pair = [OAWptPtPair pairWithFirst:points[0] second:points[1]];
    OARoadSegmentData *data = [[OARoadSegmentData alloc] initWithAppMode:OAApplicationMode.DEFAULT
                                                               start:points[0] end:points[1] points:points segments:{}];
    self.context.roadSegmentData[pair] = data;
    BOOL hadGap = self.original[3].isGap;
    XCTAssertTrue([self.context.commandManager execute:command]);
    for (NSInteger cycle = 0; cycle < 3; cycle++)
    {
        [self.bridge undo];
        XCTAssertEqual(self.context.roadSegmentData.count, 1);
        XCTAssertEqual(self.context.roadSegmentData[pair], data);
        XCTAssertEqualObjects([self latitudes:self.context.roadSegmentData[pair].gpxPoints], [self latitudes:points]);
        [self assertFinishedPoints:[self latitudes:self.original]];
        XCTAssertEqual(self.context.getPoints[3].isGap, hadGap);
        [self.bridge redo];
        if ([command isKindOfClass:OAJoinPointsCommand.class])
            XCTAssertFalse(self.context.getPoints[3].isGap);
    }
}

- (void)testReverseUndoRestoresRoadGeometryAcrossRepeatedCycles
{
    [self verifyRoadGeometryHistoryForCommand:[[OAReversePointsCommand alloc] initWithLayer:self.layer]];
}

- (void)testJoinUndoRestoresRoadGeometryAcrossRepeatedCycles
{
    [self.original[3] setGap];
    [self.context updateSegmentsForSnap];
    self.context.selectedPointPosition = 3;
    [self verifyRoadGeometryHistoryForCommand:[[OAJoinPointsCommand alloc] initWithLayer:self.layer]];
}

- (void)testJoinFromNextSegmentUndoRestoresRoadGeometryAcrossRepeatedCycles
{
    [self.original[3] setGap];
    [self.context updateSegmentsForSnap];
    self.context.selectedPointPosition = 4;
    [self verifyRoadGeometryHistoryForCommand:[[OAJoinPointsCommand alloc] initWithLayer:self.layer]];
}

- (void)testDeleteUndoWithShortenedBeforeHalfDoesNotThrow
{
    [self.bridge deletePointAtIndex:6];
    [self.context splitSegments:2];
    XCTAssertNoThrow([self.bridge undo]);
}

- (void)verifyTrimRejectsIndexInAfterHalf:(BOOL)before
{
    [self.context splitSegments:3];
    self.context.selectedPointPosition = 1;
    if (before)
        [self.bridge trimBeforeIndex:4];
    else
        [self.bridge trimAfterIndex:4];
    XCTAssertEqual(self.context.getBeforePoints.count, 3);
    XCTAssertEqual(self.context.getAfterPoints.count, 5);
    XCTAssertEqual(self.context.selectedPointPosition, 1);
    XCTAssertEqualObjects([self latitudes:self.context.getAllPoints], [self latitudes:self.original]);
    XCTAssertFalse(self.context.commandManager.canUndo);
    XCTAssertFalse(self.context.hasChanges);
}

- (void)testTrimBeforeRejectsIndexInAfterHalf
{
    [self verifyTrimRejectsIndexInAfterHalf:YES];
}

- (void)testTrimAfterRejectsIndexInAfterHalf
{
    [self verifyTrimRejectsIndexInAfterHalf:NO];
}

- (void)testSegmentBoundarySelectionRecognizesBothSegments
{
    [self.original[3] setGap];
    [self.context updateSegmentsForSnap];
    for (NSInteger index = 0; index < self.original.count; index++)
    {
        XCTAssertEqual([self.context isFirstPointSelected:index outer:NO], index == 0 || index == 4);
        XCTAssertEqual([self.context isLastPointSelected:index outer:NO], index == 3 || index == 7);
    }
    XCTAssertFalse([self.context isFirstPointSelected:-1 outer:NO]);
    XCTAssertFalse([self.context isLastPointSelected:8 outer:NO]);
}

- (void)assertPoiGroupInGpx:(OASGpxFile *)gpx color:(UIColor *)color icon:(NSString *)icon shape:(NSString *)shape
{
    OASGpxUtilitiesPointsGroup *group = gpx.pointsGroups[@"Group"];
    XCTAssertEqual(group.color, color.toARGBNumber);
    XCTAssertEqualObjects(group.iconName, icon);
    XCTAssertEqualObjects(group.backgroundType, shape);
    XCTAssertTrue(group.pinned.boolValue);
    OASWptPt *point = gpx.getPointsList.firstObject;
    XCTAssertEqual(point.getColor, color.toARGBNumber);
    XCTAssertEqualObjects(point.getIconName, icon);
    XCTAssertEqualObjects(point.getBackgroundType, shape);
}

- (void)testPoiGroupAppearanceIsSingleUndoableChange
{
    OASGpxFile *gpx = [[OASGpxFile alloc] initWithAuthor:@"test"];
    gpx.pointsGroups[@"Group"] = [[OASGpxUtilitiesPointsGroup alloc] initWithName:@"Group" iconName:@"special_star" backgroundType:@"circle" color:UIColor.redColor.toARGBNumber hidden:NO pinned:[[OASBoolean alloc] initWithBool:YES]];
    OASWptPt *point = [[OASWptPt alloc] init];
    point.lat = 50;
    point.lon = 20;
    point.category = @"Group";
    [point setColorColor:[[OASInt alloc] initWithInt:UIColor.redColor.toARGBNumber]];
    [point setIconNameIconName:@"special_star"];
    [point setBackgroundTypeBackType:@"circle"];
    [gpx addPointPoint:point];
    self.context.gpxData = [[OAGpxData alloc] initWithFile:gpx];

    WaypointsGroupAppearance *appearance = [[WaypointsGroupAppearance alloc] initWithColor:UIColor.blueColor iconName:@"special_flag" backgroundIconName:@"square"];
    XCTAssertTrue([self.bridge executePoiStateCommandWithBeforeState:nil operation:^BOOL{
        return [self.bridge performChangePoiGroupAppearanceForName:@"Group" appearance:appearance];
    }]);
    [self assertPoiGroupInGpx:gpx color:UIColor.blueColor icon:@"special_flag" shape:@"square"];

    [self.context.commandManager undo];
    [self assertPoiGroupInGpx:gpx color:UIColor.redColor icon:@"special_star" shape:@"circle"];
    XCTAssertFalse(self.context.commandManager.canUndo);

    [self.context.commandManager redo];
    [self assertPoiGroupInGpx:gpx color:UIColor.blueColor icon:@"special_flag" shape:@"square"];
}

- (void)testPoiGroupNamedAsDefaultDoesNotChangeUnnamedGroup
{
    NSString *name = OALocalizedString(@"shared_string_gpx_points");
    OASGpxFile *gpx = [[OASGpxFile alloc] initWithAuthor:@"test"];
    for (NSString *key in @[@"", name])
        gpx.pointsGroups[key] = [[OASGpxUtilitiesPointsGroup alloc] initWithName:key iconName:@"special_star" backgroundType:@"circle" color:UIColor.redColor.toARGBNumber hidden:NO pinned:nil];
    OASWptPt *point = [[OASWptPt alloc] init];
    point.lat = 50;
    point.lon = 20;
    point.category = name;
    [gpx addPointPoint:point];
    self.context.gpxData = [[OAGpxData alloc] initWithFile:gpx];

    WaypointsGroupAppearance *appearance = [[WaypointsGroupAppearance alloc] initWithColor:UIColor.blueColor iconName:nil backgroundIconName:nil];
    XCTAssertTrue([self.bridge performChangePoiGroupAppearanceForName:name appearance:appearance]);
    XCTAssertEqual(gpx.getPointsList.firstObject.getColor, UIColor.blueColor.toARGBNumber);
    XCTAssertEqual(gpx.pointsGroups[name].color, UIColor.blueColor.toARGBNumber);
    XCTAssertEqual(gpx.pointsGroups[@""].color, UIColor.redColor.toARGBNumber);
}

@end
