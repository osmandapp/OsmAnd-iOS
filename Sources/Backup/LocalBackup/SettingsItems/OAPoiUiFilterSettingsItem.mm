//
//  OAPoiUiFilterSettingsItem.mm
//  OsmAnd
//
//  Created by Anna Bibyk on 19.11.2020.
//  Copyright © 2020 OsmAnd. All rights reserved.
//

#import "OAPoiUiFilterSettingsItem.h"
#import "OAAppSettings.h"
#import "OsmAndApp.h"
#import "OAPOIHelper.h"
#import "OAPOIFiltersHelper.h"
#import "OAQuickSearchHelper.h"
#import "OAPOICategory.h"
#import "OAPOIType.h"
#import "Localization.h"

#define kNAME_KEY @"name"
#define kFILTER_ID_KEY @"filterId"
#define kACCEPTED_TYPES_KEY @"acceptedTypes"
#define kFILTER_BY_NAME @"filterByName"

#define APPROXIMATE_POI_UI_FILTER_SIZE_BYTES 500

static NSString * const kTopIndexTagKey = @"topIndexTag";
static NSString * const kTopIndexValueKey = @"topIndexValue";

@interface OAPoiUiFilterSettingsItem()

@property (nonatomic) NSMutableArray<OAPOIUIFilter *> *items;
@property (nonatomic) NSMutableArray<OAPOIUIFilter *> *appliedItems;
@property (nonatomic) NSMutableArray<OAAvoidRoadInfo *> *existingItems;

@end

@implementation OAPoiUiFilterSettingsItem
{
    OAPOIHelper *_helper;
    OAPOIFiltersHelper *_filtersHelper;
}

@dynamic items, appliedItems, existingItems;

- (void) initialization
{
    [super initialization];

    _helper = [OAPOIHelper sharedInstance];
    _filtersHelper = [OAPOIFiltersHelper sharedInstance];
    self.existingItems = [_filtersHelper getUserDefinedPoiFilters:NO].mutableCopy;
}

- (EOASettingsItemType) type
{
    return EOASettingsItemTypePoiUIFilters;
}

- (long)localModifiedTime
{
    return [_filtersHelper getLastModifiedTime];
}

- (void)setLocalModifiedTime:(long)localModifiedTime
{
    [_filtersHelper setLastModifiedTime:localModifiedTime];
}

- (NSString *)getPublicName
{
    return OALocalizedString(@"poi_dialog_poi_type");
}

- (void) apply
{
    NSArray<OAPOIUIFilter *> *newItems = [self getNewItems];
    if (newItems.count > 0 || self.duplicateItems.count > 0)
    {
        self.appliedItems = [NSMutableArray arrayWithArray:newItems];
        for (OAPOIUIFilter *duplicate in self.duplicateItems)
            [self.appliedItems addObject:self.shouldReplace ? duplicate : [self renameItem:duplicate]];
        
        for (OAPOIUIFilter *filter in self.appliedItems)
            [_filtersHelper createPoiFilter:filter];

        [[OAQuickSearchHelper instance] refreshCustomPoiFilters];
    }
}

- (BOOL) isDuplicate:(OAPOIUIFilter *)item
{
    NSString *savedName = item.name;
    for (OAPOIUIFilter *filter in self.existingItems)
        if ([filter.name isEqualToString:savedName])
            return YES;

    return NO;
}

- (OAPOIUIFilter *) renameItem:(OAPOIUIFilter *)item
{
    int number = 0;
    while (true)
    {
        number++;
        OAPOIUIFilter *renamedItem = [[OAPOIUIFilter alloc] initWithFilter:item name:[NSString stringWithFormat:@"%@_%d", item.name, number] filterId:[NSString stringWithFormat:@"%@_%d", item.filterId, number]];
        if (![self isDuplicate:renamedItem])
            return renamedItem;
    }
}

- (NSString *) name
{
    return @"poi_ui_filters";
}

- (void)deleteItem:(OAPOIUIFilter *)item
{
    [_filtersHelper removePoiFilter:item];
}

- (BOOL) shouldReadOnCollecting
{
    return YES;
}

- (long)getEstimatedItemSize:(id)item
{
    return APPROXIMATE_POI_UI_FILTER_SIZE_BYTES;
}

- (OASettingsItemReader *) getReader
{
    return [self getJsonReader];
}

- (OASettingsItemWriter *)getWriter
{
    return [self getJsonWriter];
}

- (void) readItemsFromJson:(id)json error:(NSError * _Nullable __autoreleasing *)error
{
    NSArray* itemsJson = [json mutableArrayValueForKey:@"items"];
    if (itemsJson.count == 0)
        return;
    
    for (id object in itemsJson)
    {
        if (![object isKindOfClass:NSDictionary.class])
            continue;

        NSString *name = object[kNAME_KEY];
        NSString *filterId = object[kFILTER_ID_KEY];
        id acceptedTypes = object[kACCEPTED_TYPES_KEY];
        NSString *filterByName = object[kFILTER_BY_NAME];

        NSData *acceptedTypesData = [acceptedTypes isKindOfClass:NSString.class]
            ? [(NSString *)acceptedTypes dataUsingEncoding:NSUTF8StringEncoding]
            : nil;
        id parsedAcceptedTypes = acceptedTypesData
            ? [NSJSONSerialization JSONObjectWithData:acceptedTypesData options:0 error:nil]
            : nil;
        if (![parsedAcceptedTypes isKindOfClass:NSDictionary.class])
            continue;

        NSMapTable<OAPOICategory *, NSMutableSet<NSString *> *> *acceptedTypesDone = [NSMapTable strongToStrongObjectsMapTable];
        [(NSDictionary *)parsedAcceptedTypes enumerateKeysAndObjectsUsingBlock:^(id key, id value, BOOL *stop) {
            if (![key isKindOfClass:NSString.class])
                return;

            OAPOICategory *a = [_helper getPoiCategoryByName:key];
            if (!a)
                return;

            if ([value isKindOfClass:NSNull.class])
            {
                [acceptedTypesDone setObject:[OAPOIBaseType nullSet] forKey:a];
            }
            else if ([value isKindOfClass:NSArray.class])
            {
                NSMutableSet<NSString *> *subtypes = [NSMutableSet setWithCapacity:((NSArray *)value).count];
                for (id entry in (NSArray *)value)
                {
                    if ([entry isKindOfClass:NSString.class])
                        [subtypes addObject:entry];
                }
                [acceptedTypesDone setObject:subtypes forKey:a];
            }
        }];

        OAPOIUIFilter *filter = [[OAPOIUIFilter alloc] initWithName:name filterId:filterId acceptedTypes:acceptedTypesDone];
        [filter setFilterByName:filterByName];
        [filter setTopIndexFilterWithTag:object[kTopIndexTagKey] value:object[kTopIndexValueKey]];
        [self.items addObject:filter];
    }
}

- (void) writeItemsToJson:(id)json
{
    NSMutableArray *jsonArray = [NSMutableArray array];
    if (self.items.count > 0)
    {
        for (OAPOIUIFilter *filter in self.items)
        {
            NSMutableDictionary *jsonObject = [NSMutableDictionary dictionary];
            jsonObject[kNAME_KEY] = filter.name;
            jsonObject[kFILTER_ID_KEY] = filter.filterId;
            NSMapTable<OAPOICategory *, NSMutableSet<NSString *> *> *acceptedTypes = [filter getAcceptedTypes];
            NSMutableDictionary<NSString *, NSArray *> *acceptedTypesDictionary = [NSMutableDictionary dictionary];
            for(OAPOICategory *category in acceptedTypes)
            {
                NSMutableSet<NSString *> *poiTypes = [acceptedTypes objectForKey:category];
                if (poiTypes.count == 0)
                {
                    poiTypes = [NSMutableSet<NSString *> new];
                    for(OAPOIType *poiType in category.poiTypes)
                    {
                        [poiTypes addObject:poiType.name];
                    }
                }
                acceptedTypesDictionary[category.name] = poiTypes.allObjects;
            }
            NSData *acceptedTypesData = [NSJSONSerialization dataWithJSONObject:acceptedTypesDictionary options:0 error:nil];
            NSString *acceptedTypesValue = [[NSString alloc] initWithData:acceptedTypesData encoding:NSUTF8StringEncoding];
            jsonObject[kACCEPTED_TYPES_KEY] = acceptedTypesValue;
            jsonObject[kFILTER_BY_NAME] = filter.filterByName;
            OATopIndexFilter *topIndexFilter = filter.additionalFilter;
            if (topIndexFilter)
            {
                jsonObject[kTopIndexTagKey] = [topIndexFilter getTag];
                jsonObject[kTopIndexValueKey] = [topIndexFilter getValue];
            }
            [jsonArray addObject:jsonObject];
        }
        json[@"items"] = jsonArray;
    }
}

@end
