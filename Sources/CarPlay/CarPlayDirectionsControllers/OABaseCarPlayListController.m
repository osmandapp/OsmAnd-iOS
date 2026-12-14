//
//  OABaseCarPlayListController.m
//  OsmAnd Maps
//
//  Created by Paul on 20.02.2021.
//  Copyright © 2021 OsmAnd. All rights reserved.
//

#import "OABaseCarPlayListController.h"

#import "GeneratedAssetSymbols.h"
#import "Localization.h"
#import "OAColors.h"
#import "OAAutoObserverProxy.h"
#import "OAObservable.h"
#import "OALocationServices.h"
#import "OsmAndApp.h"
#import <CarPlay/CarPlay.h>

@implementation OABaseCarPlayListController
{
    BOOL _templateDismissed;
    NSArray<OAAutoObserverProxy *> *_locationObservers;
    CPListItem *_nearestItem;
    NSArray<CPListItem *> *_rootItems;
    BOOL _showsNearest;
}


- (NSString *) screenTitle
{
    return @""; // Override
}

- (void) present
{
    _templateDismissed = NO;
    _listTemplate = [[CPListTemplate alloc] initWithTitle:self.screenTitle sections:[self generateSections]];
    id delegate = self.interfaceController.delegate;
    if ([delegate conformsToProtocol:@protocol(OACarPlayListLifecycleDelegate)])
        [(id<OACarPlayListLifecycleDelegate>)delegate registerListController:self];
    [self safePushTemplate:_listTemplate animated:YES];
}

- (NSArray<CPListSection *> *) generateSections
{
    return @[]; // Override
}

- (void) updateSections:(NSArray<CPListSection *> *)sections
{
    if (!_templateDismissed)
        [_listTemplate updateSections:sections];
}

- (NSArray<CPListSection *> *)sectionsWithRootItems:(NSArray<CPListItem *> *)rootItems
                                       nearestItems:(NSArray *)nearestItems
                                   selectionHandler:(void (^)(id<CPSelectableListItem>, CLLocation *))selectionHandler
{
    if (_templateDismissed)
        return @[];

    NSUInteger limit = CPListTemplate.maximumItemCount;
    _rootItems = [rootItems copy];
    _nearestItem = [[CPListItem alloc] initWithText:OALocalizedString(@"shared_string_nearest")
                                         detailText:@(MIN(nearestItems.count, limit)).stringValue
                                              image:[OAUtilities tintImageWithColor:[UIImage imageNamed:ACImageNameIcCustomNearby]
                                                                             color:UIColorFromRGB(color_primary_purple)]
                                     accessoryImage:nil
                                      accessoryType:CPListItemAccessoryTypeDisclosureIndicator];
    _nearestItem.userInfo = nearestItems;
    __weak __typeof(self) weakSelf = self;
    _nearestItem.handler = ^(id<CPSelectableListItem> item, dispatch_block_t completion) {
        CLLocation *location = [weakSelf locationForNearest];
        if (location)
            selectionHandler(item, location);
        else
            [weakSelf updateNearestVisibility];

        completion();
    };
    OsmAndAppInstance app = OsmAndApp.instance;
    OALocationServices *services = app.locationServices;
    if (!_locationObservers && services)
    {
        NSMutableArray<OAAutoObserverProxy *> *observers = [NSMutableArray array];
        for (OAObservable *observable in @[services.updateLocationObserver, services.stateObservable, services.statusObservable, app.simulateRoutingObservable])
            [observers addObject:[[OAAutoObserverProxy alloc] initWith:self withHandler:@selector(onLocationUpdate) andObserve:observable]];
        _locationObservers = observers;
    }
    return [self rootSectionsWithLocationAvailable:[self locationForNearest] != nil];
}

- (CLLocation *)locationForNearest
{
    return OsmAndApp.instance.locationServices.currentLocationForNearest;
}

- (NSArray<CPListSection *> *)rootSectionsWithLocationAvailable:(BOOL)available
{
    _showsNearest = available;
    NSMutableArray<CPListItem *> *items = [_rootItems mutableCopy];
    if (available)
        [items insertObject:_nearestItem atIndex:0];

    NSUInteger limit = CPListTemplate.maximumItemCount;
    if (items.count > limit && limit > 1)
    {
        NSRange overflowRange = NSMakeRange(limit - 1, items.count - (limit - 1));
        NSArray<CPListItem *> *overflowItems = [items subarrayWithRange:overflowRange];
        [items removeObjectsInRange:overflowRange];
        [items addObject:[self moreItemForItems:overflowItems]];
    }
    return @[[[CPListSection alloc] initWithItems:items header:nil sectionIndexTitle:nil]];
}

- (CPListItem *)moreItemForItems:(NSArray<CPListItem *> *)items
{
    NSString *title = OALocalizedString(@"carplay_more");
    CPListItem *moreItem = [[CPListItem alloc] initWithText:title
                                               detailText:nil
                                                    image:nil
                                           accessoryImage:nil
                                            accessoryType:CPListItemAccessoryTypeDisclosureIndicator];
    __weak __typeof(self) weakSelf = self;
    moreItem.handler = ^(id<CPSelectableListItem> item, dispatch_block_t completion) {
        CPListTemplate *listTemplate = [[CPListTemplate alloc] initWithTitle:title sections:@[]];
        [weakSelf updateOverflowTemplate:listTemplate items:items offset:0];
        [weakSelf safePushTemplate:listTemplate animated:YES];
        completion();
    };
    return moreItem;
}

- (void)updateOverflowTemplate:(CPListTemplate *)listTemplate items:(NSArray<CPListItem *> *)items offset:(NSUInteger)offset
{
    NSUInteger limit = CPListTemplate.maximumItemCount;
    NSUInteger count = MIN(items.count - offset, limit);
    NSArray<CPListItem *> *pageItems = [items subarrayWithRange:NSMakeRange(offset, count)];
    [listTemplate updateSections:@[[[CPListSection alloc] initWithItems:pageItems header:nil sectionIndexTitle:nil]]];

    NSMutableArray<CPBarButton *> *buttons = [NSMutableArray array];
    __weak __typeof(self) weakSelf = self;
    __weak CPListTemplate *weakTemplate = listTemplate;
    if (offset > 0)
    {
        NSUInteger previousOffset = offset - MIN(offset, limit);
        CPBarButton *previous = [[CPBarButton alloc] initWithTitle:OALocalizedString(@"shared_string_previous") handler:^(CPBarButton *button) {
            [weakSelf updateOverflowTemplate:weakTemplate items:items offset:previousOffset];
        }];
        [buttons addObject:previous];
    }
    if (count > 0 && offset + count < items.count)
    {
        NSUInteger nextOffset = offset + count;
        CPBarButton *next = [[CPBarButton alloc] initWithTitle:OALocalizedString(@"shared_string_next") handler:^(CPBarButton *button) {
            [weakSelf updateOverflowTemplate:weakTemplate items:items offset:nextOffset];
        }];
        [buttons addObject:next];
    }
    listTemplate.trailingNavigationBarButtons = buttons;
}

- (void)onLocationUpdate
{
    dispatch_async(dispatch_get_main_queue(), ^{
        [self updateNearestVisibility];
    });
}

- (void)updateNearestVisibility
{
    BOOL available = [self locationForNearest] != nil;
    if (_locationObservers && available != _showsNearest)
        [self updateSections:[self rootSectionsWithLocationAvailable:available]];
}

- (void)dismissTemplate
{
    if (_templateDismissed)
        return;
    _templateDismissed = YES;
    _locationObservers = nil;
    _nearestItem = nil;
    _rootItems = nil;
    [self onTemplateDismissed];
}

- (void)onTemplateDismissed
{
}

@end
