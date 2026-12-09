//
//  OAQuickSearchListItem.m
//  OsmAnd
//
//  Created by Alexey Kulish on 28/01/2017.
//  Copyright © 2017 OsmAnd. All rights reserved.
//

#import "OAQuickSearchListItem.h"
#import "OASearchResult.h"
#import "OASearchResult+cpp.h"
#import "OASearchPhrase.h"
#import "OASearchSettings.h"
#import "Localization.h"
#import "OAUtilities.h"
#import "OAHistoryItem.h"
#import <CoreLocation/CoreLocation.h>
#import "OsmAndApp.h"
#import "OAPOIBaseType.h"
#import "OAPOIType.h"
#import "OAPOIFilter.h"
#import "OAPOICategory.h"
#import "OAPOI.h"
#import "OACustomSearchPoiFilter.h"
#import "OAWorldRegion.h"
#import "OAStreet.h"
#import "OADefaultFavorite.h"
#import "OAPointDescription.h"
#import "OAOsmAndFormatter.h"
#import "OAPOIUIFilter.h"
#import "OAPOIFiltersHelper.h"
#import "OATopIndexFilter.h"
#import "OAFavoriteItem.h"
#import "OAFavoritesHelper.h"
#import "OsmAndSharedWrapper.h"
#import "OsmAnd_Maps-Swift.h"
#import "OAResourcesUIHelper.h"

#include <OsmAndCore/Data/Address.h>
#include <OsmAndCore/Data/Street.h>
#include <OsmAndCore/Data/StreetGroup.h>
#include <OsmAndCore/IFavoriteLocation.h>
#import "GeneratedAssetSymbols.h"

@implementation OAQuickSearchListItem
{
    OASearchResult *_searchResult;
    OADistanceDirection *_distanceDirection;
}

- (instancetype)initWithSearchResult:(OASearchResult *)searchResult
{
    self = [super init];
    if (self)
    {
        _searchResult = searchResult;
        if (searchResult.location)
            _distanceDirection = [[OADistanceDirection alloc] initWithLatitude:searchResult.location.coordinate.latitude longitude:searchResult.location.coordinate.longitude];
    }
    return self;
}

- (EOAQuickSearchListItemType) getType
{
    return SEARCH_RESULT;
}

- (OASearchResult *) getSearchResult
{
    return _searchResult;
}

+ (NSString *) getName:(OASearchResult *)searchResult
{
    switch (searchResult.objectType)
    {
        case EOAObjectTypeStreet:
        {
            if ([searchResult.localeName hasSuffix:@")"])
            {
                int i = [searchResult.localeName indexOf:@"("];
                if (i > 0)
                    return [[searchResult.localeName substringToIndex:i] trim];
            }
            break;
        }
        case EOAObjectTypeStreetIntersection:
        {
            if (searchResult.localeRelatedObjectName.length > 0)
                return [NSString stringWithFormat:@"%@ - %@", searchResult.localeName, searchResult.localeRelatedObjectName];
            
            break;
        }
        case EOAObjectTypeRecentObj:
        {
            OAHistoryItem *historyItem = (OAHistoryItem *) searchResult.object;
            return historyItem.name.length > 0 ? historyItem.name : historyItem.typeName;
        }
        case EOAObjectTypeLocation:
        {
            CLLocation *location = searchResult.location;
            return [OAPointDescription getLocationNamePlain:location.coordinate.latitude lon:location.coordinate.longitude];
        }
        case EOAObjectTypePoi:
        {
            if (![searchResult.object isKindOfClass:OAPOI.class])
                break;

            OAPOI *poi = (OAPOI *) searchResult.object;
            OASearchSettings *settings = [searchResult.requiredSearchPhrase getSettings];
            NSString *name = poi.nameFromType ? nil : [poi getName:[settings getLang] transliterate:[settings isTransliterate]];
            if ([poi isRouteTrack])
            {
                NSString *ref = [poi getRef];
                if (!NSStringIsEmpty(ref) && ![ref isEqualToString:name])
                    return NSStringIsBlank(name) ? ref : [NSString stringWithFormat:@"%@ (%@)", name, ref];
                return NSStringIsEmpty(name) ? [poi getAdditionalInfo:ROUTE_ID] : name;
            }
            return !NSStringIsEmpty(name) ? name : [poi getSubTypeStr];
        }
        case EOAObjectTypeIndexItem:
        {
            OARepositoryResourceItem *resourceItem = (OARepositoryResourceItem *)searchResult.relatedObject;
            return resourceItem.title;
        }
        case EOAObjectTypeGpxTrack:
        {
            NSString *title = searchResult.localeName.stringByDeletingPathExtension;
            return [[title stringByReplacingOccurrencesOfString:@"/" withString:@" • "] trim];
        }
        default:
        {
            return searchResult.localeName;
        }
    }
    return searchResult.localeName;
}

- (NSString *) getName
{
    return [self.class getName:_searchResult];
}

+ (NSString *) getIconName:(OASearchResult *)searchResult
{
    switch (searchResult.objectType)
    {
        case EOAObjectTypeSuggestion:
            return ACImageNameIcCustomSearch;
        case EOAObjectTypeLocation:
        case EOAObjectTypePartialLocation:
        {
            return ACImageNameIcActionWorldGlobe;
        }
        case EOAObjectTypeCity:
        case EOAObjectTypeVillage:
        case EOAObjectTypePostcode:
        case EOAObjectTypeStreet:
        case EOAObjectTypeHouse:
        case EOAObjectTypeBoundary:
        {
            return [((OAAddress *)searchResult.object) iconName];
        }
        case EOAObjectTypeStreetIntersection:
        {
            return ACImageNameIcCustomIntersection;
        }
        case EOAObjectTypePoiType:
        {
            if ([searchResult.object isKindOfClass:OAPOIBaseType.class])
            {
                NSString *iconName = [OAPOIUIFilter getPoiTypeIconName:(OAPOIBaseType *) searchResult.object];
                if ((!iconName || iconName.length == 0) && [searchResult.object isKindOfClass:OAPOIType.class])
                    iconName = ((OAPOIBaseType *) searchResult.object).iconName;
                if (!iconName || iconName.length == 0)
                    iconName = [@"mx_" stringByAppendingString:@"craft_default"];
                return iconName;
            }
            else if ([searchResult.object isKindOfClass:OACustomSearchPoiFilter.class])
            {
                OACustomSearchPoiFilter *searchPoiFilter = (OACustomSearchPoiFilter *) searchResult.object;
                OAPOIUIFilter *filter = [[OAPOIFiltersHelper sharedInstance] getFilterById:[searchPoiFilter getFilterId]];
                NSString *iconName;
                if (filter)
                    iconName = [OAPOIUIFilter getCustomFilterIconName:filter];
                return iconName && iconName.length > 0 ? iconName : ACImageNameIcCustomSearch;
            }
            else if ([searchResult.object isKindOfClass:OATopIndexFilter.class])
            {
                return [((OATopIndexFilter *)searchResult.object) getIconResource];
            }
            return ACImageNameIcCustomSearch;
        }
        case EOAObjectTypePoi:
        {
            OAPOI *amenity = (OAPOI *) searchResult.object;
            NSString *iconName = [amenity iconName];
            if (!iconName)
                iconName = [@"mx_" stringByAppendingString:@"craft_default"];
            return iconName;
        }
        case EOAObjectTypeGpxTrack:
        {
            return ACImageNameIcCustomTrip;
        }
        case EOAObjectTypeFavorite:
        {
            auto favorite = std::const_pointer_cast<OsmAnd::IFavoriteLocation>(searchResult.favorite);
            OAFavoriteItem *favItem = [[OAFavoriteItem alloc] initWithFavorite:favorite];
            return [favItem getIcon];
        }
        case EOAObjectTypeFavoriteGroup:
        {
            return ACImageNameIcCustomFavorites;
        }
        case EOAObjectTypeRegion:
        {
            return ACImageNameIcWorldGlobeDark;
        }
        case EOAObjectTypeRecentObj:
        {
            OAHistoryItem *entry = (OAHistoryItem *) searchResult.object;
            if (entry.iconName && entry.iconName.length > 0)
                return entry.hType == OAHistoryTypeParking ? ACImageNameIcParkingPinSmall : entry.iconName;

            OAPointDescription *name = [[OAPointDescription alloc] initWithType:[entry getPointDescriptionType]
                                                                       typeName:entry.typeName
                                                                           name:entry.name];
            if (name)
            {
                if (name.iconName && name.iconName.length > 0)
                    return name.iconName;
                else
                    return [self getItemIcon:name];
            }
            else
            {
                return ACImageNameIcCustomMarker;
            }
        }
        case EOAObjectTypeWpt:
        {
            OASWptPt *wpt = (OASWptPt *) searchResult.object;
            return [wpt getIconName];
        }
        case EOAObjectTypeIndexItem:
        {
            return ACImageNameIcCustomMap;
        }
        default:
            return nil;
    }
}

+ (NSString *)getItemIcon:(OAPointDescription *)pd
{
    if ([pd isFavorite])
        return ACImageNameIcCustomFavorites;
    else if ([pd isLocation])
        return ACImageNameIcCustomLocationMarker;
    else if ([pd isPoi])
        return ACImageNameIcCustomInfo;
    else if ([pd isGpxFile] || [pd isGpxPoint])
        return ACImageNameIcCustomTrip;
    else if ([pd isWpt])
        return ACImageNameIcCustomMarker;
//    else if ([pd isAudioNote])
//        iconId = R.drawable.ic_type_audio;
//    else if (pd.isVideoNote())
//        iconId = R.drawable.ic_type_video;
//    else if (pd.isPhotoNote())
//        iconId = R.drawable.ic_type_img;
    else
        return ACImageNameIcActionStreetName;
}

+ (NSString *) getPoiTypeName:(OASearchResult *)searchResult withAddress:(BOOL)withAddress
{
    NSString *result = @"";
    OAPOI *poi = (OAPOI *) searchResult.object;
    
    NSString *typeName = [poi getMainSubtypeStr];
    NSString *alternateName = searchResult.alternateName;
    NSString *address = withAddress ? searchResult.addressName : nil;
    NSString *city = withAddress ? poi.cityName : nil;
    NSString *distance = @"";
    
    if ([poi isRouteTrack])
    {
        typeName = [poi getRouteActivityType];
        distance = [OAPOIHelper.sharedInstance getAmenityDistanceFormatted:poi];
    }

    result = typeName;
    if (!NSStringIsEmpty(distance))
        result = [result stringByAppendingFormat:@" • %@", distance];
    
    if (!NSStringIsEmpty(alternateName))
        result = [result stringByAppendingFormat:@" • %@", alternateName];
    else if (!NSStringIsEmpty(address))
        result = [result stringByAppendingFormat:@" • %@", address];
    else if (!NSStringIsEmpty(city))
        result = [result stringByAppendingFormat:@" • %@", city];
    
    return [[self.class getName:searchResult] isEqualToString:result] ? @"" : result;
}

+ (NSString *) getPoiTypeNameWithoutAddress:(OASearchResult *)searchResult
{
    return [self getPoiTypeName:searchResult withAddress:NO];
}

+ (NSString *) getTypeName:(OASearchResult *)searchResult
{
    switch (searchResult.objectType)
    {
        case EOAObjectTypeSuggestion:
            return @"";
        case EOAObjectTypeCity:
        case EOAObjectTypeBoundary:
        {
            OACity *city = (OACity *)searchResult.object;
            return [OACity getLocalizedTypeStr:city.type];
        }
        case EOAObjectTypePostcode:
        {
            return OALocalizedString(@"postcode");
        }
        case EOAObjectTypeVillage:
        {
            OACity *city = (OACity *)searchResult.object;
            if (searchResult.localeRelatedObjectName.length > 0)
            {
                if (searchResult.distRelatedObjectName > 0)
                {
                    return [NSString stringWithFormat:@"%@ • %@ %@ %@", [OACity getLocalizedTypeStr:city.type], [OAOsmAndFormatter getFormattedDistance:(float) searchResult.distRelatedObjectName], OALocalizedString(@"shared_string_from"), searchResult.localeRelatedObjectName];
                }
                else
                {
                    return [NSString stringWithFormat:@"%@, %@", [OACity getLocalizedTypeStr:city.type], searchResult.localeRelatedObjectName];
                }
            }
            else
            {
                return [OACity getLocalizedTypeStr:city.type];
            }
        }
        case EOAObjectTypeStreet:
        {
            NSMutableString *streetBuilder = [NSMutableString string];
            if ([searchResult.localeName hasSuffix:@")"])
            {
                int i = [searchResult.localeName indexOf:@"("];
                if (i > 0)
                    [streetBuilder appendString:[searchResult.localeName substringWithRange:NSMakeRange(i + 1, searchResult.localeName.length - (i + 1) - 1)]];
            }
            if (searchResult.localeRelatedObjectName.length > 0)
            {
                if (streetBuilder.length > 0) {
                    [streetBuilder appendString:@", "];
                }
                [streetBuilder appendString:searchResult.localeRelatedObjectName];
            }
            return [NSString stringWithString:streetBuilder];
        }
        case EOAObjectTypeHouse:
        {
            if (searchResult.relatedObject)
            {
                OAStreet *relatedStreet = (OAStreet *)searchResult.relatedObject;
                if (relatedStreet.city)
                    return [NSString stringWithFormat:@"%@, %@", searchResult.localeRelatedObjectName, [relatedStreet.city getName:[[searchResult.requiredSearchPhrase getSettings] getLang] transliterate:[[searchResult.requiredSearchPhrase getSettings] isTransliterate]]];
                else
                    return searchResult.localeRelatedObjectName;
            }
            return @"";
        }
        case EOAObjectTypeStreetIntersection:
        {
            OAStreet *street = (OAStreet *)searchResult.object;
            if (street.city)
                return [street.city getName:[[searchResult.requiredSearchPhrase getSettings] getLang] transliterate:[[searchResult.requiredSearchPhrase getSettings] isTransliterate]];

            return @"";
        }
        case EOAObjectTypePoiType:
        {
            NSString *res = @"";
            if ([searchResult.object isKindOfClass:[OAPOIBaseType class]])
            {
                OAPOIBaseType *abstractPoiType = (OAPOIBaseType *) searchResult.object;
                if ([abstractPoiType isKindOfClass:[OAPOICategory class]])
                {
                    res = @"";
                }
                else if ([abstractPoiType isKindOfClass:[OAPOIFilter class]])
                {
                    OAPOIFilter *poiFilter = (OAPOIFilter *) abstractPoiType;
                    res = poiFilter.category ? poiFilter.category.nameLocalized : @"";
                }
                else if ([abstractPoiType isKindOfClass:[OAPOIType class]])
                {
                    OAPOIType *poiType = (OAPOIType *) abstractPoiType;
                    res = poiType.parentType ? poiType.parentType.nameLocalized : nil;
                    if (!res)
                        res = poiType.category ? poiType.category.nameLocalized : nil;

                    if (!res)
                        res = @"";
                }
                else
                {
                    res = @"";
                }
            }
            else if ([searchResult.object isKindOfClass:[OACustomSearchPoiFilter class]])
            {
                res = [((OACustomSearchPoiFilter *) searchResult.object) getName];
            }
            return res;
        }
        case EOAObjectTypePoi:
        {
            return [self getPoiTypeName:searchResult withAddress:YES];
        }
        case EOAObjectTypeLocation:
        {
            CLLocation *location = searchResult.location;
            if ([searchResult.object isKindOfClass:CLLocation.class])
                location = (CLLocation *) searchResult.object;
            
            if (!searchResult.localeRelatedObjectName)
            {
                OAWorldRegion *region = [[OsmAndApp instance].worldRegion findAtLat:location.coordinate.latitude lon:location.coordinate.longitude];
                searchResult.localeRelatedObjectName = !region ? @"" : region.localizedName;
            }
            return searchResult.localeRelatedObjectName;
        }
        case EOAObjectTypeFavorite:
        {
            const auto& fav = searchResult.favorite;
            return [OAFavoriteGroup getDisplayName: fav->getGroup().toNSString()];
        }
        case EOAObjectTypeRegion:
        {
            //BinaryMapIndexReader binaryMapIndexReader = (BinaryMapIndexReader) searchResult.object;
            //System.out.println(binaryMapIndexReader.getFile().getAbsolutePath() + " " + binaryMapIndexReader.getCountryName());
            break;
        }
        case EOAObjectTypeRecentObj:
        {
            OAHistoryItem *item = (OAHistoryItem *) searchResult.object;
            return item.typeName && item.name ? item.typeName : OALocalizedString(@"shared_string_history");
        }
        case EOAObjectTypeFavoriteGroup:
            return OALocalizedString(@"shared_string_favorites");
        case EOAObjectTypeWpt:
        {
            return searchResult.localeRelatedObjectName;
        }
        case EOAObjectTypeGpxTrack:
        {
            OASGpxDataItem *dataItem = (OASGpxDataItem *)searchResult.relatedObject;
            if (dataItem)
            {
                return [OAGPXUIHelper getGPXStatisticStringForGpxDataItem:dataItem showLastModifiedTime:YES];
            }
            return @"";
        }
        case EOAObjectTypeIndexItem:
        {
            NSString *name = @"";
            OARepositoryResourceItem *resourceItem = (OARepositoryResourceItem *)searchResult.relatedObject;
            if (resourceItem && resourceItem.sizePkg > 0)
            {
                OAResourceSwiftItem *mapItem = [[OAResourceSwiftItem alloc] initWithItem:resourceItem];
                
                name = [NSString stringWithFormat:@"%@  •  %@", [mapItem formatedSizePkg], [mapItem type]];
                
                NSString *dateString = [resourceItem getDate];
                if (dateString != nil)
                {
                    name = [name stringByAppendingFormat:@"  •  %@", dateString];
                }
            }
            return name;
        }
        case EOAObjectTypeUnknownNameFilter:
        {
            break;
        }
        default:
            break;
            
    }
    return [OAObjectType toString:searchResult.objectType];
}

+ (OAHistoryItem *)historyItem:(OASearchResult *)searchResult
{
    OAHistoryItem *item = [[OAHistoryItem alloc] init];
    item.name = [self getName:searchResult];
    item.latitude = searchResult.location.coordinate.latitude;
    item.longitude = searchResult.location.coordinate.longitude;
    item.date = [NSDate date];
    item.iconName = [self getIconName:searchResult];
    item.typeName = [self getTypeName:searchResult];
    item.hType = [self historyType:searchResult.objectType];

    if ([searchResult.object isKindOfClass:OAHistoryItem.class])
    {
        OAHistoryItem *historyItem = (OAHistoryItem *) searchResult.object;
        item.hType = historyItem.hType;
        [item fillMissingMetadataFrom:historyItem];
        return item;
    }

    if (searchResult.objectType != EOAObjectTypeUndefined)
        item.objectType = [OAObjectType toString:searchResult.objectType];
    if ([searchResult.object isKindOfClass:OACity.class])
        item.cityType = [[OACity getTypeStr:((OACity *) searchResult.object).type] uppercaseString];
    item.displayName = searchResult.localeName;
    item.address = searchResult.addressName;
    item.relatedObjectName = searchResult.localeRelatedObjectName;
    item.alternateName = searchResult.alternateName;
    if (searchResult.objectType == EOAObjectTypeLocation && item.address.length == 0)
        item.address = searchResult.localeRelatedObjectName;

    if ([searchResult.object isKindOfClass:OAPOI.class])
    {
        OAPOI *poi = (OAPOI *) searchResult.object;
        item.objectType = [OAObjectType toString:EOAObjectTypePoi];
        NSString *displayName = [OAPOIHelper.sharedInstance getPoiStringWithoutType:poi];
        if (displayName.length > 0)
            item.displayName = displayName;
        NSString *typeName = poi.type ? [poi getSubTypeStr] : poi.subType;
        if (typeName.length > 0)
            item.typeName = typeName;
        item.poiCategoryKey = poi.type.category.name;
        item.poiSubtypeKey = poi.subType;
        item.openingHours = poi.openingHours;
        item.photoUrl = poi.wikiIconUrl;
        if ([poi isValidObfId])
            item.osmId = @(poi.obfId);
    }
    return item;
}

+ (OAHistoryItem *)categoryHistoryItem:(OASearchResult *)searchResult
{
    OAHistoryItem *item = [[OAHistoryItem alloc] init];
    if ([searchResult.object isKindOfClass:OAPOIBaseType.class])
    {
        item.hType = OAHistoryTypePoiType;
        item.name = ((OAPOIBaseType *) searchResult.object).name;
    }
    else if ([searchResult.object isKindOfClass:OAPOIUIFilter.class])
    {
        item.hType = OAHistoryTypePoiFilter;
        item.name = ((OAPOIUIFilter *) searchResult.object).filterId;
    }
    if (item.name.length == 0)
        return nil;

    item.date = [NSDate date];
    item.iconName = [self getIconName:searchResult];
    return item;
}

+ (OAHistoryItem *)trackHistoryItem:(OASearchResult *)searchResult
{
    if (![searchResult.relatedObject isKindOfClass:OASGpxDataItem.class])
        return nil;

    NSString *path = ((OASGpxDataItem *) searchResult.relatedObject).gpxFilePath;
    if (path.length == 0)
        return nil;

    OAHistoryItem *item = [[OAHistoryItem alloc] init];
    item.hType = OAHistoryTypeGpxFile;
    item.name = path;
    item.date = [NSDate date];
    item.iconName = ACImageNameIcCustomTrip;
    return item;
}

+ (OAHistoryType)historyType:(EOAObjectType)objectType
{
    switch (objectType)
    {
        case EOAObjectTypePoi:
            return OAHistoryTypePOI;
        case EOAObjectTypeFavorite:
            return OAHistoryTypeFavorite;
        case EOAObjectTypeWpt:
            return OAHistoryTypeWpt;
        case EOAObjectTypeLocation:
            return OAHistoryTypeLocation;
        case EOAObjectTypeCity:
        case EOAObjectTypeVillage:
        case EOAObjectTypePostcode:
        case EOAObjectTypeStreet:
        case EOAObjectTypeHouse:
        case EOAObjectTypeStreetIntersection:
            return OAHistoryTypeAddress;
        default:
            return OAHistoryTypeUnknown;
    }
}

- (OADistanceDirection *) getEvaluatedDistanceDirection:(BOOL)decelerating
{
    if (_distanceDirection)
        [_distanceDirection evaluateDistanceDirection:decelerating];
    
    return _distanceDirection;
}

- (void) setMapCenterCoordinate:(CLLocationCoordinate2D)mapCenterCoordinate
{
    if (_distanceDirection)
        [_distanceDirection setMapCenterCoordinate:mapCenterCoordinate];
}

- (void) resetMapCenterSearch
{
    if (_distanceDirection)
        [_distanceDirection resetMapCenterSearch];
}

- (BOOL)isEqual:(id)other
{
    if (other == self) {
        return YES;
    } if (![self isKindOfClass:[other class]]) {
        return NO;
    } else {
        OAQuickSearchListItem *item = (OAQuickSearchListItem *)other;
        return [_searchResult.localeName isEqualToString:item.getSearchResult.localeName];
    }
}

- (NSUInteger)hash {
    return _searchResult.localeName.hash;
}

@end
