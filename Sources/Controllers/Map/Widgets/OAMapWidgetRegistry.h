//
//  OAMapWidgetRegistry.h
//  OsmAnd
//
//  Created by Alexey Kulish on 02/10/2017.
//  Copyright © 2017 OsmAnd. All rights reserved.
//

#import <Foundation/Foundation.h>

#define COLLAPSED_PREFIX @"+"
#define HIDE_PREFIX @"-"
#define SHOW_PREFIX @""
#define SETTINGS_SEPARATOR @";"

#define kWidgetModeDisabled 0x1
#define kWidgetModeEnabled 0x2
#define KWidgetModeAvailable 0x4
#define kWidgetModeDefault 0x8
#define kWidgetModeMatchingPanels 0x10

#define kWidgetRegisteredNotification @"onWidgetRegistered"
#define kWidgetVisibilityChangedMotification @"onWidgetVisibilityChanged"
#define kWidgetsCleared @"onWidgetsCleared"
#define kWidgetsPanelsDidLayoutNotification @"kWidgetsPanelsDidLayoutNotification"

@class OAApplicationMode, OATextInfoWidget, OAMapWidgetInfo, WidgetsPanel, OAWidgetType, OAWidgetPanelViewController;

@interface OAMapWidgetRegistry : NSObject

+ (OAMapWidgetRegistry *) sharedInstance;

- (void)populateControlsContainer:(OAWidgetPanelViewController *)stack mode:(OAApplicationMode *)mode widgetPanel:(WidgetsPanel *)widgetPanel;
- (void)populateControlsContainer:(OAWidgetPanelViewController *)stack
                              mode:(OAApplicationMode *)mode
                       widgetPanel:(WidgetsPanel *)widgetPanel
                  screenLayoutMode:(NSInteger)screenLayoutMode;
- (void) updateInfo:(OAApplicationMode *)mode expanded:(BOOL)expanded;
- (void) removeSideWidgetInternal:(OATextInfoWidget *)widget;

- (NSArray<OAMapWidgetInfo *> *)getAllWidgets;
- (NSArray<OAMapWidgetInfo *> *)widgetsForAppMode:(OAApplicationMode *)appMode
                                     layoutMode:(nullable NSNumber *)layoutMode
                               screenLayoutMode:(int)screenLayoutMode;
- (NSMutableOrderedSet<OAMapWidgetInfo *> *)filteredWidgets:(NSArray<OAMapWidgetInfo *> *)widgetInfos
                                                  appMode:(OAApplicationMode *)appMode
                                               layoutMode:(nullable NSNumber *)layoutMode
                                              filterModes:(NSInteger)filterModes
                                                   panels:(NSArray<WidgetsPanel *> *)panels;
- (NSMutableOrderedSet<OAMapWidgetInfo *> *)widgetsForPanel:(OAApplicationMode *)appMode
                                                filterModes:(NSInteger)filterModes
                                                     panels:(NSArray<WidgetsPanel *> *)panels
                                                 layoutMode:(nullable NSNumber *)layoutMode
                                           screenLayoutMode:(int)screenLayoutMode;

- (void) enableDisableWidgetForMode:(OAApplicationMode *)appMode
                         widgetInfo:(OAMapWidgetInfo *)widgetInfo
                            enabled:(NSNumber *)enabled
                   recreateControls:(BOOL)recreateControls;

- (NSArray<NSOrderedSet<OAMapWidgetInfo *> *> *)pagedWidgetsForPanel:(OAApplicationMode *)appMode
                                                               panel:(WidgetsPanel *)panel
                                                         filterModes:(NSInteger)filterModes;
- (NSArray<NSOrderedSet<OAMapWidgetInfo *> *> *)pagedWidgetsForPanel:(OAApplicationMode *)appMode
                                                               panel:(WidgetsPanel *)panel
                                                         filterModes:(NSInteger)filterModes
                                                    screenLayoutMode:(int)screenLayoutMode;

- (void) registerAllControls;
- (OAMapWidgetInfo *) getWidgetInfoById:(NSString *)widgetId;
- (NSMutableOrderedSet<OAMapWidgetInfo *> *)widgetsForPanel:(WidgetsPanel *)panel;
- (OAMapWidgetInfo *)widgetInfoForType:(OAWidgetType *)widgetType;
- (OAMapWidgetInfo *)widgetInfoForType:(OAWidgetType *)widgetType
                               appMode:(OAApplicationMode *)appMode
                      screenLayoutMode:(int)screenLayoutMode;
- (NSArray<OAMapWidgetInfo *> *)getWidgetInfosForType:(OAWidgetType *)widgetType;
- (void) updateWidgetsInfo:(OAApplicationMode *)appMode;

- (BOOL) isWidgetVisible:(NSString *)widgetId;
- (void) clearWidgets;
- (void) reorderWidgets;
- (void) notifyWidgetsPanelsDidLayout;
- (BOOL) isAnyWeatherWidgetVisible;

@end
