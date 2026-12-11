//
//  OAMainSettingsViewController.h
//  OsmAnd
//
//  Created by Paul on 07.30.2020
//  Copyright (c) 2020 OsmAnd. All rights reserved.
//

#import "OABaseNavbarViewController.h"

@class OAApplicationMode;

@interface OAMainSettingsViewController : OABaseNavbarViewController

- (instancetype)initWithTargetAppMode:(OAApplicationMode *)mode targetScreenKey:(NSString *)targetScreenKey;

@end

// Prototype (OsmAnd-Issues#2207): Settings as a two-column split view on iPad and Mac.
@interface OASettingsSplitViewController : UISplitViewController

+ (BOOL)isAvailable;
- (void)showDetail:(UIViewController *)viewController;

@end
