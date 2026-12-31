//
//  OANavRouteLineColorAction.mm
//  OsmAnd
//
//  Copyright © 2026 OsmAnd. All rights reserved.
//

#import "OANavRouteLineColorAction.h"
#import "OAAppSettings.h"
#import "OAColoringType.h"
#import "OAMapLayers.h"
#import "OAMapPanelViewController.h"
#import "OAMapViewController.h"
#import "OAQuickActionSelectionBottomSheetViewController.h"
#import "OARootViewController.h"
#import "OARouteCalculationResult.h"
#import "OARouteLayer.h"
#import "OARouteStatisticsHelper.h"
#import "OARoutingHelper.h"
#import "OASwitchTableViewCell.h"
#import "OAButtonTableViewCell.h"
#import "OATitleDescrDraggableCell.h"
#import "OAUtilities.h"
#import "Localization.h"
#import "OsmAndSharedWrapper.h"
#import "OsmAnd_Maps-Swift.h"
#import "GeneratedAssetSymbols.h"

static NSString * const kRouteLineColors = @"route_line_colors";

static QuickActionType *TYPE;

@implementation OANavRouteLineColorAction

- (instancetype)init
{
    return [super initWithActionType:self.class.getQuickActionType];
}

+ (void)initialize
{
    if (self != OANavRouteLineColorAction.class)
        return;
    TYPE = [[[[[[QuickActionType alloc] initWithId:EOAQuickActionIdsNavRouteLineColorActionId
                                          stringId:@"nav.route.line.color"
                                                cl:self.class]
               name:OALocalizedString(@"quick_action_route_line_color")]
              nameAction:OALocalizedString(@"shared_string_change")]
             iconName:ACImageNameIcCustomAppearanceOutlined]
            category:QuickActionTypeCategoryNavigation];
}

+ (QuickActionType *)getQuickActionType
{
    return TYPE;
}

+ (NSDictionary *)itemWithType:(OAColoringType *)type attribute:(NSString *)attribute
{
    return @{
        @"title": attribute ? OALocalizedString([attribute stringByAppendingString:@"_name"]) : type.title,
        @"value": attribute ?: type.name,
        @"icon": type.iconName
    };
}

+ (NSArray<NSDictionary *> *)availableItems
{
    NSMutableArray<NSDictionary *> *items = [NSMutableArray array];
    for (OAColoringType *type in [OAColoringType getRouteColoringTypes])
    {
        if (![type isCustomColor] && ![type isRouteInfoAttribute])
            [items addObject:[self itemWithType:type attribute:nil]];
    }
    for (NSString *attribute in [OARouteStatisticsHelper getRouteStatisticAttrsNames:YES])
        [items addObject:[self itemWithType:OAColoringType.ATTRIBUTE attribute:attribute]];
    return items;
}

- (NSDictionary *)getColoringItem:(NSString *)key
{
    if ([key hasPrefix:ROUTE_INFO_PREFIX])
        return [self.class itemWithType:OAColoringType.ATTRIBUTE attribute:key];
    for (OAColoringType *type in [OAColoringType getRouteColoringTypes])
    {
        if (![type isRouteInfoAttribute] && [type.name isEqualToString:key])
            return [self.class itemWithType:type attribute:nil];
    }
    return nil;
}

- (void)execute
{
    if ([self loadListFromParams].count == 0)
    {
        [self showToast:OALocalizedString(@"quick_action_need_to_add_item_to_list")];
        return;
    }
    if ([self.getParams[kDialog] boolValue])
    {
        [[[OAQuickActionSelectionBottomSheetViewController alloc] initWithAction:self type:EOAQASelectionTypeRouteLineColor] show];
        return;
    }
    NSString *nextItem = [self nextSelectedItem];
    if (nextItem)
        [self executeWithParams:@[nextItem]];
    else
        [self showToast:OALocalizedString(@"quick_action_route_line_color_unavailable")];
}

- (void)executeWithParams:(NSArray<NSString *> *)params
{
    NSString *key = params.firstObject;
    NSDictionary *item = key ? [self getColoringItem:key] : nil;
    if (!item)
        return;

    OAAppSettings *settings = [OAAppSettings sharedManager];
    OAApplicationMode *appMode = [[OARoutingHelper sharedInstance] getAppMode];
    OAColoringType *type = [OAColoringType getRouteColoringTypeByName:key];
    if ([type isGradient])
        [settings.routeGradientPalette set:[self paletteNameForType:type] mode:appMode];
    [settings.routeInfoAttribute set:[type isRouteInfoAttribute] ? key : nil mode:appMode];
    [settings.routeColoringType set:type mode:appMode];

    OAMapViewController *mapViewController = [OARootViewController instance].mapPanel.mapViewController;
    [mapViewController runWithRenderSync:^{
        [mapViewController.mapLayers.routeMapLayer refreshRoute];
    }];

    [self showToast:[self isAvailable:key]
        ? [NSString stringWithFormat:OALocalizedString(@"ltr_or_rtl_combine_via_colon"), OALocalizedString(@"quick_action_route_line_color"), item[@"title"]]
        : OALocalizedString(@"quick_action_route_line_color_unavailable")];
}

- (NSString *)paletteNameForType:(OAColoringType *)type
{
    OASGradientPaletteCategory *category = [[type toGradientScaleType] toPaletteCategory];
    OASPaletteItemGradient *palette = [[GradientPaletteHelper shared] paletteItemsWithCategory:category sortMode:OASPaletteSortMode.lastUsedTime].firstObject;
    if (!palette || palette.lastUsedTime <= 0)
        palette = [[GradientPaletteHelper shared] defaultPaletteItemWithCategory:category];
    return palette.id ?: [OASPaletteConstants shared].DEFAULT_NAME;
}

- (BOOL)isAvailable:(NSString *)key
{
    OAColoringType *type = [OAColoringType getRouteColoringTypeByName:key];
    if (![type isAvailableInSubscription])
        return NO;
    OARoutingHelper *routingHelper = [OARoutingHelper sharedInstance];
    return ![routingHelper isRouteCalculated]
        || [type isAvailableForDrawingRoute:[routingHelper getRoute] attributeName:[type isRouteInfoAttribute] ? key : nil];
}

- (NSString *)selectedItem
{
    OAAppSettings *settings = [OAAppSettings sharedManager];
    OAApplicationMode *appMode = [[OARoutingHelper sharedInstance] getAppMode];
    return [[settings.routeColoringType get:appMode] getName:[settings.routeInfoAttribute get:appMode]];
}

- (NSString *)nextSelectedItem
{
    NSArray<NSString *> *items = [self loadListFromParams];
    NSString *selectedItem = [self selectedItem];
    NSUInteger index = selectedItem ? [items indexOfObject:selectedItem] : NSNotFound;
    NSUInteger start = index == NSNotFound ? 0 : index + 1;
    for (NSUInteger i = 0; i < items.count; i++)
    {
        NSString *item = items[(start + i) % items.count];
        if ([self isAvailable:item])
            return item;
    }
    return nil;
}

- (NSArray *)loadListFromParams
{
    NSMutableArray<NSString *> *items = [NSMutableArray array];
    for (NSString *key in self.getParams[kRouteLineColors])
    {
        if ([self getColoringItem:key])
            [items addObject:key];
    }
    return items;
}

- (OrderedDictionary *)getUIModel
{
    MutableOrderedDictionary *data = [[MutableOrderedDictionary alloc] init];
    [data setObject:@[@{
                          @"type" : [OASwitchTableViewCell getCellIdentifier],
                          @"key" : kDialog,
                          @"title" : OALocalizedString(@"quick_action_interim_dialog"),
                          @"value" : @([self.getParams[kDialog] boolValue]),
                          },
                      @{
                          @"footer" : OALocalizedString(@"quick_action_dialog_descr")
                          }] forKey:OALocalizedString(@"quick_action_dialog")];

    NSMutableArray *rows = [NSMutableArray array];
    for (NSString *key in [self loadListFromParams])
    {
        NSDictionary *item = [self getColoringItem:key];
        [rows addObject:@{
            @"type" : [OATitleDescrDraggableCell getCellIdentifier],
            @"title" : item[@"title"],
            @"value" : key,
            @"img" : item[@"icon"]
        }];
    }
    [rows addObject:@{
        @"type" : [OAButtonTableViewCell getCellIdentifier],
        @"title" : OALocalizedString(@"shared_string_add"),
        @"target" : @"addRouteLineColor"
    }];
    [data setObject:rows forKey:[self getDescrTitle]];
    return data;
}

- (BOOL)fillParams:(NSDictionary *)model
{
    NSMutableDictionary *params = [NSMutableDictionary dictionaryWithDictionary:self.getParams];
    NSMutableArray<NSString *> *items = [NSMutableArray array];
    for (NSArray *rows in model.allValues)
    {
        for (NSDictionary *item in rows)
        {
            if ([item[@"key"] isEqualToString:kDialog])
                params[kDialog] = item[@"value"];
            else if ([item[@"type"] isEqualToString:[OATitleDescrDraggableCell getCellIdentifier]])
                [items addObject:item[@"value"]];
        }
    }
    params[kRouteLineColors] = items;
    [self setParams:params];
    return items.count > 0;
}

- (NSString *)getTitle:(NSArray *)filters
{
    NSMutableArray<NSString *> *titles = [NSMutableArray array];
    for (NSString *filter in filters)
        [titles addObject:[self getColoringItem:filter][@"title"] ?: filter];
    return [super getTitle:titles];
}

- (NSString *)getDescrTitle
{
    return OALocalizedString(@"quick_action_route_line_color");
}

- (NSString *)getListKey
{
    return kRouteLineColors;
}

- (void)showToast:(NSString *)text
{
    [OAUtilities showToast:text details:nil duration:4 inView:[OARootViewController instance].view];
}

@end
