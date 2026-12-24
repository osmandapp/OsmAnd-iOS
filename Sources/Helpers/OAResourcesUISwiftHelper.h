//
//  OAResourcesUISwiftHelper.h
//  OsmAnd
//
//  Created by nnngrach on 25.07.2023.
//  Copyright © 2023 OsmAnd. All rights reserved.
//

// Swift can't use OAResourceItem OAResourcesUIHelper because they have cpp in headers.
// So we can use this adapter for new Swit classes

#import <Foundation/Foundation.h>
#import <CoreLocation/CoreLocation.h>

@protocol OADownloadTask;

@class OAWorldRegion, FFCircularProgressView, MBProgressHUD, OAMapSource;

typedef void (^OADownloadTaskCallback)(id<OADownloadTask> task);

typedef NS_ENUM(NSInteger, EOAOAResourceSwiftItemType) {
    EOAOAResourceSwiftItemTypeUnknown = -1,
    EOAOAResourceSwiftItemTypeMapRegion = 0,
    EOAOAResourceSwiftItemTypeDeprecatedMap,
    EOAOAResourceSwiftItemTypeRoadMapRegion,
    EOAOAResourceSwiftItemTypeSrtmMapRegion,
    EOAOAResourceSwiftItemTypeDepthContourRegion,
    EOAOAResourceSwiftItemTypeDepthMapRegion,
    EOAOAResourceSwiftItemTypeWikiMapRegion,
    EOAOAResourceSwiftItemTypeHillshadeRegion,
    EOAOAResourceSwiftItemTypeSlopeRegion,
    EOAOAResourceSwiftItemTypeHeightmapRegionLegacy,
    EOAOAResourceSwiftItemTypeGeoTiffRegion,
    EOAOAResourceSwiftItemTypeLiveUpdateRegion,
    EOAOAResourceSwiftItemTypeVoicePack,
    EOAOAResourceSwiftItemTypeMapStyle,
    EOAOAResourceSwiftItemTypeMapStylesPresets,
    EOAOAResourceSwiftItemTypeOnlineTileSources,
    EOAOAResourceSwiftItemTypeGpxFile,
    EOAOAResourceSwiftItemTypeSqliteFile,
    EOAOAResourceSwiftItemTypeWeatherForecast,
    EOAOAResourceSwiftItemTypeTravel,
    EOAOAResourceSwiftItemTypeStarMap
};


@interface OAResourceSwiftItem : NSObject

@property (nonatomic) id objcResourceItem;

- (instancetype) initWithItem:(id)objcResourceItem;

- (NSString *) resourceId;
- (NSString *) title;
- (NSString *) type;
- (EOAOAResourceSwiftItemType) resourceType;
- (long long) sizePkg;
- (long long)size;
- (NSString *) formatedSize;
- (NSString *) formatedSizePkg;
- (UIImage *) icon;
- (NSString *) iconName;
- (BOOL) isInstalled;
- (BOOL)isFree;
- (id<OADownloadTask>) downloadTask;
- (void) refreshDownloadTask;
- (BOOL) isOutdatedItem;
- (OAWorldRegion *) worldRegion;
- (NSString *)getDate;

@end


@interface OAMultipleResourceSwiftItem : OAResourceSwiftItem

- (NSArray<OAResourceSwiftItem *> *) items;
- (BOOL) allDownloaded;
- (OAResourceSwiftItem *) getActiveItem:(BOOL)useDefautValue;
- (NSString *) getResourceId;

@end

@interface OAMapSourceResourceSwiftItem: OAResourceSwiftItem

- (OAMapSource *)mapSource;

@end

@interface OAResourcesUISwiftHelper : NSObject

+ (OAWorldRegion *) worldRegionByScopeId:(NSString *)regionId;
+ (NSNumber *) resourceTypeByScopeId:(NSString *)scopeId;
+ (void)prepareResourcesData;

+ (NSArray<OAResourceSwiftItem *> *) getResourcesInRepositoryIdsByRegionId:(NSString *)regionId resourceTypeNames:(NSArray<NSString *> *)resourceTypeNames;
+ (NSArray<OAResourceSwiftItem *> *) getResourcesInRepositoryIdsByRegion:(OAWorldRegion *)region resourceTypes:(NSArray<NSNumber *> *)resourceTypes;
+ (NSArray<OAResourceSwiftItem *> *)getInstalledMapResources;
+ (BOOL)isFreeRepositoryResource:(NSString *)resourceId;

+ (OAResourceSwiftItem *) getResourceFromDownloadTask:(id<OADownloadTask>)downloadTask;

+ (UIBezierPath *) tickPath:(FFCircularProgressView *)progressView;

+ (void)offerDownloadAndInstallOf:(OAResourceSwiftItem *)item
                    onTaskCreated:(OADownloadTaskCallback)onTaskCreated
                    onTaskResumed:(OADownloadTaskCallback)onTaskResumed;

+ (void)offerDownloadAndInstallOf:(OAResourceSwiftItem *)item
                    onTaskCreated:(OADownloadTaskCallback)onTaskCreated
                    onTaskResumed:(OADownloadTaskCallback)onTaskResumed
                completionHandler:(void(^)(UIAlertController *))completionHandler;

+ (void)offerDownloadAndUpdateOf:(OAResourceSwiftItem *)item
                   onTaskCreated:(OADownloadTaskCallback)onTaskCreated
                   onTaskResumed:(OADownloadTaskCallback)onTaskResumed;

+ (void) offerCancelDownloadOf:(OAResourceSwiftItem *)item onTaskStop:(OADownloadTaskCallback)onTaskStop completionHandler:(void(^)(UIAlertController *))completionHandler;

+ (void)offerMultipleDownloadAndInstallOf:(OAMultipleResourceSwiftItem *)multipleItem
                            selectedItems:(NSArray<OAResourceSwiftItem *> *)selectedItems
                            onTaskCreated:(OADownloadTaskCallback)onTaskCreated
                            onTaskResumed:(OADownloadTaskCallback)onTaskResumed;

+ (void)deleteResourcesOf:(NSArray<OAResourceSwiftItem *> *)items progressHUD:(MBProgressHUD *)progressHUD executeAfterSuccess:(dispatch_block_t)block;

+ (void)checkAndDeleteOtherSRTMResources:(NSArray<OAResourceSwiftItem *> *)itemsToCheck;

+ (void) onDownldedResourceInstalled;

+ (BOOL) isInOutdatedResourcesList:(NSString *)resourceId;

+ (NSString *) formatSize:(long long)bytes addZero:(BOOL)addZero;

+ (NSString *) formatedDownloadingProgressString:(long long)wholeSizeBytes progress:(float)progress;
+ (NSString *) formatedDownloadingProgressString:(long long)wholeSizeBytes progress:(float)progress addZero:(BOOL)addZero;
+ (NSString *) formatedDownloadingProgressString:(long long)wholeSizeBytes progress:(float)progress addZero:(BOOL)addZero combineViaSlash:(BOOL)combineViaSlash;

+ (NSString *)titleOfResourceType:(EOAOAResourceSwiftItemType)type
                         inRegion:(OAWorldRegion *)region
                   withRegionName:(BOOL)includeRegionName
                 withResourceType:(BOOL)includeResourceType;

+ (NSArray<OAResourceSwiftItem *> *)getUnsupportedResourcesWith:(OAWorldRegion *)region;

+ (NSArray<OAResourceSwiftItem *> *)findWikiMapRegionsAtCurrentMapLocation;
+ (NSArray<OAResourceSwiftItem *> *)findWikiMapRegionsAt:(CLLocationCoordinate2D)coordinate;
+ (NSArray<OAResourceSwiftItem *> *)findGeoTiffRegionsAtCurrentMapLocation;

+ (NSString *)getCountryName:(OAResourceSwiftItem *)item;

+ (NSArray<OAMapSourceResourceSwiftItem *> *)sortedRasterMapSources:(BOOL)includeOffline;

@end

@interface OAResourcesUISwiftHelper (Navigation)

+ (void)showLocalResourceInformationViewController:(OAResourceSwiftItem *)item
                              navigationController:(UINavigationController *)navigationController;

@end
