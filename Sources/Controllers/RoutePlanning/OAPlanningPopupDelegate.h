//
//  OAPlanningPopupDelegate.h
//  OsmAnd Maps
//
//  Copyright © 2026 OsmAnd. All rights reserved.
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@class OAGpxRouteApproximation, OASWptPt, OAApplicationMode, OAMeasurementEditingContext;

// Callbacks of the "Attach to the roads" sheets (AttachToRoadsWarningViewController, AttachToRoadsViewController).
@protocol OAPlanningPopupDelegate <NSObject>

- (void)onPopupDismissed;

- (void)onCancelSnapApproximation:(BOOL)hasApproximationStarted;
- (void)onContinueSnapApproximation:(UIViewController *)approximationController;
- (void)onConnectWithStraightLine;

- (void)onApplyGpxApproximation;
- (void)onGpxApproximationDone:(NSArray<OAGpxRouteApproximation *> *)gpxApproximations pointsList:(NSArray<NSArray<OASWptPt *> *> *)pointsList mode:(OAApplicationMode *)mode;

- (nullable OAMeasurementEditingContext *)getCurrentEditingContext;

// Points to attach (plain and routed, one array per segment) and the profile to start with.
- (NSArray<NSArray<OASWptPt *> *> *)getApproximationPointSegments;
- (nullable OAApplicationMode *)getApproximationInitialMode;

@end

NS_ASSUME_NONNULL_END
