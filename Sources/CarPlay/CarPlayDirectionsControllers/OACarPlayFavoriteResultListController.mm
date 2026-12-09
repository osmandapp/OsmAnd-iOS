//
//  OACarPlayFavoriteResultListController.mm
//  OsmAnd
//
//  Created by Skalii on 01.03.2023.
//  Copyright © 2023 OsmAnd. All rights reserved.
//

#import "OACarPlayFavoriteResultListController.h"
#import "OAOsmAndFormatter.h"
#import "OAFavoriteItem.h"
#import "OAPointDescription.h"
#import "OALocationServices.h"
#import "OsmAndApp.h"
#import "Localization.h"
#import <CarPlay/CarPlay.h>

#include <OsmAndCore/Utilities.h>
#include <OsmAndCore/IFavoriteLocation.h>

@implementation OACarPlayFavoriteResultListController
{
    NSString *_folderName;
    CLLocation *_referenceLocation;
    NSArray<OAFavoriteItem *> *_favoriteList;
}

- (instancetype)initWithInterfaceController:(CPInterfaceController *)interfaceController
                                 folderName:(NSString *)folderName
                               favoriteList:(NSArray<OAFavoriteItem *> *)favoriteList
                          nearestToLocation:(CLLocation *)location
{
    self = [super initWithInterfaceController:interfaceController];
    if (self)
    {
        _folderName = folderName;
        _referenceLocation = location;
        _favoriteList = location ? [favoriteList sortedArrayUsingComparator:^NSComparisonResult(OAFavoriteItem *first, OAFavoriteItem *second) {
            return [@([self distanceToItem:first from:location]) compare:@([self distanceToItem:second from:location])];
        }] : favoriteList;
    }
    return self;
}

- (NSString *)screenTitle
{
    return _folderName;
}

- (NSArray<CPListSection *> *)generateSections
{
    if (_favoriteList.count > 0)
    {
        NSInteger maximumItemCount = CPListTemplate.maximumItemCount;

        NSMutableArray<CPListItem *> *listItems = [NSMutableArray new];
        __weak __typeof(self) weakSelf = self;
        for (OAFavoriteItem *favoriteItem in _favoriteList)
        {
            if (listItems.count >= maximumItemCount)
                break;

            CPListItem *listItem = [[CPListItem alloc] initWithText:[favoriteItem getDisplayName]
                                                         detailText:[self calculateDistanceToItem:favoriteItem]
                                                              image:[favoriteItem getCompositeIcon]
                                                     accessoryImage:nil
                                                      accessoryType:CPListItemAccessoryTypeDisclosureIndicator];
            listItem.userInfo = favoriteItem;
            listItem.handler = ^(id <CPSelectableListItem> item, dispatch_block_t completionBlock) {
                [weakSelf onItemSelected:item completionHandler:completionBlock];
            };
            [listItems addObject:listItem];
        }
        return @[[[CPListSection alloc] initWithItems:listItems header:nil sectionIndexTitle:nil]];
    }
    else
    {
        return [self generateSingleItemSectionWithTitle:OALocalizedString(@"favorites_empty")];
    }
}

- (NSString *)calculateDistanceToItem:(OAFavoriteItem *)item
{
    CLLocation *location = _referenceLocation ?: OsmAndApp.instance.locationServices.lastKnownLocation;
    return location ? [OAOsmAndFormatter getFormattedDistance:[self distanceToItem:item from:location]] : nil;
}

- (double)distanceToItem:(OAFavoriteItem *)item from:(CLLocation *)location
{
    const auto& favoritePosition31 = item.favorite->getPosition31();
    const auto favoriteLon = OsmAnd::Utilities::get31LongitudeX(favoritePosition31.x);
    const auto favoriteLat = OsmAnd::Utilities::get31LatitudeY(favoritePosition31.y);
    return OsmAnd::Utilities::distance(location.coordinate.longitude, location.coordinate.latitude, favoriteLon, favoriteLat);
}

- (void)onItemSelected:(id<CPSelectableListItem>)item completionHandler:(dispatch_block_t)completionBlock
{
    OAFavoriteItem *favoritePoint = item.userInfo;
    if (!favoritePoint)
    {
        if (completionBlock)
            completionBlock();
        return;
    }
    OAPointDescription *historyName = [[OAPointDescription alloc] initWithType:POINT_TYPE_FAVORITE name:[favoritePoint getDisplayName]];
    [self startNavigationGivenLocation:[[CLLocation alloc] initWithLatitude:favoritePoint.getLatitude longitude:favoritePoint.getLongitude] historyName:historyName];
    [self safePopToRootTemplateAnimated:YES];

    if (completionBlock)
        completionBlock();
}

@end
