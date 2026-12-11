//
//  OAMonitoringPlugin.h
//  OsmAnd
//
//  Created by Alexey Kulish on 29/10/2017.
//  Copyright © 2017 OsmAnd. All rights reserved.
//

#import "OAPlugin.h"

@class OASTrackItem;

@interface OAMonitoringPlugin : OAPlugin

@property (nonatomic) BOOL saving;

- (void) showTripRecordingDialog;
- (BOOL) isLiveMonitoringEnabled;
- (void) saveTrack:(BOOL)askForRec;
// Saves the recorded track, keeps its map visibility and shows the "Track saved" sheet.
// presentingViewController: nil presents over the map; openTrackHandler: nil opens the track menu on the map;
// onComplete: called when the sheet is closed.
- (void) saveTrack:(BOOL)askForRec
presentingViewController:(nullable UIViewController *)presentingViewController
  openTrackHandler:(nullable void (^)(OASTrackItem * _Nonnull trackItem))openTrackHandler
        onComplete:(nullable void (^)(void))onComplete;
- (void) disable;
- (BOOL) isRecordingTrack;
- (BOOL) hasDataToSave;
- (void) pauseOrResumeRecording;

@end
