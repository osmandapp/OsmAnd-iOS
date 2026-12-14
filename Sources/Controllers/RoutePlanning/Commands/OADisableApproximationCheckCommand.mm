//
//  OADisableApproximationCheckCommand.mm
//  OsmAnd Maps
//
//  Copyright © 2026 OsmAnd. All rights reserved.
//
// OsmAnd/src/net/osmand/plus/measurementtool/command/DisableApproximationCheckCommand.java

#import "OADisableApproximationCheckCommand.h"
#import "OAMeasurementEditingContext.h"

@implementation OADisableApproximationCheckCommand
{
    BOOL _shouldCheckApproximation;
}

- (instancetype)initWithLayer:(OAMeasurementToolLayer *)measurementLayer
{
    self = [super initWithLayer:measurementLayer];
    if (self)
        _shouldCheckApproximation = [[self getEditingCtx] shouldCheckApproximation];
    return self;
}

- (BOOL)execute
{
    [[self getEditingCtx] setShouldCheckApproximation:NO];
    return YES;
}

- (void)undo
{
    [[self getEditingCtx] setShouldCheckApproximation:_shouldCheckApproximation];
}

- (void)redo
{
    [[self getEditingCtx] setShouldCheckApproximation:NO];
}

- (EOAMeasurementCommandType)getType
{
    return DISABLE_APPROXIMATION_CHECK;
}

@end
