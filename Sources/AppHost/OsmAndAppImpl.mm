//
//  OsmAndAppImpl.m
//  OsmAnd
//
//  Created by Alexey Pelykh on 2/25/14.
//  Copyright (c) 2014 OsmAnd. All rights reserved.
//

#import "OsmAnd_Maps-Swift.h"
#import "OsmAndAppImpl.h"
#import <UIKit/UIKit.h>
#import "OsmAndApp.h"
#import "OAResourcesInstaller.h"
#import "OADaytimeAppearance.h"
#import "OANighttimeAppearance.h"
#import "OAAutoObserverProxy.h"
#import "OAUtilities.h"
#import "OALog.h"
#import <AFNetworking/AFNetworkReachabilityManager.h>
#import "OAManageResourcesViewController.h"
#import "OAAppVersion.h"
#import "OAPOIHelper.h"
#import "OAIAPHelper.h"
#import "Localization.h"
#import "OAApplicationMode.h"
#import "OASavingTrackHelper.h"
#import "OAMapStyleSettings.h"
#import "OATerrainLayer.h"
#import "OAMapCreatorHelper.h"
#import "OAOcbfHelper.h"
#import "OAQuickSearchHelper.h"
#import "OAReverseGeocoder.h"
#import "OADiscountHelper.h"
#import "OARoutingHelper.h"
#import "OATargetPointsHelper.h"
#import "OAVoiceRouter.h"
#import "OAPlugin.h"
#import "OAPOIFiltersHelper.h"
#import "OATTSCommandPlayerImpl.h"
#import "OAOsmAndLiveHelper.h"
#import "OAAvoidSpecificRoads.h"
#import "OAIndexConstants.h"
#import "OALocationConvert.h"
#import "OAWeatherHelper.h"
#import "OAGPXDatabase.h"
#import "OAExternalTimeFormatter.h"
#import "OAFavoritesHelper.h"
#import "OAAppSettings.h"
#import "OAPluginsHelper.h"
#import "OASharedUtil.h"
#import "OAMapSource.h"
#import "OAObservable.h"
#import "StartupLogging.h"
#import "OAAbbreviations.h"

#include <algorithm>
#include <QList>
#include <QHash>
#include <OsmAndCore.h>
#include <OsmAndCore/IWebClient.h>
#include <OsmAndCore/ICU.h>
#import "OsmAndSharedWrapper.h"
#include "OAWebClient.h"
#include "OAWeatherWebClient.h"
#include "CoreResourcesFromBundleProvider.h"
#include <CommonCollections.h>
#include <binaryRead.h>
#include <routingContext.h>
#include <routingConfiguration.h>
#include <binaryRoutePlanner.h>
#include <routePlannerFrontEnd.h>
#include <OsmAndCore/Utilities.h>
#include <OsmAndCore/Map/IMapStylesCollection.h>
#include <OsmAndCore/Map/UnresolvedMapStyle.h>
#include <OsmAndCore/Map/ResolvedMapStyle.h>
#include <OsmAndCore/Map/MapPresentationEnvironment.h>
#include <OsmAndCore/Map/GeoCommonTypes.h>
#include <OsmAndCore/Map/WeatherTileResourcesManager.h>
#include <OsmAndCore/Map/MapRendererPerformanceMetrics.h>
#include <openingHoursParser.h>
#include <QVarLengthArray>
#include <OsmAndCore/Search/CommonWords.h>

static const double VERSION_3_10 = 3.10;
static const double VERSION_3_14 = 3.14;
static const double VERSION_4_2 = 4.2;
static const double VERSION_4_4_1 = 4.41;
static const double VERSION_4_7_5 = 4.75;
static const double VERSION_5_5 = 5.5;

static NSString * const kAppData = @"app_data";
static NSString * const kBuildVersion = @"buildVersion";

NSString *const OARepositoryUpdateFinishedNotification = @"OARepositoryUpdateFinishedNotification";

#define _(name)
// NSString may expose contiguous UTF-16 directly. The inline buffer covers ordinary map names.
class OASearchString
{
    QVarLengthArray<UniChar, 128> _buffer;
public:
    const int length;
    const UniChar *characters;
    explicit OASearchString(NSString *string)
        : length(static_cast<int>(string.length)), characters(CFStringGetCharactersPtr((__bridge CFStringRef)string))
    {
        if (!characters)
        {
            _buffer.resize(length);
            [string getCharacters:_buffer.data() range:NSMakeRange(0, length)];
            characters = _buffer.constData();
        }
    }
};

@interface OASearchCollationProvider : NSObject <OASIOSSearchCollationProvider>
@end

@implementation OASearchCollationProvider

static OASBoolean *boxedMatch(OsmAnd::ICU::MatchResult result)
{
    if (result == OsmAnd::ICU::MatchResult::Unavailable)
        return nil;
    return [OASBoolean numberWithBool:result == OsmAnd::ICU::MatchResult::Match];
}

- (OASBoolean *)containsLocale:(NSString *)locale base:(NSString *)base part:(NSString *)part
{
    const OASearchString text(base), query(part);
    return boxedMatch(OsmAnd::ICU::containsAligned(QString::fromNSString(locale), text.characters, text.length,
                                                   query.characters, query.length));
}

- (OASBoolean *)equalsAtAnyLocale:(NSString *)locale base:(NSString *)base part:(NSString *)part
                           length:(int32_t)length offsets:(OASKotlinIntArray *)offsets count:(int32_t)count
{
    if (count < 0 || count > offsets.size) return nil;
    const OASearchString text(base), query(part);
    QVarLengthArray<int32_t, 64> positions(count);
    for (int i = 0; i < count; i++)
        positions[i] = [offsets getIndex:i];
    return boxedMatch(OsmAnd::ICU::equalsAtAny(QString::fromNSString(locale), text.characters, text.length,
                                               query.characters, query.length, length, positions.constData(), count));
}

@end

@implementation OsmAndAppImpl
{
    BOOL _initializedCore;
    BOOL _terminating;

    NSString* _worldMiniBasemapFilename;

    OAMapMode _mapMode;
    OAMapMode _prevMapMode;

    OASPaletteRepository *_paletteRepository;
    OAResourcesInstaller* _resourcesInstaller;
    std::shared_ptr<OsmAnd::IWebClient> _webClient;

    BOOL _firstLaunch;
    UNORDERED_map<std::string, std::shared_ptr<RoutingConfigurationBuilder>> _customRoutingConfigs;
    // Plugin imports reload routing on the main queue while initialize holds self and waits for that queue.
    NSObject *_sharedRoutingConfigsLock;
    // The OsmAndShared routing configs, by the file they were parsed from ("" is the built in one).
    NSMutableDictionary<NSString *, OASRoutingConfigurationBuilder *> *_sharedRoutingConfigs;

    BOOL _isInBackground;
}

@synthesize initialized = _initialized;
@synthesize performanceMetricsEnabled = _performanceMetricsEnabled;
@synthesize dataPath = _dataPath;
@synthesize dataDir = _dataDir;
@synthesize documentsPath = _documentsPath;
@synthesize documentsDir = _documentsDir;
@synthesize gpxPath = _gpxPath;
@synthesize inboxPath = _inboxPath;
@synthesize cachePath = _cachePath;
@synthesize weatherForecastPath = _weatherForecastPath;
@synthesize favoritesPath = _favoritesPath;
@synthesize travelGuidesPath = _travelGuidesPath;
@synthesize gpxTravelPath = _gpxTravelPath;
@synthesize hiddenMapsPath = _hiddenMapsPath;
@synthesize onlineTileSourcesPath = _onlineTileSourcesPath;
@synthesize routingMapsCachePath = _routingMapsCachePath;
@synthesize models3dPath = _models3dPath;
@synthesize colorsPalettePath = _colorsPalettePath;

@synthesize initialURLMapState = _initialURLMapState;

@synthesize defaultRenderer = _defaultRenderer;
@synthesize resourcesManager = _resourcesManager;
@synthesize localResourcesChangedObservable = _localResourcesChangedObservable;
@synthesize osmAndLiveUpdatedObservable = _osmAndLiveUpdatedObservable;
@synthesize resourcesRepositoryUpdatedObservable = _resourcesRepositoryUpdatedObservable;
@synthesize defaultRoutingConfig = _defaultRoutingConfig;

@synthesize dayNightModeObservable = _dayNightModeObservable;
@synthesize carPlayDayNightModeObservable = _carPlayDayNightModeObservable;
@synthesize mapSettingsChangeObservable = _mapSettingsChangeObservable;
@synthesize updateGpxTracksOnMapObservable = _updateGpxTracksOnMapObservable;
@synthesize updateRecTrackOnMapObservable = _updateRecTrackOnMapObservable;
@synthesize updateRouteTrackOnMapObservable = _updateRouteTrackOnMapObservable;
@synthesize trackStartStopRecObservable = _trackStartStopRecObservable;
@synthesize addonsSwitchObservable = _addonsSwitchObservable;
@synthesize availableAppModesChangedObservable = _availableAppModesChangedObservable;
@synthesize followTheRouteObservable = _followTheRouteObservable;
@synthesize osmEditsChangeObservable = _osmEditsChangeObservable;
@synthesize mapillaryImageChangedObservable = _mapillaryImageChangedObservable;
@synthesize simulateRoutingObservable = _simulateRoutingObservable;
@synthesize trackRecordingObservable = _trackRecordingObservable;
@synthesize isRepositoryUpdating = _isRepositoryUpdating;

@synthesize backgroundStateObservable = _backgroundStateObservable;

- (instancetype) init
{
    self = [super init];
    if (self)
    {
        _initializedCore = NO;
        _initialized = NO;
        _terminating = NO;
        _sharedRoutingConfigsLock = [[NSObject alloc] init];

        // Get default paths
        _dataPath = [NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES) firstObject];
        _dataDir = QDir(QString::fromNSString(_dataPath));
        _documentsPath = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
        _documentsDir = QDir(QString::fromNSString(_documentsPath));
        _gpxPath = [_documentsPath stringByAppendingPathComponent:GPX_DIR];
        _models3dPath = [_documentsPath stringByAppendingPathComponent:MODEL_3D_DIR];
        _inboxPath = [_documentsPath stringByAppendingPathComponent:@"Inbox"];
        _cachePath = [NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES) firstObject];
        _weatherForecastPath = [_cachePath stringByAppendingPathComponent:@"WeatherForecast"];
        _favoritesPath = [_documentsPath stringByAppendingPathComponent:FAVORITES_INDEX_DIR];
        _favoritesBackupPath = [_documentsPath stringByAppendingPathComponent:FAVORITES_BACKUP_DIR];
        _favoritesLegacyFilename = _documentsDir.filePath(QLatin1String("favourites.gpx")).toNSString();
        _travelGuidesPath = [_documentsPath stringByAppendingPathComponent:WIKIVOYAGE_INDEX_DIR];
        _gpxTravelPath = [_gpxPath stringByAppendingPathComponent:WIKIVOYAGE_INDEX_DIR];
        _hiddenMapsPath = [_dataPath stringByAppendingPathComponent:HIDDEN_DIR];
        _onlineTileSourcesPath = [_dataPath stringByAppendingPathComponent:@"OnlineTileSources"];
        _routingMapsCachePath = [_cachePath stringByAppendingPathComponent:@"ind_routing.cache"];
        _colorsPalettePath = [_documentsPath stringByAppendingPathComponent:COLOR_PALETTE_DIR];

        _favoritesFilePrefix = @"favorites";
        _favoritesGroupNameSeparator = @"-";
        _legacyFavoritesFilePrefix = @"favourites";
        
        [self buildFolders];

        [self initOpeningHoursParser];

        // First of all, initialize user defaults
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];

        _firstLaunch = [defaults integerForKey:kAppExecCounter] == 1;
        
        [OASharedUtil initSharedLib:_documentsPath gpxPath:_gpxPath];
        
        [defaults registerDefaults:[self inflateInitialUserDefaults]];
        NSDictionary *defHideAllGPX = [NSDictionary dictionaryWithObject:@(NO) forKey:@"hide_all_gpx"];
        [defaults registerDefaults:defHideAllGPX];
        NSDictionary *defResetSettings = [NSDictionary dictionaryWithObject:@(NO) forKey:@"reset_settings"];
        [defaults registerDefaults:defResetSettings];
        NSDictionary *defResetRouting = [NSDictionary dictionaryWithObject:@(NO) forKey:@"reset_routing"];
        [defaults registerDefaults:defResetRouting];

        _applicationModeChangedObservable = [[OAObservable alloc] init];
    }
    return self;
}

- (void) dealloc
{
    _resourcesManager->localResourcesChangeObservable.detach(reinterpret_cast<OsmAnd::IObservable::Tag>((__bridge const void*)self));
    _resourcesManager->repositoryUpdateObservable.detach(reinterpret_cast<OsmAnd::IObservable::Tag>((__bridge const void*)self));
}

- (void)buildFolders
{
    [self createFolderIfNeeded:_gpxPath];
    [self createFolderIfNeeded:_favoritesPath];
    [self createFolderIfNeeded:_weatherForecastPath];
    [self createFolderIfNeeded:_hiddenMapsPath];
    [self createFolderIfNeeded:_onlineTileSourcesPath];
    [self restoreOnlineTileSourcesToCache];
    [self backupAllOnlineTileSources];
}

// The resources manager only ever looks for online tile source definitions (".metainfo" files,
// written by "Add online source") under Library/Caches, which iOS is free to purge whenever the
// app isn't running and which no device backup ever contains. That copy is therefore treated as
// disposable, and onlineTileSourcesPath holds the definitions that actually define the user's
// sources; a purge then costs only the re-download of the cached tile images. This puts the
// definitions back where the resources manager expects them, and must run before it is
// constructed, since it scans Library/Caches exactly once, at startup.
- (void)restoreOnlineTileSourcesToCache
{
    NSFileManager *fileManager = NSFileManager.defaultManager;
    for (NSString *name in [fileManager contentsOfDirectoryAtPath:_onlineTileSourcesPath error:nil])
    {
        NSString *backupMetainfoPath = [self metainfoPathIn:_onlineTileSourcesPath forSource:name];
        if (![fileManager fileExistsAtPath:backupMetainfoPath])
            continue;

        NSString *cacheMetainfoPath = [self metainfoPathIn:_cachePath forSource:name];
        if ([fileManager fileExistsAtPath:cacheMetainfoPath])
            continue;

        [self copyMetainfoFrom:backupMetainfoPath to:cacheMetainfoPath forSource:name];
    }
}

// Takes over the definitions that only Library/Caches still holds — sources added by a build that
// predates onlineTileSourcesPath, or installed straight into the cache by the core. Purely
// additive: a definition leaves onlineTileSourcesPath only through
// -removeOnlineTileSourceBackup:, so a failure here can never drop the last copy of one.
- (void)backupAllOnlineTileSources
{
    NSFileManager *fileManager = NSFileManager.defaultManager;
    for (NSString *name in [fileManager contentsOfDirectoryAtPath:_cachePath error:nil])
    {
        if ([fileManager fileExistsAtPath:[self metainfoPathIn:_cachePath forSource:name]])
            [self backupOnlineTileSource:name];
    }
}

// Write-through: call right after a source's ".metainfo" has been written to Library/Caches, so
// that the definition is never one termination or crash away from being lost.
- (void)backupOnlineTileSource:(NSString *)name
{
    NSString *cacheMetainfoPath = [self metainfoPathIn:_cachePath forSource:name];
    NSString *backupMetainfoPath = [self metainfoPathIn:_onlineTileSourcesPath forSource:name];
    NSFileManager *fileManager = NSFileManager.defaultManager;
    if (![fileManager fileExistsAtPath:cacheMetainfoPath])
        return;

    if ([fileManager contentsEqualAtPath:cacheMetainfoPath andPath:backupMetainfoPath])
        return;

    [fileManager removeItemAtPath:backupMetainfoPath error:nil];
    [self copyMetainfoFrom:cacheMetainfoPath to:backupMetainfoPath forSource:name];
}

// Write-through counterpart: call wherever a source's ".metainfo" is removed from Library/Caches,
// so that deleting a source deletes it for good instead of having it reappear on the next launch.
- (void)removeOnlineTileSourceBackup:(NSString *)name
{
    NSError *error = nil;
    NSString *backupEntryPath = [_onlineTileSourcesPath stringByAppendingPathComponent:name];
    if ([NSFileManager.defaultManager fileExistsAtPath:backupEntryPath]
        && ![NSFileManager.defaultManager removeItemAtPath:backupEntryPath error:&error])
    {
        OALog(@"Failed to remove online tile source \"%@\" from %@: %@", name, _onlineTileSourcesPath, error.localizedDescription);
    }
}

- (NSString *)metainfoPathIn:(NSString *)directory forSource:(NSString *)name
{
    return [[directory stringByAppendingPathComponent:name] stringByAppendingPathComponent:@".metainfo"];
}

- (void)copyMetainfoFrom:(NSString *)sourcePath to:(NSString *)destinationPath forSource:(NSString *)name
{
    NSError *error = nil;
    NSFileManager *fileManager = NSFileManager.defaultManager;
    if (![fileManager createDirectoryAtPath:destinationPath.stringByDeletingLastPathComponent
                withIntermediateDirectories:YES
                                 attributes:nil
                                      error:&error]
        || ![fileManager copyItemAtPath:sourcePath toPath:destinationPath error:&error])
    {
        OALog(@"Failed to copy online tile source \"%@\" to %@: %@", name, destinationPath, error.localizedDescription);
    }
}

- (void)createFolderIfNeeded:(NSString *)path
{
    NSError *error;
    NSFileManager *fileManager = NSFileManager.defaultManager;
    if (![fileManager fileExistsAtPath:path])
    {
        if (![fileManager createDirectoryAtPath:path withIntermediateDirectories:NO attributes:nil error:&error])
            OALog(@"Error creating folder \"%@\": %@", path, error.localizedFailureReason);
    }
}

- (void) initOpeningHoursParser
{
    [OAExternalTimeFormatter setLocale:[NSLocale currentLocale].localeIdentifier];
    OpeningHoursParser::setExternalTimeFormatterCallback([OAExternalTimeFormatter getExternalTimeFormatterCallback]);
    OpeningHoursParser::setTwelveHourFormattingEnabled([OAExternalTimeFormatter isCurrentRegionWith12HourTimeFormat]);
    OpeningHoursParser::setAmpmOnLeft([OAExternalTimeFormatter isCurrentRegionWithAmpmOnLeft]);
    OpeningHoursParser::setLocalizedDaysOfWeek([OAExternalTimeFormatter getLocalizedWeekdays]);
    OpeningHoursParser::setLocalizedMonths([OAExternalTimeFormatter getLocalizedMonths]);
    
    OpeningHoursParser::setAdditionalString("off", [OALocalizedString(@"day_off_label") UTF8String]);
    OpeningHoursParser::setAdditionalString("public_holiday", [OALocalizedString(@"opening_hours_public_holiday") UTF8String]);
    OpeningHoursParser::setAdditionalString("school_holiday", [OALocalizedString(@"opening_hours_school_holiday") UTF8String]);
    OpeningHoursParser::setAdditionalString("easter", [OALocalizedString(@"opening_hours_easter") UTF8String]);
    OpeningHoursParser::setAdditionalString("is_open", [OALocalizedString(@"shared_string_open") UTF8String]);
    OpeningHoursParser::setAdditionalString("is_open_24_7", [OALocalizedString(@"shared_string_is_open_24_7") UTF8String]);
    OpeningHoursParser::setAdditionalString("will_open_at", [OALocalizedString(@"will_open_at") UTF8String]);
    OpeningHoursParser::setAdditionalString("will_open_at_short", [OALocalizedString(@"open_from_short") UTF8String]);
    OpeningHoursParser::setAdditionalString("open_from", [OALocalizedString(@"open_from") UTF8String]);
    OpeningHoursParser::setAdditionalString("open_from_short", [OALocalizedString(@"open_from_short") UTF8String]);
    OpeningHoursParser::setAdditionalString("will_close_at", [OALocalizedString(@"will_close_at") UTF8String]);
    OpeningHoursParser::setAdditionalString("will_close_at_short", [OALocalizedString(@"open_till_short") UTF8String]);
    OpeningHoursParser::setAdditionalString("open_till", [OALocalizedString(@"open_till") UTF8String]);
    OpeningHoursParser::setAdditionalString("open_till_short", [OALocalizedString(@"open_till_short") UTF8String]);
    OpeningHoursParser::setAdditionalString("will_open_tomorrow_at", [OALocalizedString(@"will_open_tomorrow_at") UTF8String]);
    OpeningHoursParser::setAdditionalString("will_open_tomorrow_at_short", [OALocalizedString(@"tomorrow") UTF8String]);
    OpeningHoursParser::setAdditionalString("will_open_on", [OALocalizedString(@"will_open_on") UTF8String]);
    OpeningHoursParser::setAdditionalString("will_open_on_short", [OALocalizedString(@"open_from_short") UTF8String]);

    // [self runOpeningHoursParserTests]; // Synced with Java and moved to OpeningHoursParserTest.swift
}

- (BOOL) initializeCore
{
    @synchronized (self)
    {
        if (_initializedCore)
        {
            NSLog(@"OsmAndApp Core already initialized. Finish.");
            return YES;
        }

        @try
        {
            // Initialize OsmAnd Core
            NSLog(@"OsmAndApp InitializeCore start");
            const std::shared_ptr<CoreResourcesFromBundleProvider> coreResourcesFromBundleProvider(new CoreResourcesFromBundleProvider());
            if (!OsmAnd::InitializeCore(coreResourcesFromBundleProvider))
                return NO;
            OASIOSSearchCollation.shared.provider = [[OASearchCollationProvider alloc] init];
            _initializedCore = YES;
            NSLog(@"OsmAndApp InitializeCore finish");
            return YES;
        }
        @catch (NSException *e)
        {
            NSLog(@"Failed to InitializeCore. Reason: %@", e.reason);
            return NO;
        }
    }
}

- (BOOL) initialize
{
    @synchronized (self)
    {
        @try
        {
            return [self initializeImpl];
        }
        @catch (NSException *e)
        {
            NSLog(@"Failed to initialize OsmAndApp. Reason: %@", e.reason);
            return NO;
        }
    }
}

- (BOOL) initializeImpl
{
    LogStartup(@"initialize start");
    NSLog(@"OsmAndApp initialize start (%@)", [NSThread isMainThread] ? @"Main thread" : @"Background thread");

    if (_initialized)
    {
        LogStartup(@"already initialized - finish");
        return YES;
    }

    NSError* versionError = nil;

    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    BOOL hideAllGPX = [defaults boolForKey:@"hide_all_gpx"];
    BOOL resetSettings = [defaults boolForKey:@"reset_settings"];
    BOOL resetRouting = [defaults boolForKey:@"reset_routing"];
    OAAppSettings *settings = [OAAppSettings sharedManager];

    self.performanceMetricsEnabled = settings.debugRenderingInfo.get;
    
    [settings setDisabledTypes:[settings.speedCamerasUninstalled get] ? [NSSet setWithObject:SPEED_CAMERA] : [NSSet set]];
    LogStartup(@"settings disabled types set");

    if (hideAllGPX)
    {
        [settings.mapSettingVisibleGpx set:@[]];
        [defaults setBool:NO forKey:@"hide_all_gpx"];
        [defaults synchronize];
        LogStartup(@"hideAllGPX applied");
    }
    if (resetRouting)
    {
        [settings clearImpassableRoads];
        [defaults setBool:NO forKey:@"reset_routing"];
        [defaults synchronize];
        LogStartup(@"resetRouting applied");
    }
    if (resetSettings)
    {
        LogStartup(@"resetSettings start");
        NSString *appDomain = [[NSBundle mainBundle] bundleIdentifier];
        [defaults removePersistentDomainForName:appDomain];
        [defaults synchronize];

        [defaults registerDefaults:[self inflateInitialUserDefaults]];
        NSDictionary *defHideAllGPX = [NSDictionary dictionaryWithObject:@(NO) forKey:@"hide_all_gpx"];
        [defaults registerDefaults:defHideAllGPX];
        NSDictionary *defResetSettings = [NSDictionary dictionaryWithObject:@(NO) forKey:@"reset_settings"];
        [defaults registerDefaults:defResetSettings];
        NSDictionary *defResetRouting = [NSDictionary dictionaryWithObject:@(NO) forKey:@"reset_routing"];
        [defaults registerDefaults:defResetRouting];

        _data = [OAAppData defaults];
        [defaults setObject:[NSKeyedArchiver archivedDataWithRootObject:_data]
                     forKey:kAppData];

        [defaults setBool:NO forKey:@"hide_all_gpx"];
        [defaults setBool:NO forKey:@"reset_settings"];
        [defaults setBool:NO forKey:@"reset_routing"];
        [defaults synchronize];
        LogStartup(@"resetSettings completed");
    }

    OALog(@"Data path: %@", _dataPath);
    OALog(@"Documents path: %@", _documentsPath);
    OALog(@"GPX path: %@", _gpxPath);
    OALog(@"Cache path: %@", _cachePath);
    OALog(@"Weather Forecast path: %@", _weatherForecastPath);
    LogStartup(@"paths logged");

    // Unpack app data
    _data = [NSKeyedUnarchiver unarchiveObjectWithData:[[NSUserDefaults standardUserDefaults] dataForKey:kAppData]];
    [_data postInit];
    LogStartup(@"app data unpacked and postInit done");

    settings.simulateNavigation = NO;
    settings.simulateNavigationMode = [OASimulationMode toKey:EOASimulationModePreview];
    settings.simulateNavigationSpeed = kSimMinSpeed;

    [_data setLastMapSourceVariant:settings.applicationMode.get.variantKey];
    LogStartup(@"simulation settings configured");

    // Get location of a shipped world mini-basemap and its version stamp
    _worldMiniBasemapFilename = [[NSBundle mainBundle] pathForResource:@"WorldMiniBasemap"
                                                                ofType:@"obf"
                                                           inDirectory:@"Shipped"];
    NSString* worldMiniBasemapStamp = [[NSBundle mainBundle] pathForResource:kWorldMiniBasemapKey
                                                                      ofType:@"stamp"
                                                                 inDirectory:@"Shipped"];
    NSString* worldMiniBasemapStampContents = [NSString stringWithContentsOfFile:worldMiniBasemapStamp
                                                                        encoding:NSASCIIStringEncoding
                                                                           error:&versionError];
    NSString* worldMiniBasemapVersion = [worldMiniBasemapStampContents stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    OALog(@"Located shipped world mini-basemap (version %@) at %@", worldMiniBasemapVersion, _worldMiniBasemapFilename);
    LogStartup(@"world mini-basemap located");

    _webClient = std::make_shared<OAWebClient>();
    LogStartup(@"web client created");

    _localResourcesChangedObservable = [[OAObservable alloc] init];
    _resourcesRepositoryUpdatedObservable = [[OAObservable alloc] init];
    _osmAndLiveUpdatedObservable = [[OAObservable alloc] init];
    LogStartup(@"observables initialized");

    BOOL isTestInit = NSClassFromString(@"SearchUICoreTest") != nil;
    _resourcesManager.reset(new OsmAnd::ResourcesManager(_documentsDir.absoluteFilePath(QString::fromNSString(RESOURCES_DIR)),
                                                         _documentsDir.absolutePath(),
                                                         QList<QString>() << QString::fromNSString([[NSBundle mainBundle] resourcePath]),
                                                         _worldMiniBasemapFilename != nil && !isTestInit ? QString::fromNSString(_worldMiniBasemapFilename) : QString(),
                                                         QString::fromNSString(NSTemporaryDirectory()),
                                                         QString::fromNSString(_hiddenMapsPath),
                                                         QString::fromNSString(_cachePath),
                                                         QString::fromNSString(OAAppVersion.getVersion),
                                                         QString::fromNSString(@"https://download.osmand.net"),
                                                         QString::fromNSString([self generateIndexesUrl]),
                                                         _webClient));
    LogStartup(@"resources manager created");

    // Attach observables handlers
    _resourcesManager->localResourcesChangeObservable.attach(reinterpret_cast<OsmAnd::IObservable::Tag>((__bridge const void*)self),
                                                             [self]
                                                             (const OsmAnd::ResourcesManager* const resourcesManager,
                                                              const QList< QString >& added,
                                                              const QList< QString >& removed,
                                                              const QList< QString >& updated)
                                                             {
                                                                 [_localResourcesChangedObservable notifyEventWithKey:self];
                                                                 [OAResourcesBaseViewController setDataInvalidated];
                                                                 dispatch_async(dispatch_get_main_queue(), ^{
                                                                     if (self.defaultRoutingConfig)
                                                                         [[OAAvoidSpecificRoads instance] initRouteObjects:YES];
                                                                 });
                                                             });
    LogStartup(@"localResourcesChangeObservable attached");

    _resourcesManager->repositoryUpdateObservable.attach(reinterpret_cast<OsmAnd::IObservable::Tag>((__bridge const void*)self),
                                                         [self]
                                                         (const OsmAnd::ResourcesManager* const resourcesManager)
                                                         {
                                                             [_resourcesRepositoryUpdatedObservable notifyEventWithKey:self];
        NSLog(@"repositoryUpdateObservable");
                                                         });
    LogStartup(@"repositoryUpdateObservable attached");

    if (_terminating)
    {
        LogStartup(@"terminating early");
        return NO;
    }

    [self instantiateWeatherResourcesManager];
    LogStartup(@"weather resources manager instantiated");

    // Check and apply excluded from backup attributes
    const auto& localResources = _resourcesManager->getLocalResources();
    for (const auto& resource : localResources)
    {
        if (resource->origin == OsmAnd::ResourcesManager::ResourceOrigin::Installed)
        {
            NSString *localPath = resource->localPath.toNSString();
            [localPath applyExcludedFromBackup];
        }
    }
    LogStartup(@"excludedFromBackup applied to local resources");

    for (NSString *filePath in [OAMapCreatorHelper sharedInstance].files.allValues)
    {
        [filePath applyExcludedFromBackup];
    }
    LogStartup(@"excludedFromBackup applied to map creator files");

    // Versioning logic
    float currentVersion = OAAppVersion.getVersionNumber;
    float prevVersion = [[NSUserDefaults standardUserDefaults] objectForKey:@"appVersion"] ? [[NSUserDefaults standardUserDefaults] floatForKey:@"appVersion"] : 0.;

    NSString *prevBuildVersion = [[NSUserDefaults standardUserDefaults] stringForKey:kBuildVersion];
    if (prevBuildVersion)
    {
        NSString *buildVersion = [OAAppVersion getBuildVersion];
        if (![prevBuildVersion isEqualToString:buildVersion])
        {
            [OAAppSettings sharedManager].shouldShowWhatsNewScreen = YES;
            [[NSUserDefaults standardUserDefaults] setObject:buildVersion forKey:kBuildVersion];
        }
    }
    else
    {
        [[NSUserDefaults standardUserDefaults] setObject:[OAAppVersion getBuildVersion] forKey:kBuildVersion];
    }
    LogStartup(@"version check done");

    if (_terminating)
    {
        LogStartup(@"terminating early after version check");
        return NO;
    }

    if (_firstLaunch)
    {
        [[NSUserDefaults standardUserDefaults] setFloat:currentVersion forKey:@"appVersion"];
        _resourcesManager->installBuiltInTileSources();
        [self backupAllOnlineTileSources];
        LogStartup(@"first launch - built-in tile sources installed");
        [OAAppSettings sharedManager].shouldShowWhatsNewScreen = YES;
    }
    else if (currentVersion != prevVersion)
    {
        LogStartup(@"app version changed - migrating settings");
        if (prevVersion < VERSION_3_10)
        {
            // Reset map sources
            _data.overlayMapSource = nil;
            _data.underlayMapSource = nil;
            _data.lastMapSource = [OAAppData defaultMapSource];
            _resourcesManager->installBuiltInTileSources();
            [self backupAllOnlineTileSources];

            [self clearUnsupportedTilesCache];
            LogStartup(@"version < 3.10 migration done");
        }
        if (prevVersion < VERSION_3_14)
        {
            [OAAppSettings.sharedManager.availableApplicationModes set:@"car,bicycle,pedestrian,public_transport,"];
            LogStartup(@"version < 3.14 migration done");
        }
        if (prevVersion < VERSION_4_2)
        {
            NSError *error;
            NSArray *inboxFiles = [NSFileManager.defaultManager contentsOfDirectoryAtPath:_inboxPath error:&error];
            if (!error)
            {
                for (NSString *inboxFile in inboxFiles)
                {
                    [NSFileManager.defaultManager removeItemAtPath:[_inboxPath stringByAppendingPathComponent:inboxFile] error:nil];
                }
            }
            LogStartup(@"version < 4.2 migration done");
        }
        if (prevVersion < VERSION_4_4_1)
        {
            OAAppSettings *settings = [OAAppSettings sharedManager];
            for (OAApplicationMode *appMode in OAApplicationMode.values)
            {
                NSInteger value = [settings.activeMarkers get:appMode];
                if (value == 0)
                    [settings.activeMarkers set:ONE_ACTIVE_MARKER mode:appMode];
                else if (value == 1)
                    [settings.activeMarkers set:TWO_ACTIVE_MARKERS mode:appMode];
            }
            LogStartup(@"version < 4.4.1 migration done");
        }
        if (prevVersion < VERSION_4_7_5)
        {
            [OAAppSettings sharedManager].requireUploadPurchases = YES;
            LogStartup(@"version < 4.7.5 migration done");
        }
        if (prevVersion < VERSION_5_5)
        {
            [OAAppSettings sharedManager].shouldShowOutdatedMapsWarning = YES;
            LogStartup(@"version < 5.5 migration done");
        }

        [[NSUserDefaults standardUserDefaults] setFloat:currentVersion forKey:@"appVersion"];
    }

    if (_terminating)
    {
        LogStartup(@"terminating early after migrations");
        return NO;
    }

    BOOL rescan = [BundledAssets.shared migrateResourcesToDocumentsIfNeededWithDataPath:_dataPath documentsPath:_documentsPath
                versionChanged: currentVersion != prevVersion || _firstLaunch];
    if (!_firstLaunch && [BundledAssets.shared migrateLegacyTilesIfNeededWithDocumentsPath:_documentsPath])
    {
        rescan = YES;
        [[OAMapCreatorHelper sharedInstance] fetchSQLiteDBFiles:YES];
    }

    if (rescan)
    {
        _resourcesManager->rescanUnmanagedStoragePaths(true);
        LogStartup(@"resources rescanned after migration");
    }

    // Copy regions.ocbf to Documents/Resources if needed
    NSString *ocbfPathBundle = [[NSBundle mainBundle] pathForResource:@"regions" ofType:@"ocbf"];
    NSString *ocbfPathLib = [NSHomeDirectory() stringByAppendingString:@"/Documents/Resources/regions.ocbf"];

    if ([OAOcbfHelper isBundledOcbfNewer])
    {
        [[NSFileManager defaultManager] removeItemAtPath:ocbfPathLib error:nil];
        LogStartup(@"old regions.ocbf removed");
    }

    if (![[NSFileManager defaultManager] fileExistsAtPath:ocbfPathLib])
    {
        NSError *error = nil;
        [[NSFileManager defaultManager] copyItemAtPath:ocbfPathBundle toPath:ocbfPathLib error:&error];
        if (error)
            NSLog(@"Error copying file: %@ to %@ - %@", ocbfPathBundle, ocbfPathLib, [error localizedDescription]);
        LogStartup(@"regions.ocbf copied");
    }
    [ocbfPathLib applyExcludedFromBackup];
    LogStartup(@"excludedFromBackup applied to regions.ocbf");

    // Copy proj.db to Library/Application Support/proj
    NSString *projDbPathBundle = [[NSBundle mainBundle] pathForResource:@"proj" ofType:@"db"];
    NSString *projDbPathLib = [NSHomeDirectory() stringByAppendingString:@"/Library/Application Support/proj/proj.db"];

    [[NSFileManager defaultManager] removeItemAtPath:projDbPathLib error:nil];
    LogStartup(@"old proj.db removed");

    if (![[NSFileManager defaultManager] fileExistsAtPath:projDbPathLib])
    {
        NSError *errorDir = nil;
        [[NSFileManager defaultManager] createDirectoryAtPath:[NSHomeDirectory() stringByAppendingString:@"/Library/Application Support/proj"]
                                  withIntermediateDirectories:YES attributes:nil error:&errorDir];
        if (errorDir)
            NSLog(@"Error creating dir for proj: %@", [errorDir localizedDescription]);

        NSError *error = nil;
        [[NSFileManager defaultManager] copyItemAtPath:projDbPathBundle toPath:projDbPathLib error:&error];
        if (error)
            NSLog(@"Error copying file: %@ to %@ - %@", projDbPathBundle, projDbPathLib, [error localizedDescription]);
        LogStartup(@"proj.db copied");
    }
    [projDbPathLib applyExcludedFromBackup];
    LogStartup(@"excludedFromBackup applied to proj.db");

    if (_terminating)
    {
        LogStartup(@"terminating early after file setup");
        return NO;
    }

    [OAFavoritesHelper initFavorites];
    LogStartup(@"favorites initialized");

    // Load resources list

    // If there's no repository available and there's internet connection, just update it
    if (!self.resourcesManager->isRepositoryAvailable() && AFNetworkReachabilityManager.sharedManager.isReachable)
    {
        [self startRepositoryUpdateAsync:YES];
        LogStartup(@"repository update started async");
    }

    if (_terminating)
    {
        LogStartup(@"terminating early after repository update");
        return NO;
    }

    // Load world regions
    [self loadWorldRegions];
    [self addRegionNamesToCommonWords];
    LogStartup(@"world regions loaded");

    [self loadSharedRegions];
    LogStartup(@"shared world regions loaded");

    [OAManageResourcesViewController prepareData];
    LogStartup(@"manage resources view controller data prepared");

    [_worldRegion buildResourceGroupItem];
    LogStartup(@"world region resource group built");

    if (_terminating)
    {
        LogStartup(@"terminating early after world region build");
        return NO;
    }

    [[OAWeatherHelper sharedInstance] clearOutdatedCache];
    LogStartup(@"weather cache cleared");

    if (_terminating)
    {
        LogStartup(@"terminating early after weather cache clear");
        return NO;
    }

    _defaultRoutingConfig = [self getDefaultRoutingConfig];
    [[OAAvoidSpecificRoads instance] initRouteObjects:NO];
    [self loadRoutingFiles];
    LogStartup(@"routing files loaded");

    if (_terminating)
    {
        LogStartup(@"terminating early after routing files load");
        return NO;
    }

    initMapFilesFromCache(_routingMapsCachePath.UTF8String);
    LogStartup(@"map files initialized from cache");

    // Init observables
    _dayNightModeObservable = [[OAObservable alloc] init];
    _carPlayDayNightModeObservable = [[OAObservable alloc] init];
    _mapSettingsChangeObservable = [[OAObservable alloc] init];
    _updateGpxTracksOnMapObservable = [[OAObservable alloc] init];
    _updateRecTrackOnMapObservable = [[OAObservable alloc] init];
    _updateRouteTrackOnMapObservable = [[OAObservable alloc] init];
    _addonsSwitchObservable = [[OAObservable alloc] init];
    _availableAppModesChangedObservable = [[OAObservable alloc] init];
    _followTheRouteObservable = [[OAObservable alloc] init];
    _osmEditsChangeObservable = [[OAObservable alloc] init];
    _mapillaryImageChangedObservable = [[OAObservable alloc] init];
    _simulateRoutingObservable = [[OAObservable alloc] init];
    _backgroundStateObservable = [[OAObservable alloc] init];
    _trackRecordingObservable = [[OAObservable alloc] init];
    _trackStartStopRecObservable = [[OAObservable alloc] init];
    _mapModeObservable = [[OAObservable alloc] init];
    LogStartup(@"observables initialized");

    _mapMode = OAMapModeFree;
    _prevMapMode = OAMapModeFree;

    _downloadsManager = [[OADownloadsManager alloc] init];
    LogStartup(@"downloads manager initialized");

    if (_terminating)
    {
        LogStartup(@"terminating early after downloads manager init");
        return NO;
    }

    _resourcesInstaller = [[OAResourcesInstaller alloc] init];
    LogStartup(@"resources installer initialized");

    _locationServices = [[OALocationServices alloc] initWith:self];
    if (_locationServices.available && _locationServices.allowed)
    {
        [_locationServices start];
        LogStartup(@"location services initialized and started");
    }

    _appearance = [[OADaytimeAppearance alloc] init];
    LogStartup(@"OADaytimeAppearance initialized");
    _appearanceChangeObservable = [[OAObservable alloc] init];
    LogStartup(@"_appearanceChangeObservable initialized");

    [OAMapStyleSettings sharedInstance];
    LogStartup(@"map style settings initialized");

    [[OATargetPointsHelper sharedInstance] removeAllWayPoints:NO clearBackup:NO];
    LogStartup(@"target points cleared");

    [[OASGpxDbHelper shared] loadItemsBlocking];
    LogStartup(@"GPX DB helper loaded items blocking");

    [OASavingTrackHelper sharedInstance];
    LogStartup(@"track recorder initialized");

    [OAMapCreatorHelper sharedInstance];
    LogStartup(@"map creator helper initialized");

    [OATerrainLayer sharedInstanceHillshade];
    LogStartup(@"terrain layer hillshade initialized");

    [OATerrainLayer sharedInstanceSlope];
    LogStartup(@"terrain layer slope initialized");

    if (_terminating)
    {
        LogStartup(@"terminating early after terrain layers");
        return NO;
    }

    OAIAPHelper *iapHelper = [OAIAPHelper sharedInstance];
    [iapHelper resetTestPurchases];
    [iapHelper requestProductsWithCompletionHandler:nil];
    LogStartup(@"IAP helper reset and requested products");

    [OAApplicationMode onApplicationStart];
    OAApplicationMode *initialAppMode = [settings.useLastApplicationModeByDefault get] ?
        [OAApplicationMode valueOfStringKey:[settings.lastUsedApplicationMode get] def:OAApplicationMode.DEFAULT] :
                                                                                    settings.defaultApplicationMode.get;
    [settings setApplicationModePref:initialAppMode];
    LogStartup(@"application mode set");

    if (_terminating)
    {
        LogStartup(@"terminating early after app mode set");
        return NO;
    }

    [OAPluginsHelper initPlugins];
    LogStartup(@"plugins initialized");
    
    VehicleMetricsPlugin *plugin = (VehicleMetricsPlugin *)[OAPluginsHelper getEnabledPlugin:[VehicleMetricsPlugin class]];
    if (plugin)
    {
        [plugin reconnectOBDIfNeeded];
        LogStartup(@"reconnectOBDIfNeeded");
    }
    
    [URLSessionManager cleanupExpiredResponsesWithSessionKey:[URLSessionConfigProvider onlineAndMapillaryPhotosAPIKey]];
    LogStartup(@"cleanupExpiredResponses");

    [OAMigrationManager.shared migrateIfNeeded:_firstLaunch];
    LogStartup(@"migration manager migration checked/done");

    [[ScreenAwakeService shared] start];

    [OAPOIHelper sharedInstance];
    LogStartup(@"POI helper initialized");

    if (_terminating)
    {
        LogStartup(@"terminating early after POI helper init");
        return NO;
    }

    [OAQuickSearchHelper instance];
    LogStartup(@"quick search helper initialized");

    OAPOIFiltersHelper *helper = [OAPOIFiltersHelper sharedInstance];
    [helper reloadAllPoiFilters];
    [helper loadSelectedPoiFilters];
    LogStartup(@"POI filters loaded");
    
    [[MenuHelpDataService shared] fetchDataWithCompletion:nil];
    LogStartup(@"MenuHelpDataService fetchData");

    if (_terminating)
    {
        LogStartup(@"terminating early before finalizing init");
        return NO;
    }

    _initialized = YES;
    LogStartup(@"initialize finish");
    NSLog(@"OsmAndApp initialize finish");
    return YES;
}

- (NSString *) generateIndexesUrl
{
    NSMutableString *res = [NSMutableString stringWithFormat:@"https://download.osmand.net/get_indexes?gzip&osmandver=%@", OAAppVersion.getVersionForUrl];
    [res appendFormat:@"&nd=%d&ns=%d", self.getAppInstalledDays, self.getAppExecCount];
    if (self.getUserIosId.length > 0)
        [res appendFormat:@"&aid=%@", self.getUserIosId];
    return res;
}

- (void) instantiateWeatherResourcesManager
{
    QHash<OsmAnd::BandIndex, std::shared_ptr<const OsmAnd::GeoBandSettings>> bandSettings;
    _resourcesManager->instantiateWeatherResourcesManager(
        bandSettings,
        QString::fromNSString(_weatherForecastPath),
        QString::fromNSString([NSHomeDirectory() stringByAppendingString:@"/Library/Application Support/proj"]),
        256,
        [UIScreen mainScreen].scale,
        std::make_shared<OAWeatherWebClient>()
    );
    // tile tasks may start before the first map source update
    _resourcesManager->getWeatherResourcesManager()->setBandSettings(OAWeatherHelper.sharedInstance.getBandSettings);
}

- (std::shared_ptr<OsmAnd::MapPresentationEnvironment>)defaultRenderer
{
    if (!_defaultRenderer)
    {
        if (!_resourcesManager)
            return nullptr;

        OAMapSource *defaultSource = [OAAppData defaultMapSource];
        auto defSourceResource = _resourcesManager->getResource(QString::fromNSString(defaultSource.resourceId));
        const auto mapStyleMetadata = (defSourceResource && defSourceResource->type == OsmAnd::ResourcesManager::ResourceType::MapStyle)
            ? std::static_pointer_cast<const OsmAnd::ResourcesManager::MapStyleMetadata>(defSourceResource->metadata)
            : nullptr;
        const auto unresolvedMapStyle = mapStyleMetadata ? mapStyleMetadata->mapStyle : nullptr;
        const auto resolvedMapStyle = unresolvedMapStyle
            ? _resourcesManager->mapStylesCollection->getResolvedStyleByName(unresolvedMapStyle->name)
            : nullptr;
        if (!resolvedMapStyle)
        {
            OALog(@"Failed to resolve default renderer style from '%@' resource", defaultSource.resourceId);
            return nullptr;
        }
        _defaultRenderer = std::make_shared<OsmAnd::MapPresentationEnvironment>(resolvedMapStyle);
    }
    return _defaultRenderer;
}

- (void) clearUnsupportedTilesCache
{
    // Clear old cache
    NSArray<NSString *> *folders = @[@"osmand_hd", @"bing_earth", @"bing_maps", @"bing_hybrid", @"hike_bike", @"hike_hillshade"];
    NSFileManager *manager = [NSFileManager defaultManager];
    for (NSString *folderName in folders)
    {
        NSString *pathToCache = [self.cachePath stringByAppendingPathComponent:folderName];
        BOOL success = [manager removeItemAtPath:pathToCache error:nil];
        NSLog(@"Removing tiles at path: %@ %@", pathToCache, success ? @"successful" : @"failed - No such directory");
    }
}

- (std::vector<std::shared_ptr<RoutingConfigurationBuilder>>) getAllRoutingConfigs
{
    std::vector<std::shared_ptr<RoutingConfigurationBuilder>> values;
    for (auto it = _customRoutingConfigs.begin(); it != _customRoutingConfigs.end(); ++it)
        if (it->second)
            values.push_back(it->second);
    auto defaultRoutingConfig = self.defaultRoutingConfig;
    if (defaultRoutingConfig)
        values.push_back(defaultRoutingConfig);
    return values;
}

- (std::shared_ptr<RoutingConfigurationBuilder>) getDefaultRoutingConfig
{
    float tm = [[NSDate date] timeIntervalSince1970];
    @try
    {
        return parseRoutingConfigurationFromXml([[[NSBundle mainBundle] pathForResource:@"routing" ofType:@"xml"] UTF8String], "");
    }
    @finally
    {
        float te = [[NSDate date] timeIntervalSince1970];
        if (te - tm > 30)
            NSLog(@"Defalt routing config init took %f ms", (te - tm));
    }
}

- (UNORDERED_map<std::string, std::shared_ptr<RoutingConfigurationBuilder>>) getCustomRoutingConfigs
{
    return _customRoutingConfigs;
}

- (std::shared_ptr<RoutingConfigurationBuilder>) getCustomRoutingConfig:(std::string &)key
{
    return _customRoutingConfigs[key];
}

- (void)setPerformanceMetricsEnabled:(bool)performanceMetricsEnabled
{
    _performanceMetricsEnabled = performanceMetricsEnabled;
    OsmAnd::enablePerformanceMetrics(performanceMetricsEnabled);
}

- (std::shared_ptr<RoutingConfigurationBuilder>) getRoutingConfigForMode:(OAApplicationMode *)mode
{
    std::shared_ptr<RoutingConfigurationBuilder> builder = self.defaultRoutingConfig;
    NSString *routingProfileKey = [mode getRoutingProfile];
    if (routingProfileKey.length > 0)
    {
        int index = [routingProfileKey indexOf:@".xml"];
        if (index != -1)
        {
            NSString *configKey = [routingProfileKey substringToIndex:index + @".xml".length];
            if (_customRoutingConfigs.find(configKey.UTF8String) != _customRoutingConfigs.end())
                builder = _customRoutingConfigs[configKey.UTF8String];
        }
    }
    return builder;
}

// The OsmAndShared twin of getRoutingConfigForMode:, choosing the same file: a custom one only once the
// C++ loader has accepted it, as the OsmAndShared parser throws on a file it cannot read. A file is
// parsed when it is first needed rather than at startup.
- (OASRoutingConfigurationBuilder *) getSharedRoutingConfigForMode:(OAApplicationMode *)mode
{
    NSString *fileName = nil;
    NSString *routingProfileKey = [mode getRoutingProfile];
    if (routingProfileKey.length > 0)
    {
        int index = [routingProfileKey indexOf:ROUTING_FILE_EXT];
        if (index != -1)
        {
            NSString *key = [routingProfileKey substringToIndex:index + ROUTING_FILE_EXT.length];
            if (_customRoutingConfigs.find(key.UTF8String) != _customRoutingConfigs.end()
                && [NSFileManager.defaultManager fileExistsAtPath:[self sharedRoutingFilePath:key]])
                fileName = key;
        }
    }
    @synchronized (_sharedRoutingConfigsLock)
    {
        if (!_sharedRoutingConfigs)
            _sharedRoutingConfigs = [NSMutableDictionary dictionary];

        if (!fileName)
            return [self sharedDefaultRoutingConfig];

        OASRoutingConfigurationBuilder *builder = _sharedRoutingConfigs[fileName];
        if (!builder)
        {
            OASRoutingConfigurationBuilder *config =
                [[OASRoutingConfigurationBuilder alloc] initWithDefaultAttributes:[self getSharedDefaultAttributes]];
            builder = [OASRoutingConfiguration.companion parseFromFileFilePath:[self sharedRoutingFilePath:fileName]
                                                                     filename:fileName
                                                                       config:config];
            _sharedRoutingConfigs[fileName] = builder;
        }
        return builder;
    }
}

- (OASRoutingConfigurationBuilder *) sharedDefaultRoutingConfig
{
    @synchronized (_sharedRoutingConfigsLock)
    {
        if (!_sharedRoutingConfigs)
            _sharedRoutingConfigs = [NSMutableDictionary dictionary];

        OASRoutingConfigurationBuilder *builder = _sharedRoutingConfigs[@""];
        if (!builder)
        {
            builder = [OASRoutingConfiguration.companion parseFromFileFilePath:[NSBundle.mainBundle pathForResource:@"routing" ofType:@"xml"]
                                                                     filename:nil
                                                                       config:[[OASRoutingConfigurationBuilder alloc] init]];
            _sharedRoutingConfigs[@""] = builder;
        }
        return builder;
    }
}

- (OASGeneralRouter *) getSharedRouter:(OASRoutingConfigurationBuilder *)builder mode:(OAApplicationMode *)mode
{
    if (!builder)
        return nil;

    OASGeneralRouter *router = [builder getRouterRoutingProfileName:[mode getRoutingProfile]];
    if (!router && mode.parent)
        router = [builder getRouterRoutingProfileName:mode.parent.stringKey];
    return router;
}

- (NSString *) sharedRoutingFilePath:(NSString *)fileName
{
    return [[self.documentsPath stringByAppendingPathComponent:ROUTING_PROFILES_DIR] stringByAppendingPathComponent:fileName];
}

- (NSDictionary<NSString *, NSString *> *) getSharedDefaultAttributes
{
    NSMutableDictionary<NSString *, NSString *> *defaultAttributes = [NSMutableDictionary dictionary];
    NSDictionary<NSString *, NSString *> *attributes = [[self sharedDefaultRoutingConfig] getAttributes];
    for (NSString *key in attributes)
    {
        if (![key isEqualToString:@"routerName"])
            defaultAttributes[key] = attributes[key];
    }
    return defaultAttributes;
}

- (void) loadRoutingFiles
{
    @synchronized (_sharedRoutingConfigsLock)
    {
        // the custom files are read again below; their OsmAndShared twins when they are next asked for
        OASRoutingConfigurationBuilder *builtIn = _sharedRoutingConfigs[@""];
        [_sharedRoutingConfigs removeAllObjects];
        if (builtIn)
            _sharedRoutingConfigs[@""] = builtIn;
    }
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        const auto defaultAttributes = [self getDefaultAttributes];
        UNORDERED_map<std::string, std::shared_ptr<RoutingConfigurationBuilder>> customConfigs;
        
        NSFileManager *fileManager = NSFileManager.defaultManager;
        BOOL isDir = NO;
        NSString *routingPath = [self.documentsPath stringByAppendingPathComponent:ROUTING_PROFILES_DIR];
        BOOL exists = [fileManager fileExistsAtPath:routingPath isDirectory:&isDir];
        if (exists && isDir)
        {
            NSArray<NSString *> *files = [fileManager contentsOfDirectoryAtPath:routingPath error:nil];
            if (files != nil && files.count > 0)
            {
                for (NSString *f : files)
                {
                    NSString *fullPath = [routingPath stringByAppendingPathComponent:f];
                    [fileManager fileExistsAtPath:fullPath isDirectory:&isDir];
                    if (!isDir && [f.lastPathComponent hasSuffix:ROUTING_FILE_EXT])
                    {
                        NSString *fileName = fullPath.lastPathComponent;
                        auto builder = parseRoutingConfigurationFromXml(fullPath.UTF8String, fullPath.lastPathComponent.UTF8String);
                        if (builder)
                        {
                            for (auto it = defaultAttributes.begin(); it != defaultAttributes.end(); ++it)
                                builder->addAttribute(it->first, it->second);
                            
                            customConfigs[fileName.UTF8String] = builder;
                        }
                    }
                }
            }
        }
        _customRoutingConfigs = customConfigs;
    });
}

- (void)rescanUnmanagedStoragePaths
{
    _resourcesManager->rescanUnmanagedStoragePaths();
}

- (OASPaletteRepository *)paletteRepository
{
    @synchronized (self)
    {
        if (!_paletteRepository)
            _paletteRepository = [[OASPaletteRepository alloc] init];
    }
    
    return _paletteRepository;
}

- (MAP_STR_STR) getDefaultAttributes
{
    MAP_STR_STR defaultAttributes;
    for (auto it = self.defaultRoutingConfig->attributes.begin(); it != self.defaultRoutingConfig->attributes.end(); ++it)
    {
        if ("routerName" != it->first)
            defaultAttributes[it->first] = it->second;
    }
    return defaultAttributes;
}

- (std::shared_ptr<GeneralRouter>) getRouter:(OAApplicationMode *)am
{
    auto builder = [OsmAndApp.instance getRoutingConfigForMode:am];
    return [self getRouter:builder mode:am];
}

- (std::shared_ptr<GeneralRouter>) getRouter:(std::shared_ptr<RoutingConfigurationBuilder> &)builder mode:(OAApplicationMode *)am
{
    if (!builder)
        return nullptr;

    auto router = builder->getRouter([am.getRoutingProfile UTF8String]);
    if (!router && am.parent)
        router = builder->getRouter([am.parent.stringKey UTF8String]);
    return router;
}

- (void) initVoiceCommandPlayer:(OAApplicationMode *)applicationMode warningNoneProvider:(BOOL)warningNoneProvider showDialog:(BOOL)showDialog force:(BOOL)force
{
    NSString *voiceProvider = [[OAAppSettings sharedManager].voiceProvider get:applicationMode];
    OAVoiceRouter *vrt = [OARoutingHelper sharedInstance].getVoiceRouter;
    [[vrt getPlayer] clear];
    [vrt setPlayer:[[OATTSCommandPlayerImpl alloc] initWithVoiceRouter:vrt voiceProvider:voiceProvider]];
}

- (void) showToastMessage:(NSString *)message
{
    // TODO toast
}

- (void) showShortToastMessage:(NSString *)message
{
    // TODO toast
}

- (void)setCarPlayActive:(BOOL)carPlayActive
{
    BOOL prevIsInBackground = self.isInBackground;

    BOOL isInBackground = self.isInBackground;
    if (prevIsInBackground != isInBackground)
        [self.backgroundStateObservable notifyEvent];
}

- (BOOL) isInBackground
{
    return _isInBackground && !UIApplication.sharedApplication.isCarPlayConnected;
}

- (BOOL) isInBackgroundOnDevice
{
    return _isInBackground;
}

- (void)startRepositoryUpdateAsync:(BOOL)async
{
    _isRepositoryUpdating = YES;
    NSLog(@"_isRepositoryUpdating = YES");
    
    if (async)
    {
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            
            self.resourcesManager->updateRepository();
            
            dispatch_async(dispatch_get_main_queue(), ^{
                _isRepositoryUpdating = NO;
                NSLog(@"_isRepositoryUpdating = NO");
                [[NSNotificationCenter defaultCenter] postNotificationName:OARepositoryUpdateFinishedNotification object:nil];
            });
        });
    }
    else
    {
        self.resourcesManager->updateRepository();
        _isRepositoryUpdating = NO;
        NSLog(@"_isRepositoryUpdating = NO");
        dispatch_async(dispatch_get_main_queue(), ^{
            [[NSNotificationCenter defaultCenter] postNotificationName:OARepositoryUpdateFinishedNotification object:nil];
        });
    }
}


- (void) checkAndDownloadOsmAndLiveUpdates:(BOOL)checkUpdatesAsync
{
    if (!AFNetworkReachabilityManager.sharedManager.isReachable)
        return;

    @synchronized (self)
    {
        NSLog(@"Prepare checkAndDownloadOsmAndLiveUpdates start");
        QList<std::shared_ptr<const OsmAnd::IncrementalChangesManager::IncrementalUpdate> > updates;
        for (const auto& localResource : _resourcesManager->getLocalResources())
            [OAOsmAndLiveHelper downloadUpdatesForRegion:QString(localResource->id).remove(QStringLiteral(".obf")) resourcesManager:_resourcesManager checkUpdatesAsync:checkUpdatesAsync forceUpdate:NO];

        NSLog(@"Prepare checkAndDownloadOsmAndLiveUpdates finish");
    }
}

- (void) checkAndDownloadWeatherForecastsUpdates
{
    if (!AFNetworkReachabilityManager.sharedManager.isReachable)
        return;

    @synchronized (self)
    {
        NSLog(@"Prepare checkAndDownloadWeatherForecastsUpdates start");
        OAWeatherHelper *weatherHelper = [OAWeatherHelper sharedInstance];
        NSArray<NSString *> *regionIds = [weatherHelper getRegionIdsForDownloadedWeatherForecast];
        [weatherHelper checkAndDownloadForecastsByRegionIds:regionIds];
        NSLog(@"Prepare checkAndDownloadWeatherForecastsUpdates finish");
    }
}

- (BOOL) installTestResource:(NSString *)filePath
{
    if(_resourcesManager == nullptr)
    {
        _resourcesManager.reset(new OsmAnd::ResourcesManager(_documentsDir.absoluteFilePath(QString::fromNSString(RESOURCES_DIR)),
                                                             _documentsDir.absolutePath(),
                                                             QList<QString>() << QString::fromNSString([[NSBundle mainBundle] resourcePath]),
                                                             QString(),
                                                             QString::fromNSString(NSTemporaryDirectory()),
                                                             QString::fromNSString(_hiddenMapsPath),
                                                             QString::fromNSString(_cachePath),
                                                             QString::fromNSString(OAAppVersion.getVersion),
                                                             QString::fromNSString(@"https://download.osmand.net"),
                                                             QString::fromNSString([self generateIndexesUrl]),
                                                             _webClient));
    }
    
    const auto filePathQ = QString::fromNSString(filePath);
    return _resourcesManager->addLocalResource(filePathQ);
}

- (BOOL) removeTestResource:(NSString *)filePath
{
    NSString *fileId = filePath.lastPathComponent.lowerCase;
    return _resourcesManager->uninstallResource(QString::fromNSString(fileId));
}

- (OAWorldRegion *) readWorldRegions
{
    NSString *ocbfPathLib = [NSHomeDirectory() stringByAppendingString:@"/Documents/Resources/regions.ocbf"];
    return [OAWorldRegion loadFrom:ocbfPathLib];
}

- (void) applyWorldRegions:(OAWorldRegion *)worldRegion
{
    if (worldRegion)
        _worldRegion = worldRegion;
}

- (void) loadWorldRegions
{
    [self applyWorldRegions:[self readWorldRegions]];
}

// The regions of the shared search, and the names its common words take from them, so they are
// read before any search. A file that cannot be read leaves them out; the C++ search has its own.
- (void) loadSharedRegions
{
    NSString *ocbfPathLib = [NSHomeDirectory() stringByAppendingString:@"/Documents/Resources/regions.ocbf"];
    OASOsmandRegions *regions = [[OASOsmandRegions alloc] initWithIsInitialized:NO];
    [regions setLocaleLocale:[OAUtilities currentLang] ?: @"en" country:[NSLocale.currentLocale objectForKey:NSLocaleCountryCode]];
    NSError *error = nil;
    if (![regions prepareFileFileName:ocbfPathLib error:&error])
    {
        NSLog(@"Shared regions not read from %@: %@", ocbfPathLib, error);
        [regions close];
        return;
    }
    [OASOsmandRegions.companion setDefaultRegions:regions];
}

- (void) addRegionNamesToCommonWords
{
    NSMutableArray<NSString *> *regionNames = [NSMutableArray array];
    [self parseRegionNames:_worldRegion result:regionNames];
    QStringList qRegionNames;
    for (NSString * region in regionNames)
    {
        qRegionNames.append(QString::fromNSString(region));
    }
    OsmAnd::CommonWords::getInstance(qRegionNames);
}

- (void)parseRegionNames:(OAWorldRegion *)region result:(NSMutableArray<NSString *> *)result
{
    for (OAWorldRegion *s in region.subregions)
    {
        NSString *t = s.regionSearchText;
        if (t != nil && t.length > 0)
        {
            NSArray *ns = [t componentsSeparatedByString:@" "];
            for (NSString *n in ns)
            {
                if ([n containsString:@";"])
                {
                    NSArray *ot = [n componentsSeparatedByString:@";"];
                    for (NSString *o in ot)
                    {
                        if ([o length] > 1)
                        {
                            [result addObject:[o lowercaseString]];
                        }
                    }
                }
                else
                {
                    if ([n length] > 1)
                    {
                        [result addObject:[n lowercaseString]];
                    }
                }
            }
        }
        [self parseRegionNames:s result:result];
    }
}

- (void) shutdown
{
    [[OAReverseGeocoder instance] stop];

    if (_initialized)
    {
        [OAQuickSearchHelper.instance cancelSearch:YES];

        [_locationServices stop];
        _locationServices = nil;

        [_downloadsManager cancelDownloadTasks];
        _downloadsManager = nil;
    }
    else
    {
        _terminating = YES;
    }
}

- (NSDictionary*)inflateInitialUserDefaults
{
    NSMutableDictionary* initialUserDefaults = [[NSMutableDictionary alloc] init];

    [initialUserDefaults setValue:[NSKeyedArchiver archivedDataWithRootObject:[OAAppData defaults]]
                           forKey:kAppData];

    return initialUserDefaults;
}

@synthesize data = _data;
@synthesize worldRegion = _worldRegion;

@synthesize locationServices = _locationServices;
@synthesize downloadsManager = _downloadsManager;

- (OAMapMode) mapMode
{
    return _mapMode;
}

- (void) setMapMode:(OAMapMode)mapMode
{
    if (_mapMode == mapMode)
        return;
    _prevMapMode = _mapMode;
    _mapMode = mapMode;
    [[NSUserDefaults standardUserDefaults] setInteger:_mapMode forKey:kUDLastMapModePositionTrack];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [_mapModeObservable notifyEvent];
}

@synthesize mapModeObservable = _mapModeObservable;
@synthesize applicationModeChangedObservable = _applicationModeChangedObservable;

@synthesize gpxCollectionChangedObservable = _gpxCollectionChangedObservable;
@synthesize gpxChangedObservable = _gpxChangedObservable;

@synthesize favoritesFilePrefix = _favoritesFilePrefix;
@synthesize favoritesGroupNameSeparator = _favoritesGroupNameSeparator;
@synthesize legacyFavoritesFilePrefix = _legacyFavoritesFilePrefix;
@synthesize favoritesLegacyStorageFilename = _favoritesLegacyFilename;
@synthesize favoritesBackupPath = _favoritesBackupPath;

- (void) saveDataToPermamentStorage
{
    NSUserDefaults* userDefaults = [NSUserDefaults standardUserDefaults];

    // App data
    [userDefaults setObject:[NSKeyedArchiver archivedDataWithRootObject:_data]
                                              forKey:kAppData];
    [userDefaults synchronize];
}

- (NSString *) favoritesBackupPath
{
    NSFileManager *manager = [NSFileManager defaultManager];
    if (![manager fileExistsAtPath:_favoritesBackupPath])
        [manager createDirectoryAtPath:_favoritesBackupPath withIntermediateDirectories:NO attributes:nil error:nil];

    return _favoritesBackupPath;
}

- (NSString *) favoritesStorageFilename:(NSString *)groupName
{
    NSString *fileName = [groupName.length == 0
                          ? _favoritesFilePrefix
                          : [NSString stringWithFormat:@"%@%@%@", _favoritesFilePrefix, _favoritesGroupNameSeparator, [self getGroupFileName:groupName]] stringByAppendingString:GPX_FILE_EXT];
    return [_favoritesPath stringByAppendingPathComponent:fileName];
}

- (NSString *)getGroupFileName:(NSString *)groupName
{
    NSString *result = [groupName stringByReplacingOccurrencesOfString:@"/" withString:SUBFOLDER_PLACEHOLDER];
    result = [result stringByReplacingOccurrencesOfString:@":" withString:XML_COLON];
    return result;
}

- (NSString *)getGroupName:(NSString *)fileName {
    NSString *result = [fileName stringByReplacingOccurrencesOfString:SUBFOLDER_PLACEHOLDER withString:@"/"];
    result = [result stringByReplacingOccurrencesOfString:XML_COLON withString:@":"];
    return result;
}

- (unsigned long long) freeSpaceAvailableOnDevice
{
    NSError* error = nil;
    unsigned long long deviceMemoryAvailable = 0;
    
    NSURL *home = [NSURL fileURLWithPath:NSHomeDirectory()];
    NSDictionary *results = [home resourceValuesForKeys:@[NSURLVolumeAvailableCapacityForImportantUsageKey] error:&error];
    if (results)
        deviceMemoryAvailable = [results[NSURLVolumeAvailableCapacityForImportantUsageKey] unsignedLongLongValue];
    
    if (deviceMemoryAvailable == 0)
    {
        NSDictionary* dictionary = [[NSFileManager defaultManager] attributesOfFileSystemForPath:_documentsPath error:&error];
        if (dictionary)
        {
            NSNumber *fileSystemFreeSizeInBytes = [dictionary objectForKey: NSFileSystemFreeSize];
            deviceMemoryAvailable = [fileSystemFreeSizeInBytes unsignedLongLongValue];
        }
    }
    return deviceMemoryAvailable;
}

@synthesize appearance = _appearance;
@synthesize appearanceChangeObservable = _appearanceChangeObservable;

- (void) onApplicationWillResignActive
{
}

- (void) onApplicationDidEnterBackground
{
    _isInBackground = YES;
    [self.backgroundStateObservable notifyEvent];

    [self saveDataToPermamentStorage];

    NSTimeInterval backgroundTimeRemaining = [UIApplication sharedApplication].backgroundTimeRemaining;
    if (backgroundTimeRemaining == DBL_MAX) {
        OALog(@"Background time remaining: unlimited");
    } else {
        OALog(@"Background time remaining: %f seconds", backgroundTimeRemaining);
    }
}

- (void) onApplicationWillEnterForeground
{
    [InstallAttribution checkAndReport];
    [[OADiscountHelper instance] checkAndDisplay];
}

- (void) onApplicationDidBecomeActive
{
    _isInBackground = NO;

    [[OASavingTrackHelper sharedInstance] saveIfNeeded];

    [self.backgroundStateObservable notifyEvent];
}

- (void) stopNavigation
{
    /* TODO
    if (locationProvider.getLocationSimulation().isRouteAnimating()) {
        locationProvider.getLocationSimulation().stop();
    }
     */
    
    OARoutingHelper *routingHelper = [OARoutingHelper sharedInstance];
    OATargetPointsHelper *targetPointsHelper = [OATargetPointsHelper sharedInstance];
    
    [[routingHelper getVoiceRouter] interruptRouteCommands];
    [routingHelper clearCurrentRoute:nil newIntermediatePoints:@[]];
    [routingHelper setRoutePlanningMode:false];
    OAAppSettings* settings = [OAAppSettings sharedManager];
    settings.lastRoutingApplicationMode = settings.applicationMode.get;
    
    [targetPointsHelper removeAllWayPoints:NO clearBackup:NO];
    
    OAApplicationMode *carPlayMode = [settings.isCarPlayModeDefault get] ? [[CarPlayService shared] firstCarMode] : [OAAppSettings.sharedManager.carPlayMode get];
    OAApplicationMode *defaultAppMode = [settings.useLastApplicationModeByDefault get] ?
        [OAApplicationMode valueOfStringKey:[settings.lastUsedApplicationMode get] def:OAApplicationMode.DEFAULT] :
        settings.defaultApplicationMode.get;
    OAApplicationMode *restoredAppMode = UIApplication.sharedApplication.isCarPlayConnected ? carPlayMode : defaultAppMode;
    [routingHelper setAppMode:restoredAppMode];
    [settings setApplicationModePref:restoredAppMode markAsLastUsed:NO];
}

- (void) setupDrivingRegion:(OAWorldRegion *)reg
{
    OADrivingRegion *drg = nil;
    BOOL americanSigns = [@"american" isEqualToString:reg.regionRoadSigns];
    BOOL leftHand = [@"yes" isEqualToString:reg.regionLeftHandDriving];
    //EOAMetricsConstant::KILOMETERS_AND_METERS
    EOAMetricsConstant mc1 = [@"miles" isEqualToString:reg.regionMetric] ? EOAMetricsConstant::MILES_AND_FEET : EOAMetricsConstant::KILOMETERS_AND_METERS;
    EOAMetricsConstant mc2 = [@"miles" isEqualToString:reg.regionMetric] ? EOAMetricsConstant::MILES_AND_METERS : EOAMetricsConstant::KILOMETERS_AND_METERS;
    
    for (OADrivingRegion *r in [OADrivingRegion values])
    {
        if ([OADrivingRegion isAmericanSigns:r.region] == americanSigns && [OADrivingRegion isLeftHandDriving:r.region] == leftHand && ([OADrivingRegion getDefMetrics:r.region] == mc1 || [OADrivingRegion getDefMetrics:r.region] == mc2))
        {
            drg = r;
            break;
        }
    }
    
    if (drg)
        [[OAAppSettings sharedManager].drivingRegion set:drg.region];
}

- (NSString *)getUserIosId {
    OAAppSettings *settings = [OAAppSettings sharedManager];
    if (![settings.sendAnonymousAppUsageData get])
        return @"";
    NSString *userIosId = settings.userIosId.get;
    
    if (userIosId.length == 0 || [self isUserIosIdExpired])
    {
        userIosId = [[[NSUUID UUID] UUIDString] stringByReplacingOccurrencesOfString:@"-" withString:@""];
        [settings.userIosId set:userIosId];
        
        NSDateComponents *components = [[NSDateComponents alloc] init];
        components.month = 3;
        NSDate *expireDate = [[NSCalendar currentCalendar] dateByAddingComponents:components
                                                                           toDate:[NSDate date]
                                                                          options:0];
        NSTimeInterval expireTimeInterval = [expireDate timeIntervalSince1970];
        [settings.userIosIdExpiredTime set:expireTimeInterval];
    }
    return userIosId;
}

- (BOOL)isUserIosIdExpired
{
    double userIosIdExpiredTime = [[[OAAppSettings sharedManager] userIosIdExpiredTime] get];
    return userIosIdExpiredTime <= [[NSDate date] timeIntervalSince1970];
}

- (int) getAppExecCount
{
    return (int)[[NSUserDefaults standardUserDefaults] integerForKey:kAppExecCounter];
}

- (int) getAppInstalledDays
{
    NSTimeInterval currentTime = [[NSDate date] timeIntervalSince1970];
    double appInstalledTime = [[NSUserDefaults standardUserDefaults] doubleForKey:kAppInstalledDate];
    return (int)((currentTime - appInstalledTime) / (24 * 60 * 60));
}

- (NSString *) getLanguageCode
{
    NSString *language = [[NSLocale preferredLanguages] objectAtIndex:0];
    NSDictionary *languageDictionary = [NSLocale componentsFromLocaleIdentifier:language];
    return [languageDictionary objectForKey:NSLocaleLanguageCode];
}

@end
