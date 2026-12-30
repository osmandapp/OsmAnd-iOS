//
//  OALanesDrawable.m
//  OsmAnd
//
//  Created by Alexey Kulish on 07/11/2017.
//  Copyright © 2017 OsmAnd. All rights reserved.
//

#import "OALanesDrawable.h"
#import "OsmAndApp.h"
#import "OAAppSettings.h"
#import "OATurnResource.h"
#import "OATurnPathHelper.h"
#import "OsmAndSharedWrapper.h"
#import "OAUtilities.h"
#import "OAColors.h"
#import "OAApplicationMode.h"
#import "GeneratedAssetSymbols.h"
#import "OsmAnd_Maps-Swift.h"

#define IMG_BORDER 2.0
#define IMG_MIN_DELTA 16.0
#define BUS_BADGE_SIZE 14.0
#define BUS_BADGE_BOTTOM 34.0
#define BUS_ICON_SIZE 11.0

@implementation OALanesDrawable
{
    vector<int> _lanes;
    vector<int> _mergeTurns;
    NSMapTable<OATurnResource *, UIBezierPath *> *_pathsCache;
    UIColor *_routeDirectionColor;
    UIColor *_secondTurnColor;
}

+ (NSArray<NSNumber *> *) busLanesForDirection:(NSString *)direction roadValue:(NSString *(^)(NSString *tag))roadValue
{
    NSArray<NSString *> *(^laneValues)(NSString *) = ^(NSString *tag) {
        return [roadValue([NSString stringWithFormat:@"%@:lanes%@", tag, direction]) componentsSeparatedByString:@"|"];
    };
    NSMutableArray<NSString *> *access = nil;
    for (NSString *tag in @[@"motorcar", @"motor_vehicle", @"vehicle", @"access"])
    {
        NSArray<NSString *> *values = laneValues(tag);
        if (values.count < 2)
            continue;
        if (!access)
            access = [values mutableCopy];
        for (NSUInteger i = 0; values.count == access.count && i < access.count; i++)
        {
            if (access[i].length == 0)
                access[i] = values[i];
        }
    }
    NSArray<NSString *> *bus = laneValues(@"bus");
    NSMutableArray<NSNumber *> *busLanes = access ? [NSMutableArray array] : nil;
    for (NSUInteger i = 0; i < access.count; i++)
    {
        BOOL busAllowed = bus.count == access.count && [@[@"yes", @"designated"] containsObject:bus[i]];
        [busLanes addObject:@([@[@"bus", @"psv"] containsObject:access[i]] || (busAllowed && [access[i] isEqualToString:@"no"]))];
    }
    return busLanes;
}

- (instancetype) initWithScaleCoefficient:(float)scaleCoefficient
{
    self = [super init];
    if (self)
    {
        _pathsCache = [NSMapTable strongToStrongObjectsMapTable];
        _imminent = NO;
        _boldStroke = YES;
        _scaleCoefficient = scaleCoefficient;
        _miniCoeff = 2.f;
        _leftSide = [OADrivingRegion isLeftHandDriving:[[OAAppSettings sharedManager].drivingRegion get]];
        _routeDirectionColor = [UIColor colorNamed:ACColorNameNavArrowColor].appMapThemeColor;
        _secondTurnColor = [UIColor colorNamed:ACColorNameNavArrowDistantColor].appMapThemeColor;
        
        self.opaque = NO;
        self.backgroundColor = [UIColor clearColor];
    }
    return self;
}

- (std::vector<int>&) getLanes
{
    return _lanes;
}

- (void) setLanes:(std::vector<int>)lanes
{
    _lanes = lanes;
}

- (void) setTurnLanes:(OASKotlinIntArray *)lanes
{
    _lanes.clear();
    for (int i = 0; lanes != nil && i < lanes.size; i++)
        _lanes.push_back([lanes getIndex:i]);
}

- (void) updateMergeTurns
{
    _mergeTurns.clear();
    NSArray<NSString *> *tags = [_turnLanesTag componentsSeparatedByString:@"|"];
    if (tags.count != _lanes.size() || ![[OAAppSettings sharedManager].showMinorTurns get])
        return;

    for (NSString *tag in tags)
    {
        NSArray<NSString *> *turns = [tag componentsSeparatedByString:@";"];
        BOOL left = [turns containsObject:@"merge_to_left"];
        BOOL right = [turns containsObject:@"merge_to_right"];
        BOOL merge = left != right && ![turns containsObject:@"through"] && ![turns containsObject:@"none"];
        _mergeTurns.push_back(!merge ? 0 : left ? OASTurnType.companion.TSLL : OASTurnType.companion.TSLR);
    }
}

- (BOOL) isBusLane:(int)lane
{
    return _busLanes.count == _lanes.size() && _busLanes[lane].boolValue
        && [[[OAAppSettings sharedManager].applicationMode get] isDerivedRoutingFrom:OAApplicationMode.CAR];
}

- (BOOL) isActiveLane:(int)lane
{
    if ((_lanes[lane] & 1) == 0 || ![self isBusLane:lane])
        return (_lanes[lane] & 1) == 1;

    for (int i = 0; i < _lanes.size(); i++)
    {
        if ((_lanes[i] & 1) == 1 && ![self isBusLane:i])
            return NO;
    }
    return YES;
}

- (CGRect) busBadgeRect
{
    return CGRectMake((LANE_IMG_SIZE - BUS_BADGE_SIZE) / 2, BUS_BADGE_BOTTOM - BUS_BADGE_SIZE, BUS_BADGE_SIZE, BUS_BADGE_SIZE);
}

- (CGRect) laneBounds:(CGRect)bounds lane:(int)lane
{
    return [self isBusLane:lane] ? CGRectUnion(bounds, CGRectInset([self busBadgeRect], -1.0, -1.0)) : bounds;
}

- (void) drawBusBadge
{
    CGRect badge = [self busBadgeRect];
    UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:badge cornerRadius:3.0];
    [UIColorFromRGB(color_active_light) setFill];
    [path fill];
    [path stroke];
    CGFloat inset = (BUS_BADGE_SIZE - BUS_ICON_SIZE) / 2;
    UIImage *icon = [[UIImage imageNamed:@"ic_action_bus_dark"] imageWithTintColor:UIColor.whiteColor];
    [icon drawInRect:CGRectInset(badge, inset, inset)];
}

- (BOOL) isSameSide:(int)turn merge:(int)merge
{
    return merge == OASTurnType.companion.TSLL
        ? [OASTurnType.companion isLeftTurnNoUTurnType:turn]
        : [OASTurnType.companion isRightTurnNoUTurnType:turn];
}

- (array<int, 3>) shownTurns:(int)lane
{
    array<int, 3> turns = {
        [OASTurnType.companion getPrimaryTurnLaneValue:_lanes[lane]],
        [OASTurnType.companion getSecondaryTurnLaneValue:_lanes[lane]],
        [OASTurnType.companion getTertiaryTurnLaneValue:_lanes[lane]]
    };
    int merge = _mergeTurns.empty() ? 0 : _mergeTurns[lane];
    if (merge == 0)
        return turns;

    BOOL turnActive = (_lanes[lane] & 1) == 1 && [self isSameSide:turns[0] merge:merge];
    array<int, 3> shown = {0, 0, 0};
    int count = 0;
    for (int turn : turns)
    {
        BOOL hidden = turnActive ? turn == OASTurnType.companion.C : [self isSameSide:turn merge:merge];
        if (!hidden)
            shown[count++] = turn;
    }
    return shown;
}

- (UIBezierPath *) turnPath:(int)lane turns:(array<int, 3>)turns turnIndex:(int)turnIndex
{
    int merge = _mergeTurns.empty() ? 0 : _mergeTurns[lane];
    if (merge != 0 && turns[turnIndex - 1] == OASTurnType.companion.C)
        return [OATurnPathHelper getMergePath:merge == OASTurnType.companion.TSLL centered:turns[1] != 0 size:LANE_IMG_SIZE smallArrow:YES boldStroke:_boldStroke];

    return [OATurnPathHelper getPathFromTurnType:_pathsCache firstTurn:turns[0] secondTurn:turns[1] thirdTurn:turns[2] turnIndex:turnIndex coef:_scaleCoefficient / _miniCoeff leftSide:_leftSide smallArrow:YES boldStroke:_boldStroke];
}

- (void) updateBounds
{
    [self updateMergeTurns];
    CGFloat w = 0;
    CGFloat h = 0;
    CGFloat delta = IMG_MIN_DELTA;
    if (!_lanes.empty())
    {
        NSMutableArray *boundsArr = [NSMutableArray arrayWithCapacity:_lanes.size()];
        for (int i = 0; i < _lanes.size(); i++)
        {
            array<int, 3> turns = [self shownTurns:i];
            int secondTurnType = turns[1];
            int thirdTurnType = turns[2];
            
            CGRect imgBounds = CGRectZero;
            
            if (thirdTurnType > 0)
            {
                UIBezierPath *p = [self turnPath:i turns:turns turnIndex:THIRD_TURN];
                if (!p.empty)
                    imgBounds = CGRectIsEmpty(imgBounds) ? p.bounds : CGRectUnion(imgBounds, p.bounds);
            }
            if (secondTurnType > 0)
            {
                UIBezierPath *p = [self turnPath:i turns:turns turnIndex:SECOND_TURN];
                if (!p.empty)
                    imgBounds = CGRectIsEmpty(imgBounds) ? p.bounds : CGRectUnion(imgBounds, p.bounds);
            }
            UIBezierPath *p = [self turnPath:i turns:turns turnIndex:FIRST_TURN];
            if (!p.empty)
                imgBounds = CGRectIsEmpty(imgBounds) ? p.bounds : CGRectUnion(imgBounds, p.bounds);
            imgBounds = [self laneBounds:imgBounds lane:i];

            if (imgBounds.size.width > 0)
            {
                [boundsArr addObject:[NSValue valueWithCGRect:imgBounds]];
                
                CGFloat imageHeight = imgBounds.origin.y + imgBounds.size.height;
                if (imageHeight > h)
                    h = imageHeight;
            }
        }

        if (boundsArr.count > 1)
        {
            for (int i = 1; i < boundsArr.count; i++)
            {
                CGRect b1 = [boundsArr[i - 1] CGRectValue];
                CGRect b2 = [boundsArr[i] CGRectValue];
                CGFloat d = CGRectGetMaxX(b1) + IMG_BORDER * 2 - CGRectGetMinX(b2);
                if (delta < d)
                    delta = d;
            }
            CGRect b1 = [boundsArr[0] CGRectValue];
            CGRect b2 = [boundsArr[boundsArr.count - 1] CGRectValue];
            w = -CGRectGetMinX(b1) + (boundsArr.count - 1) * delta + CGRectGetMaxX(b2);
        }
        else if (boundsArr.count > 0)
        {
            CGRect b1 = [boundsArr[0] CGRectValue];
            w = b1.size.width;
        }
        
        if (w > 0)
            w += 4.0;
        if (h > 0)
            h += 4.0;
    }
    _width = w;
    _height = h;
    _delta = delta;
}

- (void) drawRect:(CGRect)rect
{
    CGContextRef context = UIGraphicsGetCurrentContext();
    CGContextClearRect(context, rect);
    CGContextSetAllowsAntialiasing(context, true);
    CGContextSetStrokeColorWithColor(context, [UIColor colorNamed:ACColorNameNavArrowStrokeColor].appMapThemeColor.CGColor);

    //to change color immediately when needed
    if (!_lanes.empty())
    {
        CGContextSaveGState(context);
        // canvas.translate((int) (16 * scaleCoefficient), 0);
        for (int i = 0; i < _lanes.size(); i++)
        {
            if ([self isActiveLane:i])
                _routeDirectionColor = [UIColor colorNamed:_imminent ? ACColorNameNavArrowImminentColor : ACColorNameNavArrowColor].appMapThemeColor;
            else
                _routeDirectionColor = [UIColor colorNamed:ACColorNameNavArrowDistantColor].appMapThemeColor;

            array<int, 3> turns = [self shownTurns:i];
            int secondTurnType = turns[1];
            int thirdTurnType = turns[2];

            CGRect imgBounds = CGRectZero;
            UIBezierPath *thirdTurnPath;
            UIBezierPath *secondTurnPath;
            UIBezierPath *firstTurnPath;
            
            if (thirdTurnType > 0)
            {
                UIBezierPath *p = [self turnPath:i turns:turns turnIndex:THIRD_TURN];
                if (!p.empty)
                {
                    imgBounds = CGRectIsEmpty(imgBounds) ? p.bounds : CGRectUnion(imgBounds, p.bounds);
                    thirdTurnPath = p;
                }
            }
            if (secondTurnType > 0)
            {
                UIBezierPath *p = [self turnPath:i turns:turns turnIndex:SECOND_TURN];
                if (!p.empty)
                {
                    imgBounds = CGRectIsEmpty(imgBounds) ? p.bounds : CGRectUnion(imgBounds, p.bounds);
                    secondTurnPath = p;
                }
            }
            UIBezierPath *p = [self turnPath:i turns:turns turnIndex:FIRST_TURN];
            if (!p.empty)
            {
                imgBounds = CGRectIsEmpty(imgBounds) ? p.bounds : CGRectUnion(imgBounds, p.bounds);
                firstTurnPath = p;
            }
            
            imgBounds = [self laneBounds:imgBounds lane:i];
            if (thirdTurnPath || secondTurnPath || firstTurnPath)
            {
                if (i == 0)
                {
                    imgBounds = CGRectMake(imgBounds.origin.x - 2, imgBounds.origin.y, imgBounds.size.width + 2, imgBounds.size.height);
                    CGContextTranslateCTM(context, -imgBounds.origin.x, 0);
                }
                else
                {
                    CGContextTranslateCTM(context, -LANE_IMG_HALF_SIZE, 0);
                }

                // 1st pass
                CGContextSetFillColorWithColor(context, [UIColor blackColor].CGColor);
                if (thirdTurnPath)
                {
                    //[thirdTurnPath fill];
                    [thirdTurnPath stroke];
                }
                if (secondTurnPath)
                {
                    //[secondTurnPath fill];
                    [secondTurnPath stroke];
                }
                if (firstTurnPath)
                {
                    //[firstTurnPath fill];
                    [firstTurnPath stroke];
                }

                // 2nd pass
                if (thirdTurnPath)
                {
                    CGContextSetFillColorWithColor(context, _secondTurnColor.CGColor);
                    [thirdTurnPath fill];
                }
                if (secondTurnPath)
                {
                    CGContextSetFillColorWithColor(context, _secondTurnColor.CGColor);
                    [secondTurnPath fill];
                }
                if (firstTurnPath)
                {
                    CGContextSetFillColorWithColor(context, _routeDirectionColor.CGColor);
                    [firstTurnPath fill];
                }
                if ([self isBusLane:i])
                    [self drawBusBadge];
                CGContextTranslateCTM(context, LANE_IMG_HALF_SIZE + _delta, 0);
            }
        }
        CGContextRestoreGState(context);
    }
}


@end
