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
    CLLocation *_referenceLocation;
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
        _referenceLocation = location;
        _trackItems = location ? [TracksSortModeHelper sortTracksWithMode:trackItems mode:TracksSortModeNearestToCurrentLocation from:location] : trackItems;
    }
    return self;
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
                                                         detailText:[self getTrackDescription:trackItem]
                                                              image:[UIImage imageNamed:ACImageNameIcCustomTrip]
                                                     accessoryImage:nil
                                                      accessoryType:CPListItemAccessoryTypeDisclosureIndicator];
            listItem.userInfo = trackItem;
            listItem.handler = ^(id <CPSelectableListItem> item, dispatch_block_t completionBlock) {
                [weakSelf onItemSelected:item completionHandler:completionBlock];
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

- (NSString *)getTrackDescription:(OASTrackItem *)trackItem
{
    OASGpxDataItem *gpx = trackItem.dataItem;
    NSMutableString *res = [NSMutableString new];
    BOOL needsSeparator = NO;
    if (_referenceLocation && gpx)
    {
        CGFloat distance = [TracksSortModeHelper distanceToGPX:gpx from:_referenceLocation];
        if (distance != CGFLOAT_MAX)
        {
            [res appendString:[OAOsmAndFormatter getFormattedDistance:distance]];
            needsSeparator = YES;
        }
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

- (void)onItemSelected:(id<CPSelectableListItem>)item completionHandler:(dispatch_block_t)completionBlock
{
    OASTrackItem *trackItem = item.userInfo;
    if (!trackItem)
    {
        if (completionBlock)
            completionBlock();
        return;
    }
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
    if (completionBlock)
        completionBlock();
}

@end
