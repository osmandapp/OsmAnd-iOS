//
//  OAMeasurementEditingContext.h
//  OsmAnd
//
//  Created by Paul on 22.10.2020.
//  Copyright © 2020 OsmAnd. All rights reserved.
//
// OsmAnd/src/net/osmand/plus/measurementtool/MeasurementEditingContext.java
// git revision 17b7386514528d4ac1ca6fd729278d6321ec95a8
// Partially synced!

#import <Foundation/Foundation.h>
#import "OAMeasurementEditingContextTypes.h"

#include <OsmAndCore/Color.h>

typedef NS_ENUM(NSInteger, EOACalculationMode)
{
    NEXT_SEGMENT = 0,
    WHOLE_TRACK
};

@class OAApplicationMode, OAMeasurementCommandManager, OAGpxData, OARoadSegmentData, OAGpxRouteApproximation;

@class OASWptPt, OASTrkSegment, OASGpxFile;

@protocol OASnapToRoadProgressDelegate <NSObject>

- (void) showProgressBar;
- (void) hideProgressBar;
- (void) refresh;

@optional
- (void) updateProgress:(int)progress;

@end

/// The two points a road segment runs between, as the key of [roadSegmentData]. The counterpart of
/// `Pair<WptPt, WptPt>` in android's `MeasurementEditingContext`: `-[NSArray hash]` is the number of
/// elements, so a dictionary keyed by two-point arrays gives every entry the same hash and every
/// lookup walks all of them.
@interface OAWptPtPair : NSObject <NSCopying>

@property (nonatomic, readonly, nullable) OASWptPt *first;
@property (nonatomic, readonly, nullable) OASWptPt *second;

/// Either point may be missing, as in android's `Pair`; such a pair matches no key of the map.
+ (instancetype)pairWithFirst:(nullable OASWptPt *)first second:(nullable OASWptPt *)second;

@end

@interface OAMeasurementEditingContext : NSObject

@property (nonatomic, weak) id<OASnapToRoadProgressDelegate> progressDelegate;

@property (nonatomic, readonly) OAMeasurementCommandManager *commandManager;
@property (nonatomic) OAApplicationMode *appMode;
@property (nonatomic) NSInteger selectedPointPosition;

@property (nonatomic) OASWptPt *originalPointToMove;

@property (nonatomic) BOOL inAddPointMode;
@property (nonatomic) BOOL approximationSessionActive;

@property (nonatomic) OAGpxData *gpxData;
@property (nonatomic) NSInteger selectedSegment;

@property (nonatomic) EOACalculationMode lastCalculationMode;

@property (nonatomic) EOAAddPointMode addPointMode;
@property (nonatomic, assign) BOOL approximationMode;

@property (nonatomic) NSMutableDictionary<OAWptPtPair *, OARoadSegmentData *> *roadSegmentData;

- (NSArray<OARoadSegmentData *> *)orderedRoadSegmentData;
- (void)beginBatchPointUpdates;
- (void)endBatchPointUpdates;

- (NSArray<OASWptPt *> *) getAllPoints;
- (NSArray<OASWptPt *> *) getPoints;
- (NSArray<NSArray<OASWptPt *> *> *) getPointsSegments:(BOOL)plain route:(BOOL)route;
- (NSArray<OASWptPt *> *) getBeforePoints;
- (NSArray<OASWptPt *> *) getAfterPoints;
- (NSInteger) getPointsCount;
- (void) clearPoints;
- (void) clearSnappedToRoadPoints;

- (OASWptPt *) removePoint:(NSInteger)position updateSnapToRoad:(BOOL)updateSnapToRoad;
- (void) addPoint:(NSInteger)position pt:(OASWptPt *)pt;
- (void) addPoints:(NSArray<OASWptPt *> *)points;
- (void) addPoints;
- (void) setPoints:(NSArray<OASWptPt *> *)points;

- (NSArray<OASTrkSegment *> *) getBeforeTrkSegmentLine;
- (NSArray<OASTrkSegment *> *) getAfterTrkSegmentLine;

- (NSArray<OASTrkSegment *> *) getBeforeSegments;
- (NSArray<OASTrkSegment *> *) getAfterSegments;

- (OAApplicationMode *) getBeforeSelectedPointAppMode;
- (OAApplicationMode *) getSelectedPointAppMode;

- (void) addPoint:(OASWptPt *)pt;
- (void) addPoint:(OASWptPt *)pt mode:(EOAAddPointMode)mode;
- (void) addPoint:(NSInteger)position point:(OASWptPt *)pt mode:(EOAAddPointMode)mode;

- (NSArray<OASWptPt *> *) setPoints:(OAGpxRouteApproximation *)gpxApproximation originalPoints:(NSArray<OASWptPt *> *)originalPoints mode:(OAApplicationMode *)mode;

- (double)getRouteDistance;
- (BOOL) isNewData;
- (BOOL) hasRoutePoints;
- (BOOL) isInMultiProfileMode;
- (BOOL) isApproximationNeeded;
- (BOOL) isAddNewSegmentAllowed;
- (BOOL) hasRoute;
- (BOOL)shouldCheckApproximation;
- (void)setShouldCheckApproximation:(BOOL)checkApproximation;
- (BOOL)hasTimestamps;

- (BOOL) isInAddPointMode;

- (void) splitPoints:(NSInteger) selectedPointPosition after:(BOOL)after;
- (void) joinPoints:(NSInteger) selectedPointPosition;
- (void) clearSegments;
- (void) trimBefore:(NSInteger)selectedPointPosition;
- (void) trimAfter:(NSInteger)selectedPointPosition;
- (void) splitSegments:(NSInteger)position;

- (BOOL) isFirstPointSelected:(BOOL)outer;
- (BOOL) isFirstPointSelected:(NSInteger)selectedPointPosition outer:(BOOL)outer;
- (BOOL) isLastPointSelected:(BOOL) outer;
- (BOOL) isLastPointSelected:(NSInteger)selectedPointPosition outer:(BOOL)outer;

- (void) updateSegmentsForSnap;
- (void) updateSegmentsForSnap:(BOOL)both;

- (void) cancelSnapToRoad;

- (OsmAnd::ColorARGB) getLineColor;

- (OASGpxFile *) exportGpx:(NSString *)gpxName;
- (nullable OASGpxFile *) exportGpx:(NSString *)gpxName startPointIndex:(NSInteger)startPointIndex endPointIndex:(NSInteger)endPointIndex;
- (NSArray<NSArray<OASWptPt *> *> *) getRoutePoints;

- (void)scheduleRouteCalculateIfNotEmpty;

- (void) setChangesSaved;
- (BOOL) hasChanges;

- (BOOL) canSplit:(BOOL)after;

- (void) resetAppMode;

@end
