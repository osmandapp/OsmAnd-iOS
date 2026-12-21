//
//  OAMeasurementEditingContext.m
//  OsmAnd
//
//  Created by Paul on 22.10.2020.
//  Copyright © 2020 OsmAnd. All rights reserved.
//

#import "OAMeasurementEditingContext.h"
#import "OAApplicationMode.h"
#import "OAMeasurementCommandManager.h"
#import "OAMapUtils.h"
#import "OAGpxData.h"
#import "OAGPXDocumentPrimitives.h"
#import "OARoadSegmentData.h"
#import "OARouteImporter.h"
#import "OARoutingHelper.h"
#import "OARouteCalculationParams.h"
#import "OANativeRoutingMemoryGuard.h"
#import "OARouteExporter.h"
#import "OAGpxRouteApproximation.h"
#import "OANativeUtilities.h"
#import "OsmAndSharedWrapper.h"

#include <CommonCollections.h>
#include <commonOsmAndCore.h>

#include <routeSegmentResult.h>
#include <routeCalculationProgress.h>
#include <routePlannerFrontEnd.h>
#include <gpxRouteApproximation.h>

static OAApplicationMode *DEFAULT_APP_MODE;
static int MIN_METERS_BETWEEN_INTERMEDIATES = 100;

@interface OAGpxTimeCalculator : NSObject

- (instancetype)initWithInitialTimestamp:(int64_t)initialTimestamp;
- (void)fillPointsArray:(NSMutableArray<OASWptPt *> *)points
                segment:(OASRouteSegmentResult *)segment
        includeEndPoint:(BOOL)includeEndPoint;
- (void)addPointToArray:(NSMutableArray<OASWptPt *> *)points
                segment:(OASRouteSegmentResult *)segment
                  index:(NSInteger)index
            heightArray:(OASKotlinFloatArray *)heightArray;
- (int64_t)durationForSegment:(OASRouteSegmentResult *)segment
                 fromLocation:(OASKLatLon *)fromLocation
                   toLocation:(OASKLatLon *)toLocation;
- (int64_t)durationForSegment:(OASRouteSegmentResult *)segment
                 fromLatitude:(double)latitude
                    longitude:(double)longitude
                   toLocation:(OASKLatLon *)toLocation;

@end

@implementation OAGpxTimeCalculator
{
    int64_t _timestamp;
    double _previousLatitude;
    double _previousLongitude;
    BOOL _hasPreviousPoint;
}

- (instancetype)initWithInitialTimestamp:(int64_t)initialTimestamp
{
    self = [super init];
    if (self)
        _timestamp = initialTimestamp;
    return self;
}

- (void)fillPointsArray:(NSMutableArray<OASWptPt *> *)points
                segment:(OASRouteSegmentResult *)segment
        includeEndPoint:(BOOL)includeEndPoint
{
    NSInteger index = [segment getStartPointIndex];
    BOOL isForward = [segment isForwardDirection];
    OASKotlinFloatArray *heightArray = [[segment getObject] calculateHeightArrayCurrentLocation:nil];
    while (index != [segment getEndPointIndex])
    {
        [self addPointToArray:points segment:segment index:index heightArray:heightArray];
        index = isForward ? index + 1 : index - 1;
    }
    if (includeEndPoint)
        [self addPointToArray:points segment:segment index:index heightArray:heightArray];
}

- (void)addPointToArray:(NSMutableArray<OASWptPt *> *)points
                segment:(OASRouteSegmentResult *)segment
                  index:(NSInteger)index
            heightArray:(OASKotlinFloatArray *)heightArray
{
    OASKLatLon *location = [segment getPointI:(int)index];
    OASWptPt *point = [[OASWptPt alloc] init];
    point.lat = location.latitude;
    point.lon = location.longitude;
    if (heightArray != nil && heightArray.size > index * 2 + 1)
        point.ele = [heightArray getIndex:(int) (index * 2 + 1)];

    if (_timestamp > 0 && index == [segment getStartPointIndex] && _hasPreviousPoint)
        _timestamp += [self durationForSegment:segment
                                  fromLatitude:_previousLatitude
                                     longitude:_previousLongitude
                                    toLocation:location];

    if (_timestamp > 0)
    {
        point.time = _timestamp;
        point.speed = [segment getSegmentSpeed];
    }

    if (_timestamp > 0 && index != [segment getEndPointIndex])
    {
        NSInteger nextIndex = index + ([segment isForwardDirection] ? 1 : -1);
        OASKLatLon *nextLocation = [segment getPointI:(int)nextIndex];
        _timestamp += [self durationForSegment:segment fromLocation:location toLocation:nextLocation];
        _previousLatitude = nextLocation.latitude;
        _previousLongitude = nextLocation.longitude;
        _hasPreviousPoint = YES;
    }

    [points addObject:point];
}

- (int64_t)durationForSegment:(OASRouteSegmentResult *)segment
                 fromLocation:(OASKLatLon *)fromLocation
                   toLocation:(OASKLatLon *)toLocation
{
    return [self durationForSegment:segment
                       fromLatitude:fromLocation.latitude
                          longitude:fromLocation.longitude
                         toLocation:toLocation];
}

- (int64_t)durationForSegment:(OASRouteSegmentResult *)segment
                 fromLatitude:(double)latitude
                    longitude:(double)longitude
                   toLocation:(OASKLatLon *)toLocation
{
    float speed = [segment getSegmentSpeed];
    double distance = [OAMapUtils getDistance:latitude
                                         lon1:longitude
                                         lat2:toLocation.latitude
                                         lon2:toLocation.longitude];
    return distance > 0 && speed > 0 ? (int64_t)(distance / speed * 1000.0) : 0;
}

@end

@interface OAMeasurementEditingContext() <OARouteCalculationProgressCallback, OARouteCalculationResultListener>
@property (nonatomic, assign) BOOL checkApproximation;
- (NSArray<OAWptPtPair *> *)getOrderedRoadSegmentDataKeys;
- (void)removeUnusedRoadSegmentData;
- (void)updateSegmentsForSnap:(BOOL)both;
- (BOOL)needDuplicatePoint:(NSArray<OASGpxPoint *> *)gpxPoints index:(NSInteger)index;
@end

@implementation OAWptPtPair
{
    NSUInteger _hash;
}

+ (instancetype)pairWithFirst:(nullable OASWptPt *)first second:(nullable OASWptPt *)second
{
    OAWptPtPair *pair = [[OAWptPtPair alloc] init];
    pair->_first = first;
    pair->_second = second;
    // taken once: WptPt is mutable, and a key whose hash moves after it was stored can no longer be
    // found in the bucket it went into, so the dictionary could neither reach nor remove it
    pair->_hash = (first ? first.hash : 0) ^ (second ? second.hash : 0);
    return pair;
}

// android.util.Pair: equal when both members are equal, hashed by their hashes xored
- (BOOL)isEqual:(id)object
{
    if (self == object)
        return YES;
    if (![object isKindOfClass:OAWptPtPair.class])
        return NO;

    OAWptPtPair *other = (OAWptPtPair *)object;
    return (_first == other.first || [_first isEqual:other.first])
        && (_second == other.second || [_second isEqual:other.second]);
}

- (NSUInteger)hash
{
    return _hash;
}

// a dictionary copies its keys; there is nothing to copy in an immutable pair
- (id)copyWithZone:(NSZone *)zone
{
    return self;
}

@end

@implementation OAMeasurementEditingContext
{
    OASTrkSegment *_before;
    NSMutableArray<OASTrkSegment *> *_beforeSegments;
    NSMutableArray<OASTrkSegment *> *_beforeSegmentsForSnap;
    OASTrkSegment *_after;
    NSMutableArray<OASTrkSegment *> *_afterSegments;
    NSMutableArray<OASTrkSegment *> *_afterSegmentsForSnap;
    
    NSInteger _calculatedPairs;
    NSInteger _pointsToCalculateSize;
    
    OARouteCalculationParams *_params;
    OAWptPtPair *_currentPair;
    
    BOOL _insertIntermediates;
    BOOL _batchPointUpdates;
    
    OASRouteCalculationProgress *_calculationProgress;
}

+ (void) initialize
{
    DEFAULT_APP_MODE = OAApplicationMode.DEFAULT;
}

- (instancetype)init
{
    self = [super init];
    if (self) {
        _commandManager = [[OAMeasurementCommandManager alloc] init];
        _selectedPointPosition = -1;
        _selectedSegment = -1;
        _lastCalculationMode = WHOLE_TRACK;
        _appMode = DEFAULT_APP_MODE;
        _addPointMode = EOAAddPointModeUndefined;
        
        _before = [[OASTrkSegment alloc] init];
        _before.points = [@[] mutableCopy];
        _beforeSegments = [NSMutableArray new];
        _after = [[OASTrkSegment alloc] init];
        _after.points = [@[] mutableCopy];
        _afterSegments = [NSMutableArray new];
        
        _roadSegmentData = [NSMutableDictionary new];
        self.checkApproximation = YES;
    }
    return self;
}


- (BOOL) hasChanges
{
    return [_commandManager hasChanges];
}

- (void) setChangesSaved
{
    [_commandManager resetChangesCounter];
}

- (BOOL) isAddNewSegmentAllowed
{
    return _beforeSegments.count > 0 && _beforeSegments.lastObject.points.count >= 2;
}

- (BOOL)shouldCheckApproximation
{
    return self.checkApproximation;
}

- (BOOL) isApproximationNeeded
{
    BOOL hasDefaultPointsOnly = NO;
    BOOL newData = self.isNewData;
    if (!newData)
    {
        NSArray<OASWptPt *> *points = self.getPoints;
        hasDefaultPointsOnly = YES;
        for (OASWptPt *point in points)
        {
            if (point.hasProfile)
            {
                hasDefaultPointsOnly = NO;
                break;
            }
        }
    }
    return !newData && self.getPoints.count > 2 && hasDefaultPointsOnly;
}

- (BOOL)hasTimestamps
{
    if (![self isNewData])
    {
        for (OASWptPt *point in self.getPoints)
        {
            if (point.time != 0)
                return YES;
        }
    }
    return NO;
}

- (BOOL) isNewData
{
    return !_gpxData;
}

- (BOOL) hasRoutePoints
{
    return _gpxData != nil && _gpxData.gpxFile != nil && _gpxData.gpxFile.hasRtePt;
}

- (BOOL)isInMultiProfileMode
{
    NSMutableSet *profiles = [NSMutableSet new];
    NSMutableArray<OASTrkSegment *> *allSegments = [NSMutableArray new];
    [allSegments addObjectsFromArray:_beforeSegments];
    [allSegments addObjectsFromArray:_afterSegments];
    for (OASTrkSegment *segment in allSegments)
    {
        NSArray<OASWptPt *> *points = segment.points;
        NSInteger pointsCount = (NSInteger) points.count;
        if (pointsCount == 0)
            continue;

        for (NSInteger i = 0; i < pointsCount / 2 + 1; i++)
        {
            OASWptPt *left = points[i];
            NSInteger rightIdx = pointsCount - 1 - i;
            OASWptPt *right = points[rightIdx];
            if (!left.isGap && i + 1 < pointsCount)
                [profiles addObject:left.getProfileType ?: NSNull.null];
            if (!right.isGap && rightIdx + 1 < pointsCount)
                [profiles addObject:right.getProfileType ?: NSNull.null];
            if (profiles.count >= 2)
                return YES;
        }
    }

    return NO;
}

- (BOOL) hasSavedRoute
{
    return _gpxData != nil && _gpxData.gpxFile != nil && _gpxData.gpxFile.tracks.count > 0;
}

- (void) resetAppMode
{
    _appMode = DEFAULT_APP_MODE;
}

- (double)getRouteDistance
{
    double distance = 0;
    for (NSArray<OASWptPt *> *points in @[_before.points, _after.points])
    {
        if (points.count == 0)
            continue;
        
        for (NSUInteger i = 0; i < points.count - 1; i++)
        {
            OASWptPt *first = points[i];
            OASWptPt *second = points[i + 1];
            if (first.isGap)
                continue;
            OARoadSegmentData *data = _roadSegmentData[[OAWptPtPair pairWithFirst:first second:second]];
            
            if (data == nil)
            {
                if (_appMode != OAApplicationMode.DEFAULT || !first.lastPoint || !second.firstPoint)
                {
                    double localDist = [OASKMapUtils.shared getEllipsoidDistanceLat1:first.lat lon1:first.lon
                                                                               lat2:second.lat lon2:second.lon];
                    distance += localDist;
                }
            }
            else
            {
                distance += data.distance;
            }
        }
    }
    return distance;
}

- (BOOL) hasRoute
{
    return self.orderedRoadSegmentData.count > 0;
}

- (NSArray<OARoadSegmentData *> *)orderedRoadSegmentData
{
    NSMutableArray<OARoadSegmentData *> *data = [NSMutableArray array];
    for (OAWptPtPair *pair in [self getOrderedRoadSegmentDataKeys])
    {
        OARoadSegmentData *segmentData = _roadSegmentData[pair];
        if (segmentData != nil)
            [data addObject:segmentData];
    }
    return [data copy];
}

- (void)beginBatchPointUpdates
{
    _batchPointUpdates = YES;
}

- (void)endBatchPointUpdates
{
    _batchPointUpdates = NO;
    [self removeUnusedRoadSegmentData];
    [self updateSegmentsForSnap:NO];
}

- (void) clearSnappedToRoadPoints
{
    [_roadSegmentData removeAllObjects];
}

- (NSArray<OASTrkSegment *> *) getBeforeTrkSegmentLine
{
    if (_beforeSegmentsForSnap != nil)
        return _beforeSegmentsForSnap;
    return _beforeSegments;
}

- (NSArray<OASTrkSegment *> *) getAfterTrkSegmentLine
{
    if (_afterSegmentsForSnap != nil)
        return _afterSegmentsForSnap;
    return _afterSegments;
}

- (NSArray<OASTrkSegment *> *)getBeforeSegments
{
    return _beforeSegments;
}

- (NSArray<OASTrkSegment *> *)getAfterSegments
{
    return _afterSegments;
}


- (NSArray<OASWptPt *> *) getAllPoints
{
    return [_before.points arrayByAddingObjectsFromArray:_after.points];
}

- (NSArray<OASWptPt *> *) getPoints
{
    return [self getBeforePoints];
}

- (NSArray<NSArray<OASWptPt *> *> *) getPointsSegments:(BOOL)plain route:(BOOL)route
{
	NSMutableArray<NSArray<OASWptPt *> *> *res = [NSMutableArray array];
	NSArray<OASWptPt *> *allPoints = self.getPoints;
	NSMutableArray<OASWptPt *> *segment = [NSMutableArray array];
	NSString *prevProfileType = nil;
	for (OASWptPt *point in allPoints)
	{
		NSString *profileType = point.getProfileType;
		BOOL isGap = point.isGap;
		BOOL plainPoint = profileType.length == 0 || (isGap && prevProfileType.length == 0);
		BOOL routePoint = !plainPoint;
		if ((plain && plainPoint) || (route && routePoint))
		{
			[segment addObject:point];
			if (isGap)
			{
				[res addObject:segment];
				segment = [NSMutableArray array];
			}
		}
		prevProfileType = profileType;
	}
	if (segment.count > 0)
		[res addObject:segment];
	return res;
}

- (NSArray<OASWptPt *> *) getBeforePoints
{
    return _before.points;
}

- (NSArray<OASWptPt *> *) getAfterPoints
{
    return _after.points;
}

- (NSInteger) getPointsCount
{
    return _before.points.count;
}

- (void) clearPoints
{
    _before.points = [@[] mutableCopy];
}

- (void) splitSegments:(NSInteger)position
{
    NSMutableArray<OASWptPt *> *points = [NSMutableArray new];
    [points addObjectsFromArray:_before.points];
    [points addObjectsFromArray:_after.points];
    
    _before.points = [[points subarrayWithRange:NSMakeRange(0, position)] mutableCopy];
    _after.points = [[points subarrayWithRange:NSMakeRange(position, points.count - position)] mutableCopy];
    
    [self updateSegmentsForSnap:YES];
}

- (void) preAddPoint:(NSInteger)position mode:(EOAAddPointMode)mode point:(OASWptPt *)point
{
    switch (mode) {
        case EOAAddPointModeUndefined:
        {
            if (_appMode != DEFAULT_APP_MODE)
            {
                [point setProfileTypeProfileType:_appMode.stringKey];
            }
            break;
        }
        case EOAAddPointModeAfter:
        {
            NSArray<OASWptPt *> *points = self.getBeforePoints;
            if (position > 0 && position <= points.count)
            {
                OASWptPt *prevPt = points[position - 1];
                if (prevPt.isGap)
                {
                    if (position == points.count && self.getAfterPoints.count == 0)
                    {
                        if (_appMode != DEFAULT_APP_MODE)
                        {
                            [point setProfileTypeProfileType:_appMode.stringKey];
                        }
                    }
                    else
                    {
                        [point setGap];
                        OASWptPt *pt = position > 1 ? points[position - 2] : nil;
                        if (pt && !pt.isGap)
                        {
                            if ([pt hasProfile])
                            {
                                [prevPt setProfileTypeProfileType:pt.getProfileType];
                            }
                            else
                            {
                                [prevPt removeProfileType];
                            }
                        }
                        else
                        {
                            [prevPt removeProfileType];
                        }
                    }
                }
                else if ([prevPt hasProfile])
                {
                    [point setProfileTypeProfileType:prevPt.getProfileType];
                }
            }
            else if (_appMode != DEFAULT_APP_MODE)
            {
                [point setProfileTypeProfileType:_appMode.stringKey];
            }
            break;
        }
        case EOAAddPointModeBefore: {
            NSArray<OASWptPt *> *points = self.getAllPoints;
            OASWptPt *profilePoint = nil;
            if (position > 0 && position <= points.count && !points[position - 1].isGap)
                profilePoint = points[position - 1];
            else if (position >= 0 && position < points.count && !points[position].isGap)
                profilePoint = points[position];
            NSString *profile = profilePoint ? profilePoint.getProfileType : _appMode.stringKey;
            if (profile.length > 0 && ![profile isEqualToString:DEFAULT_APP_MODE.stringKey])
                [point setProfileTypeProfileType:profile];
            else
                [point removeProfileType];
            break;
        }
    }
}

- (void) addPoint:(OASWptPt *)pt
{
    [self addPoint:pt mode:EOAAddPointModeUndefined];
}

- (void) addPoint:(OASWptPt *)pt mode:(EOAAddPointMode)mode
{
    if (mode == EOAAddPointModeAfter || mode == EOAAddPointModeBefore)
        [self preAddPoint:self.getBeforePoints.count mode:mode point:pt];
    _before.points = [[_before.points arrayByAddingObject:pt] mutableCopy];
    [self updateSegmentsForSnap:NO];
}

- (void) addPoint:(NSInteger)position pt:(OASWptPt *)pt
{
    [self addPoint:position point:pt mode:EOAAddPointModeUndefined];
}

- (void) addPoint:(NSInteger)position point:(OASWptPt *)pt mode:(EOAAddPointMode)mode
{
    if (mode == EOAAddPointModeAfter || mode == EOAAddPointModeBefore)
        [self preAddPoint:position mode:mode point:pt];
    NSMutableArray<OASWptPt *> *points = [NSMutableArray arrayWithArray:_before.points];
    if (position < 0 || position > points.count)
    {
        NSLog(@"[OAMeasurementEditingContext] [ERROR] Invalid insert index: %ld (count=%lu)", (long)position, (unsigned long)points.count);
        position = MIN(MAX(position, 0), points.count);
    }
    [points insertObject:pt atIndex:position];
    _before.points = points;
    [self updateSegmentsForSnap:false];
}

- (void) addPoints:(NSArray<OASWptPt *> *)points
{
    NSMutableArray<OASWptPt *> *pnts = [NSMutableArray arrayWithArray:_before.points];
    [pnts addObjectsFromArray:points];
    _before.points = pnts;
    [self updateSegmentsForSnap:NO];
}

- (void) setPoints:(NSArray<OASWptPt *> *)points
{
    _before.points =  [points mutableCopy];
}

- (OASWptPt *) removePoint:(NSInteger)position updateSnapToRoad:(BOOL)updateSnapToRoad
{
    if (position < 0 || position >= _before.points.count)
        return [[OASWptPt alloc] init];
    NSMutableArray<OASWptPt *> *points = [NSMutableArray arrayWithArray:_before.points];
    OASWptPt *pt = points[position];
    if (updateSnapToRoad && position > 0 && pt.isGap)
    {
        OASWptPt *prevPt = _before.points[position - 1];
        if (!prevPt.isGap)
            [prevPt setGap];
    }
    [points removeObjectAtIndex:position];
    _before.points = points;
    if (updateSnapToRoad)
        [self updateSegmentsForSnap:NO];
    return pt;
}

- (void) trimBefore:(NSInteger)selectedPointPosition
{
    [self splitSegments:selectedPointPosition];
    [self clearBeforeSegments];
}

- (void) trimAfter:(NSInteger)selectedPointPosition
{
    [self splitSegments:selectedPointPosition + 1];
    [self clearAfterSegments];
}

- (void) splitPoints:(NSInteger) selectedPointPosition after:(BOOL)after
{
    NSInteger pointIndex = after ? selectedPointPosition : selectedPointPosition - 1;
    if (pointIndex >=0 && pointIndex < _before.points.count)
    {
        OASWptPt *point = _before.points[pointIndex];
        OASWptPt *nextPoint = _before.points.count > pointIndex + 1 ? _before.points[pointIndex + 1] : nil;
        [point setGap];
        
        NSMutableArray<OASWptPt *> *points = [NSMutableArray arrayWithArray:_before.points];
        [points removeObjectAtIndex:pointIndex];
        [points insertObject:point atIndex:pointIndex];
        _before.points = points;
        
        if (point)
            [_roadSegmentData removeObjectForKey:[OAWptPtPair pairWithFirst:point second:nextPoint]];
        [self updateSegmentsForSnap:NO];
    }
}

- (void) joinPoints:(NSInteger) selectedPointPosition
{
    OASWptPt *gapPoint = [[OASWptPt alloc] init];
    NSInteger gapIndex = -1;
    if ([self isFirstPointSelected:selectedPointPosition outer:NO])
    {
        if (selectedPointPosition - 1 >= 0)
        {
            gapPoint = _before.points[selectedPointPosition - 1];
            gapIndex = selectedPointPosition - 1;
        }
    }
    else if ([self isLastPointSelected:selectedPointPosition outer:NO])
    {
        gapPoint = _before.points[selectedPointPosition];
        gapIndex = selectedPointPosition;
    }
    if (gapPoint)
    {
        [gapPoint removeProfileType];

        NSMutableArray<OASWptPt *> *points = [NSMutableArray arrayWithArray:_before.points];
        [points removeObjectAtIndex:gapIndex];
        [points insertObject:gapPoint atIndex:gapIndex];
        _before.points = points;
        
        [self updateSegmentsForSnap:NO];
    }
}

- (void) clearSegments
{
    [self clearBeforeSegments];
    [self clearAfterSegments];
    [self clearSnappedToRoadPoints];
}

- (void) clearBeforeSegments
{
    _before.points = [@[] mutableCopy];
    [_beforeSegments removeAllObjects];
    if (_beforeSegmentsForSnap != nil)
        [_beforeSegmentsForSnap removeAllObjects];
}

- (void) clearAfterSegments
{
    _after.points = [@[] mutableCopy];
    [_afterSegments removeAllObjects];
    if (_afterSegmentsForSnap != nil)
        [_afterSegmentsForSnap removeAllObjects];
}

- (BOOL) isFirstPointSelected
{
    return _selectedPointPosition == 0;
}

- (BOOL) isLastPointSelected
{
    return _selectedPointPosition == self.getPointsCount - 1;
}

- (BOOL) isFirstPointSelected:(BOOL)outer
{
    return [self isFirstPointSelected:_selectedPointPosition outer:outer];
}

- (BOOL) isFirstPointSelected:(NSInteger)selectedPointPosition outer:(BOOL)outer
{
    if (outer)
        return _selectedPointPosition == 0;
    else
        return [self isBorderPointSelected:selectedPointPosition first:YES];
}

- (BOOL) isLastPointSelected:(BOOL)outer
{
    return [self isLastPointSelected:_selectedPointPosition outer:outer];
}

- (BOOL) isLastPointSelected:(NSInteger)selectedPointPosition outer:(BOOL)outer
{
    if (outer)
        return _selectedPointPosition == self.getPointsCount - 1;
    else
        return [self isBorderPointSelected:selectedPointPosition first:NO];
}

- (BOOL) isBorderPointSelected:(NSInteger) selectedPointPosition first:(BOOL)first
{
    NSArray<OASWptPt *> *points = [self getPoints];
    if (selectedPointPosition < 0 || selectedPointPosition >= (NSInteger)points.count)
        return NO;

    OASWptPt *selectedPoint = points[selectedPointPosition];
    NSArray <OASTrkSegment *> *segments = [NSArray arrayWithArray: [self getBeforeSegments]];
    NSInteger count = 0;
    for (OASTrkSegment *segment in segments)
    {
        NSInteger i = [segment.points indexOfObject:selectedPoint];
        if (i != NSNotFound)
        {
            NSInteger segmentPosition = selectedPointPosition - count;
            return first ? segmentPosition == 0 : segmentPosition == (NSInteger) segment.points.count - 1;
        }
        else
        {
            count += segment.points.count;
        }
    }
    return NO;
}

- (BOOL)isInAddPointMode
{
    return _addPointMode != EOAAddPointModeUndefined;
}

- (OAApplicationMode *) getSelectedPointAppMode
{
    return [self getPointAppMode:_selectedPointPosition];
}

- (OAApplicationMode *) getBeforeSelectedPointAppMode
{
    return [self getPointAppMode:MAX(_selectedPointPosition - 1, 0)];
}

- (OAApplicationMode *) getPointAppMode:(NSInteger)pointPosition
{
    NSString *profileType = [self getPoints][pointPosition].getProfileType;
    return [OAApplicationMode valueOfStringKey:profileType def:OAApplicationMode.DEFAULT];
}

- (NSArray<OAWptPtPair *> *) getPointsToCalculate
{
    NSMutableArray<OAWptPtPair *> *res = [NSMutableArray new];
    for (NSArray<OASWptPt *> *points in @[_before.points, _after.points])
    {
        NSInteger segmentStart = 0;
        BOOL hasRoute = NO;
        for (NSInteger i = 0; i < points.count; i++)
        {
            if (points[i].isGap || i == points.count - 1)
            {
                for (NSInteger j = segmentStart; j < i; j++)
                {
                    OAWptPtPair *pair = [OAWptPtPair pairWithFirst:points[j] second:points[j + 1]];
                    if (_roadSegmentData[pair] == nil && (points[j].hasProfile || hasRoute))
                        [res addObject:pair];
                }
                segmentStart = i + 1;
                hasRoute = NO;
            }
            else if (_roadSegmentData[[OAWptPtPair pairWithFirst:points[i] second:points[i + 1]]] != nil)
            {
                hasRoute = YES;
            }
        }
    }
    return res;
}

- (NSArray<OAWptPtPair *> *)getOrderedRoadSegmentDataKeys
{
    NSMutableArray<OAWptPtPair *> *keys = [NSMutableArray new];
    for (NSArray<OASWptPt *> *points in @[_before.points, _after.points])
    {
        for (NSInteger i = 0; i < ((NSInteger)points.count) - 1; i++)
        {
            [keys addObject:[OAWptPtPair pairWithFirst:points[i] second:points[i + 1]]];
        }
    }
    return keys;
}

- (void)removeUnusedRoadSegmentData
{
    NSSet<OAWptPtPair *> *usedPairs = [NSSet setWithArray:[self getOrderedRoadSegmentDataKeys]];
    NSMutableArray<OAWptPtPair *> *unusedPairs = [NSMutableArray array];
    for (OAWptPtPair *pair in _roadSegmentData.allKeys)
    {
        if (![usedPairs containsObject:pair])
            [unusedPairs addObject:pair];
    }
    [_roadSegmentData removeObjectsForKeys:unusedPairs];
}

- (void)scheduleRouteCalculateIfNotEmpty
{
    if (_before.points.count == 0 && _after.points.count == 0)
        return;
    OARoutingHelper *routingHelper = OARoutingHelper.sharedInstance;
    id<OASnapToRoadProgressDelegate> progressDelegate = self.progressDelegate;
    BOOL canStartCalculation = !routingHelper.isRouteBeingCalculated
        || _calculationProgress.isCancelled;
    if (progressDelegate != nil && canStartCalculation)
    {
        OARouteCalculationParams *params = [self getParams:YES];
        if (params != nil)
        {
            dispatch_async(dispatch_get_main_queue(), ^{
                [progressDelegate showProgressBar];
            });
            [routingHelper startRouteCalculationThread:params paramsChanged:YES updateProgress:YES];
        }
    }
}
  
- (void)recreateSegments:(NSMutableArray<OASTrkSegment *> *)segments segmentsForSnap:(NSMutableArray<OASTrkSegment *> *)segmentsForSnap points:(NSArray<OASWptPt *> *)points calculateIfNeeded:(BOOL)calculateIfNeeded
{
    NSMutableArray<NSNumber *> *roadSegmentIndexes = [NSMutableArray new];
    OASTrkSegment *s = [[OASTrkSegment alloc] init];
    [segments addObject:s];
    BOOL defaultMode = YES;
    if (points.count > 1)
    {
        for (NSInteger i = 0; i < points.count; i++)
        {
            OASWptPt *point = points[i];
            OASWptPt *nextPoint = i + 1 < points.count ? points[i + 1] : nil;
            
            [s.points addObject:point];
            NSString *profileType = point.getProfileType;
            BOOL addIntermediates = nextPoint && [self shouldAddIntermediatesFrom:point to:nextPoint];
            
            if (profileType || addIntermediates)
            {
                BOOL isDefault = !profileType || [profileType isEqualToString:OAApplicationMode.DEFAULT.stringKey];
                BOOL isGap = point.isGap;
                if (defaultMode && (!isDefault || addIntermediates) && !isGap)
                {
                    [roadSegmentIndexes addObject:@(segments.count - 1)];
                    defaultMode = NO;
                }
                if (isGap)
                {
                    if (s.points && s.points.count > 0)
                    {
                        s = [[OASTrkSegment alloc] init];
                        [segments addObject:s];
                        defaultMode = YES;
                    }
                }
            }
        }
    }
    else
    {
        [s.points addObjectsFromArray:points];
    }
    if (s.points.count == 0)
        [segments removeObject:s];
    
    if (segments.count > 0)
    {
        for (OASTrkSegment *segment in segments)
        {
            OASTrkSegment *segmentForSnap = [[OASTrkSegment alloc] init];
            NSMutableArray<OASWptPt *> *segmentPoints = segment.points;
            NSMutableArray<OASWptPt *> *segmentForSnapPoints = segmentForSnap.points;
            
            for (NSInteger i = 0; i < (NSInteger) segmentPoints.count - 1; i++)
            {
                OASWptPt *point = segmentPoints[i];
                OASWptPt *nextpPoint = segmentPoints[i + 1];
                OAWptPtPair *pair = [OAWptPtPair pairWithFirst:point second:nextpPoint];
                
                OARoadSegmentData *data = _roadSegmentData[pair];
                NSArray<OASWptPt *> *pts = data != nil ? data.gpxPoints : nil;
                
                if (pts != nil)
                {
                    [segmentForSnapPoints addObjectsFromArray:pts];
                }
                else
                {
                    if (calculateIfNeeded && [roadSegmentIndexes containsObject:@(segmentsForSnap.count)])
                        [self scheduleRouteCalculateIfNotEmpty];
                    if (segmentForSnapPoints.count == 0)
                        [segmentForSnapPoints addObject:point];
                    [segmentForSnapPoints addObject:nextpPoint];
                }
            }
            if (segmentForSnapPoints.count == 0)
                [segmentForSnapPoints addObjectsFromArray:segmentPoints];
            [segmentsForSnap addObject:segmentForSnap];
        }
    }
    else if (points.count > 0)
    {
        OASTrkSegment *segmentForSnap = [[OASTrkSegment alloc] init];
        segmentForSnap.points = [points mutableCopy];
        [segmentsForSnap addObject:segmentForSnap];
    }
}

- (BOOL) shouldAddIntermediatesFrom:(OASWptPt *)start to:(OASWptPt *)end
{
    return _insertIntermediates &&
        (![start getProfileType] || [[start getProfileType] isEqualToString:DEFAULT_APP_MODE.stringKey]) &&
        ![end isGap] &&
        ((int) [OAMapUtils getDistance:start.lat lon1:start.lon lat2:end.lat lon2:end.lon] / MIN_METERS_BETWEEN_INTERMEDIATES) >= 2;
}

- (void) setInsertIntermediates:(BOOL)insertIntermediates
{
    if (_insertIntermediates != insertIntermediates)
    {
        _insertIntermediates = insertIntermediates;
        [self recalculateRouteSegmentsWithMode:DEFAULT_APP_MODE];
    }
}

- (void) recalculateRouteSegmentsWithMode:(OAApplicationMode *) mode
{
    BOOL changed = NO;

    if (!mode)
    {
        [_roadSegmentData removeAllObjects];
        changed = YES;
    } else
    {
        NSString *modeKey = mode.stringKey;
        BOOL isDefaultMode = [modeKey isEqualToString:DEFAULT_APP_MODE.stringKey];

        for (OAWptPtPair *pair in [self getOrderedRoadSegmentDataKeys])
        {
            OASWptPt *first = pair.first;
            OASWptPt *second = pair.second;
            NSString *pointModeKey = [first getProfileType];

            BOOL recalculateStraightSegment = isDefaultMode &&
                                              (pointModeKey == nil || [modeKey isEqualToString:pointModeKey]) &&
                                              [self shouldAddIntermediatesFrom:first to:second];

            if (recalculateStraightSegment)
            {
                [self.roadSegmentData removeObjectForKey:pair];
                changed = YES;
            } else if ([modeKey isEqualToString:pointModeKey])
            {
                if (_roadSegmentData[pair])
                {
                    [_roadSegmentData removeObjectForKey:pair];
                    changed = YES;
                }
            }
        }
    }

    if (changed) {
        [self updateSegmentsForSnap:NO];
    }
}

- (NSArray<OASWptPt *> *)collectRoutePointsFromSegment:(OASTrkSegment *)segment segmentInd:(NSInteger)segmentInd
{
    NSArray<OASWptPt *> *routePointsRte = [_gpxData.gpxFile getRoutePointsRouteIndex:(int)segmentInd];
    NSMutableArray<OASWptPt *> *routePoints = [NSMutableArray arrayWithArray:routePointsRte];
    NSArray<OASWptPt *> *points = segment.points;
    NSInteger prevPointIndex = 0;
    if (routePoints.count == 0 && points.count > 1)
    {
        [routePoints addObject:points[0]];
        [routePoints addObject:points[points.count - 1]];
    }
    
    OARouteImporter *routeImporter = [[OARouteImporter alloc] initWithTrkSeg:segment segmentRoutePoints:routePoints];
    NSMutableArray<OASRouteSegmentResult *> *routeSegments = [[routeImporter importRoute] mutableCopy];
    
    for (NSInteger i = 0; i < (NSInteger) routePoints.count - 1; i++)
    {
        OAWptPtPair *pair = [OAWptPtPair pairWithFirst:routePoints[i] second:routePoints[i + 1]];
        NSInteger startIndex = pair.first.getTrkPtIndex;
        if (startIndex < 0 || startIndex < prevPointIndex || startIndex >= points.count)
            startIndex = [self findPointIndex:pair.first points:points firstIndex:prevPointIndex];
        NSInteger endIndex = pair.second.getTrkPtIndex;
        if (endIndex < 0 || endIndex < startIndex || endIndex >= points.count)
            endIndex = [self findPointIndex:pair.second points:points firstIndex:startIndex];
        if (endIndex + 1 == points.count)
            endIndex++;
        if (startIndex >= 0 && endIndex >= 0)
        {
            NSMutableArray<OASWptPt *> *pairPoints = [NSMutableArray new];
            for (NSInteger j = startIndex; j < endIndex && j < points.count; j++)
            {
                [pairPoints addObject:points[j]];
                prevPointIndex = j;
            }
            if (points.count > prevPointIndex + 1 && i == routePoints.count - 2)
                [pairPoints addObject:points[prevPointIndex + 1]];
            
            NSInteger k = endIndex - startIndex - 1;
            NSMutableArray<OASRouteSegmentResult *> *pairSegments = [NSMutableArray array];
            if (k == 0 && routeSegments.count > 0)
            {
                [pairSegments addObject:routeSegments[0]];
                [routeSegments removeObjectAtIndex:0];
            }
            else
            {
                while (routeSegments.count > 0 && k > 0)
                {
                    OASRouteSegmentResult *seg = routeSegments[0];
                    [pairSegments addObject:seg];
                    [routeSegments removeObjectAtIndex:0];
                    k -= abs([seg getEndPointIndex] - [seg getStartPointIndex]);
                }
            }
            OAApplicationMode *appMode = [OAApplicationMode valueOfStringKey:pair.first.getProfileType def:OAApplicationMode.DEFAULT];
            _roadSegmentData[pair] = [[OARoadSegmentData alloc] initWithAppMode:appMode start:pair.first end:pair.second points:pairPoints segments:pairSegments];
        }
    }
    return routePoints;
}

- (void) addPoints
{
    OAGpxData *gpxData = self.gpxData;
    if (gpxData == nil || gpxData.gpxFile == nil)
        return;
    OASGpxFile *gpxFile = gpxData.gpxFile;
    if (gpxFile.hasRtePt && !gpxFile.hasTrkPt)
    {
        [self addPoints:gpxFile.getRoutePoints];
        return;
    }
    NSArray<OASTrkSegment *> *segments = [gpxData.gpxFile getNonEmptyTrkSegmentsRoutesOnly:NO];
    if (segments.count == 0)
        return;

    if (_selectedSegment != -1 && segments.count > _selectedSegment)
    {
        OASTrkSegment *seg = segments[_selectedSegment];
        if (seg.hasRoute)
            [self addPoints:[self collectRoutePointsFromSegment:seg segmentInd:_selectedSegment]];
        else
            [self addPoints:seg.points];
    }
    else
    {
        for (NSInteger si = 0; si < segments.count; si++)
        {
            OASTrkSegment *segment = segments[si];
            if (segment.hasRoute)
            {
                NSArray<OASWptPt *> *routePoints = [self collectRoutePointsFromSegment:segment segmentInd:si];
                if (routePoints.count > 0 && si < segments.count - 1)
                    [routePoints[routePoints.count - 1] setGap];
                [self addPoints:routePoints];
            }
            else
            {
                NSArray<OASWptPt *> *points = segment.points;
                [self addPoints:points];
                if (points.count > 0 && si < segments.count - 1)
                    [points[points.count - 1] setGap];
            }
        }
    }
}

- (NSArray<OASWptPt *> *) setPoints:(OAGpxRouteApproximation *)gpxApproximation originalPoints:(NSArray<OASWptPt *> *)originalPoints mode:(OAApplicationMode *)mode
{
	if (gpxApproximation == nil || gpxApproximation.finalPoints.count == 0 || gpxApproximation.fullRoute.count == 0)
		return nil;
	
	NSMutableArray<OASWptPt *> *routePoints = [NSMutableArray array];
	int64_t initialTimestamp = originalPoints.count == 0 ? 0 : originalPoints.firstObject.time;
	OAGpxTimeCalculator *timeCalculator = [[OAGpxTimeCalculator alloc]
		initWithInitialTimestamp:initialTimestamp];
	NSArray<OASGpxPoint *> *gpxPoints = gpxApproximation.finalPoints;
	for (NSInteger i = 0; i < gpxPoints.count; i++)
	{
		OASGpxPoint *gp1 = gpxPoints[i];
		BOOL lastGpxPoint = [self isLastGpxPoint:gpxPoints index:i];
		NSMutableArray<OASWptPt *> *points = [NSMutableArray array];
		NSMutableArray<OASRouteSegmentResult *> *segments = [NSMutableArray array];
		for (OASRouteSegmentResult *seg in gp1.routeToTarget)
		{
			if ([seg getStartPointIndex] != [seg getEndPointIndex])
				[segments addObject:seg];
		}
		BOOL duplicatePoint = [self needDuplicatePoint:gpxPoints index:i];
		for (NSInteger k = 0; k < (NSInteger) segments.count; k++)
		{
			OASRouteSegmentResult *seg = segments[k];
			BOOL includeEndPoint = (duplicatePoint || lastGpxPoint) && k == (NSInteger) segments.count - 1;
			[timeCalculator fillPointsArray:points segment:seg includeEndPoint:includeEndPoint];
		}
		if (points.count > 0)
		{
			OASWptPt *wp1 = [[OASWptPt alloc] init];
			wp1.lat = gp1.loc.latitude;
			wp1.lon = gp1.loc.longitude;
			[wp1 setProfileTypeProfileType:mode.stringKey];
			[routePoints addObject:wp1];
			OASWptPt *wp2 = [[OASWptPt alloc] init];
			if (lastGpxPoint)
			{
				OASWptPt *lastObject = points.lastObject;
				wp2.lat = lastObject.lat;
				wp2.lon = lastObject.lon;
				[routePoints addObject:wp2];
			}
			else
			{
				OASGpxPoint *gp2 = gpxPoints[i + 1];
				wp2.lat = gp2.loc.latitude;
				wp2.lon = gp2.loc.longitude;
			}
			[wp2 setProfileTypeProfileType:mode.stringKey];
			OAWptPtPair *pair = [OAWptPtPair pairWithFirst:wp1 second:wp2];
			if (_roadSegmentData[pair] == nil)
				_roadSegmentData[pair] = [[OARoadSegmentData alloc] initWithAppMode:_appMode start:pair.first end:pair.second points:points segments:segments];
		}
		if (lastGpxPoint)
			break;
	}
	OASWptPt *lastOriginalPoint = originalPoints.lastObject;
	OASWptPt *lastRoutePoint = routePoints.lastObject;
	if (lastOriginalPoint.isGap)
		[lastRoutePoint setGap];
	
	[self replacePoints:originalPoints points:routePoints];
	return routePoints;
}

- (BOOL)needDuplicatePoint:(NSArray<OASGpxPoint *> *)gpxPoints index:(NSInteger)index
{
	if (index == gpxPoints.count - 1)
		return NO;
	NSArray<OASRouteSegmentResult *> *routeToTarget = gpxPoints[index].routeToTarget;
	NSArray<OASRouteSegmentResult *> *nextRouteToTarget = gpxPoints[index + 1].routeToTarget;
	return routeToTarget.count > 0 && nextRouteToTarget.count > 0
		&& [[routeToTarget.lastObject getEndPoint] isEqual:[nextRouteToTarget.firstObject getStartPoint]];
}

- (void) replacePoints:(NSArray<OASWptPt *> *)originalPoints points:(NSArray<OASWptPt *> *)points
{
	if (originalPoints.count > 1)
	{
		// by identity: isEqual: is by coordinates, and a track can hold the same point in two segments,
		// or a loop segment that ends where it starts. The original points are this context's own
		// objects, and neither a segment that failed to approximate nor a routed one shifts them
		NSInteger firstPointIndex = [_before.points indexOfObjectIdenticalTo:originalPoints.firstObject];
		NSInteger lastPointIndex = [_before.points indexOfObjectIdenticalTo:originalPoints.lastObject];
		NSMutableArray<OASWptPt *> *newPoints = [NSMutableArray array];
		if (firstPointIndex != NSNotFound && lastPointIndex != NSNotFound)
		{
			[newPoints addObjectsFromArray:[_before.points subarrayWithRange:NSMakeRange(0, firstPointIndex)]];
			[newPoints addObjectsFromArray:points];
			if (_before.points.count > lastPointIndex + 1)
			{
				[newPoints addObjectsFromArray:[_before.points subarrayWithRange:NSMakeRange(lastPointIndex + 1,  _before.points.count - (lastPointIndex + 1))]];
			}
		}
		else
		{
			[newPoints addObjectsFromArray:points];
		}
		_before.points = newPoints;
	}
	else
	{
        _before.points = [points mutableCopy];
	}
	if (!_batchPointUpdates)
	{
		[self removeUnusedRoadSegmentData];
		[self updateSegmentsForSnap:NO];
	}
}

- (BOOL) isLastGpxPoint:(NSArray<OASGpxPoint *> *)gpxPoints index:(NSInteger)index
{
	if (index == gpxPoints.count - 1)
	{
		return YES;
	}
	else
	{
		for (NSInteger i = index + 1; i < gpxPoints.count; i++)
		{
			OASGpxPoint *gp = gpxPoints[i];
			for (OASRouteSegmentResult *seg in gp.routeToTarget)
			{
				if ([seg getStartPointIndex] != [seg getEndPointIndex])
				{
					return NO;
				}
			}
			
		}
	}
	return YES;
}

- (BOOL) canSplit:(BOOL)after
{
    NSArray<OASWptPt *> *points = [self getPoints];
    if (self.selectedPointPosition < 0 || points.count < self.selectedPointPosition)
        return NO;

    OASWptPt *selectedPoint = points[self.selectedPointPosition];
    NSArray<OASTrkSegment *> *segments = [self getBeforeSegments];
    for (OASTrkSegment *segment in segments)
    {
        NSInteger i = [segment.points indexOfObject:selectedPoint];
        if (i != NSNotFound)
        {
            return after ? i < segment.points.count - 2 : i > 1;
        }
    }
    return NO;
}

- (NSInteger) findPointIndex:(OASWptPt *)point points:(NSArray<OASWptPt *> *)points firstIndex:(NSInteger)firstIndex
{
    double minDistance = DBL_MAX;
    NSInteger index = 0;
    for (NSInteger i = MAX(0, firstIndex); i < points.count; i++)
    {
        double distance = getDistance(point.getLatitude, point.getLongitude, points[i].getLatitude, points[i].getLongitude);
        if (distance < minDistance)
        {
            minDistance = distance;
            index = i;
        }
    }
    return index;
}

- (void) updateSegmentsForSnap
{
    [self updateSegmentsForSnap:YES];
}

- (void) updateSegmentsForSnap:(BOOL)both
{
    [self updateSegmentsForSnap:both calculateIfNeeded:YES];
}

- (void) updateSegmentsForSnap:(BOOL)both calculateIfNeeded:(BOOL)calculateIfNeeded
{
    _beforeSegments = [NSMutableArray new];
    _beforeSegmentsForSnap = [NSMutableArray new];
    [self recreateSegments:_beforeSegments
           segmentsForSnap:_beforeSegmentsForSnap
                    points:_before.points
         calculateIfNeeded:calculateIfNeeded];
    if (both)
    {
        _afterSegments = [NSMutableArray new];
        _afterSegmentsForSnap = [NSMutableArray new];
        [self recreateSegments:_afterSegments
               segmentsForSnap:_afterSegmentsForSnap
                        points:_after.points
             calculateIfNeeded:calculateIfNeeded];
    }
}


- (void) cancelSnapToRoad
{
    _currentPair = nil;
    _params = nil;
    __weak __typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (weakSelf.progressDelegate)
            [weakSelf.progressDelegate hideProgressBar];
    });
    if (_calculationProgress != nil)
    {
        _calculationProgress.isCancelled = YES;
        [OANativeRoutingMemoryGuard clearMemoryLimitExceededForProgress:_calculationProgress];
    }
}

- (OARouteCalculationParams *) getParams:(BOOL)resetCounter
{
    NSArray<OAWptPtPair *> *pointsToCalculate = [self getPointsToCalculate];
    if (pointsToCalculate.count == 0)
        return nil;
    if (resetCounter)
    {
        _calculatedPairs = 0;
        _pointsToCalculateSize = pointsToCalculate.count;
    }
    OAWptPtPair *currentPair = pointsToCalculate.firstObject;
    CLLocation *start = [[CLLocation alloc] initWithLatitude:currentPair.first.getLatitude longitude:currentPair.first.getLongitude];
    
    CLLocation *end = [[CLLocation alloc] initWithLatitude:currentPair.second.getLatitude longitude:currentPair.second.getLongitude];
    
//    RouteRegion reg = new RouteRegion();
//    reg.initRouteEncodingRule(0, "highway", RouteResultPreparation.UNMATCHED_HIGHWAY_TYPE);
    
    OARouteCalculationParams *params = [[OARouteCalculationParams alloc] init];
    params.inSnapToRoadMode = YES;
    params.start = start;
    
    OAApplicationMode *appMode = [OAApplicationMode valueOfStringKey:currentPair.first.getProfileType def:OAApplicationMode.DEFAULT];
    params.end = end;
    [OARoutingHelper applyApplicationSettings:params appMode:appMode];
    params.mode = appMode;
    
    _calculationProgress = [[OASRouteCalculationProgress alloc] init];
    params.calculationProgress = _calculationProgress;
    params.calculationProgressCallback = self;

    params.resultListener = self;
    
    _params = params;
    _currentPair = currentPair;
    
    return params;
}

- (NSArray<NSArray<OASWptPt *> *> *) getRoutePoints
{
    NSMutableArray<NSArray <OASWptPt *> *> *res = [NSMutableArray new];
    NSMutableArray<OASWptPt *> *plainPoints = [NSMutableArray arrayWithArray:_before.points];
    [plainPoints addObjectsFromArray:_after.points];
    NSMutableArray<OASWptPt *> *points = [NSMutableArray new];
    for (OASWptPt *point in plainPoints)
    {
        if (point.getTrkPtIndex != -1)
        {
            [points addObject:point];
            if (point.isGap)
            {
                [res addObject:[NSArray arrayWithArray:points]];
                [points removeAllObjects];
            }
        }
    }
    if (points.count > 0)
        [res addObject:points];
    return res;
}

- (OASGpxFile *) exportGpx:(NSString *)gpxName
{
    if (_before.points.count == 0)
        return nil;
    
    NSArray<OASWptPt *> *points = nil;
    if (_gpxData != nil && _gpxData.gpxFile != nil)
        points = [_gpxData.gpxFile getPointsList];
    
    return [OARouteExporter exportRoute:gpxName trkSegments:[self getRouteSegments] points:points routePoints:[self getRoutePoints]];
}

- (nullable OASGpxFile *) exportGpx:(NSString *)gpxName startPointIndex:(NSInteger)startPointIndex endPointIndex:(NSInteger)endPointIndex
{
    NSArray<OASWptPt *> *allPoints = [self getPoints];
    if (startPointIndex < 0 || endPointIndex < startPointIndex || endPointIndex >= (NSInteger)allPoints.count)
        return nil;

    NSMutableArray<NSNumber *> *savedTrkPtIndexes = [NSMutableArray arrayWithCapacity:(endPointIndex - startPointIndex + 1)];
    for (NSInteger i = startPointIndex; i <= endPointIndex; i++)
        [savedTrkPtIndexes addObject:@(allPoints[i].getTrkPtIndex)];

    OASTrkSegment *trackSegment = [self getRouteSegment:startPointIndex endPointIndex:endPointIndex];

    NSArray<NSArray<OASWptPt *> *> *routePointGroups = nil;
    if (trackSegment != nil)
    {
        NSInteger lastTrackIndex = (NSInteger)trackSegment.points.count - 1;
        NSMutableArray<OASWptPt *> *routePoints = [NSMutableArray array];
        BOOL routePointsValid = YES;
        for (NSInteger i = startPointIndex; i <= endPointIndex; i++)
        {
            NSInteger trkPtIndex = allPoints[i].getTrkPtIndex;
            if (trkPtIndex == -1)
                continue;
            if (i == endPointIndex)
                trkPtIndex = lastTrackIndex;
            if (trkPtIndex < 0 || trkPtIndex > lastTrackIndex)
            {
                routePointsValid = NO;
                break;
            }
            OASWptPt *routePoint = [[OASWptPt alloc] initWithWptPt:allPoints[i]];
            [routePoint setTrkPtIndexIndex:(int)trkPtIndex];
            [routePoints addObject:routePoint];
        }
        routePointGroups = (routePointsValid && routePoints.count > 0) ? @[routePoints] : nil;
    }

    for (NSInteger i = startPointIndex; i <= endPointIndex; i++)
        [allPoints[i] setTrkPtIndexIndex:savedTrkPtIndexes[i - startPointIndex].intValue];

    if (trackSegment == nil)
        return nil;

    return [OARouteExporter exportRoute:gpxName trkSegments:@[trackSegment] points:nil routePoints:routePointGroups];
}

- (NSArray<OASTrkSegment *> *) getRouteSegments
{
    NSMutableArray<OASTrkSegment *> *res = [NSMutableArray new];
    NSMutableArray<NSNumber *> *lastPointIndexes = [NSMutableArray new];
    for (NSInteger i = 0; i < _before.points.count; i++)
    {
        OASWptPt *pt = _before.points[i];
        if (pt.isGap)
            [lastPointIndexes addObject:@(i)];
    }
    if (lastPointIndexes.count == 0 || lastPointIndexes.lastObject.integerValue < _before.points.count - 1)
        [lastPointIndexes addObject:@(_before.points.count - 1)];
    NSInteger firstPointIndex = 0;
    for (NSNumber *lastPointIndex in lastPointIndexes)
    {
        OASTrkSegment *segment = [self getRouteSegment:firstPointIndex endPointIndex:lastPointIndex.integerValue];
        if (segment)
            [res addObject:segment];
        firstPointIndex = lastPointIndex.integerValue + 1;
    }
    return res;
}

- (BOOL)routeSegment:(OASRouteSegmentResult *)segment matchesPoints:(NSArray<OASWptPt *> *)points atIndex:(NSInteger)index
{
    int start = [segment getStartPointIndex];
    int end = [segment getEndPointIndex];
    OASRouteDataObject *road = segment.getObject;
    if (start < 0 || end < 0 || start >= road.getPointsLength || end >= road.getPointsLength)
        return NO;

    NSInteger count = abs(end - start) + 1;
    if (index < 0 || index + count > points.count)
        return NO;

    int step = end >= start ? 1 : -1;
    for (NSInteger offset = 0; offset < count; offset++)
    {
        OASWptPt *point = points[index + offset];
        int roadIndex = start + (int)offset * step;
        int64_t pointX = [OASKMapUtils.shared get31TileNumberXLongitude:point.lon];
        int64_t pointY = [OASKMapUtils.shared get31TileNumberYLatitude:point.lat];
        if (llabs(pointX - [road getPoint31XTileI:roadIndex]) > 1
            || llabs(pointY - [road getPoint31YTileI:roadIndex]) > 1)
            return NO;
    }
    return YES;
}

- (OASWptPt *)getPairPointAt:(OAWptPtPair *)pair point:(OASWptPt *)pt first:(BOOL)first last:(BOOL)last
{
    if (first && [OAMapUtils areLatLonEqual:pt.getLatitude lon1:pt.getLongitude lat2:pair.first.getLatitude lon2:pair.first.getLongitude])
        return pair.first;
    if (last && [OAMapUtils areLatLonEqual:pt.getLatitude lon1:pt.getLongitude lat2:pair.second.getLatitude lon2:pair.second.getLongitude])
        return pair.second;
    return nil;
}

- (OASTrkSegment *)getRouteSegment:(NSInteger)startPointIndex endPointIndex:(NSInteger)endPointIndex
{
    BOOL hasCachedGeometry = NO;
    for (NSInteger index = startPointIndex; index < endPointIndex; index++)
    {
        OAWptPtPair *pair = [OAWptPtPair pairWithFirst:_before.points[index] second:_before.points[index + 1]];
        if (_roadSegmentData[pair].gpxPoints.count > 1)
        {
            hasCachedGeometry = YES;
            break;
        }
    }
    if (!hasCachedGeometry)
    {
        if (endPointIndex < startPointIndex)
            return nil;
        OASTrkSegment *segment = [[OASTrkSegment alloc] init];
        segment.points = [[_before.points subarrayWithRange:NSMakeRange(startPointIndex, endPointIndex + 1 - startPointIndex)] mutableCopy];
        return segment;
    }

    NSMutableArray<OASRouteSegmentResult *> *route = [NSMutableArray array];
    NSMutableArray<CLLocation *> *locations = [NSMutableArray new];
    NSMutableArray<NSNumber *> *routePointIndexes = [NSMutableArray arrayWithObject:@(0)];
    for (NSInteger i = startPointIndex; i < endPointIndex; i++)
    {
        OAWptPtPair *pair = [OAWptPtPair pairWithFirst:_before.points[i] second:_before.points[i + 1]];
        OARoadSegmentData *data = _roadSegmentData[pair];
        NSArray<OASWptPt *> *dataPoints = data.gpxPoints;
        NSArray<OASRouteSegmentResult *> *dataSegments = data.segments ?: @[];
        if (dataPoints.count < 2)
        {
            dataPoints = @[pair.first, pair.second];
            dataSegments = @[];
        }
        NSInteger coveredEdges = 0;
        for (OASRouteSegmentResult *segment in dataSegments)
        {
            NSInteger edgeCount = abs([segment getEndPointIndex] - [segment getStartPointIndex]);
            if (edgeCount == 0 || edgeCount >= dataPoints.count)
                continue;

            NSInteger segmentStartIndex = coveredEdges;
            while (segmentStartIndex + edgeCount < dataPoints.count
                   && ![self routeSegment:segment matchesPoints:dataPoints atIndex:segmentStartIndex])
                segmentStartIndex++;
            if (segmentStartIndex + edgeCount >= dataPoints.count)
                continue;

            if (segmentStartIndex > coveredEdges)
            {
                NSArray<OASWptPt *> *unmatchedPoints = [dataPoints subarrayWithRange:NSMakeRange(coveredEdges, segmentStartIndex - coveredEdges + 1)];
                [route addObject:[OASRoutePlannerFrontEnd.companion generateStraightLineSegmentAverageSpeed:[DEFAULT_APP_MODE defaultSpeed]
                                                                                                  points:[self waypointsToLatLons:unmatchedPoints]]];
            }
            [route addObject:segment];
            coveredEdges = segmentStartIndex + edgeCount;
        }
        if (coveredEdges < dataPoints.count - 1)
        {
            NSArray<OASWptPt *> *unmatchedPoints = [dataPoints subarrayWithRange:NSMakeRange(coveredEdges, dataPoints.count - coveredEdges)];
            [route addObject:[OASRoutePlannerFrontEnd.companion generateStraightLineSegmentAverageSpeed:[DEFAULT_APP_MODE defaultSpeed]
                                                                                              points:[self waypointsToLatLons:unmatchedPoints]]];
        }
        for (NSInteger j = 0; j < dataPoints.count; j++)
        {
            OASWptPt *pt = dataPoints[j];
            OASWptPt *original = [self getPairPointAt:pair point:pt first:j == 0 last:j == dataPoints.count - 1];
            double ele = original && !isnan(original.ele) ? original.ele : pt.ele;
            int64_t time = original && original.time > 0 ? original.time : pt.time;
            NSDate *timestamp = [NSDate dateWithTimeIntervalSince1970:time / 1000.0];
            CLLocation *location = [[CLLocation alloc] initWithCoordinate:CLLocationCoordinate2DMake(pt.getLatitude, pt.getLongitude)
                                                                 altitude:ele
                                                       horizontalAccuracy:0
                                                         verticalAccuracy:0
                                                                   course:0
                                                                    speed:pt.speed
                                                                timestamp:timestamp];
            [locations addObject:location];
        }
        NSInteger nextPointIndex = i + 1 == endPointIndex ? locations.count - 1 : locations.count;
        [pair.second setTrkPtIndexIndex:(int)nextPointIndex];
        [routePointIndexes addObject:@(nextPointIndex)];
    }
    if (locations.count > 0 && route.count > 0)
    {
        [_before.points[startPointIndex] setTrkPtIndexIndex:0];
        OARouteExporter *routeExporter = [[OARouteExporter alloc] initWithName:@""
                                                                        route:route
                                                                    locations:locations
                                                            routePointIndexes:routePointIndexes
                                                                       points:nil
                                                           preserveTimestamps:YES];
        return [routeExporter generateRouteSegment];
    }
    return nil;
}

#pragma mark OARouteCalculationProgressCallback

- (void)finish
{
    _calculatedPairs = 0;
    _pointsToCalculateSize = 0;
    OAWptPtPair *pair = _currentPair;
    __weak __typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        __strong __typeof(weakSelf) strongSelf = weakSelf;
        if (strongSelf != nil && pair != nil && strongSelf->_currentPair == pair)
            [strongSelf cancelSnapToRoad];
    });
}

- (void)requestPrivateAccessRouting
{
}

- (void)startProgress
{
}

- (void)updateProgress:(int)progress
{
    NSInteger pairs = _pointsToCalculateSize;
    if (pairs != 0)
    {
        double pairProgress = 100. / pairs;
        progress = (int) (_calculatedPairs * pairProgress + (double) progress / pairs);
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        if ([self.progressDelegate respondsToSelector:@selector(updateProgress:)])
            [self.progressDelegate updateProgress:progress];
    });
}

#pragma mark - OARouteCalculationResultListener

- (BOOL)isRoadSegmentPairUsed:(OAWptPtPair *)pair
{
    if (pair == nil)
        return NO;

    for (NSArray<OASWptPt *> *points in @[_before.points, _after.points])
    {
        for (NSInteger i = 0; i < (NSInteger) points.count - 1; i++)
        {
            if (points[i] == pair.first && points[i + 1] == pair.second)
                return YES;
        }
    }
    return NO;
}

- (BOOL)isCurrentRouteCalculationForPair:(OAWptPtPair *)pair
                                    route:(OARouteCalculationResult *)route
                                    start:(CLLocation *)start
                                      end:(CLLocation *)end
{
    if (_batchPointUpdates || pair == nil || _currentPair != pair || ![self isRoadSegmentPairUsed:pair])
        return NO;

    OASWptPt *startPoint = pair.first;
    OASWptPt *endPoint = pair.second;
    BOOL matchesCoordinates = getDistance(startPoint.lat, startPoint.lon, start.coordinate.latitude, start.coordinate.longitude) < 1
        && getDistance(endPoint.lat, endPoint.lon, end.coordinate.latitude, end.coordinate.longitude) < 1;
    if (!matchesCoordinates)
        return NO;

    OAApplicationMode *expectedMode = [OAApplicationMode valueOfStringKey:startPoint.getProfileType def:OAApplicationMode.DEFAULT];
    return [route.appMode.stringKey isEqualToString:expectedMode.stringKey];
}

- (void)onRouteCalculated:(OARouteCalculationResult *)route
                  segment:(OAWalkingRouteSegment *)segment
                    start:(CLLocation *)start
                      end:(CLLocation *)end
{
    OAWptPtPair *pair = _currentPair;
    if (![self isCurrentRouteCalculationForPair:pair route:route start:start end:end])
    {
        __weak __typeof(self) weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong __typeof(weakSelf) strongSelf = weakSelf;
            if (strongSelf != nil && pair != nil && strongSelf->_currentPair == pair)
                [strongSelf cancelSnapToRoad];
        });
        return;
    }

    NSArray<CLLocation *> *locations = route.getRouteLocations;
    NSMutableArray<OASWptPt *> *pts = [NSMutableArray arrayWithCapacity:locations.count];
    double prevAltitude = NAN;
    for (CLLocation *loc in locations)
    {
        OASWptPt *pt = [[OASWptPt alloc] init];
        pt.lat = loc.coordinate.latitude;
        pt.lon = loc.coordinate.longitude;
        if (loc.altitude > 0)
        {
            prevAltitude = loc.altitude;
            pt.ele = prevAltitude;
        }
        else if (!isnan(prevAltitude))
        {
            pt.ele = prevAltitude;
        }
        [pts addObject:pt];
    }
    NSArray<OASRouteSegmentResult *> *originalRoute = route.getOriginalRoute;
    if (originalRoute.count == 0)
        originalRoute = @[[OASRoutePlannerFrontEnd.companion generateStraightLineSegmentAverageSpeed:[DEFAULT_APP_MODE defaultSpeed]
                                                                                              points:[self waypointsToLatLons:pts]]];

    __weak __typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        __strong __typeof(weakSelf) strongSelf = weakSelf;
        if (![strongSelf isCurrentRouteCalculationForPair:pair route:route start:start end:end])
        {
            if (strongSelf != nil && pair != nil && strongSelf->_currentPair == pair)
                [strongSelf cancelSnapToRoad];
            return;
        }

        strongSelf->_calculatedPairs++;
        [strongSelf updateProgress:0];
        strongSelf->_roadSegmentData[pair] = [[OARoadSegmentData alloc] initWithAppMode:route.appMode start:pair.first end:pair.second points:pts segments:originalRoute];
        [strongSelf updateSegmentsForSnap:YES calculateIfNeeded:NO];
        if (strongSelf.progressDelegate)
            [strongSelf.progressDelegate refresh];
        OARouteCalculationParams *params = [strongSelf getParams:NO];
        if (params)
            [OARoutingHelper.sharedInstance startRouteCalculationThread:params paramsChanged:YES updateProgress:YES];
        else
        {
            strongSelf->_currentPair = nil;
            strongSelf->_params = nil;
            if (strongSelf.progressDelegate)
                [strongSelf.progressDelegate hideProgressBar];
        }
    });
}

- (NSArray<OASKLatLon *> *) waypointsToLatLons:(NSArray<OASWptPt *> *)points
{
    NSMutableArray<OASKLatLon *> *res = [NSMutableArray arrayWithCapacity:points.count];
    for (OASWptPt *pt in points)
        [res addObject:[[OASKLatLon alloc] initWithLatitude:pt.getLatitude longitude:pt.getLongitude]];

    return res;
}

- (OsmAnd::ColorARGB) getLineColor
{
    if (_appMode == DEFAULT_APP_MODE)
        return OsmAnd::ColorARGB(0xff, 0xff, 0x88, 0x00);
    else
        return [_appMode.getProfileColor toFColorARGB];
}

@end
