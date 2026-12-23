//
//  OAGpxTrackSelectionTest.mm
//  OsmAnd MapsTests
//
//  Three tracks of 2, 3 and 1 segments. Points of segment n have latitude n and longitudes 0, 1, 2.
//

#import <XCTest/XCTest.h>
#import <CoreLocation/CoreLocation.h>
#import "OARouteProvider.h"
#import "OsmAndSharedWrapper.h"

@interface OAGpxTrackSelectionTest : XCTestCase

@end

@implementation OAGpxTrackSelectionTest

- (void)testWholeFileFollowsEverySegment
{
    OAGPXRouteParams *params = [[self builderForFile:[self createFile:@"test"] track:-1] build:nil];

    XCTAssertEqualObjects([self segmentsOf:params], (@[@0, @1, @2, @3, @4, @5]));
    XCTAssertEqual(params.segmentEndPoints.count, 10);
}

- (void)testSelectedTrackFollowsOnlyItsSegments
{
    OAGPXRouteParams *params = [[self builderForFile:[self createFile:@"test"] track:1] build:nil];

    XCTAssertEqualObjects([self segmentsOf:params], (@[@2, @3, @4]));
    XCTAssertEqual(params.segmentEndPoints.count, 4);
    XCTAssertEqual(params.points.lastObject.coordinate.latitude, 4.);
}

- (void)testReversedTrackStartsAtItsEnd
{
    OAGPXRouteParamsBuilder *builder = [self builderForFile:[self createFile:@"test"] track:1];
    builder.reverse = YES;

    XCTAssertEqualObjects([self segmentsOf:[builder build:nil]], (@[@4, @3, @2]));
}

- (void)testGeneralTrackAndEmptySegmentsDoNotShiftSelection
{
    OASGpxFile *file = [self createFile:@"test"];
    [file.tracks[0].segments insertObject:[[OASTrkSegment alloc] init] atIndex:0];
    [file.tracks insertObject:[file getGeneralTrack] atIndex:0];

    XCTAssertEqualObjects([self segmentsOf:[[self builderForFile:file track:1] build:nil]], (@[@2, @3, @4]));
}

- (void)testSelectedTrackTakesItsRoutePoints
{
    OASGpxFile *file = [self createFile:@"OsmAndRouterV2"];
    for (NSInteger i = 0; i < 6; i++)
    {
        OASRoute *route = [[OASRoute alloc] init];
        [route.points addObject:[[OASWptPt alloc] initWithLat:i lon:0.]];
        [file.routes addObject:route];
    }
    OAGPXRouteParams *params = [[self builderForFile:file track:1] build:nil];

    XCTAssertEqualObjects([params.routePoints valueForKey:@"lat"], (@[@2., @3., @4.]));
}

- (void)testMissingTrackFallsBackToWholeFile
{
    OAGPXRouteParams *params = [[self builderForFile:[self createFile:@"test"] track:7] build:nil];

    XCTAssertEqualObjects([self segmentsOf:params], (@[@0, @1, @2, @3, @4, @5]));
}

- (OAGPXRouteParamsBuilder *)builderForFile:(OASGpxFile *)file track:(NSInteger)track
{
    OAGPXRouteParamsBuilder *builder = [[OAGPXRouteParamsBuilder alloc] initWithDoc:file];
    builder.selectedSegment = -1;
    builder.selectedTrack = track;
    return builder;
}

- (NSArray<NSNumber *> *)segmentsOf:(OAGPXRouteParams *)params
{
    NSMutableOrderedSet<NSNumber *> *segments = [NSMutableOrderedSet orderedSet];
    for (CLLocation *location in params.points)
        [segments addObject:@((NSInteger) location.coordinate.latitude)];
    return segments.array;
}

- (OASGpxFile *)createFile:(NSString *)author
{
    OASGpxFile *file = [[OASGpxFile alloc] initWithAuthor:author];
    NSInteger index = 0;
    for (NSNumber *segmentsCount in @[@2, @3, @1])
    {
        OASTrack *track = [[OASTrack alloc] init];
        for (NSInteger i = 0; i < segmentsCount.integerValue; i++)
        {
            OASTrkSegment *segment = [[OASTrkSegment alloc] init];
            for (NSInteger lon = 0; lon < 3; lon++)
                [segment.points addObject:[[OASWptPt alloc] initWithLat:index lon:lon]];
            [track.segments addObject:segment];
            index++;
        }
        [file.tracks addObject:track];
    }
    return file;
}

@end
