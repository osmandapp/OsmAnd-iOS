//
//  OAMonitoringPlugin.m
//  OsmAnd
//
//  Created by Alexey Kulish on 29/10/2017.
//  Copyright © 2017 OsmAnd. All rights reserved.
//

#import "OAMonitoringPlugin.h"
#import "OsmAndApp.h"
#import "OAAppSettings.h"
#import "OATextInfoWidget.h"
#import "OAApplicationMode.h"
#import "OAIAPHelper.h"
#import "OAProducts.h"
#import "OARoutingHelper.h"
#import "OAMapPanelViewController.h"
#import "OAMapHudViewController.h"
#import "OAMapInfoController.h"
#import "Localization.h"
#import "OAUtilities.h"
#import "OAMapViewController.h"
#import "OAOsmAndFormatter.h"
#import "OAAlertBottomSheetViewController.h"
#import "OARecordSettingsBottomSheetViewController.h"
#import "OARootViewController.h"
#import "OALiveMonitoringHelper.h"
#import "OASavingTrackHelper.h"
#import "OsmAnd_Maps-Swift.h"
#import "GeneratedAssetSymbols.h"

#define PLUGIN_ID kInAppId_Addon_TrackRecording

#define TRIP_RECORDING_DISTANCE @"monitoring"
#define TRIP_RECORDING_TIME @"trip_recording_time"
#define TRIP_RECORDING_UPHILL @"trip_recording_uphill"
#define TRIP_RECORDING_DOWNHILL @"trip_recording_downhill"

@interface OAMonitoringPlugin ()

@property (nonatomic) OsmAndAppInstance app;
@property (nonatomic) OAAppSettings *settings;
@property (nonatomic) OALiveMonitoringHelper *liveMonitoringHelper;
@property (nonatomic) OASavingTrackHelper *savingTrackHelper;

@end

@implementation OAMonitoringPlugin

- (instancetype) init
{
    self = [super init];
    if (self)
    {
        _app = [OsmAndApp instance];
        _settings = [OAAppSettings sharedManager];
        _liveMonitoringHelper = [[OALiveMonitoringHelper alloc] init];
        _savingTrackHelper = [OASavingTrackHelper sharedInstance];
        [self registerWidgetsVisibility];
    }
    return self;
}

- (NSString *) getId
{
    return PLUGIN_ID;
}

- (void) updateLocation:(CLLocation *)location
{
    [_liveMonitoringHelper updateLocation:location];
}

- (void) disable
{
    _settings.mapSettingTrackRecording = NO;
    
    if ([_savingTrackHelper hasDataToSave])
        [_savingTrackHelper saveDataToGpx];
    
    [[self getMapViewController] hideRecGpxTrack];
}

- (void) registerLayers
{
}

- (void) registerWidgetsVisibility
{
    for (OAWidgetType *widget in OAWidgetGroup.tripRecording.getWidgets)
    {
        NSArray<OAApplicationMode *> *appModes = widget == OAWidgetType.tripRecordingDistance ? nil : @[];
        [OAWidgetsAvailabilityHelper regWidgetVisibilityWithWidgetType:widget appModes:appModes];
    }
}

- (NSArray<NSString *> *) getWidgetIds
{
    return @[OAWidgetType.tripRecordingDistance.id, OAWidgetType.tripRecordingTime.id, OAWidgetType.tripRecordingUphill.id, OAWidgetType.tripRecordingDownhill.id, OAWidgetType.tripRecordingAverageSlope.id, OAWidgetType.tripRecordingMaxSpeed.id, OAWidgetType.tripRecordingMovingTime.id];
}

- (void)createWidgets:(id<OAWidgetRegistrationDelegate>)delegate
              appMode:(OAApplicationMode *)appMode
         widgetParams:(NSDictionary *)widgetParams
{
    OAWidgetInfoCreator *creator = [[OAWidgetInfoCreator alloc] initWithAppMode:appMode
                                                            screenLayoutMode:delegate.screenLayoutMode
                                                        preferenceLayoutMode:delegate.preferenceLayoutMode];

    OABaseWidgetView *distanceWidget = [self createMapWidgetForParams:OAWidgetType.tripRecordingDistance customId:nil appMode:appMode widgetParams:[creator widgetParamsFor:OAWidgetType.tripRecordingDistance widgetParams:widgetParams]];
    [delegate addWidget:[creator createWidgetInfoWithWidget:distanceWidget]];

    OABaseWidgetView *timeWidget = [self createMapWidgetForParams:OAWidgetType.tripRecordingTime customId:nil appMode:appMode widgetParams:[creator widgetParamsFor:OAWidgetType.tripRecordingTime widgetParams:widgetParams]];
    [delegate addWidget:[creator createWidgetInfoWithWidget:timeWidget]];

    OABaseWidgetView *uphillWidget = [self createMapWidgetForParams:OAWidgetType.tripRecordingUphill customId:nil appMode:appMode widgetParams:[creator widgetParamsFor:OAWidgetType.tripRecordingUphill widgetParams:widgetParams]];
    [delegate addWidget:[creator createWidgetInfoWithWidget:uphillWidget]];

    OABaseWidgetView *downhillWidget = [self createMapWidgetForParams:OAWidgetType.tripRecordingDownhill customId:nil appMode:appMode widgetParams:[creator widgetParamsFor:OAWidgetType.tripRecordingDownhill widgetParams:widgetParams]];
    [delegate addWidget:[creator createWidgetInfoWithWidget:downhillWidget]];
    
    OABaseWidgetView *averageSlopeWidget = [self createMapWidgetForParams:OAWidgetType.tripRecordingAverageSlope customId:nil appMode:appMode widgetParams:[creator widgetParamsFor:OAWidgetType.tripRecordingAverageSlope widgetParams:widgetParams]];
    [delegate addWidget:[creator createWidgetInfoWithWidget:averageSlopeWidget]];
    
    OABaseWidgetView *maxSpeedWidget = [self createMapWidgetForParams:OAWidgetType.tripRecordingMaxSpeed customId:nil appMode:appMode widgetParams:[creator widgetParamsFor:OAWidgetType.tripRecordingMaxSpeed widgetParams:widgetParams]];
    [delegate addWidget:[creator createWidgetInfoWithWidget:maxSpeedWidget]];
    
    OABaseWidgetView *movingTimeWidget = [self createMapWidgetForParams:OAWidgetType.tripRecordingMovingTime customId:nil appMode:appMode widgetParams:[creator widgetParamsFor:OAWidgetType.tripRecordingMovingTime widgetParams:widgetParams]];
    [delegate addWidget:[creator createWidgetInfoWithWidget:movingTimeWidget]];
}

- (nullable OABaseWidgetView *)createMapWidgetForParams:(OAWidgetType *)widgetType
                                               customId:(NSString *)customId
                                                appMode:(OAApplicationMode *)appMode
                                           widgetParams:(NSDictionary *)widgetParams
{
    if (widgetType == OAWidgetType.tripRecordingDistance) {
        return [[TripRecordingDistanceWidget alloc] initWithCustomId:customId appMode:appMode widgetParams:widgetParams];
    } else if (widgetType == OAWidgetType.tripRecordingTime) {
        return [[TripRecordingTimeWidget alloc] initWithCustomId:customId appMode:appMode widgetParams:widgetParams];
    } else if (widgetType == OAWidgetType.tripRecordingUphill) {
        return [[TripRecordingUphillWidget alloc] initWithCustomId:customId appMode:appMode widgetParams:widgetParams];
    } else if (widgetType == OAWidgetType.tripRecordingDownhill) {
        return [[TripRecordingDownhillWidget alloc] initWithCustomId:customId appMode:appMode widgetParams:widgetParams];
    } else if (widgetType == OAWidgetType.tripRecordingAverageSlope) {
        return [[TripRecordingSlopeWidget alloc] initWithCustomId:customId appMode:appMode widgetParams:widgetParams];
    } else if (widgetType == OAWidgetType.tripRecordingMaxSpeed) {
        return [[TripRecordingMaxSpeedWidget alloc] initWithCustomId:customId appMode:appMode widgetParams:widgetParams];
    } else if (widgetType == OAWidgetType.tripRecordingMovingTime) {
        return [[TripRecordingMovingTimeWidget alloc] initWithCustomId:customId appMode:appMode widgetParams:widgetParams];
    }
    return nil;
}

- (void) updateLayers
{
    
}

- (void) showTripRecordingDialog
{
    // Android: OsmandMonitoringPlugin.askShowTripRecordingDialog
    if ([self isRecordingTrack] || [_savingTrackHelper hasData])
    {
        [OATripRecordingViewController presentFrom:nil];
    }
    else if (![_settings.mapSettingSaveTrackIntervalApproved get])
    {
        OARecordSettingsBottomSheetViewController *bottomSheet = [[OARecordSettingsBottomSheetViewController alloc] initWithCompletitionBlock:^(int recordingInterval, BOOL rememberChoice, BOOL showOnMap) {
            [_settings.mapSettingSaveTrackIntervalGlobal set:[_settings.trackIntervalArray[recordingInterval] intValue]];
            if (rememberChoice)
                [_settings.mapSettingSaveTrackIntervalApproved set:YES];
            [_settings.mapSettingShowRecordingTrack set:showOnMap];
            [self startRecording];
            // Android: TripRecordingStartingBottomSheet opens the trip recording dialog after start.
            // The start sheet calls this block before its 0.3 s hide animation and dismissal.
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [OATripRecordingViewController presentFrom:nil];
            });
        }];
        [bottomSheet presentInViewController:OARootViewController.instance];
    }
    else
    {
        [self startRecording];
    }
}

- (void) startRecording
{
    [_savingTrackHelper startNewSegment];
    _settings.mapSettingTrackRecording = YES;
}

- (void) saveTrack:(BOOL)askForRec
{
    [self saveTrack:askForRec presentingViewController:nil openTrackHandler:nil onComplete:nil];
}

- (void) saveTrack:(BOOL)askForRec
presentingViewController:(nullable UIViewController *)presentingViewController
  openTrackHandler:(nullable void (^)(OASTrackItem *trackItem))openTrackHandler
        onComplete:(nullable void (^)(void))onComplete
{
    // Saving must not change map visibility: the saved file takes over the visibility of the recorded track.
    BOOL showOnMap = [_settings.mapSettingShowRecordingTrack get];
    __block NSString *savedFilePath = nil;
    _saving = YES;
    if ([_savingTrackHelper hasDataToSave])
    {
        // Runs synchronously on the recording queue.
        [_savingTrackHelper saveDataToGpxWithResultHandler:^(NSArray<NSString *> *savedFilePaths) {
            savedFilePath = savedFilePaths.firstObject;
        }];
    }
    _saving = NO;

    if (savedFilePath && showOnMap)
    {
        NSString *gpxDir = [_app.gpxPath stringByAppendingString:@"/"];
        if ([savedFilePath hasPrefix:gpxDir])
            [_settings showGpx:@[[savedFilePath substringFromIndex:gpxDir.length]] update:YES];
    }

    dispatch_async(dispatch_get_main_queue(), ^{
        [[self getMapViewController] hideRecGpxTrack];
        [[self getMapViewController] hideContextPinMarker];
    });
    
    OAMapPanelViewController *mapPanelViewController = [self getMapPanelViewController];
    if (mapPanelViewController.activeTargetActive && [mapPanelViewController hasGpxActiveTargetType] && !mapPanelViewController.activeTargetObj)
        [mapPanelViewController targetHideMenu:.3 backButtonClicked:NO onComplete:nil];

    void (^afterSaved)(void) = ^{
        if (onComplete)
            onComplete();
        if (askForRec)
            [self askToContinueRecording];
    };

    if (!savedFilePath)
    {
        afterSaved();
        return;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        [OATrackSavedViewController presentWithFilePath:savedFilePath
                                              showOnMap:showOnMap
                                                   from:presentingViewController
                                       openTrackHandler:openTrackHandler
                                              onDismiss:afterSaved];
    });
}

- (void) askToContinueRecording
{
    [OAAlertBottomSheetViewController showAlertWithTitle:OALocalizedString(@"track_continue_rec_q")
                                               titleIcon:ACImageNameIcCustomRoute
                                                 message:nil
                                             cancelTitle:OALocalizedString(@"shared_string_no")
                                               doneTitle:OALocalizedString(@"shared_string_yes")
                                        doneColpletition:^{
        _settings.mapSettingTrackRecording = YES;
    }];
}

- (NSArray<QuickActionType *> *)getQuickActionTypes
{
    return @[TripRecordingAction.getQuickActionType, StartNewTripSegmentAction.getQuickActionType, SaveRecordedTripAndContinueAction.getQuickActionType, FinishTripRecordingAction.getQuickActionType];
}

- (void) pauseOrResumeRecording
{
    if ([self isRecordingTrack])
    {
        _settings.mapSettingTrackRecording = NO;
    }
    else
    {
        [_savingTrackHelper startNewSegment];
        _settings.mapSettingTrackRecording = YES;
    }
}

- (NSString *) getName
{
    return OALocalizedString(@"record_plugin_name");
}

- (NSString *) getDescription
{
    return [NSString stringWithFormat:OALocalizedString(@"record_plugin_description"), k_docs_plugin_trip_recording];
}

- (BOOL) isLiveMonitoringEnabled
{
    return [_liveMonitoringHelper isLiveMonitoringEnabled];
}

- (BOOL) isRecordingTrack
{
    return _settings.mapSettingTrackRecording;
}

- (BOOL) hasDataToSave
{
    return [_savingTrackHelper hasDataToSave];
}

@end
