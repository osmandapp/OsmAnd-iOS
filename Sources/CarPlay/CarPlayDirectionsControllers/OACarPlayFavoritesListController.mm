//
//  OACarPlayFavoritesListController.mm
//  OsmAnd Maps
//
//  Created by Paul on 12.02.2021.
//  Copyright © 2021 OsmAnd. All rights reserved.
//

#import "OACarPlayFavoritesListController.h"
#import "OACarPlayFavoriteResultListController.h"
#import "OAFavoritesHelper.h"
#import "OAFavoriteItem.h"
#import "OAPointDescription.h"
#import "OAOsmAndFormatter.h"
#import "OALocationServices.h"
#import "OAMapUtils.h"
#import "OsmAndApp.h"
#import "OAColors.h"
#import "Localization.h"
#import <CarPlay/CarPlay.h>
#import "GeneratedAssetSymbols.h"

@implementation OACarPlayFavoritesListController
{
    __weak CPListItem *_nearestItem;
    OACarPlayFavoriteResultListController *_favoriteResultController;
}

- (NSString *)screenTitle
{
    return OALocalizedString(@"favorites_item");
}

- (NSArray<CPListSection *> *) generateSections
{
    NSArray<OAFavoriteGroup *> *favoriteGroups = [OAFavoritesHelper favoriteGroups];
    if (favoriteGroups.count > 0)
    {
        NSMutableArray<CPListItem *> *listItems = [NSMutableArray new];
        __weak __typeof(self) weakSelf = self;
        void (^selectionHandler)(id<CPSelectableListItem>, dispatch_block_t) = ^(id<CPSelectableListItem> item, dispatch_block_t completionBlock) {
            [weakSelf onItemSelected:item completionHandler:completionBlock];
        };
        NSMutableArray<OAFavoriteItem *> *lastModifiedList = [NSMutableArray new];
        [favoriteGroups enumerateObjectsUsingBlock:^(OAFavoriteGroup * _Nonnull group, NSUInteger idx, BOOL * _Nonnull stop) {
            // Copy: sorting or trimming group.points itself would drop favorites on the next save
            NSMutableArray<OAFavoriteItem *> *points = [group.points mutableCopy];
            [self sortFavoriteItems:points];
            if (points.count > CPListTemplate.maximumItemCount)
                [points removeObjectsInRange:NSMakeRange(CPListTemplate.maximumItemCount, points.count - CPListTemplate.maximumItemCount)];

            CPListItem *listItem = [[CPListItem alloc] initWithText:[OAFavoriteGroup getDisplayName:group.name]
                                                         detailText:[NSString stringWithFormat:OALocalizedString(@"ltr_or_rtl_combine_via_space"),
                                                                                               OALocalizedString(@"points_count"),
                                                                                               @(points.count).stringValue]
                                                              image:[OAUtilities tintImageWithColor:[UIImage imageNamed:ACImageNameIcCustomFolder]
                                                                                              color:group.color]
                                                     accessoryImage:nil
                                                      accessoryType:CPListItemAccessoryTypeDisclosureIndicator];
            listItem.userInfo = points;
            listItem.handler = selectionHandler;
            [listItems addObject:listItem];
            [lastModifiedList addObjectsFromArray:points];
        }];
        CPListItem *homeItem = [self createHomeItem];
        CPListItem *nearestItem = [self nearestListItemWithItems:OAFavoritesHelper.getFavoriteItems];
        _nearestItem = nearestItem;
        NSInteger maximumItemCount = CPListTemplate.maximumItemCount;
        NSInteger maximumFolderCount = MAX(0, maximumItemCount - 1 - (homeItem ? 1 : 0) - (nearestItem ? 1 : 0));
        if (listItems.count > maximumFolderCount)
            [listItems removeObjectsInRange:NSMakeRange(maximumFolderCount, listItems.count - maximumFolderCount)];

        [self sortFavoriteItems:lastModifiedList];
        if (lastModifiedList.count > maximumItemCount)
            [lastModifiedList removeObjectsInRange:NSMakeRange(maximumItemCount, lastModifiedList.count - maximumItemCount)];
        CPListItem *lastModifiedItem = [[CPListItem alloc] initWithText:OALocalizedString(@"sort_last_modified")
                                                             detailText:@(lastModifiedList.count).stringValue
                                                                  image:[OAUtilities tintImageWithColor:[UIImage imageNamed:ACImageNameIcCustomHistory]
                                                                                                  color:UIColorFromRGB(color_primary_purple)]
                                                         accessoryImage:nil
                                                          accessoryType:CPListItemAccessoryTypeDisclosureIndicator];
        lastModifiedItem.userInfo = lastModifiedList;
        lastModifiedItem.handler = selectionHandler;
        [listItems insertObject:lastModifiedItem atIndex:0];
        if (homeItem)
            [listItems insertObject:homeItem atIndex:0];
        if (nearestItem)
        {
            nearestItem.handler = selectionHandler;
            [listItems insertObject:nearestItem atIndex:0];
        }

        return @[[[CPListSection alloc] initWithItems:listItems header:nil sectionIndexTitle:nil]];
    }
    else
    {
        return [self generateSingleItemSectionWithTitle:OALocalizedString(@"favorites_empty")];
    }
}

- (nullable CPListItem *)createHomeItem
{
    OAFavoriteItem *home = [OAFavoritesHelper getSpecialPoint:OASpecialPointType.HOME];
    if (!home)
        return nil;

    NSString *distance = nil;
    CLLocation *location = OsmAndApp.instance.locationServices.lastKnownLocation;
    if (location)
        distance = [OAOsmAndFormatter getFormattedDistance:[OAMapUtils getDistance:location.coordinate second:CLLocationCoordinate2DMake([home getLatitude], [home getLongitude])]];
    CPListItem *homeItem = [[CPListItem alloc] initWithText:[home getDisplayName]
                                                 detailText:distance
                                                      image:[home getCompositeIcon]
                                             accessoryImage:nil
                                              accessoryType:CPListItemAccessoryTypeNone];
    __weak __typeof(self) weakSelf = self;
    homeItem.handler = ^(id <CPSelectableListItem> item, dispatch_block_t completionBlock) {
        OAPointDescription *historyName = [[OAPointDescription alloc] initWithType:POINT_TYPE_FAVORITE name:[home getDisplayName]];
        [weakSelf startNavigationGivenLocation:[[CLLocation alloc] initWithLatitude:[home getLatitude] longitude:[home getLongitude]] historyName:historyName];
        [weakSelf safePopToRootTemplateAnimated:YES];
        if (completionBlock)
            completionBlock();
    };
    return homeItem;
}

- (void)sortFavoriteItems:(NSMutableArray<OAFavoriteItem *> *)favoriteItems
{
    [favoriteItems sortUsingComparator:^NSComparisonResult(OAFavoriteItem *i1, OAFavoriteItem *i2) {
        NSDate *date1 = [i1 getTimestamp];
        NSDate *date2 = [i2 getTimestamp];
        NSTimeInterval lastTime1 = date1 ? date1.timeIntervalSince1970 : 0;
        NSTimeInterval lastTime2 = date2 ? date2.timeIntervalSince1970 : 0;
        return (lastTime1 < lastTime2) ? NSOrderedDescending : ((lastTime1 == lastTime2) ? NSOrderedSame : NSOrderedAscending);
    }];
}

- (void)onItemSelected:(id<CPSelectableListItem>)item completionHandler:(dispatch_block_t)completionBlock
{
    NSString *folderName = item.text;
    NSArray<OAFavoriteItem *> *favoriteList = item.userInfo;
    CLLocation *location = item == _nearestItem ? OsmAndApp.instance.locationServices.lastKnownLocation : nil;
    if (!favoriteList || (item == _nearestItem && !location))
    {
        if (completionBlock)
            completionBlock();
        return;
    }
    _favoriteResultController = [[OACarPlayFavoriteResultListController alloc] initWithInterfaceController:self.interfaceController
                                                                                                folderName:folderName
                                                                                              favoriteList:favoriteList
                                                                                         nearestToLocation:location];
    [_favoriteResultController present];

    if (completionBlock)
        completionBlock();
}

@end
