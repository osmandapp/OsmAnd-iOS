//
//  OATurnPathHelper.h
//  OsmAnd
//
//  Created by Alexey Kulish on 02/11/2017.
//  Copyright © 2017 OsmAnd. All rights reserved.
//

#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>


//Index of processed turn
#define FIRST_TURN 1
#define SECOND_TURN 2
#define THIRD_TURN 3
#define SHOW_STEPS YES

#define LANE_IMG_SIZE 36.0
#define LANE_IMG_HALF_SIZE LANE_IMG_SIZE / 2.0

@class OATurnResource, OASTurnType;

@interface OATurnPathHelper : NSObject

+ (void)calcTurnPath:(UIBezierPath *)pathForTurn outlay:(UIBezierPath *)outlay turnType:(OASTurnType *)turnType transform:(CGAffineTransform)transform center:(CGPoint *)center mini:(BOOL)mini shortArrow:(BOOL)shortArrow noOverlap:(BOOL)noOverlap smallArrow:(BOOL)smallArrow;

+ (UIBezierPath *)getPathFromTurnType:(NSMapTable<OATurnResource *, UIBezierPath *> *)cache firstTurn:(int)firstTurn secondTurn:(int)secondTurn thirdTurn:(int)thirdTurn turnIndex:(int)turnIndex coef:(float)coef leftSide:(BOOL)leftSide smallArrow:(BOOL)smallArrow boldStroke:(BOOL)boldStroke;

+ (UIBezierPath *)getMergePath:(BOOL)left centered:(BOOL)centered size:(CGFloat)size smallArrow:(BOOL)smallArrow boldStroke:(BOOL)boldStroke;

@end
