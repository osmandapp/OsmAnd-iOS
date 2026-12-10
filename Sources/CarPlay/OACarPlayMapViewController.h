//
//  OACarPlayMapViewController.h
//  OsmAnd Maps
//
//  Created by Paul on 11.02.2021.
//  Copyright © 2021 OsmAnd. All rights reserved.
//

#import <UIKit/UIKit.h>

@protocol OACarPlayDashboardDelegate;

@protocol OACarPlayMapViewDelegate <NSObject>

- (void)onInterfaceControllerAttached;
- (void)onInterfaceControllerDetached;
- (void)onMapViewAttached;
- (void)onUpdateMapTemplateStyle;

@end

@class CPWindow, OAMapViewController;

@interface OACarPlayMapViewController : UIViewController <OACarPlayDashboardDelegate>

@property (nonatomic, weak) id<OACarPlayMapViewDelegate> delegate;
@property (nonatomic, copy, nullable) void (^onMapAttached)(void);

- (null_unspecified instancetype)initWithCarPlayWindow:(null_unspecified CPWindow *)window mapViewController:(null_unspecified OAMapViewController *)mapVC;

- (void)detachFromCarPlayWindow;
- (void)configureSpeedometer;

@end
