//
//  OATargetMultiView.h
//  OsmAnd
//
//  Created by Alexey Kulish on 12/12/2016.
//  Copyright © 2016 OsmAnd. All rights reserved.
//

#import <UIKit/UIKit.h>
#import "OATargetPoint.h"

@class SelectedMapObject;

// Presents the "What's here" list (several objects under one tap) as a native bottom sheet.
@interface OATargetMultiView : NSObject

@property (nonatomic) NSArray<OATargetPoint *> *targetPoints;

@property (nonatomic) NSArray<SelectedMapObject *> *selectedMapObjects;
@property (nonatomic) CLLocation *touchPoint;

@property (nonatomic, copy) NSString *accessibilityIdentifier;

@property (nonatomic, readonly) BOOL isVisible;
// Height the sheet covers at the bottom of the screen, 0 when hidden.
@property (nonatomic, readonly) CGFloat visibleHeight;

- (void)show:(BOOL)animated onComplete:(void (^)(void))onComplete;
- (void)hide:(BOOL)animated duration:(NSTimeInterval)duration onComplete:(void (^)(void))onComplete;
// Reports NO when a newer show or hide supersedes this dismissal.
- (void)hide:(BOOL)animated duration:(NSTimeInterval)duration completion:(void (^)(BOOL hidden))completion;

- (void)transitionToSize;

@end
