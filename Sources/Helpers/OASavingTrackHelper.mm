//
//  OASavingTrackHelper.m
//  OsmAnd
//
//  Created by Alexey Kulish on 29/04/15.
//  Copyright (c) 2015 OsmAnd. All rights reserved.
//

#import "OASavingTrackHelper.h"
#import "CLLocation+Extension.h"
#import "OALog.h"
#import "OAGPXDatabase.h"
#import "OsmAndApp.h"
#import "OAAutoObserverProxy.h"
#import "OAAppSettings.h"
#import "OACommonTypes.h"
#import "OARoutingHelper.h"
#import "OAMonitoringPlugin.h"
#import "OAPlugin.h"
#import "Localization.h"
#import "OAGPXAppearanceCollection.h"
#import "OAPluginsHelper.h"
#import "OAGPXDatabase.h"
#import "OAColoringType.h"
#import "OAObservable.h"
#import <sqlite3.h>
#import <CoreLocation/CoreLocation.h>
#import "OAAppVersion.h"

#import "OsmAndSharedWrapper.h"
#import "OsmAnd_Maps-Swift.h"

#include <OsmAndCore.h>
#include <OsmAndCore/Utilities.h>

#define DATABASE_NAME @"tracks"
#define DATABASE_VERSION 4

#define TRACK_NAME @"track"
#define TRACK_COL_DATE @"date"
#define TRACK_COL_LAT @"lat"
#define TRACK_COL_LON @"lon"
#define TRACK_COL_ALTITUDE @"altitude"
#define TRACK_COL_SPEED @"speed"
#define TRACK_COL_HDOP @"hdop"
#define TRACK_COL_HEADING @"heading"
#define TRACK_COL_PLUGINS_INFO @"plugins_info"

#define POINT_NAME @"point"
#define POINT_COL_DATE @"date"
#define POINT_COL_LAT @"lat"
#define POINT_COL_LON @"lon"
#define POINT_COL_NAME @"description"
#define POINT_COL_CATEGORY @"group_name"
#define POINT_COL_DESCRIPTION @"desc_text"
#define POINT_COL_COLOR @"color"
#define POINT_COL_ICON @"icon"
#define POINT_COL_BACKGROUND @"background"

#define ACCURACY_FOR_GPX_AND_ROUTING 50.0

#define recordedTrackFolder @"/rec/"

NSNotificationName const OARecordingTrackAnalysisUpdatedNotification = @"OARecordingTrackAnalysisUpdatedNotification";

static const NSInteger kDBVersion = 1;
// Preserve the existing iOS/Android recording rule: a gap over 3 minutes starts a new segment.
// Use the same threshold when restoring the current recording so restarts do not change its segments.
static const NSTimeInterval kRecordingSegmentGapSeconds = 180;
static const NSTimeInterval kLiveActivityElevationAnalysisInterval = 5;
static NSString * const kCurrentTrackIdentifier = @"current_recording_track_identifier";

@interface OASavingTrackHelper ()

@property (atomic, readwrite) int currentTrackIndex;
@property (atomic, copy, readwrite) NSString *currentTrackIdentifier;
@property (atomic) BOOL hasTrackPoints;
@property (atomic) BOOL hasWaypoints;

@end

@implementation OASavingTrackHelper
{
    OsmAndAppInstance _app;
    
    sqlite3 *tracksDB;
    NSString *databasePath;
    dispatch_queue_t dbQueue;
    dispatch_queue_t syncQueue;
    // Accessed on dbQueue; waypoint equality does not identify a database row.
    NSMapTable<OASWptPt *, NSNumber *> *_waypointRowIds;
    NSHashTable<OASWptPt *> *_unpersistedWaypoints;
    
    CLLocationCoordinate2D lastPoint;

    OASGpxTrackAnalysis *_currentTrackAnalysis;
    std::atomic<uint64_t> _currentTrackRevision;
    uint64_t _currentTrackAnalysisRevision;
    BOOL _trackAnalysisPending;
    BOOL _isLiveActivityAnalysisRefreshScheduled;
    NSTimeInterval _lastTrackAnalysisCompletionUptime;
    // Cumulative elevation in meters, protected by @synchronized(self) with the analysis cache.
    double _recordingUphill;
    double _recordingDownhill;

    // GPX times in milliseconds, accessed on syncQueue. Snapshots do not scan the track.
    int64_t _recordingStartTime;
    int64_t _recordingEndTime;
    int64_t _recordingTimeWithoutGaps;
    int64_t _durationSegmentStartTime;
    int64_t _durationSegmentEndTime;
}

@synthesize lastTimeUpdated, points, isRecording, distance, currentTrackIndex;

+ (OASavingTrackHelper*)sharedInstance
{
    static OASavingTrackHelper *_sharedInstance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        _sharedInstance = [[OASavingTrackHelper alloc] init];
    });
    return _sharedInstance;
}

- (void)setupCurrentTrack
{
    OAAppSettings *settings = [OAAppSettings sharedManager];
    
    _currentTrack = [[OASGpxFile alloc] initWithAuthor:[OAAppVersion getFullVersionWithAppName]];
    [self resetRecordingDuration];
    self.hasTrackPoints = NO;
    self.hasWaypoints = NO;
    _currentTrack.showCurrentTrack = YES;
    [_currentTrack setWidthWidth:[settings.currentTrackWidth get]];
    [_currentTrack setShowArrowsShowArrows:[settings.currentTrackShowArrows get]];
    [_currentTrack setLineStyleTypeLineStyleType:[settings.currentTrackLineStyle get]];
    [_currentTrack setShowStartFinishShowStartFinish:[settings.currentTrackShowStartFinish get]];
    // setVerticalExaggerationScale -> setAdditionalExaggerationAdditionalExaggeration (SharedLib)
    [_currentTrack setAdditionalExaggerationAdditionalExaggeration:[settings.currentTrackVerticalExaggerationScale get]];
    [_currentTrack setElevationMetersElevation:[settings.currentTrackElevationMeters get]];
    
    [_currentTrack set3DVisualizationTypeVisualizationType:[OAGPXDatabase lineVisualizationByTypeNameForType:(EOAGPX3DLineVisualizationByType)[settings.currentTrackVisualization3dByType get]]];
    
    [_currentTrack set3DWallColoringTypeTrackWallColoringType:[OAGPXDatabase lineVisualizationWallColorTypeNameForType:(EOAGPX3DLineVisualizationWallColorType)[settings.currentTrackVisualization3dWallColorType get]]];
    
    [_currentTrack set3DLinePositionTypeTrackLinePositionType:[OAGPXDatabase lineVisualizationPositionTypeNameForType:(EOAGPX3DLineVisualizationPositionType)[settings.currentTrackVisualization3dPositionType get]]];
    
    OASInt *color = [[OASInt alloc] initWithInt:[settings.currentTrackColor get]];
    [_currentTrack setColorColor:color];
    [_currentTrack setColoringTypeColoringType:[settings.currentTrackColoringType get].name];
    [_currentTrack setGradientColorPaletteGradientColorPaletteName:[settings.currentTrackGradientPalette get]];
    [_currentTrack setJoinSegmentIsJoinSegment:[settings.currentTrackIsJoinSegments get]];
}

- (instancetype)init
{
    self = [super init];
    if (self)
    {
        _app = [OsmAndApp instance];
        self.currentTrackIndex = 1;
        _currentTrackRevision = 0;
        syncQueue = dispatch_queue_create("sth_syncQueue", DISPATCH_QUEUE_SERIAL);
        
        _waypointRowIds = [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsStrongMemory | NSPointerFunctionsObjectPointerPersonality
                                             valueOptions:NSPointerFunctionsStrongMemory];
        _unpersistedWaypoints = [NSHashTable hashTableWithOptions:NSPointerFunctionsStrongMemory | NSPointerFunctionsObjectPointerPersonality];
        [self createDb];
        
        [self setupCurrentTrack];
        
        if (![self saveIfNeeded])
            [self loadGpxFromDatabase];

        NSString *savedIdentifier = [NSUserDefaults.standardUserDefaults stringForKey:kCurrentTrackIdentifier];
        // Recording can be active before the first point passes the recording filters.
        if ((self.hasRecordedData || [OAAppSettings sharedManager].mapSettingTrackRecording) && savedIdentifier.length > 0)
            self.currentTrackIdentifier = savedIdentifier;
        else
            [self resetCurrentTrackIdentifier];
    }
    return self;
}

- (void)resetCurrentTrackIdentifier
{
    self.currentTrackIdentifier = NSUUID.UUID.UUIDString;
    [NSUserDefaults.standardUserDefaults setObject:self.currentTrackIdentifier forKey:kCurrentTrackIdentifier];
}

- (void)onTrackRecordingChanged
{
    //
}

- (void)createDb
{
    dbQueue = dispatch_queue_create("sth_dbQueue", DISPATCH_QUEUE_SERIAL);
    
    NSString *dir = [NSHomeDirectory() stringByAppendingString:@"/Library/TracksDatabase"];
    databasePath = [dir stringByAppendingString:@"/tracks.db"];
    
    BOOL isDir = YES;
    if (![[NSFileManager defaultManager] fileExistsAtPath:dir isDirectory:&isDir])
        [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    
    dispatch_sync(dbQueue, ^{
        
        NSFileManager *filemgr = [NSFileManager defaultManager];
        const char *dbpath = [databasePath UTF8String];
        
        if ([filemgr fileExistsAtPath: databasePath] == NO)
        {
            if (sqlite3_open(dbpath, &tracksDB) == SQLITE_OK)
            {
                char *errMsg;
                const char *sql_stmt = [[NSString stringWithFormat:@"CREATE TABLE IF NOT EXISTS %@ (%@ double, %@ double, %@ double, %@ double, %@ double, %@ double, %@ double, %@ text)", TRACK_NAME, TRACK_COL_LAT, TRACK_COL_LON, TRACK_COL_ALTITUDE, TRACK_COL_SPEED, TRACK_COL_HDOP, TRACK_COL_DATE, TRACK_COL_HEADING, TRACK_COL_PLUGINS_INFO] UTF8String];
                
                if (sqlite3_exec(tracksDB, sql_stmt, NULL, NULL, &errMsg) != SQLITE_OK)
                {
                    OALog(@"Failed to create table: %@", [NSString stringWithCString:errMsg encoding:NSUTF8StringEncoding]);
                }
                if (errMsg != NULL) sqlite3_free(errMsg);
                
                sql_stmt = [[NSString stringWithFormat:@"CREATE TABLE IF NOT EXISTS %@ (%@ double, %@ double, %@ double, %@ text, %@ text, %@ text, %@ text, %@ text, %@ text)", POINT_NAME, POINT_COL_LAT, POINT_COL_LON, POINT_COL_DATE, POINT_COL_NAME, POINT_COL_COLOR, POINT_COL_CATEGORY, POINT_COL_DESCRIPTION, POINT_COL_ICON, POINT_COL_BACKGROUND] UTF8String];
                
                if (sqlite3_exec(tracksDB, sql_stmt, NULL, NULL, &errMsg) != SQLITE_OK)
                {
                    OALog(@"Failed to create table: %@", [NSString stringWithCString:errMsg encoding:NSUTF8StringEncoding]);
                }
                if (errMsg != NULL) sqlite3_free(errMsg);
                [self writeDBVersion:kDBVersion];
                
                sqlite3_close(tracksDB);
            }
            else
            {
                // Failed to open/create database
            }
        }
        else
        {
            // Upgrade if needed
            if (sqlite3_open(dbpath, &tracksDB) == SQLITE_OK)
            {
                char *errMsg;
                
                const char *sql_stmt = [[NSString stringWithFormat:@"ALTER TABLE %@ ADD COLUMN %@ text", POINT_NAME, POINT_COL_COLOR] UTF8String];
                if (sqlite3_exec(tracksDB, sql_stmt, NULL, NULL, &errMsg) != SQLITE_OK)
                {
                    NSLog(@"Failed to add column - %@, for table - %@ | error: %s", POINT_COL_COLOR, POINT_NAME, errMsg);
                }
                if (errMsg != NULL) sqlite3_free(errMsg);
                
                sql_stmt = [[NSString stringWithFormat:@"ALTER TABLE %@ ADD COLUMN %@ text", POINT_NAME, POINT_COL_CATEGORY] UTF8String];
                if (sqlite3_exec(tracksDB, sql_stmt, NULL, NULL, &errMsg) != SQLITE_OK)
                {
                    NSLog(@"Failed to add column - %@, for table - %@ | error: %s", POINT_COL_CATEGORY, POINT_NAME, errMsg);
                }
                if (errMsg != NULL) sqlite3_free(errMsg);
                
                sql_stmt = [[NSString stringWithFormat:@"ALTER TABLE %@ ADD COLUMN %@ text", POINT_NAME, POINT_COL_DESCRIPTION] UTF8String];
                if (sqlite3_exec(tracksDB, sql_stmt, NULL, NULL, &errMsg) != SQLITE_OK)
                {
                    NSLog(@"Failed to add column - %@, for table - %@ | error: %s", POINT_COL_DESCRIPTION, POINT_NAME, errMsg);
                }
                if (errMsg != NULL) sqlite3_free(errMsg);
                
                sql_stmt = [[NSString stringWithFormat:@"ALTER TABLE %@ ADD COLUMN %@ text", POINT_NAME, POINT_COL_ICON] UTF8String];
                if (sqlite3_exec(tracksDB, sql_stmt, NULL, NULL, &errMsg) != SQLITE_OK)
                {
                    NSLog(@"Failed to add column - %@, for table - %@ | error: %s", POINT_COL_ICON, POINT_NAME, errMsg);
                }
                if (errMsg != NULL) sqlite3_free(errMsg);
                
                sql_stmt = [[NSString stringWithFormat:@"ALTER TABLE %@ ADD COLUMN %@ text", POINT_NAME, POINT_COL_BACKGROUND] UTF8String];
                if (sqlite3_exec(tracksDB, sql_stmt, NULL, NULL, &errMsg) != SQLITE_OK)
                {
                    NSLog(@"Failed to add column - %@, for table - %@ | error: %s", POINT_COL_BACKGROUND, POINT_NAME, errMsg);
                }
                if (errMsg != NULL) sqlite3_free(errMsg);
                
                sql_stmt = [[NSString stringWithFormat:@"ALTER TABLE %@ ADD COLUMN %@ double", TRACK_NAME, TRACK_COL_HEADING] UTF8String];
                if (sqlite3_exec(tracksDB, sql_stmt, NULL, NULL, &errMsg) != SQLITE_OK)
                {
                    NSLog(@"Failed to add column - %@, for table - %@ | error: %s", TRACK_COL_HEADING, TRACK_NAME, errMsg);
                }
                if (errMsg != NULL) sqlite3_free(errMsg);
                
                sql_stmt = [[NSString stringWithFormat:@"ALTER TABLE %@ ADD COLUMN %@ text", TRACK_NAME, TRACK_COL_PLUGINS_INFO] UTF8String];
                if (sqlite3_exec(tracksDB, sql_stmt, NULL, NULL, &errMsg) != SQLITE_OK)
                {
                    NSLog(@"Failed to add column - %@, for table - %@ | error: %s", TRACK_COL_PLUGINS_INFO, TRACK_NAME, errMsg);
                }
                if (errMsg != NULL) sqlite3_free(errMsg);
                [self migrationsDB];
                
                sqlite3_close(tracksDB);
            }
            else
            {
                // Failed to upate database
            }
        }
    });
}

- (void)migrationsDB
{
    int currentVersion = [self readDBVersion];
    if (currentVersion < 1)
    {
        [self migratePointTableDateIfNeeded];
    }
    if (currentVersion != kDBVersion)
    {
        [self writeDBVersion:kDBVersion];
    }
}

- (int)readDBVersion
{
    __block int dbVersion = -1;
    sqlite3_stmt *statement;
    const char *stmt = [@"PRAGMA user_version" UTF8String];
    if (sqlite3_prepare_v2(tracksDB, stmt, -1, &statement, NULL) == SQLITE_OK)
    {
        if (sqlite3_step(statement) == SQLITE_ROW)
        {
            dbVersion = sqlite3_column_int(statement, 0);
        }
    }
    sqlite3_finalize(statement);
    
    return dbVersion;
}

- (void)writeDBVersion:(int)versionNumber
{
    char *errMsg;
    const char *stmt = [[NSString stringWithFormat:@"PRAGMA user_version = %i", versionNumber] UTF8String];
    sqlite3_exec(tracksDB, stmt, NULL, NULL, &errMsg);
    if (errMsg != NULL) sqlite3_free(errMsg);
}

- (void)migratePointTableDateIfNeeded {
    char *errMsg;
    // NOTE: field "date" should store milliseconds, but seconds were mistakenly entered. We need to convert them to milliseconds.
    const char *sql_stmt = "UPDATE point SET date = date * 1000 WHERE date < 10000000000;";
    
    if (sqlite3_exec(tracksDB, sql_stmt, NULL, NULL, &errMsg) != SQLITE_OK)
    {
        NSLog(@"Failed to update time format: %s", errMsg);
    }
    
    if (errMsg != NULL) sqlite3_free(errMsg);
}

- (double)getLastTrackPointTime
{
    double __block res = 0.0;
    dispatch_sync(dbQueue, ^{
        
        const char *dbpath = [databasePath UTF8String];
        sqlite3_stmt    *statement;
        
        if (sqlite3_open(dbpath, &tracksDB) == SQLITE_OK)
        {
            NSString *querySQL = [NSString stringWithFormat:@"SELECT %@ FROM %@ ORDER BY %@ DESC", TRACK_COL_DATE, TRACK_NAME, TRACK_COL_DATE];
            
            const char *query_stmt = [querySQL UTF8String];
            if (sqlite3_prepare_v2(tracksDB, query_stmt, -1, &statement, NULL) == SQLITE_OK)
            {
                while (sqlite3_step(statement) == SQLITE_ROW)
                {
                    res = sqlite3_column_double(statement, 0);
                    break;
                }
                sqlite3_finalize(statement);
            }
            sqlite3_close(tracksDB);
        }
    });
    
    return res;
}

- (BOOL)hasRecordedData
{
    return self.hasTrackPoints || self.hasWaypoints;
}

- (BOOL) hasData
{
    return points > 0 || distance > 0 || lastPoint.longitude > 0 || lastPoint.latitude > 0;
}

- (BOOL) hasDataToSave
{
    BOOL __block res = NO;
    dispatch_sync(dbQueue, ^{
        
        const char *dbpath = [databasePath UTF8String];
        sqlite3_stmt *statement;
        
        if (sqlite3_open(dbpath, &tracksDB) == SQLITE_OK)
        {
            NSString *querySQL = [NSString stringWithFormat:@"SELECT count(*) FROM %@", TRACK_NAME];
            const char *query_stmt = [querySQL UTF8String];
            if (sqlite3_prepare_v2(tracksDB, query_stmt, -1, &statement, NULL) == SQLITE_OK)
            {
                while (sqlite3_step(statement) == SQLITE_ROW)
                {
                    res = sqlite3_column_int(statement, 0) > 0;
                    break;
                }
                sqlite3_finalize(statement);
            }
            
            if (!res) {
                querySQL = [NSString stringWithFormat:@"SELECT %@, %@ FROM %@", POINT_COL_LAT, POINT_COL_LON, POINT_NAME];
                const char *query_stmt = [querySQL UTF8String];
                if (sqlite3_prepare_v2(tracksDB, query_stmt, -1, &statement, NULL) == SQLITE_OK)
                {
                    while (sqlite3_step(statement) == SQLITE_ROW)
                    {
                        double lat = sqlite3_column_double(statement, 0);
                        double lon = sqlite3_column_double(statement, 1);
                        
                        if (lat != 0.0 || lon != 0.0)
                        {
                            res = YES;
                            break;
                        }
                    }
                    sqlite3_finalize(statement);
                }
            }
            
            sqlite3_close(tracksDB);
        }
    });
    
    return res;
}

- (void)clearData
{
    [self runSyncBlock:^{ [self clearDataOnRecordingQueue]; }];
}

- (void)clearDataOnRecordingQueue
{
    dispatch_assert_queue(syncQueue);

    dispatch_async(dbQueue, ^{
        [_waypointRowIds removeAllObjects];
        [_unpersistedWaypoints removeAllObjects];
        sqlite3_stmt    *statement;
        
        const char *dbpath = [databasePath UTF8String];
        
        if (sqlite3_open(dbpath, &tracksDB) == SQLITE_OK)
        {
            NSString *updateSQL = [NSString stringWithFormat: @"DELETE FROM %@ WHERE %@ <= %f", TRACK_NAME, TRACK_COL_DATE, [[NSDate date] timeIntervalSince1970]];
            const char *update_stmt = [updateSQL UTF8String];
            
            sqlite3_prepare_v2(tracksDB, update_stmt, -1, &statement, NULL);
            sqlite3_step(statement);
            sqlite3_finalize(statement);
            
            updateSQL = [NSString stringWithFormat: @"DELETE FROM %@ WHERE %@ <= %f", POINT_NAME, POINT_COL_DATE, [[NSDate date] timeIntervalSince1970] * 1000];
            update_stmt = [updateSQL UTF8String];
            
            sqlite3_prepare_v2(tracksDB, update_stmt, -1, &statement, NULL);
            sqlite3_step(statement);
            sqlite3_finalize(statement);
            
            sqlite3_close(tracksDB);
        }
    });
    
    distance = 0;
    points = 0;
    self.currentTrackIndex++;
    [self invalidateCurrentTrackAnalysis];
    
    [_currentTrack clearData];
    
    lastTimeUpdated = 0;
    lastPoint = kCLLocationCoordinate2DInvalid;
    
    [self setupCurrentTrack];
    
    _currentTrack.modifiedTime = (long)([[NSDate date] timeIntervalSince1970] * 1000.0);
    
    [self prepareCurrentTrackForRecording];
    [self resetCurrentTrackIdentifier];
    [LiveActivityManager.shared refresh];
}

- (void) saveDataToGpx
{
    [self saveDataToGpxWithCompletionHandler:nil];
}

- (void) saveDataToGpxWithCompletionHandler:(void (^)(void))completionHandler
{
    dispatch_sync(syncQueue, ^{
        
        NSDictionary *data = [self collectRecordedData:NO];
        NSFileManager *fileManager = [NSFileManager defaultManager];
        
        // save file
        NSString *fout;
        for (NSString *f in data.allKeys)
        {
            // .../Documents/GPX/rec/2024-09-30.gpx
            fout = [NSString stringWithFormat:@"%@%@%@.gpx", _app.gpxPath, recordedTrackFolder, f];
            
            OASGpxFile *gpxFile = data[f];
            if (![gpxFile isEmpty])
            {
                OASWptPt *pt = [gpxFile findPointToShow];
                
                NSDateFormatter *simpleFormat = [[NSDateFormatter alloc] init];
                [simpleFormat setDateFormat:@"HH-mm_EEE"];
                
                NSString *fileName = [NSString stringWithFormat:@"%@_%@", f, [simpleFormat stringFromDate:[NSDate dateWithTimeIntervalSince1970:pt.time / 1000.0]]];
                fout = [NSString stringWithFormat:@"%@%@%@.gpx", _app.gpxPath, recordedTrackFolder, fileName];
                int ind = 1;
                while ([fileManager fileExistsAtPath:fout]) {
                    fout = [NSString stringWithFormat:@"%@%@%@_%d.gpx", _app.gpxPath, recordedTrackFolder, fileName, ++ind];
                }
            }
            
            NSFileManager *fileManager = NSFileManager.defaultManager;
            // ...Documents/GPX/rec/2024-09-30_14-28_Пн.gpx
            NSString *directory = [fout stringByDeletingLastPathComponent];
            if (![fileManager fileExistsAtPath:directory])
                [fileManager createDirectoryAtPath:directory withIntermediateDirectories:NO attributes:nil error:nil];
            
            OAAppSettings *settings = [OAAppSettings sharedManager];
            
            [gpxFile setWidthWidth:[settings.currentTrackWidth get]];
            [gpxFile setShowArrowsShowArrows:[settings.currentTrackShowArrows get]];
            [gpxFile setLineStyleTypeLineStyleType:[settings.currentTrackLineStyle get]];
            [gpxFile setShowStartFinishShowStartFinish:[settings.currentTrackShowStartFinish get]];
            // setVerticalExaggerationScale -> setAdditionalExaggerationAdditionalExaggeration (SharedLib)
            [gpxFile setAdditionalExaggerationAdditionalExaggeration:[settings.currentTrackVerticalExaggerationScale get]];
            [gpxFile setElevationMetersElevation:[settings.currentTrackElevationMeters get]];
            [gpxFile set3DVisualizationTypeVisualizationType:[OAGPXDatabase lineVisualizationByTypeNameForType:(EOAGPX3DLineVisualizationByType)[settings.currentTrackVisualization3dByType get]]];
            [gpxFile set3DWallColoringTypeTrackWallColoringType:[OAGPXDatabase lineVisualizationWallColorTypeNameForType:(EOAGPX3DLineVisualizationWallColorType)[settings.currentTrackVisualization3dWallColorType get]]];
            [gpxFile set3DLinePositionTypeTrackLinePositionType:[OAGPXDatabase lineVisualizationPositionTypeNameForType:(EOAGPX3DLineVisualizationPositionType)[settings.currentTrackVisualization3dPositionType get]]];
            
            OASInt *color = [[OASInt alloc] initWithInt:[settings.currentTrackColor get]];
            [gpxFile setColorColor:color];
            [gpxFile setColoringTypeColoringType:[settings.currentTrackColoringType get].name];
            [gpxFile setGradientColorPaletteGradientColorPaletteName:[settings.currentTrackGradientPalette get]];
            [gpxFile setJoinSegmentIsJoinSegment:[settings.currentTrackIsJoinSegments get]];
            [self savePreselectedRouteActivity:gpxFile];
           
            // TODO: - not implemented
            /*
            auto getSplitType = [OAGPXDatabase splitTypeByName:[gpxFile getSplitType]];
            auto getSplitInterval = [gpxFile getSplitInterval];
             */
            
            
            OASKFile *file = [[OASKFile alloc] initWithFilePath:fout];
            
            // save to disk
            OASKException *exception = [OASGpxUtilities.shared writeGpxFileFile:file gpxFile:gpxFile];
            if (!exception)
            {
                if (![[OAGPXDatabase sharedDb] containsGPXItem:file.absolutePath])
                {
                    OASGpxDataItem *dataItem = [[OASGpxDataItem alloc] initWithFile:file];
                    [dataItem setAnalysisAnalysis:[gpxFile getAnalysisFileTimestamp:file.lastModified]];
                    [[OASGpxDbHelper shared] addItem:dataItem];
                    [self saveTrackAppearance:dataItem settings:settings];
                }
            } else {
                NSLog(@"[ERROR] -> OASavingTrackHelper | save gpx");
            }
        }
        
        [self clearDataOnRecordingQueue];
        
        if (completionHandler)
            completionHandler();
    });
}

- (void)savePreselectedRouteActivity:(OASGpxFile *)gpxFile
{
    OASRouteActivityHelper *activityHelper = [OASRouteActivityHelper shared];
    OASRouteActivity *activity = [gpxFile.metadata getRouteActivityActivities:[activityHelper getActivities]];
    if (!activity)
    {
        NSString *selectedId = [[OAAppSettings sharedManager].currentTrackRouteActivity get];
        [gpxFile.metadata setRouteActivityActivity:[activityHelper findRouteActivityId:selectedId]];
    }
}

- (void)saveTrackAppearance:(OASGpxDataItem *)item
                   settings:(OAAppSettings *)settings
{
    item.color = [settings.currentTrackColor get];
    item.coloringType = [settings.currentTrackColoringType get].name;
    item.width = [settings.currentTrackWidth get];
    item.showArrows = [settings.currentTrackShowArrows get];
    item.lineStyle = [OASGpxLineStyleType.companion getLineStyleTypeTypeName:[settings.currentTrackLineStyle get]];
    item.showStartFinish = [settings.currentTrackShowStartFinish get];
    item.joinSegments = [settings.currentTrackIsJoinSegments get];
    item.verticalExaggerationScale = [settings.currentTrackVerticalExaggerationScale get];
    item.elevationMeters = [settings.currentTrackElevationMeters get];
    item.gradientPaletteName = [settings.currentTrackGradientPalette get];
    
    item.visualization3dByType = (EOAGPX3DLineVisualizationByType)[settings.currentTrackVisualization3dByType get];
    item.visualization3dWallColorType = (EOAGPX3DLineVisualizationWallColorType)[settings.currentTrackVisualization3dWallColorType get];
    item.visualization3dPositionType = (EOAGPX3DLineVisualizationPositionType)[settings.currentTrackVisualization3dPositionType get];
    /* TODO: Track visualization settings are missing
    item.splitType = //[OAGPXDatabase splitTypeByName:[gpxFile getSplitType]];
    item.splitInterval = [settings.currentTrackSplitInterval get]; // [gpxFile getSplitInterval];
     */
    [[OASGpxDbHelper shared] updateDataItemItem:item];
}

- (BOOL)saveCurrentTrack:(NSString *)fileName
{
    BOOL __block res = NO;
    dispatch_sync(syncQueue, ^{
        OASKFile *filePathToSaveGPX = [[OASKFile alloc] initWithFilePath:fileName];
        OASKException *exception = [[OASGpxUtilities shared] writeGpxFileFile:filePathToSaveGPX gpxFile:_currentTrack];
        res = !exception;
    });
    
    return res;
}

- (NSDictionary *) collectRecordedData:(BOOL)fillCurrentTrack
{
    NSMutableDictionary *data = [NSMutableDictionary dictionary];
    
    [self collectDBPoints:data fillCurrentTrack:fillCurrentTrack];
    [self collectDBTracks:data fillCurrentTrack:fillCurrentTrack];
    
    return [NSDictionary dictionaryWithDictionary:data];
}

- (void)collectDBPoints:(NSMutableDictionary *)dataTracks fillCurrentTrack:(BOOL)fillCurrentTrack
{
    dispatch_sync(dbQueue, ^{
        if (fillCurrentTrack)
        {
            [_waypointRowIds removeAllObjects];
            [_unpersistedWaypoints removeAllObjects];
        }
        
        NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
        [fmt setDateFormat:@"yyyy-MM-dd"];
        
        OASGpxFile *gpx;
        
        const char *dbpath = [databasePath UTF8String];
        sqlite3_stmt *statement;
        
        if (sqlite3_open(dbpath, &tracksDB) == SQLITE_OK)
        {
            NSString *querySQL = [NSString stringWithFormat:@"SELECT %@, %@, %@, %@, %@, %@, %@, %@, %@, rowid FROM %@ ORDER BY %@ ASC, rowid ASC", POINT_COL_LAT, POINT_COL_LON, POINT_COL_DATE, POINT_COL_NAME, POINT_COL_COLOR, POINT_COL_CATEGORY, POINT_COL_DESCRIPTION, POINT_COL_ICON, POINT_COL_BACKGROUND, POINT_NAME, POINT_COL_DATE];
            const char *query_stmt = [querySQL UTF8String];
            if (sqlite3_prepare_v2(tracksDB, query_stmt, -1, &statement, NULL) == SQLITE_OK)
            {
                while (sqlite3_step(statement) == SQLITE_ROW)
                {
                    OASWptPt *wpt = [[OASWptPt alloc] init];
                    
                    double lat = sqlite3_column_double(statement, 0);
                    double lon = sqlite3_column_double(statement, 1);
                    
                    wpt.lat = lat;
                    wpt.lon = lon;
                    wpt.time = (long)(sqlite3_column_double(statement, 2));
                    
                    if (sqlite3_column_text(statement, 3) != nil)
                    {
                        wpt.name = [[NSString alloc] initWithUTF8String:(const char *) sqlite3_column_text(statement, 3)];
                    }
                    
                    if (sqlite3_column_text(statement, 4) != nil)
                    {
                        OASInt *color = [[OASInt alloc] initWithInt:[[UIColor colorFromString:[[NSString alloc] initWithUTF8String:(const char *) sqlite3_column_text(statement, 4)]] toARGBNumber]];
                        [wpt setColorColor:color];
                    }
                    if (sqlite3_column_text(statement, 5) != nil)
                    {
                        wpt.category = [[NSString alloc] initWithUTF8String:(const char *) sqlite3_column_text(statement, 5)];
                    }
                    if (sqlite3_column_text(statement, 6) != nil) {
                        wpt.desc = [[NSString alloc] initWithUTF8String:(const char *) sqlite3_column_text(statement, 6)];
                    }
                    if (sqlite3_column_text(statement, 7) != nil) {
                        [wpt setIconNameIconName:[[NSString alloc] initWithUTF8String:(const char *) sqlite3_column_text(statement, 7)]];
                    }
                    if (sqlite3_column_text(statement, 8) != nil) {
                        [wpt setBackgroundTypeBackType:[[NSString alloc] initWithUTF8String:(const char *) sqlite3_column_text(statement, 8)]];
                    }
                    
                    NSString *date = [fmt stringFromDate:[NSDate dateWithTimeIntervalSince1970:wpt.time / 1000]];
                    
                    if (fillCurrentTrack) {
                        [_waypointRowIds setObject:@(sqlite3_column_int64(statement, 9)) forKey:wpt];
                        gpx = _currentTrack;
                    } else {
                        gpx = dataTracks[date];
                    }
                    
                    if (!gpx)
                    {
                        gpx = [[OASGpxFile alloc] initWithAuthor:[OAAppVersion getFullVersionWithAppName]];
                        [dataTracks setObject:gpx forKey:date];
                    }
                    [gpx addPointPoint:wpt];
                    
                }
                sqlite3_finalize(statement);
            }
            
            sqlite3_close(tracksDB);
        }
    });
}

- (void)collectDBTracks:(NSMutableDictionary *)dataTracks fillCurrentTrack:(BOOL)fillCurrentTrack
{
    dispatch_sync(dbQueue, ^{
        
        NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
        [fmt setDateFormat:@"yyyy-MM-dd"];
        
        const char *dbpath = [databasePath UTF8String];
        sqlite3_stmt *statement;
        
        if (sqlite3_open(dbpath, &tracksDB) == SQLITE_OK)
        {
            NSString *querySQL = [NSString stringWithFormat:@"SELECT %@, %@, %@, %@, %@, %@, %@, %@ FROM %@ ORDER BY %@ ASC", TRACK_COL_LAT, TRACK_COL_LON, TRACK_COL_ALTITUDE, TRACK_COL_SPEED, TRACK_COL_HDOP, TRACK_COL_DATE, TRACK_COL_HEADING, TRACK_COL_PLUGINS_INFO, TRACK_NAME, TRACK_COL_DATE];
            const char *query_stmt = [querySQL UTF8String];
            if (sqlite3_prepare_v2(tracksDB, query_stmt, -1, &statement, NULL) == SQLITE_OK)
            {
                long previousTime = 0;
                long previousInterval = 0;
                
                OASTrkSegment *segment;
                OASTrack *track;
                OASGpxFile *gpx;
                
                while (sqlite3_step(statement) == SQLITE_ROW)
                {
                    OASWptPt *pt = [[OASWptPt alloc] init];
                    double lat = sqlite3_column_double(statement, 0);
                    double lon = sqlite3_column_double(statement, 1);
                    pt.lat = lat;
                    pt.lon = lon;
                    pt.ele = sqlite3_column_type(statement, 2) == SQLITE_NULL ? NAN : sqlite3_column_double(statement, 2);
                    pt.speed = sqlite3_column_double(statement, 3);
                    double hdop = sqlite3_column_double(statement, 4);
                    pt.hdop = hdop == 0 ? NAN : hdop;
                    pt.time = (long)(sqlite3_column_double(statement, 5) * 1000.0);
                    double heading = sqlite3_column_double(statement, 6);
                    pt.heading = heading == kTrackNoHeading ? NAN : heading;
                    const unsigned char *pluginsInfoChar = sqlite3_column_text(statement, 7);
                    if (pluginsInfoChar != NULL)
                    {
                        NSString *pluginsInfo = [[NSString alloc] initWithUTF8String:(const char *) pluginsInfoChar];
                        if (pluginsInfo && pluginsInfo.length > 0)
                        {
                            NSDictionary<NSString *, NSString *> *extensions = [self getPluginsExtensions:pluginsInfo];
                            if (extensions.count > 0)
                            {
                                [OASGpxUtilities.shared assignExtensionWriterWptPt:pt extensions:extensions regularExtensionsKey:@"plugins" keepDeferred:YES];
                            }
                        }
                    }
                    
                    long currentInterval = labs(pt.time - previousTime);
                    BOOL newInterval = (lat == 0.0 && lon == 0.0);
                    BOOL autoSplit = [OAAppSettings sharedManager].autoSplitRecording.get;
                    // Restore the same recording segments used by insertData, independently of GPX export grouping.
                    BOOL sameSegment = fillCurrentTrack
                        ? currentInterval <= kRecordingSegmentGapSeconds * 1000.0
                        : (!autoSplit || currentInterval < 6 * 60 * 1000 || currentInterval < 10 * previousInterval);

                    if (track && !newInterval && sameSegment)
                    {
                        [segment.points addObject:pt];
                        
                    }
                    else if (track && (fillCurrentTrack || ((autoSplit || newInterval) && currentInterval < 2 * 60 * 60 * 1000)))
                    {
                        // Keep the current recording in one track, as when appending live points.
                        segment = [[OASTrkSegment alloc] init];
                        segment.points = [NSMutableArray array];
                        
                        if (!newInterval)
                            [segment.points addObject:pt];
                        
                        [track.segments addObject:segment];
                    }
                    else
                    {
                        // check if date the same - new track otherwise new file
                        track = [[OASTrack alloc] init];
                        track.segments = [NSMutableArray array];
                        
                        segment = [[OASTrkSegment alloc] init];
                        segment.points = [NSMutableArray array];
                        
                        NSString *date = [fmt stringFromDate:[NSDate dateWithTimeIntervalSince1970:pt.time / 1000.0]];
                        
                        if (fillCurrentTrack)
                            gpx = _currentTrack;
                        else
                            gpx = dataTracks[date];
                        
                        if (!gpx)
                        {
                            gpx = [[OASGpxFile alloc] initWithAuthor:[OAAppVersion getFullVersionWithAppName]];
                            [dataTracks setObject:gpx forKey:date];
                        }
                        [gpx.tracks addObject:track];
                        [track.segments addObject:segment];
                        
                        if (!newInterval)
                            [segment.points addObject:pt];
                        
                    }
                    previousInterval = currentInterval;
                    previousTime = pt.time;
                }
                sqlite3_finalize(statement);
            }
            
            sqlite3_close(tracksDB);
        }
    });
}

- (void) startNewSegment
{
    dispatch_sync(syncQueue, ^{
        // An empty tail already represents a break; a new recording has nothing to separate.
        OASTrkSegment *lastSegment = _currentTrack.tracks.lastObject.segments.lastObject;
        if (lastSegment.points.count > 0)
        {
            lastTimeUpdated = 0;
            lastPoint = kCLLocationCoordinate2DInvalid;
            NSTimeInterval time = NSDate.date.timeIntervalSince1970;
            [self doUpdateTrackLat:0.0 lon:0.0 alt:0.0 speed:0.0 hdop:0.0 time:time heading:NAN pluginsInfo:nil];
            [self addTrackPointNew:nil newSegment:YES time:time];
        }
    });
}

- (void) updateLocation:(CLLocation *)location heading:(CLLocationDirection)heading
{
    dispatch_sync(syncQueue, ^{
        if (location)
        {
            long locationTime = (long)[location.timestamp timeIntervalSince1970];
            
            BOOL record = NO;
            
            OAAppSettings *settings = [OAAppSettings sharedManager];
            double headingNew = heading;
            if (headingNew != kTrackNoHeading && settings.saveHeadingToGpx.get)
                headingNew = OsmAnd::Utilities::normalizedAngleDegrees(headingNew);
            else
                headingNew = kTrackNoHeading;
            
            if ([settings.saveTrackToGPX get]
                && locationTime - lastTimeUpdated > [settings.mapSettingSaveTrackInterval get]
                && [[OARoutingHelper sharedInstance] isFollowingMode])
            {
                record = true;
            }
            else if (settings.mapSettingTrackRecording
                     && locationTime - lastTimeUpdated > [settings.mapSettingSaveTrackIntervalGlobal get])
            {
                record = true;
            }
            float minDistance = [settings.saveTrackMinDistance get];
            if(minDistance > 0 && CLLocationCoordinate2DIsValid(lastPoint) && OsmAnd::Utilities::distance(lastPoint.longitude, lastPoint.latitude,
                                                                                                          location.coordinate.longitude, location.coordinate.latitude) <
               minDistance) {
                record = false;
            }
            float precision = [settings.saveTrackPrecision get];
            CLLocationAccuracy hdop = location.horizontalAccuracy;
            if(isnan(hdop) || hdop <= 0 || (precision > 0 && hdop > precision))
            {
                record = false;
            }
            float minSpeed = [settings.saveTrackMinSpeed get];
            if(minSpeed > 0 && (location.speed < 0 || location.speed < minSpeed))
            {
                record = NO;
            }
            
            if (record)
            {
                NSString *pluginsInfo = [self getPluginsInfo:location];
                [self insertDataLat:location.coordinate.latitude
                                lon:location.coordinate.longitude
                                alt:location.hasAltitude ? location.altitude : NAN
                              speed:location.speed
                               hdop:hdop
                               time:[location.timestamp timeIntervalSince1970]
                            heading:headingNew
                        pluginsInfo:pluginsInfo
                ];
                
                [[_app trackRecordingObservable] notifyEvent];
            }
        }
        
    });
}

- (BOOL) getIsRecording
{
    if ([OAPluginsHelper getEnabledPlugin:OAMonitoringPlugin.class])
    {
        OAAppSettings *settings = [OAAppSettings sharedManager];
        if (settings.mapSettingTrackRecording || ([settings.saveTrackToGPX get] && [[OARoutingHelper sharedInstance] isFollowingMode]))
            return YES;
    }
    return NO;
}

- (OASGpxTrackAnalysis *)getCurrentTrackAnalysis
{
    return [self currentTrackAnalysisWithMinimumInterval:0];
}

- (OASGpxTrackAnalysis *)currentTrackAnalysisWithMinimumInterval:(NSTimeInterval)minimumInterval
{
    @synchronized (self)
    {
        if (!_trackAnalysisPending && (!_currentTrackAnalysis || _currentTrackAnalysisRevision != _currentTrackRevision))
        {
            NSTimeInterval remainingDelay = minimumInterval - (NSProcessInfo.processInfo.systemUptime - _lastTrackAnalysisCompletionUptime);
            if (_currentTrackAnalysis && remainingDelay > 0)
            {
                if (!_isLiveActivityAnalysisRefreshScheduled)
                {
                    _isLiveActivityAnalysisRefreshScheduled = YES;
                    // Include the last recorded points even if no more locations arrive.
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(remainingDelay * NSEC_PER_SEC)), syncQueue, ^{
                        @synchronized (self)
                        {
                            self->_isLiveActivityAnalysisRefreshScheduled = NO;
                        }
                        // The manager checks whether the activity is still enabled and active before reading a snapshot.
                        [LiveActivityManager.shared refresh];
                    });
                }
            }
            else
            {
                _trackAnalysisPending = YES;
                dispatch_async(syncQueue, ^{ [self prepareCurrentTrackAnalysis]; });
            }
        }

        return _currentTrackAnalysis;
    }
}

- (void)prepareCurrentTrackAnalysis
{
    uint64_t revision = _currentTrackRevision;
    int64_t timeWithoutGaps = _recordingTimeWithoutGaps;
    NSMutableArray<NSArray<OASWptPt *> *> *segments = [NSMutableArray array];
    for (OASTrkSegment *segment in [_currentTrack getNonEmptyTrkSegmentsRoutesOnly:NO])
    {
        [segments addObject:[segment.points copy]];
    }

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        OASGpxFile *snapshot = [[OASGpxFile alloc] initWithAuthor:nil];
        snapshot.showCurrentTrack = YES;
        for (NSArray<OASWptPt *> *segment in segments)
        {
            NSMutableArray<OASWptPt *> *points = [NSMutableArray arrayWithCapacity:segment.count];
            for (OASWptPt *point in segment)
            {
                [points addObject:[[OASWptPt alloc] initWithLat:point.lat lon:point.lon time:point.time ele:point.ele speed:point.speed hdop:point.hdop]];
            }

            [snapshot addTrkSegmentPoints:points];
        }

        OASGpxTrackAnalysis *analysis = [snapshot getAnalysisFileTimestamp:0 fromDistance:nil toDistance:nil pointsAnalyzer:nil collectPointData:NO];
        // Use the same original-segment duration in recording widgets and Live Activity.
        analysis.timeSpanWithoutGaps = timeWithoutGaps;
        BOOL accepted;
        @synchronized (self)
        {
            _trackAnalysisPending = NO;
            accepted = revision >= _currentTrackAnalysisRevision;
            if (accepted)
            {
                _currentTrackAnalysis = analysis;
                _currentTrackAnalysisRevision = revision;
                _lastTrackAnalysisCompletionUptime = NSProcessInfo.processInfo.systemUptime;
                // GPX smoothing can lower the latest result. Preserve totals as the recording widgets do.
                _recordingUphill = MAX(_recordingUphill, analysis.diffElevationUp);
                _recordingDownhill = MAX(_recordingDownhill, analysis.diffElevationDown);
            }
        }

        dispatch_async(dispatch_get_main_queue(), ^{
            if (accepted)
                [NSNotificationCenter.defaultCenter postNotificationName:OARecordingTrackAnalysisUpdatedNotification object:self];
            [OARootViewController.instance.mapPanel.hudViewController updateInfo];
            [LiveActivityManager.shared refresh];
        });
    });
}

- (void)invalidateCurrentTrackAnalysis
{
    @synchronized (self)
    {
        _currentTrackAnalysis = nil;
        _currentTrackAnalysisRevision = ++_currentTrackRevision;
        _recordingUphill = 0;
        _recordingDownhill = 0;
    }
}

- (BOOL)removeSegment:(OASTrkSegment *)segment fromCurrentTrack:(OASGpxFile *)track
{
    __block BOOL removed = NO;
    [self runSyncBlock:^{
        if (_currentTrack != track)
            return;

        // Segment removal resets the cached general segment only when its general track exists.
        [track getGeneralTrack];
        removed = [track removeTrkSegmentSegment:segment];
        if (removed)
        {
            [self rebuildRecordingStatistics];
            if (CLLocationCoordinate2DIsValid(lastPoint))
            {
                OASWptPt *lastTrackPoint = _currentTrack.tracks.lastObject.segments.lastObject.points.lastObject;
                lastTimeUpdated = lastTrackPoint ? lastTrackPoint.time / 1000 : 0;
                lastPoint = lastTrackPoint ? CLLocationCoordinate2DMake(lastTrackPoint.lat, lastTrackPoint.lon) : kCLLocationCoordinate2DInvalid;
            }
            [self invalidateCurrentTrackAnalysis];
        }
    }];

    if (removed)
        [LiveActivityManager.shared refresh];
    return removed;
}

- (NSString *)getPluginsInfo:(CLLocation *)location
{
    NSMutableData *json = [NSMutableData data];
    [OAPluginsHelper attachAdditionalInfoToRecordedTrack:location json:json];
    return json.length > 0 ? [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding] : nil;
}

- (NSDictionary<NSString *, NSString *> *)getPluginsExtensions:(NSString *)pluginsInfo
{
    if (pluginsInfo.length > 0)
    {
        NSError *error = nil;
        NSData *jsonData = [pluginsInfo dataUsingEncoding:NSUTF8StringEncoding];
        id jsonObject = [NSJSONSerialization JSONObjectWithData:jsonData options:0 error:&error];
        
        if (error)
        {
            NSLog(@"[getPluginsExtensions] JSON parsing error: %@\nInput: %@", error.localizedDescription, pluginsInfo);
            return @{};
        }
        
        if ([jsonObject isKindOfClass:[NSDictionary class]])
        {
            return (NSDictionary<NSString *, NSString *> *)jsonObject;
        }
        else
        {
            NSLog(@"[getPluginsExtensions] Parsed JSON is not a dictionary. Input: %@", pluginsInfo);
        }
    }
    return @{};
}

- (void) insertDataLat:(double)lat
                   lon:(double)lon
                   alt:(double)alt
                 speed:(double)speed
                  hdop:(double)hdop
                  time:(double)time
               heading:(double)heading
           pluginsInfo:(NSString *)pluginsInfo
{
    [self doUpdateTrackLat:lat lon:lon alt:alt speed:speed hdop:hdop time:time heading:heading pluginsInfo:pluginsInfo];
    
    OASWptPt *ptNew = [[OASWptPt alloc] initWithLat:lat lon:lon time:time * 1000.0 ele:alt speed:speed hdop:hdop heading:heading];
    OASWptPt *lastTrackPoint = _currentTrack.tracks.lastObject.segments.lastObject.points.lastObject;
    // Use GPX timestamps in milliseconds, matching segment restoration in collectDBTracks.
    long currentInterval = labs(ptNew.time - lastTrackPoint.time);
    BOOL newSegment = NO;
    if (!lastTrackPoint || !CLLocationCoordinate2DIsValid(lastPoint) || (lastPoint.latitude == 0.0 && lastPoint.longitude == 0.0)
        || currentInterval > kRecordingSegmentGapSeconds * 1000.0)
    {
        lastPoint = CLLocationCoordinate2DMake(lat, lon);
        newSegment = YES;
    }
    else
    {
        double lastInterval = OsmAnd::Utilities::distance(lon, lat, lastPoint.longitude, lastPoint.latitude);
        distance += lastInterval;
        lastPoint = CLLocationCoordinate2DMake(lat, lon);
    }
    
    lastTimeUpdated = time;
    
    NSDictionary<NSString *, NSString *> *extensions = [self getPluginsExtensions:pluginsInfo];
    
    if (extensions.count > 0)
    {
        [OASGpxUtilities.shared assignExtensionWriterWptPt:ptNew extensions:extensions regularExtensionsKey:@"plugins" keepDeferred:YES];
    }
    [self addTrackPointNew:ptNew newSegment:newSegment time:time];
}

- (void)addTrackPointNew:(OASWptPt *)pt newSegment:(BOOL)newSegment time:(double)time
{
    OASTrack *track = [_currentTrack tracks].lastObject;
    BOOL segmentAdded = NO;
    if (newSegment)
        [_currentTrack addEmptySegmentToDisplay];
    
    if (track.segments.count == 0 || newSegment)
    {
        OASTrkSegment *segment = [[OASTrkSegment alloc] init];
        segment.points = [NSMutableArray array];
        [track.segments addObject:segment];
        segmentAdded = YES;
    }

    if (pt != nil)
    {
        [_currentTrack appendTrackPointToDisplay:pt];
        OASTrkSegment *lt = [track.segments lastObject];
        [lt.points addObject:pt];
        [self updateRecordingDurationWithPoint:pt newSegment:lt.points.count == 1];
        self.hasTrackPoints = YES;
    }

    if (segmentAdded)
        [_currentTrack processPoints];
    
    _currentTrack.modifiedTime = time * 1000.0;
    _currentTrackRevision++;
}

- (void)addWpt:(OASWptPt *)wpt
{
    OAGPXAppearanceCollection *appearanceCollection = [OAGPXAppearanceCollection sharedInstance];
    [appearanceCollection selectColor:[appearanceCollection getColorItemWithValue:[wpt getColor]]];
    
    [_currentTrack addPointPoint:wpt];
    _currentTrack.modifiedTime = wpt.time;
    
    points++;
    self.hasWaypoints = points > 0;
    
    [self doAddPointsLat:wpt.lat
                     lon:wpt.lon
                    time:wpt.time
                    desc:wpt.desc
                    name:wpt.name
                   color:UIColorFromARGB([wpt getColor]).toHexARGBString
                   group:wpt.category
                    icon:wpt.getIconName
              background:[wpt getBackgroundType]
                   point:wpt];
    [LiveActivityManager.shared refresh];
}

- (void) doUpdateTrackLat:(double)lat
                      lon:(double)lon
                      alt:(double)alt
                    speed:(double)speed
                     hdop:(double)hdop
                     time:(double)time
                  heading:(double)heading
              pluginsInfo:(NSString *)pluginsInfo
{
    dispatch_async(dbQueue, ^{
        sqlite3_stmt    *statement;
        
        const char *dbpath = [databasePath UTF8String];
        
        if (sqlite3_open(dbpath, &tracksDB) == SQLITE_OK)
        {
            NSString *query = [NSString stringWithFormat:@"INSERT INTO %@ (%@, %@, %@, %@, %@, %@, %@, %@) VALUES (?, ?, ?, ?, ?, ?, ?, ?)", TRACK_NAME, TRACK_COL_LAT, TRACK_COL_LON, TRACK_COL_ALTITUDE, TRACK_COL_SPEED, TRACK_COL_HDOP, TRACK_COL_DATE, TRACK_COL_HEADING, TRACK_COL_PLUGINS_INFO];
            const char *update_stmt = [query UTF8String];
            sqlite3_prepare_v2(tracksDB, update_stmt, -1, &statement, NULL);
            
            int row = 1;
            sqlite3_bind_double(statement, row++, lat);
            sqlite3_bind_double(statement, row++, lon);
            sqlite3_bind_double(statement, row++, alt);
            sqlite3_bind_double(statement, row++, speed);
            sqlite3_bind_double(statement, row++, hdop);
            // Keep fractional seconds so restoring the track preserves its segment boundaries.
            sqlite3_bind_double(statement, row++, time);
            sqlite3_bind_double(statement, row++, heading);
            sqlite3_bind_text(statement, row++, (pluginsInfo ? pluginsInfo : @"").UTF8String, -1, SQLITE_TRANSIENT);
            
            sqlite3_step(statement);
            sqlite3_finalize(statement);
            
            sqlite3_close(tracksDB);
        }
    });
}

- (void)doAddPointsLat:(double)lat
                    lon:(double)lon
                   time:(long)time
                   desc:(NSString *)desc
                   name:(NSString *)name
                  color:(NSString *)color
                  group:(NSString *)group
                   icon:(NSString *)icon
             background:(NSString *)background
                  point:(OASWptPt *)point
{
    dispatch_async(dbQueue, ^{
        // A failed insert leaves this point only in memory, where it can still be deleted.
        [_unpersistedWaypoints addObject:point];
        sqlite3_stmt *statement = NULL;
        
        const char *dbpath = [databasePath UTF8String];
        
        if (sqlite3_open(dbpath, &tracksDB) == SQLITE_OK)
        {
            NSString *query = [NSString stringWithFormat:@"INSERT INTO %@ (%@, %@, %@, %@, %@, %@, %@, %@, %@) VALUES (?, ?, %ld, ?, ?, ?, ?, ?, ?)", POINT_NAME, POINT_COL_LAT, POINT_COL_LON, POINT_COL_DATE, POINT_COL_DESCRIPTION, POINT_COL_NAME, POINT_COL_COLOR, POINT_COL_CATEGORY, POINT_COL_ICON, POINT_COL_BACKGROUND, time];
            
            const char *update_stmt = [query UTF8String];
            
            if (sqlite3_prepare_v2(tracksDB, update_stmt, -1, &statement, NULL) == SQLITE_OK)
            {
                sqlite3_bind_double(statement, 1, lat);
                sqlite3_bind_double(statement, 2, lon);
                sqlite3_bind_text(statement, 3, [desc UTF8String], -1, SQLITE_TRANSIENT);
                sqlite3_bind_text(statement, 4, [name UTF8String], -1, SQLITE_TRANSIENT);
                sqlite3_bind_text(statement, 5, [color UTF8String], -1, SQLITE_TRANSIENT);
                sqlite3_bind_text(statement, 6, [group UTF8String], -1, SQLITE_TRANSIENT);
                sqlite3_bind_text(statement, 7, [icon UTF8String], -1, SQLITE_TRANSIENT);
                sqlite3_bind_text(statement, 8, [background UTF8String], -1, SQLITE_TRANSIENT);

                if (sqlite3_step(statement) == SQLITE_DONE && sqlite3_changes(tracksDB) == 1)
                {
                    [_waypointRowIds setObject:@(sqlite3_last_insert_rowid(tracksDB)) forKey:point];
                    [_unpersistedWaypoints removeObject:point];
                }
            }
        }
        sqlite3_finalize(statement);
        sqlite3_close(tracksDB);
    });
}

- (BOOL)updatePointCoordinates:(OASWptPt *)wpt newLocation:(CLLocationCoordinate2D)newLocation
{
    return [self updatePointCoordinates:wpt newLocation:newLocation removingPoint:nil];
}

- (BOOL)updatePointCoordinates:(OASWptPt *)wpt newLocation:(CLLocationCoordinate2D)newLocation removingPoint:(OASWptPt *)removedPoint
{
    NSArray<OASWptPt *> *storedPoints = _currentTrack.getPointsList;
    if (!wpt || [storedPoints indexOfObjectIdenticalTo:wpt] == NSNotFound
        || (removedPoint && (removedPoint == wpt || [storedPoints indexOfObjectIdenticalTo:removedPoint] == NSNotFound)))
        return NO;

    __block BOOL updated = NO;
    dispatch_sync(dbQueue, ^{
        NSNumber *rowId = [_waypointRowIds objectForKey:wpt];
        NSNumber *removedRowId = removedPoint ? [_waypointRowIds objectForKey:removedPoint] : nil;
        if (!rowId || (removedPoint && !removedRowId && ![_unpersistedWaypoints containsObject:removedPoint]))
            return;

        // Replace moves the existing point and removes the edited point in one transaction.
        updated = sqlite3_open(databasePath.UTF8String, &tracksDB) == SQLITE_OK
            && sqlite3_exec(tracksDB, "BEGIN IMMEDIATE", NULL, NULL, NULL) == SQLITE_OK;
        sqlite3_stmt *statement = NULL;
        NSString *query = [NSString stringWithFormat:@"UPDATE %@ SET %@=?, %@=? WHERE rowid=?", POINT_NAME, POINT_COL_LAT, POINT_COL_LON];
        if (updated)
            updated = sqlite3_prepare_v2(tracksDB, query.UTF8String, -1, &statement, NULL) == SQLITE_OK;
        if (updated)
        {
            sqlite3_bind_double(statement, 1, newLocation.latitude);
            sqlite3_bind_double(statement, 2, newLocation.longitude);
            sqlite3_bind_int64(statement, 3, rowId.longLongValue);
            updated = sqlite3_step(statement) == SQLITE_DONE && sqlite3_changes(tracksDB) == 1;
        }
        sqlite3_finalize(statement);
        if (updated && removedRowId)
        {
            statement = NULL;
            query = [NSString stringWithFormat:@"DELETE FROM %@ WHERE rowid=?", POINT_NAME];
            updated = sqlite3_prepare_v2(tracksDB, query.UTF8String, -1, &statement, NULL) == SQLITE_OK;
            if (updated)
            {
                sqlite3_bind_int64(statement, 1, removedRowId.longLongValue);
                updated = sqlite3_step(statement) == SQLITE_DONE && sqlite3_changes(tracksDB) == 1;
            }
            sqlite3_finalize(statement);
        }
        if (updated)
            updated = sqlite3_exec(tracksDB, "COMMIT", NULL, NULL, NULL) == SQLITE_OK;
        if (!updated)
            sqlite3_exec(tracksDB, "ROLLBACK", NULL, NULL, NULL);
        sqlite3_close(tracksDB);
        if (updated && removedPoint)
        {
            [_waypointRowIds removeObjectForKey:removedPoint];
            [_unpersistedWaypoints removeObject:removedPoint];
        }
    });
    if (!updated)
        return NO;

    wpt.position = newLocation;
    if (removedPoint)
    {
        NSMutableArray<OASWptPt *> *remaining = [storedPoints mutableCopy];
        [remaining removeObjectIdenticalTo:removedPoint];
        [_currentTrack setPointsListPoints:remaining];
        for (OASGpxUtilitiesPointsGroup *group in _currentTrack.pointsGroups.allValues)
            [group.points removeObjectIdenticalTo:removedPoint];
        points = (int)remaining.count;
    }
    _currentTrack.modifiedTime = (long)(NSDate.date.timeIntervalSince1970 * 1000.0);
    _currentTrack.pointsModifiedTime = _currentTrack.modifiedTime;
    return YES;
}

- (void)doDeleteAllPoints
{
    dispatch_async(dbQueue, ^{
        [_waypointRowIds removeAllObjects];
        [_unpersistedWaypoints removeAllObjects];
        sqlite3_stmt    *statement;
        
        const char *dbpath = [databasePath UTF8String];
        
        if (sqlite3_open(dbpath, &tracksDB) == SQLITE_OK)
        {
            NSString *query = [NSString stringWithFormat:@"DELETE FROM %@", POINT_NAME];
            
            const char *update_stmt = [query UTF8String];
            
            sqlite3_prepare_v2(tracksDB, update_stmt, -1, &statement, NULL);
            sqlite3_step(statement);
            sqlite3_finalize(statement);
            
            sqlite3_close(tracksDB);
        }
    });
}

- (BOOL)deleteWpt:(OASWptPt *)wpt
{
    return wpt && [self deleteWpts:@[wpt]];
}

- (BOOL)deleteWpts:(NSArray<OASWptPt *> *)waypoints
{
    if (waypoints.count == 0)
        return NO;

    NSMutableArray<OASWptPt *> *remaining = [_currentTrack.getPointsList mutableCopy];
    for (OASWptPt *point in waypoints)
    {
        NSUInteger index = [remaining indexOfObjectIdenticalTo:point];
        if (index == NSNotFound)
            return NO;
        [remaining removeObjectAtIndex:index];
    }

    __block BOOL deleted = NO;
    dispatch_sync(dbQueue, ^{
        NSMutableArray<NSNumber *> *rowIds = [NSMutableArray arrayWithCapacity:waypoints.count];
        for (OASWptPt *point in waypoints)
        {
            NSNumber *rowId = [_waypointRowIds objectForKey:point];
            if (rowId)
                [rowIds addObject:rowId];
            else if (![_unpersistedWaypoints containsObject:point])
                return;
        }

        // A failed batch must leave both the database and the selected points unchanged.
        deleted = YES;
        if (rowIds.count > 0)
        {
            deleted = sqlite3_open(databasePath.UTF8String, &tracksDB) == SQLITE_OK
                && sqlite3_exec(tracksDB, "BEGIN IMMEDIATE", NULL, NULL, NULL) == SQLITE_OK;
            sqlite3_stmt *statement = NULL;
            NSString *query = [NSString stringWithFormat:@"DELETE FROM %@ WHERE rowid=?", POINT_NAME];
            if (deleted)
                deleted = sqlite3_prepare_v2(tracksDB, query.UTF8String, -1, &statement, NULL) == SQLITE_OK;
            for (NSNumber *rowId in rowIds)
            {
                if (!deleted)
                    break;
                sqlite3_bind_int64(statement, 1, rowId.longLongValue);
                deleted = sqlite3_step(statement) == SQLITE_DONE && sqlite3_changes(tracksDB) == 1;
                sqlite3_reset(statement);
            }
            sqlite3_finalize(statement);
            if (deleted)
                deleted = sqlite3_exec(tracksDB, "COMMIT", NULL, NULL, NULL) == SQLITE_OK;
            if (!deleted)
                sqlite3_exec(tracksDB, "ROLLBACK", NULL, NULL, NULL);
            sqlite3_close(tracksDB);
        }
        if (deleted)
        {
            for (OASWptPt *point in waypoints)
            {
                [_waypointRowIds removeObjectForKey:point];
                [_unpersistedWaypoints removeObject:point];
            }
        }
    });
    if (!deleted)
        return NO;

    [_currentTrack setPointsListPoints:remaining];
    for (OASGpxUtilitiesPointsGroup *group in _currentTrack.pointsGroups.allValues)
    {
        for (OASWptPt *point in waypoints)
            [group.points removeObjectIdenticalTo:point];
    }
    _currentTrack.modifiedTime = (long)(NSDate.date.timeIntervalSince1970 * 1000.0);
    _currentTrack.pointsModifiedTime = _currentTrack.modifiedTime;
    points = (int)remaining.count;
    self.hasWaypoints = points > 0;
    [LiveActivityManager.shared refresh];
    return YES;
}

- (void)deleteAllWpts
{
    [_currentTrack clearPoints];
    
    points = 0;
    self.hasWaypoints = NO;

    [self doDeleteAllPoints];
    [LiveActivityManager.shared refresh];
}

- (BOOL)saveWpt:(OASWptPt *)wpt
{
    if (!wpt || [_currentTrack.getPointsList indexOfObjectIdenticalTo:wpt] == NSNotFound)
        return NO;

    __block BOOL saved = NO;
    dispatch_sync(dbQueue, ^{
        saved = [self writeWaypoints:@[wpt] values:@[wpt]];
    });
    return saved;
}

- (void)saveWpts:(NSArray<OASWptPt *> *)waypoints completion:(void (^)(BOOL saved))completion
{
    // Keep queued edits independent of subsequent changes to the live waypoints.
    NSMutableArray<OASWptPt *> *values = [NSMutableArray arrayWithCapacity:waypoints.count];
    for (OASWptPt *point in waypoints)
        [values addObject:[[OASWptPt alloc] initWithWptPt:point]];

    [self saveWpts:waypoints values:values completion:completion];
}

- (void)saveWpts:(NSArray<OASWptPt *> *)waypoints values:(NSArray<OASWptPt *> *)values completion:(void (^)(BOOL saved))completion
{
    NSArray<OASWptPt *> *points = [waypoints copy];
    NSArray<OASWptPt *> *savedValues = [values copy];
    dispatch_async(dbQueue, ^{
        BOOL saved = points.count == savedValues.count && [self writeWaypoints:points values:savedValues];
        if (completion)
            dispatch_async(dispatch_get_main_queue(), ^{ completion(saved); });
    });
}

// Called on dbQueue; row identities and the entire batch share one transaction.
- (BOOL)writeWaypoints:(NSArray<OASWptPt *> *)waypoints values:(NSArray<OASWptPt *> *)values
{
    if (waypoints.count == 0)
        return YES;

    BOOL saved = sqlite3_open(databasePath.UTF8String, &tracksDB) == SQLITE_OK
        && sqlite3_exec(tracksDB, "BEGIN IMMEDIATE", NULL, NULL, NULL) == SQLITE_OK;
    sqlite3_stmt *statement = NULL;
    NSString *query = [NSString stringWithFormat:@"UPDATE %@ SET %@=?, %@=?, %@=?, %@=?, %@=?, %@=? WHERE rowid=?",
                       POINT_NAME, POINT_COL_DESCRIPTION, POINT_COL_NAME, POINT_COL_COLOR, POINT_COL_CATEGORY, POINT_COL_ICON, POINT_COL_BACKGROUND];
    if (saved)
        saved = sqlite3_prepare_v2(tracksDB, query.UTF8String, -1, &statement, NULL) == SQLITE_OK;
    for (NSUInteger i = 0; saved && i < waypoints.count; i++)
    {
        NSNumber *rowId = [_waypointRowIds objectForKey:waypoints[i]];
        if (!rowId)
        {
            saved = NO;
            break;
        }
        OASWptPt *wpt = values[i];
        sqlite3_reset(statement);
        sqlite3_clear_bindings(statement);
        saved = sqlite3_bind_text(statement, 1, wpt.desc.UTF8String, -1, SQLITE_TRANSIENT) == SQLITE_OK
            && sqlite3_bind_text(statement, 2, wpt.name.UTF8String, -1, SQLITE_TRANSIENT) == SQLITE_OK
            && sqlite3_bind_text(statement, 3, UIColorFromARGB(wpt.getColor).toHexARGBString.UTF8String, -1, SQLITE_TRANSIENT) == SQLITE_OK
            && sqlite3_bind_text(statement, 4, wpt.category.UTF8String, -1, SQLITE_TRANSIENT) == SQLITE_OK
            && sqlite3_bind_text(statement, 5, wpt.getIconName.UTF8String, -1, SQLITE_TRANSIENT) == SQLITE_OK
            && sqlite3_bind_text(statement, 6, wpt.getBackgroundType.UTF8String, -1, SQLITE_TRANSIENT) == SQLITE_OK
            && sqlite3_bind_int64(statement, 7, rowId.longLongValue) == SQLITE_OK
            && sqlite3_step(statement) == SQLITE_DONE && sqlite3_changes(tracksDB) == 1;
    }
    sqlite3_finalize(statement);
    if (saved)
        saved = sqlite3_exec(tracksDB, "COMMIT", NULL, NULL, NULL) == SQLITE_OK;
    if (!saved)
        sqlite3_exec(tracksDB, "ROLLBACK", NULL, NULL, NULL);
    sqlite3_close(tracksDB);
    return saved;
}

- (void) loadGpxFromDatabase
{
    dispatch_sync(syncQueue, ^{
        [_currentTrack clearPoints];
        [[_currentTrack tracks] removeAllObjects];
        [self collectRecordedData:YES];
        [_currentTrack processPoints];
        [self prepareCurrentTrackForRecording];

        // Continue from the restored tail so a restart does not introduce an unpersisted segment break.
        OASWptPt *lastTrackPoint = _currentTrack.tracks.lastObject.segments.lastObject.points.lastObject;
        lastTimeUpdated = lastTrackPoint ? lastTrackPoint.time / 1000 : 0;
        lastPoint = lastTrackPoint ? CLLocationCoordinate2DMake(lastTrackPoint.lat, lastTrackPoint.lon) : kCLLocationCoordinate2DInvalid;
        
        [self rebuildRecordingStatistics];
        points = (int)_currentTrack.getPointsList.count;
        self.hasWaypoints = points > 0;
        [self invalidateCurrentTrackAnalysis];
    });
}

- (void) prepareCurrentTrackForRecording
{
    if ([_currentTrack tracks].count == 0)
        [[_currentTrack tracks] addObject:[[OASTrack alloc] init]];
}

- (BOOL) saveIfNeeded
{
    if ([self hasDataToSave] && (distance > 10.0) && ([[NSDate date] timeIntervalSince1970] - [self getLastTrackPointTime] >= 60 * 30))
    {
        [self saveDataToGpx];
        return YES;
    }
    else
    {
        return NO;
    }
}

- (void)resetRecordingDuration
{
    _recordingStartTime = INT64_MAX;
    _recordingEndTime = INT64_MIN;
    _recordingTimeWithoutGaps = 0;
    _durationSegmentStartTime = 0;
    _durationSegmentEndTime = 0;
}

- (void)updateRecordingDurationWithPoint:(OASWptPt *)point newSegment:(BOOL)newSegment
{
    if (newSegment)
    {
        _durationSegmentStartTime = 0;
        _durationSegmentEndTime = 0;
    }
    int64_t time = point.time;
    if (time == 0)
        return;

    _recordingStartTime = MIN(_recordingStartTime, time);
    _recordingEndTime = MAX(_recordingEndTime, time);
    // Current-track general segments do not mark firstPoint/lastPoint. Use the original segment boundaries.
    if (_durationSegmentStartTime == 0)
    {
        _durationSegmentStartTime = time;
        _durationSegmentEndTime = time;
    }
    else
    {
        int64_t previousDuration = _durationSegmentEndTime - _durationSegmentStartTime;
        _durationSegmentStartTime = MIN(_durationSegmentStartTime, time);
        _durationSegmentEndTime = MAX(_durationSegmentEndTime, time);
        _recordingTimeWithoutGaps += _durationSegmentEndTime - _durationSegmentStartTime - previousDuration;
    }
}

- (void)rebuildRecordingStatistics
{
    dispatch_assert_queue(syncQueue);

    [self resetRecordingDuration];
    distance = 0;
    NSArray<OASTrkSegment *> *segments = [_currentTrack getNonEmptyTrkSegmentsRoutesOnly:NO];
    self.hasTrackPoints = segments.count > 0;
    for (OASTrkSegment *segment in segments)
    {
        OASWptPt *previousPoint = nil;
        for (OASWptPt *point in segment.points)
        {
            // Match insertData: neither pauses nor GPS gaps add distance between segments.
            if (previousPoint)
            {
                distance += OsmAnd::Utilities::distance(point.lon, point.lat, previousPoint.lon, previousPoint.lat);
            }
            [self updateRecordingDurationWithPoint:point newSegment:previousPoint == nil];
            previousPoint = point;
        }
    }
}

- (NSTimeInterval)recordingDuration
{
    dispatch_assert_queue(syncQueue);

    BOOL joinSegments = [[OAAppSettings sharedManager].currentTrackIsJoinSegments get];
    BOOL withoutGaps = !joinSegments && (_currentTrack.tracks.count == 0 || _currentTrack.tracks.firstObject.generalTrack);
    if (withoutGaps)
        return _recordingTimeWithoutGaps / 1000.0;
    return _recordingStartTime == INT64_MAX || _recordingEndTime == INT64_MIN
        ? 0 : (_recordingEndTime - _recordingStartTime) / 1000.0;
}

- (void)readTrackRecordingSnapshotWithCompletion:(void (^)(TrackRecordingSnapshot *snapshot))completion
{
    dispatch_async(syncQueue, ^{
        // Reuse cached elevation between full analyses; distance and duration remain current for every snapshot.
        [self currentTrackAnalysisWithMinimumInterval:kLiveActivityElevationAnalysisInterval];
        double uphill;
        double downhill;
        @synchronized (self)
        {
            uphill = _recordingUphill;
            downhill = _recordingDownhill;
        }
        TrackRecordingSnapshot *snapshot = [[TrackRecordingSnapshot alloc] initWithTrackIndex:self.currentTrackIndex
                                                                                     distance:self->distance
                                                                                     duration:[self recordingDuration]
                                                                                       uphill:uphill
                                                                                     downhill:downhill
                                                                              hasRecordedData:self.hasRecordedData];
        completion(snapshot);
    });
}

- (void) runSyncBlock:(void (^)(void))block
{
    dispatch_sync(syncQueue, ^{
        block();
    });
}

@end
