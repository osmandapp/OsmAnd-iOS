//
//  OAGPXUIHelper.h
//  OsmAnd Maps
//
//  Created by Paul on 9/12/19.
//  Copyright © 2019 OsmAnd. All rights reserved.
//

#import <Foundation/Foundation.h>
#import <CoreLocation/CoreLocation.h>

@class OARouteCalculationResult, OAPOI, OASTrkSegment, OASGpxFile, OASTrack, OASGpxDataItem, OASTrackItem, OASWptPt, OASGpxTrackAnalysis, OARouteKey;

@protocol OATrackSavingHelperUpdatableDelegate <NSObject>

- (void) onNeedUpdateHostData;

@end

NS_ASSUME_NONNULL_BEGIN

@interface OAGpxFileInfo : NSObject

@property (nonatomic, readonly) NSString *fileName;
@property (nonatomic, readonly) long lastModified;
@property (nonatomic, readonly) long fileSize;
@property (nonatomic) BOOL selected;

- (instancetype) initWithFileName:(NSString *)fileName lastModified:(long)lastModified fileSize:(long)fileSize;

@end

@interface OAGPXUIHelper : NSObject

+ (OASGpxFile *) makeGpxFromRoute:(OARouteCalculationResult *)route;
+ (NSString *) getDescription:(OASGpxDataItem *)gpx;

+ (long) getSegmentTime:(OASTrkSegment *)segment;
+ (double) getSegmentDistance:(OASTrkSegment *)segment;
+ (long)getTrackTime:(OASTrack *)track;
+ (double)getTrackDistance:(OASTrack *)track;
+ (NSString *)getTrackName:(OASGpxFile *)gpxFile track:(OASTrack *)track;
+ (NSString *)getSegmentTitle:(OASTrkSegment *)segment segmentIdx:(NSInteger)segmentIdx;

+ (NSArray<OASGpxDataItem *> *)sortedGPXDataItems;

+ (void) addAppearanceToGpx:(OASGpxFile *)gpxFile gpxItem:(OASGpxDataItem *)gpxItem;

+ (nullable OAPOI *)searchNearestCity:(CLLocationCoordinate2D)latLon;

/// Nearest settlement name. Reads the address index, falling back to the POI search only where
/// there is no address data.
+ (NSString *)searchNearestCityName:(CLLocationCoordinate2D)latLon;

- (void) openExportForTrack:(nullable OASGpxDataItem *)gpx
                     gpxDoc:(nullable id)gpxDoc
             isCurrentTrack:(BOOL)isCurrentTrack
           inViewController:(UIViewController *)hostViewController
 hostViewControllerDelegate:(nullable id)hostViewControllerDelegate
             touchPointArea:(CGRect)touchPointArea;

- (void)copyGPXToNewFolder:(NSString *)newFolderName
           renameToNewName:(nullable NSString *)newFileName
        deleteOriginalFile:(BOOL)deleteOriginalFile
                 openTrack:(BOOL)openTrack
                       trackItem:(OASTrackItem *)trackItem
                completion:(void (^_Nullable)(OASTrackItem *updatedTrackItem))completion;

- (void)copyGPXToNewFolder:(NSString *)newFolderName
           renameToNewName:(nullable NSString *)newFileName
        deleteOriginalFile:(BOOL)deleteOriginalFile
                 openTrack:(BOOL)openTrack
                 trackItem:(OASTrackItem *)trackItem
                   gpxFile:(nullable OASGpxFile *)gpxFile
  updatedTrackItemСallback:(void (^_Nullable)(OASTrackItem *updatedTrackItem))updatedTrackItemСallback;

- (void) renameTrack:(nullable OASGpxDataItem *)gpx
             newName:(NSString *)newName
              hostVC:(UIViewController*)hostVC;

- (void) renameTrackItem:(OASTrackItem *)trackItem
                 newName:(NSString *)newName
                  hostVC:(UIViewController*)hostVC;

- (void) renameTrack:(nullable OASGpxDataItem *)gpx
                 doc:(nullable OASGpxFile *)doc
             newName:(nullable NSString *)newName
              hostVC:(UIViewController*)hostVC
    updatedTrackItemСallback:(void (^_Nullable)(OASTrackItem *updatedTrackItem))updatedTrackItemСallback;

+ (NSString *)buildTrackSegmentName:(OASGpxFile *)gpxFile
                              track:(OASTrack *)track
                            segment:(OASTrkSegment *)segment;

+ (NSString *)getGPXStatisticStringForGpxDataItem:(OASGpxDataItem *)dataItem showLastModifiedTime:(BOOL)showLastModifiedTime;
+ (NSString *)getGPXStatisticStringFor:(nullable NSDate *)lastModifiedTime
                         totalDistance:(float)totalDistance
                              timeSpan:(NSInteger)timeSpan
                             wptPoints:(int)wptPoints;

+ (void)saveAndOpenGpx:(NSString *)name filepath:(NSString *)filepath gpxFile:(OASGpxFile *)gpxFile selectedPoint:(nullable OASWptPt *)selectedPoint analysis:(nullable OASGpxTrackAnalysis *)analysis routeKey:(nullable OARouteKey *)routeKey;
+ (void)saveAndOpenGpx:(NSString *)name filepath:(NSString *)filepath gpxFile:(OASGpxFile *)gpxFile selectedPoint:(nullable OASWptPt *)selectedPoint analysis:(nullable OASGpxTrackAnalysis *)analysis routeKey:(nullable OARouteKey *)routeKey forceAdjustCentering:(BOOL)forceAdjustCentering;


@end

NS_ASSUME_NONNULL_END
