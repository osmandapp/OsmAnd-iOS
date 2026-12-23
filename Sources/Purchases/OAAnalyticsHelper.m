//
//  OAFirebaseHelper.m
//  OsmAnd
//
//  Created by Alexey Kulish on 25/11/2016.
//  Copyright © 2016 OsmAnd. All rights reserved.
//

#import "OAAnalyticsHelper.h"
#import "OsmAnd_Maps-Swift.h"

@implementation OAAnalyticsHelper

+ (void)logEvent:(nonnull NSString *)name
{
    [AnalyticsService.shared logEvent:name];
}

@end
