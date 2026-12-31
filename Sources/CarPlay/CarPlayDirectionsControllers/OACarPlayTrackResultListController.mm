//
//  OACarPlayTrackResultListController.mm
//  OsmAnd
//
//  Created by Skalii on 01.03.2023.
//  Copyright © 2023 OsmAnd. All rights reserved.
//

#import "OACarPlayTrackResultListController.h"
#import "OARootViewController.h"
#import "OAMapPanelViewController.h"
#import "OARoutingHelper.h"
#import "OASelectedGPXHelper.h"
#import "OATargetPointsHelper.h"
#import "OAOsmAndFormatter.h"
#import "OAApplicationMode.h"
#import "OAMapActions.h"
#import "OAGPXDocumentPrimitives.h"
#import "OAGPXDatabase.h"
#import "Localization.h"
#import <CarPlay/CarPlay.h>
#import "OsmAnd_Maps-Swift.h"
#import "OsmAndSharedWrapper.h"
#import "GeneratedAssetSymbols.h"

@implementation OACarPlayTrackResultListController
{
    NSString *_folderName;
    NSMapTable<OASTrackItem *, NSNumber *> *_distancesToStart;
    NSArray<OASTrackItem *> *_trackItems;
}

- (instancetype)initWithInterfaceController:(CPInterfaceController *)interfaceController
                                 folderName:(NSString *)folderName
                                 trackItems:(NSArray<OASTrackItem *> *)trackItems
                          nearestToLocation:(CLLocation *)location
{
    self = [super initWithInterfaceController:interfaceController];
    if (self)
    {
        _folderName = folderName;
        _trackItems = location ? [self tracksSortedByDistance:trackItems from:location] : trackItems;
    }
    return self;
}

- (NSArray<OASTrackItem *> *)tracksSortedByDistance:(NSArray<OASTrackItem *> *)tracks from:(CLLocation *)location
{
    _distancesToStart = [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsObjectPointerPersonality valueOptions:NSPointerFunctionsStrongMemory];
    for (OASTrackItem *track in tracks)
    {
        OASGpxDataItem *gpx = track.dataItem;
        if (gpx)
            [_distancesToStart setObject:@([TracksSortModeHelper distanceToGPX:gpx from:location]) forKey:track];
    }

    return [tracks sortedArrayWithOptions:NSSortStable usingComparator:^NSComparisonResult(OASTrackItem *first, OASTrackItem *second) {
        NSNumber *firstDistance = [_distancesToStart objectForKey:first];
        NSNumber *secondDistance = [_distancesToStart objectForKey:second];
        if (firstDistance && secondDistance)
            return [firstDistance compare:secondDistance];
        if (firstDistance)
            return NSOrderedAscending;
        if (secondDistance)
            return NSOrderedDescending;
        return [first.name localizedCaseInsensitiveCompare:second.name];
    }];
}

- (NSString *)screenTitle
{
    return _folderName;
}

- (NSArray<CPListSection *> *)generateSections
{
    if (_trackItems.count > 0)
    {
        NSInteger maximumItemCount = CPListTemplate.maximumItemCount;
        NSMutableArray<CPListItem *> *listItems = [NSMutableArray new];
        __weak __typeof(self) weakSelf = self;
        for (OASTrackItem *trackItem in _trackItems)
        {
            if (listItems.count >= maximumItemCount)
                break;

            CPListItem *listItem = [[CPListItem alloc] initWithText:trackItem.gpxFileNameWithoutExtension
                                                         detailText:[self trackDescription:trackItem]
                                                              image:[UIImage imageNamed:ACImageNameIcCustomTrip]
                                                     accessoryImage:nil
                                                      accessoryType:CPListItemAccessoryTypeDisclosureIndicator];
            listItem.userInfo = trackItem;
            listItem.handler = ^(id <CPSelectableListItem> item, dispatch_block_t completionBlock) {
                [weakSelf onItemSelected:item];
                completionBlock();
            };
            [listItems addObject:listItem];
        }
        return @[[[CPListSection alloc] initWithItems:listItems header:nil sectionIndexTitle:nil]];
    }
    else
    {
        return [self generateSingleItemSectionWithTitle:OALocalizedString(@"tracks_empty")];
    }
}

- (NSString *)trackDescription:(OASTrackItem *)trackItem
{
    OASGpxDataItem *gpx = trackItem.dataItem;
    NSMutableString *res = [NSMutableString new];
    BOOL needsSeparator = NO;
    NSNumber *distance = [_distancesToStart objectForKey:trackItem];
    if (distance && distance.doubleValue != CGFLOAT_MAX)
    {
        [res appendString:[OAOsmAndFormatter getFormattedDistance:distance.floatValue]];
        needsSeparator = YES;
    }
    if (!isnan(gpx.totalDistance) && gpx.totalDistance > 0)
    {
        if (needsSeparator)
            [res appendString:@" • "];
        [res appendString:[OAOsmAndFormatter getFormattedDistance:gpx.totalDistance]];
        needsSeparator = YES;
    }
    if (!isnan(gpx.timeSpan) && gpx.timeSpan > 0)
    {
        if (needsSeparator)
            [res appendString:@" • "];
        [res appendString:[OAOsmAndFormatter getFormattedTimeInterval:gpx.timeSpan / 1000 shortFormat:YES]];
        needsSeparator = YES;
    }
    if (gpx.wptPoints > 0)
    {
        if (needsSeparator)
            [res appendString:@" • "];
        [res appendFormat:@"%@: %d", OALocalizedString(@"shared_string_waypoints"), gpx.wptPoints];
    }
    return res;
}

- (void)onItemSelected:(id<CPSelectableListItem>)item
{
    OASTrackItem *trackItem = item.userInfo;
    if (!trackItem)
        return;
    NSDictionary<NSString *, OASGpxFile *> *activeGpx = [OASelectedGPXHelper instance].activeGpx;
    
    NSString *gpxFilePath = [trackItem gpxFilePath];
    if (![activeGpx objectForKey:gpxFilePath]) {
        [OAAppSettings.sharedManager showGpx:@[gpxFilePath]];
    }
    
    [[OARoutingHelper sharedInstance] setAppMode:OAApplicationMode.CAR];
        
    [OARootViewController.instance.mapPanel.mapActions enterRoutePlanningModeGivenGpx:trackItem
                                                                                 from:nil
                                                                             fromName:nil
                                                       useIntermediatePointsByDefault:NO
                                                                           showDialog:NO];

    [self safePopToRootTemplateAnimated:YES];
}

@end
