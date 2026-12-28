//
//  OAPOI.m
//  OsmAnd
//
//  Created by Alexey Kulish on 19/03/15.
//  Copyright (c) 2015 OsmAnd. All rights reserved.
//

#import "OAPOI.h"
#import "OAPOIType.h"
#import "OAPOICategory.h"
#import "OAAppSettings.h"
#import "OAPOIHelper.h"
#import "OAPOIHelper+cpp.h"
#import "OAGPXDocumentPrimitives.h"
#import "OARenderedObject.h"
#import "OARenderedObject+cpp.h"
#import "OsmAnd_Maps-Swift.h"
#import "OsmAndSharedWrapper.h"

NSString * const TYPE = @"type";
NSString * const POI_NAME = @"name";
NSString * const COLLAPSABLE_PREFIX = @"collapsable_";
NSString * const SEPARATOR = @";";
NSString * const ALT_NAME_WITH_LANG_PREFIX = @"alt_name:";

NSString * const URL_TAG = @"url";
NSString * const WEBSITE_TAG = @"website";
NSString * const PHONE_TAG = @"phone";
NSString * const MOBILE_TAG = @"mobile";
NSString * const BRAND_TAG = @"brand";
NSString * const OPERATOR_TAG = @"operator";
NSString * const DESCRIPTION_TAG = @"description";
NSString * const ROUTE_TAG = @"route";
NSString * const OPENING_HOURS_TAG = @"opening_hours";
NSString * const CHECK_DATE_TAG = @"check_date";
NSString * const CHECK_DATE_OPENING_HOURS_TAG = @"check_date_opening_hours";
NSString * const XMAS_OPENING_HOURS_TAG = @"xmas_opening_hours";
NSString * const XMAS_DAY_DATE_TAG = @"xmas_day_date";
NSString * const POPULATION_TAG = @"population";
NSString * const WIDTH_TAG = @"width";
NSString * const HEIGHT_TAG = @"height";
NSString * const DISTANCE_TAG = @"distance";
NSString * const SERVICE_TIMES_TAG = @"service_times";
NSString * const COLLECTION_TIMES_TAG = @"collection_times";
NSString * const CONTENT_TAG = @"content";
NSString * const CUISINE_TAG = @"cuisine";
NSString * const WIKIDATA_TAG = @"wikidata";
NSString * const WIKIMEDIA_COMMONS_TAG = @"wikimedia_commons";
NSString * const WIKIPEDIA_TAG = @"wikipedia";
NSString * const WIKI_PHOTO_TAG = @"wiki_photo";
NSString * const MAPILLARY_TAG = @"mapillary";
NSString * const DISH_TAG = @"dish";
NSString * const POI_REF = @"ref";
NSString * const OSM_DELETE_VALUE = @"delete";
NSString * const OSM_DELETE_TAG = @"osmand_change";
NSString * const OSM_ACCESS_PRIVATE_VALUE = @"private";
NSString * const OSM_ACCESS_PRIVATE_TAG = @"access_private";
NSString * const IMAGE_TITLE = @"image_title";
NSString * const IS_PART = @"is_part";
NSString * const IS_PARENT_OF = @"is_parent_of";
NSString * const IS_AGGR_PART = @"is_aggr_part";
NSString * const CONTENT_JSON = @"json";
NSString * const ROUTE_ID = @"route_id";
NSString * const ROUTE_SOURCE = @"route_source";
NSString * const ROUTE_NAME = @"route_name";
NSString * const COLOR_TAG = @"color";
NSString * const LANG_YES = @"lang_yes";
NSString * const GPX_ICON = @"gpx_icon";
NSString * const POITYPE = @"type";
NSString * const SUBTYPE = @"subtype";
NSString * const AMENITY_NAME = @"name";
NSString * const ROUTES = @"routes";
NSString * const ROUTE_ARTICLE = @"route_article";
NSString * const ROUTE_PREFIX = @"route_";
NSString * const ROUTE_TRACK = @"route_track";
NSString * const ROUTES_PREFIX= @"routes_";
NSString * const ROUTE_TRACK_POINT = @"route_track_point";
NSString * const ROUTE_BBOX_RADIUS = @"route_bbox_radius";
NSString * const ROUTE_MEMBERS_IDS = @"route_members_ids";
NSString * const TRAVEL_EVO_TAG = @"travel_elo";
NSString * const SHORT_DESCRIPTION_TAG = @"short_description";
NSString * const WIKI_PHOTO = @"wiki_photo";

static NSArray<NSString *> *const HIDDEN_EXTENSIONS = @[
    COLOR_NAME_EXTENSION_KEY,
    ICON_NAME_EXTENSION_KEY,
    BACKGROUND_TYPE_EXTENSION_KEY,
    PROFILE_TYPE_EXTENSION_KEY,
    ADDRESS_EXTENSION_KEY,
    [NSString stringWithFormat:@"%@%@", AMENITY_PREFIX, AMENITY_NAME],
    [NSString stringWithFormat:@"%@%@", AMENITY_PREFIX, TYPE],
    [NSString stringWithFormat:@"%@%@", AMENITY_PREFIX, SUBTYPE]
];

static NSArray<NSString *> *const HIDING_EXTENSIONS_AMENITY_TAGS = @[
    PHONE_TAG,
    WEBSITE_TAG
];

@implementation OAPOIRoutePoint

@end

@implementation OAPOI
{
    NSMutableSet<NSString *> *_contentLocales;
    int _travelElo;
    NSString *_sharedDisplayName;
    NSDictionary<NSString *, NSString *> *_sharedDisplayNames;
    OrderedDictionary<NSString *, NSString *> *_sharedContentKeys;
}

@synthesize localizedContent = _localizedContent;

- (nullable NSString *)getTransliterationRegion
{
    return self.regionName;
}

- (void)attachSharedAmenity:(OASAmenity *)amenity contentKeys:(OrderedDictionary<NSString *, NSString *> *)contentKeys
{
    _sharedAmenity = amenity;
    _sharedContentKeys = contentKeys;
    if (contentKeys)
        _localizedContent = nil;
    _sharedDisplayName = [self.name copy];
    _sharedDisplayNames = [self.localizedNames copy];
}

- (nullable NSString *)articleContentForLanguage:(NSString *)language
{
    @synchronized (self)
    {
        OrderedDictionary<NSString *, NSString *> *content = _sharedContentKeys ?: _localizedContent;
        if (content.count == 0)
            return nil;

        // The deferred dictionary holds original tag keys. Once edited, use the actual values.
        auto readArticle = [&](NSString *entry) -> NSString * {
            NSString *text = entry && _sharedContentKeys ? [_sharedAmenity getAdditionalInfoKey:entry] : entry;
            return text.length ? text : nil;
        };
        NSString *preferred = language.lowercaseString;
        NSString *text = preferred.length ? readArticle(content[preferred]) : nil;
        if (!text)
            text = readArticle(content[@""]);
        if (!text && ![preferred isEqualToString:@"en"])
            text = readArticle(content[@"en"]);

        for (NSUInteger i = 0; !text && i < content.count; i++)
        {
            NSString *key = [content keyAtIndex:i];
            if (key.length && ![key isEqualToString:preferred] && ![key isEqualToString:@"en"])
                text = readArticle([content objectAtIndex:i]);
        }
        return text;
    }
}

- (MutableOrderedDictionary<NSString *, NSString *> *)localizedContent
{
    @synchronized (self)
    {
        if (_sharedContentKeys)
        {
            _localizedContent = [[MutableOrderedDictionary alloc] initWithCapacity:_sharedContentKeys.count];
            for (NSString *lang in _sharedContentKeys)
            {
                NSString *value = [_sharedAmenity getAdditionalInfoKey:_sharedContentKeys[lang]];
                if (value)
                    _localizedContent[lang] = value;
            }
            _sharedContentKeys = nil;
        }
        return _localizedContent;
    }
}

- (void)setLocalizedContent:(MutableOrderedDictionary<NSString *, NSString *> *)content
{
    @synchronized (self)
    {
        _sharedContentKeys = nil;
        _localizedContent = content;
    }
}

- (void)copyLocalizedContentToSharedAmenity:(OASAmenity *)amenity
{
    @synchronized (self)
    {
        // Once exposed, the mutable dictionary is authoritative, including edits and removals.
        for (NSString *lang in _sharedContentKeys ?: _localizedContent)
        {
            NSString *tag = lang.length ? [@"content:" stringByAppendingString:lang] : CONTENT_TAG;
            if (_sharedContentKeys)
                [amenity doCopyAdditionalInfoAmenity:_sharedAmenity sourceTag:_sharedContentKeys[lang] targetTag:tag];
            else
                [amenity setAdditionalInfoTag:tag value:_localizedContent[lang]];
        }
    }
}

- (void)copyNamesToSharedAmenity:(OASAmenity *)amenity
{
    NSString *name = self.name;
    NSMutableDictionary<NSString *, NSString *> *names = [self.localizedNames mutableCopy];
    if (_sharedAmenity)
    {
        if (name == _sharedDisplayName || [name isEqualToString:_sharedDisplayName])
            name = [_sharedAmenity getName];
        names = [[_sharedAmenity getNamesMapIncludeEn:YES] mutableCopy];
        NSMutableSet<NSString *> *sourceLanguages = [NSMutableSet set];
        for (NSString *sourceKey in names.allKeys)
        {
            NSString *lang = OANormalizeLocalizedNameKey(QString::fromNSString(sourceKey)).toNSString();
            [sourceLanguages addObject:lang];
            NSString *value = self.localizedNames[lang];
            if (!value)
                [names removeObjectForKey:sourceKey];
            else if (![value isEqualToString:_sharedDisplayNames[lang]])
                names[sourceKey] = value;
        }
        for (NSString *lang in self.localizedNames)
        {
            NSString *value = self.localizedNames[lang];
            if (![sourceLanguages containsObject:lang] && ![value isEqualToString:_sharedDisplayNames[lang]])
                names[lang] = value;
        }
    }
    NSString *englishName = names[@"en"];
    for (NSString *key in names.allKeys)
    {
        if (OANormalizeLocalizedNameKey(QString::fromNSString(key)) == QStringLiteral("en"))
        {
            if (!englishName)
                englishName = names[key];
            [names removeObjectForKey:key];
        }
    }
    [amenity setNameName:name];
    [amenity setEnNameEnName:englishName];
    [amenity setNamesName:names];
}

-(void)setType:(OAPOIType *)type
{
    _type = type;
    _type.parent = self;
}

- (UIImage *)icon
{
    NSString *subwayRegion = [self getAdditionalInfo:@"subway_region"];
    if (subwayRegion.length > 0)
    {
        // not every subway region has its own logo
        UIImage *subwayIcon = [UIImage svgImageNamed:[NSString stringWithFormat:@"map-icons-svg/c_mx_subway_%@", subwayRegion]];
        if (subwayIcon)
            return subwayIcon;
    }
    if (_mapIconName.length > 0 && ![_mapIconName containsString:@"_small"])
        return [UIImage mapSvgImageNamed:[NSString stringWithFormat:@"mx_%@", _mapIconName]];

    NSString *iconTagIconName = [self iconTagIconName];
    return iconTagIconName ? [UIImage mapSvgImageNamed:iconTagIconName] : [_type icon];
}

- (NSString *)iconName
{
    if (_mapIconName && _mapIconName.length > 0)
        return [NSString stringWithFormat:@"mx_%@", _mapIconName];

    return [self iconTagIconName] ?: [_type iconName];
}

// the same icon as the POI has on the map
- (nullable NSString *)iconTagIconName
{
    if (_type.iconTags.count == 0 && _type.iconConditions.count == 0)
        return nil;

    NSString *iconName = [[OAPOIHelper sharedInstance] getIconTagIconName:_type hasValue:^BOOL(NSString *key) {
        return [self getAdditionalInfo:key].length > 0;
    }];
    return iconName && [OAUtilities hasMapImage:iconName] ? iconName : nil;
}

- (NSString *)gpxIcon
{
    return _values[@"gpx_icon"];
}

-(void)setValues:(MutableOrderedDictionary *)values
{
    _values = values;
    [self processValues];
}

- (BOOL)hasOpeningHours
{
    return _openingHours.length > 0;
}

- (void) processValues
{
    if (self.values)
    {
        NSString __block *_prefLang = [OAAppSettings sharedManager].settingPrefMapLanguage.get;
        MutableOrderedDictionary __block *content = [MutableOrderedDictionary new];
        NSString __block *descFieldLoc;
        if (_prefLang)
            descFieldLoc = [@"description:" stringByAppendingString:_prefLang];

        [self.values enumerateKeysAndObjectsUsingBlock:^(NSString *key, NSString *value, BOOL * _Nonnull stop)
        {
            if ([key hasPrefix:@"content"])
            {
                NSString *loc;
                if (key.length > 8)
                    loc = [[key substringFromIndex:8] lowercaseString];
                else
                    loc = @"";
                
                [content setObject:value forKey:loc];
            }
            
            if (_prefLang && !self.nameLocalized)
            {
                NSString *langTag = [NSString stringWithFormat:@"%@%@", @"name:", _prefLang];
                if ([key isEqualToString:langTag])
                {
                    self.nameLocalized = value;
                }
            }
            
            if ([key hasPrefix:@"description"] && !self.desc)
            {
                self.desc = value;
            }
            if (descFieldLoc && [key isEqualToString:descFieldLoc])
            {
                self.desc = value;
            }
            
            if ([key isEqualToString:@"opening_hours"])
            {
                self.openingHours = value;
            }
            
        }];
     
        self.localizedContent = content;
    }
}

- (BOOL)isClosed
{
    NSString *val = _values[OSM_DELETE_TAG];
    return val && [val isEqualToString:OSM_DELETE_VALUE];
}

- (BOOL)isPrivateAccess
{
    NSString *val = _values[OSM_ACCESS_PRIVATE_TAG];
    return val && [val isEqualToString:OSM_ACCESS_PRIVATE_VALUE];
}

- (BOOL)isRouteTrack
{
    if (!_subType)
    {
        return NO;
    }
    else
    {
        BOOL hasRouteTrackSubtype = [_subType hasPrefix:ROUTES_PREFIX] || [_subType containsString:[@";" stringByAppendingString:ROUTES_PREFIX]] || [_subType isEqualToString:ROUTE_TRACK];
        BOOL hasGeometry = _values && _values[ROUTE_BBOX_RADIUS];
        return hasRouteTrackSubtype && hasGeometry && !NSStringIsEmpty([self getRouteId]);
    }
    return NO;
}

- (BOOL)isRoutePoint
{
    return _subType && ([_subType isEqualToString:ROUTE_TRACK_POINT] || [_subType isEqualToString:ROUTE_ARTICLE_POINT]);
}

- (BOOL)isSuperRoute
{
    return _values[ROUTE_MEMBERS_IDS];
}

- (NSSet<NSString *> *)getSupportedContentLocales
{
    if (_contentLocales)
    {
        return [_contentLocales copy];
    }
    else
    {
        NSMutableSet<NSString *> *supported = [NSMutableSet new];
        [supported addObjectsFromArray:[self getNames:CONTENT_TAG defTag:@"en"]];
        [supported addObjectsFromArray:[self getNames:DESCRIPTION_TAG defTag:@"en"]];
        [supported addObjectsFromArray:[self getNames:@"wiki_lang" defTag:@"en"]];
        return [supported copy];
    }
}

- (void) updateContentLocales:(NSSet<NSString *> *)locales
{
    if (!_contentLocales)
        _contentLocales = [NSMutableSet new];
    [_contentLocales addObjectsFromArray:[locales allObjects]];
}

- (NSArray<NSString *> *)getNames:(NSString *)tag defTag:(NSString *)defTag
{
    NSMutableArray<NSString *> *l = [NSMutableArray new];
    for (NSString *nm in _values.allKeys)
    {
        if ([nm hasPrefix:[NSString stringWithFormat:@"%@:", tag]])
            [l addObject:[nm substringFromIndex:tag.length + 1]];
        else if ([nm isEqualToString:tag])
            [l addObject:defTag];
    }
    return l;
}

- (NSString *)getName:(NSString *)lang
{
    return [self getName:lang transliterate:NO];
}

- (NSDictionary<NSString *, NSString *> *)getNamesMap:(BOOL)includeEn
{
    if ((!includeEn || !self.name || self.name.length == 0) && (!self.localizedNames || self.localizedNames.count == 0))
    {
        return [NSDictionary dictionary];
    }
    else
    {
        NSMutableDictionary *mp = [NSMutableDictionary dictionary];
        if (self.localizedNames || self.localizedNames.count != 0)
        {
            for (NSString *key in self.localizedNames.allKeys)
                mp[key] = self.localizedNames[key];
        }
        
        if (includeEn && self.enName.length > 0)
            mp[@"en"] = self.enName;
        
        return mp;
    }
}

- (NSDictionary<NSString *, NSString *> *)getAltNamesMap
{
    NSMutableDictionary *names = [NSMutableDictionary dictionary];
    for (NSString *nm in [self getAdditionalInfoKeys])
    {
        NSString *name = [self getAdditionalInfo][nm];
        if ([nm hasPrefix:ALT_NAME_WITH_LANG_PREFIX])
        {
            NSString *key = [nm substringFromIndex:ALT_NAME_WITH_LANG_PREFIX.length];
            names[key] = name;
        }
    }
    return names;
}

- (NSString *)getContentLanguage:(NSString *)tag lang:(nullable NSString *)lang defLang:(NSString *)defLang
{
    if (lang)
    {
        NSString *translateName = [self getAdditionalInfo][[NSString stringWithFormat:@"%@:%@", tag, lang]];
        if (translateName && translateName.length > 0)
            return translateName;
    }
    NSString *plainContent = [self getAdditionalInfo][tag];
    if (plainContent && plainContent.length > 0)
        return defLang;

    NSString *enName = [self getAdditionalInfo][[tag stringByAppendingString:@":en"]];
    if (enName && enName.length > 0)
        return @"en";

    NSInteger maxLen = 0;
    NSString *lng = defLang;
    for (NSString *nm in [self getAdditionalInfo].allKeys)
    {
        if ([nm hasPrefix:[NSString stringWithFormat:@"%@:", tag]])
        {
            NSString *key = [nm substringFromIndex:tag.length + 1];
            NSString *cnt = [self getAdditionalInfo][[NSString stringWithFormat:@"%@:%@", tag, key]];
            if (cnt && cnt.length > 0  && cnt.length > maxLen)
            {
                maxLen = cnt.length;
                lng = key;
            }
        }
    }
    return lng;
}

- (NSString *)getStrictTagContent:(NSString *)tag lang:(NSString *)lang
{
    if (lang)
    {
        NSString *translateName = [self getAdditionalInfo][[NSString stringWithFormat:@"%@:%@", tag, lang]];
        if (translateName && translateName.length > 0)
            return translateName;
    }
    NSString *plainName = [self getAdditionalInfo][tag];
    if (plainName && plainName.length > 0)
        return plainName;

    NSString *enName = [self getAdditionalInfo][[NSString stringWithFormat:@"%@:en", tag]];
    if (enName && enName.length > 0)
        return enName;

    return nil;
}

- (NSString *)getTagContent:(NSString *)tag
{
    return [self getTagContent:tag lang:nil];
}

- (NSString *)getTagContent:(NSString *)tag lang:(NSString *)lang
{
    NSString *translateName = [self getStrictTagContent:tag lang:lang];
    if (translateName)
        return translateName;

    for (NSString *nm in [self getAdditionalInfo].allKeys)
    {
        if ([nm hasPrefix:[NSString stringWithFormat:@"%@:", tag]])
            return [self getAdditionalInfo][nm];
    }
    return nil;
}

- (NSString *)getLocalizedContent:(NSString *)tag lang:(NSString *)lang
{
    OrderedDictionary<NSString *, NSString *> *content = self.localizedContent;
    NSString *prefix = [tag stringByAppendingString:@":"];
    if (lang.length && ![lang isEqualToString:@"en"])
    {
        NSString *result = content[[prefix stringByAppendingString:lang]];
        if (result.length)
            return result;
    }
    NSString *english = content[[prefix stringByAppendingString:@"en"]];
    if (english.length)
        return english;

    for (NSString *key in content)
    {
        if ([key hasPrefix:prefix])
            return content[key];
    }
    
    return nil;
}

- (NSString *)getTagSuffix:(NSString *)tagPrefix
{
    for (NSString *infoTag in [self getAdditionalInfo].allKeys)
    {
        if ([infoTag hasPrefix:tagPrefix])
            return [infoTag substringFromIndex:tagPrefix.length];
    }
    return nil;
}

- (NSString *)getDescription:(NSString *)lang
{
    NSString *info = [self getTagContent:@"description" lang:lang];
    if (info && info.length > 0)
        return info;

    return [self getTagContent:@"content" lang:lang];
}

- (MutableOrderedDictionary<NSString *, NSString *> *) getAdditionalInfo
{
    MutableOrderedDictionary<NSString *, NSString *> *res = [MutableOrderedDictionary new];
    if (!_values)
        return res;
    
    for (NSString *key in _values)
    {
        if (![key isEqualToString:@"name"])
            res[key] = _values[key];
    }
    return res;
}

- (NSArray<NSString *> *) getAdditionalInfoKeys
{
    NSDictionary<NSString *, NSString *> *info = [self getAdditionalInfo];
    return info ? info.allKeys : @[];
}

- (NSString *)getAdditionalInfo:(NSString *)key
{
    if (!_values)
        return nil;
    
    return [_values objectForKey:key];
}

- (MutableOrderedDictionary<NSString *, NSString *> *)getInternalAdditionalInfoMap
{
    return _values ?: [MutableOrderedDictionary new];
}

- (void)setAdditionalInfo:(NSDictionary<NSString *, NSString *> *)additionalInfo
{
    _values = nil;
    _openingHours = nil;
    if (additionalInfo)
    {
        for (NSString *key in additionalInfo.allKeys)
        {
            [self setAdditionalInfo:key value:additionalInfo[key]];
        }
    }
}

- (void)setAdditionalInfo:(NSString *)tag value:(NSString *)value
{
    if ([tag isEqualToString:@"name:"])
    {
        self.name = value;
    }
    else if ([self.class isNameLangTag:tag])
    {
        [self setName:[tag substringFromIndex:@"name:".length] name:value];
    }
    else
    {
        if (!_values)
            _values = [MutableOrderedDictionary new];
        
        _values[tag] = value;
        
        if ([tag isEqualToString:OPENING_HOURS_TAG])
        {
            self.openingHours = value;
        }
    }
}

- (void) copyAdditionalInfo:(OAPOI *)amenity overwrite:(BOOL)overwrite
{
    MutableOrderedDictionary<NSString *,NSString *> *map = [amenity getInternalAdditionalInfoMap];
    [self copyAdditionalInfoWithMap:map overwrite:overwrite];
}

- (void) copyAdditionalInfoWithMap:(MutableOrderedDictionary<NSString *,NSString *> *)map overwrite:(BOOL)overwrite
{
    if (overwrite || !_values)
    {
        [self setAdditionalInfo:map];
    }
    else
    {
        for (NSString *key in map.allKeys)
        {
            NSString *value = map[key];
            NSString *additionalInfoValue = _values[key];
            if (!additionalInfoValue)
            {
                [self setAdditionalInfo:key value:value];
            }
        }
    }
}

- (NSString *)getSite
{
    return [self getAdditionalInfo][@"website"];
}

- (NSString *)getColor
{
    return [self getAdditionalInfo][@"color"];
}

- (NSString *)getRef
{
    return [self getAdditionalInfo:POI_REF];
}

- (NSString *)getRouteId
{
    return [self getAdditionalInfo:ROUTE_ID];
}

- (NSString *)getWikidata
{
    return _values[WIKIDATA_TAG];
}

- (NSString *)getTravelElo
{
    return [self getAdditionalInfo:TRAVEL_EVO_TAG];
}

- (int)getTravelEloNumber
{
    if (_travelElo > 0)
    {
        return _travelElo;
    }
    else
    {
        NSString *travelEloStr = [self getTravelElo];
        _travelElo = [OASKAlgorithms.shared parseIntSilentlyInput:travelEloStr def:DEFAULT_ELO];
        return _travelElo;
    }
}

- (void)setTravelEloNumber:(int)elo
{
    _travelElo = elo;
}

- (NSString *)getGpxFileName:(NSString *)lang
{
    NSString *gpxFileName = lang ? [self getName:lang] : [self getEnName:YES];
    if (!NSStringIsEmpty(gpxFileName))
    {
        return [gpxFileName sanitizeFileName];
    }
    else if (!NSStringIsEmpty([self getRouteId]))
    {
        return [self getRouteId];
    }
    else if (!NSStringIsEmpty(self.subType))
    {
        return [NSString stringWithFormat:@"%@ %@", [self.type name], self.subType];
    }
    return [self.type name];
}

- (NSString *)getMainSubtypeStr
{
    NSString *subtype = self.subType;
    NSRange index = [subtype rangeOfString:@";"];
    NSString *firstKey = index.location == NSNotFound ? subtype : [subtype substringToIndex:index.location];
    OAPOIType *poiType = [self findPoiTypeWithKeyName:firstKey category:self.type.category];
    return poiType != nil ? poiType.nameLocalized : [OAUtilities capitalizeFirstLetter:[[firstKey stringByReplacingOccurrencesOfString:@"_" withString:@" "] lowercaseString]];
}

- (NSString *)getSubTypeStr
{
    OAPOICategory *pc = self.type.category;
    NSMutableString *typeStr = [NSMutableString string];
    if (_subType.length > 0)
    {
        NSArray<NSString *> * subs = [_subType componentsSeparatedByString:@";"];
        for (NSString * subType : subs)
        {
            OAPOIType * pt = [self findPoiTypeWithKeyName:subType category:pc];
            if (pt != nil)
            {
                if (typeStr.length > 0)
                    [typeStr appendFormat:@", %@", [pt.nameLocalized lowercaseString]];
                else
                    [typeStr appendString:pt.nameLocalized];
            }
        }
        if (typeStr.length == 0)
        {
            typeStr = [NSMutableString stringWithString:[OAUtilities capitalizeFirstLetter:[_subType lowercaseString]]];
            [typeStr replaceOccurrencesOfString:@"_" withString:@" " options:0 range:NSMakeRange(0, [typeStr length])];
        }
    }
    return typeStr;
}

- (OAPOIType *)findPoiTypeWithKeyName:(NSString *)keyName category:(OAPOICategory *)category
{
    OAPOIType *poiType = [category getPoiTypeByKeyName:keyName];
    if (poiType == nil)
    {
        // Try to get POI type from another category, but skip non-OSM-types
        OAPOIBaseType *abstractPoiType = [OAPOIHelper.sharedInstance getAnyPoiTypeByName:keyName];
        if ([abstractPoiType isKindOfClass:[OAPOIType class]] && !abstractPoiType.nonEditableOsm)
            poiType = (OAPOIType *)abstractPoiType;
    }
    
    return poiType;
}

- (NSString *)getRouteActivityType
{
    if (![self isRouteTrack] && ![self isSuperRoute])
        return @"";
    
    NSString *routeActivityPrefix = [NSString stringWithFormat:@"%@_", OATravelGpx.ROUTE_ACTIVITY_TYPE];
    for (NSString *key in _values.allKeys)
    {
        if ([key hasPrefix:routeActivityPrefix])
        {
            OAPOIBaseType *type = [OAPOIHelper.sharedInstance getAnyPoiAdditionalTypeByKey:key];
            return [type nameLocalized];
        }
    }
    return @"";
}

- (NSString *)encodedPoiNameForLink
{
    NSString *name = @"";
    if ([self.type.category isWiki])
    {
        NSString *wikidata = [self getWikidata];
        if (wikidata.length == 0)
            return @"";
        
        unichar firstChar = [wikidata characterAtIndex:0];
        if (firstChar == 'Q' || firstChar == 'q')
            wikidata = [wikidata substringFromIndex:1];
        
        name = wikidata;
    }
    else
    {
        name = self.name ?: @"";
        if (name.length == 0)
        {
            int64_t osmId = [self getOsmId];
            if (osmId > 0 && osmId != [OAMapObject getInvalidObfId])
                name = [NSString stringWithFormat:@"%lld", osmId];
        }
    }
    
    return [name escapeUrl] ?: @"";
}

- (NSString *)encodedPoiTypeForLink
{
    NSString *shareType = @"";
    BOOL isWiki = [self.type.category isWiki];
    NSString *subType = self.subType ?: @"";
    NSRange sep = [subType rangeOfString:@";"];
    if (sep.location != NSNotFound)
        subType = [subType substringToIndex:sep.location];
    
    NSString *typeKey = self.type.category.name;
    if (isWiki)
        shareType = [self prepareShareType:typeKey.length > 0 ? typeKey : subType];
    else
        shareType = [self prepareShareType:subType.length > 0 ? subType : typeKey];
    
    NSString *rawType = shareType.length > 0 ? shareType : OSM_WIKI_CATEGORY;
    return [rawType escapeUrl] ?: @"";
}

- (NSString *)prepareShareType:(NSString *)strType
{
    if (strType.length == 0)
        return strType;
    
    NSString *replaced = [strType stringByReplacingOccurrencesOfString:@"_" withString:@" "];
    return [OAUtilities capitalizeFirstLetter:replaced];
}

- (NSString *)toStringEn
{
    NSString *nameEn = self.localizedNames[@"en"] ? self.localizedNames[@"en"] : @"";
    NSString *type = self.type.category.name ? self.type.category.name : @"";
    NSString *subType = self.type.name ? self.type.name : @"";
    if (nameEn.length == 0 && type.length == 0 && subType.length == 0)
        return @"";
    else
        return [NSString stringWithFormat:@"Amenity:%@: %@:%@", nameEn, type, subType];
}

- (NSDictionary<NSString *, NSString *> *) toTagValue:(NSString *)privatePrefix osmPrefix:(NSString *)osmPrefix
{
    NSMutableDictionary<NSString *, NSString *> *result = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, NSArray<OAPOIType *> *> *collectedPoiAdditionalCategories = [NSMutableDictionary dictionary];
    if (self.name)
    {
        NSString *savingKey = [NSString stringWithFormat:@"%@%@", privatePrefix, POI_NAME];
        result[savingKey] = self.name;
    }
    if (self.type)
    {
        NSString *savingKey = [NSString stringWithFormat:@"%@%@", privatePrefix, SUBTYPE];
        result[savingKey] = self.type.name;
    }
    if (self.type.category)
    {
        NSString *savingKey = [NSString stringWithFormat:@"%@%@", privatePrefix, TYPE];
        result[savingKey] = self.type.category.name;
    }
    if (self.openingHours)
    {
        NSString *savingKey = [NSString stringWithFormat:@"%@%@", privatePrefix, OPENING_HOURS_TAG];
        result[savingKey] = self.openingHours;
    }
    
    MutableOrderedDictionary<NSString *, NSString *> *additionalInfo = [self getAdditionalInfo];
    if (additionalInfo.count > 0)
    {
        OAPOIHelper *poiHelper = OAPOIHelper.sharedInstance;
        [additionalInfo enumerateKeysAndObjectsUsingBlock:^(NSString * _Nonnull key, NSString * _Nonnull value, BOOL * _Nonnull stop) {
            OAPOIBaseType *pt = [poiHelper getAnyPoiAdditionalTypeByKey:key];
            if (pt == nil && value.length > 0 && value.length < 50)
            {
                pt = [poiHelper getAnyPoiAdditionalTypeByKey:[NSString stringWithFormat:@"%@_%@", key, value]];
            }
            OAPOIType *pType = nil;
            if (pt)
            {
                pType = (OAPOIType *) pt;
                if (pType.filterOnly)
                    return;
            }
            if (pType != nil && !pType.isText)
            {
                NSString *categoryName = pType.poiAdditionalCategory;
                if (categoryName.length > 0)
                {
                    NSArray<OAPOIType *> *poiAdditionalCategoryTypes = collectedPoiAdditionalCategories[categoryName];
                    if (poiAdditionalCategoryTypes == nil)
                        collectedPoiAdditionalCategories[categoryName] = @[pType];
                    else
                        collectedPoiAdditionalCategories[categoryName] = [poiAdditionalCategoryTypes arrayByAddingObject:pType];
                    return;
                }
            }
            
            //save all other values to separate lines
            if ([key hasSuffix:OPENING_HOURS_TAG] && ![key isEqualToString:CHECK_DATE_OPENING_HOURS_TAG] && ![key isEqualToString:XMAS_OPENING_HOURS_TAG])
                return;
            
//            if (!HIDING_EXTENSIONS_AMENITY_TAGS.contains(key)) {
//                key = OSM_PREFIX_KEY + key;
//            }
            NSString *savingKey = [NSString stringWithFormat:@"%@%@", osmPrefix, key];
            result[savingKey] = value;
        }];
        
        [collectedPoiAdditionalCategories enumerateKeysAndObjectsUsingBlock:^(NSString * _Nonnull key, NSArray<OAPOIType *> * _Nonnull categoryTypes, BOOL * _Nonnull stop)
         {
            NSString *categoryName = [NSString stringWithFormat:@"%@%@", COLLAPSABLE_PREFIX, key];
            if (categoryTypes.count > 0)
            {
                NSMutableString *res = [NSMutableString string];
                for (OAPOIType *poiType in categoryTypes)
                {
                    if (res.length > 0)
                    {
                        [res appendString:SEPARATOR];
                    }
                    [res appendString:poiType.name];
                }
                result[categoryName] = res;
            }
        }];
        
    }
    return result;
}

+ (OAPOI *) fromTagValue:(NSDictionary<NSString *, NSString *> *)map privatePrefix:(NSString *)privatePrefix osmPrefix:(NSString *)osmPrefix
{
    OAPOI *amenity = nil;
    if (map && map.count > 0)
    {
        NSString *name = nil;
        OAPOIType *type = nil;
        NSString *typeStr = nil;
        NSString *subType = nil;
        NSString *openingHours = nil;
        MutableOrderedDictionary<NSString *, NSString *> *additionalInfo = [MutableOrderedDictionary new];

        for (NSString *key in map.allKeys)
        {
            if ([key hasPrefix:privatePrefix])
            {
                NSString *shortKey = [key stringByReplacingOccurrencesOfString:privatePrefix withString:@""];
                if ([shortKey isEqualToString:POI_NAME])
                {
                    name = map[key];
                }
                else if ([shortKey isEqualToString:TYPE])
                {
                    typeStr = map[key];
                    type = [OAPOIHelper.sharedInstance getPoiTypeByName:typeStr];
                }
                else if ([shortKey isEqualToString:SUBTYPE])
                {
                    subType = map[key];
                }
                else if ([shortKey isEqualToString:OPENING_HOURS_TAG] && map[key].length > 0)
                {
                    openingHours = map[key];
                    additionalInfo[shortKey] = openingHours;
                }
            }
            else if ([key hasPrefix:osmPrefix])
            {
                NSString *shortKey = [key stringByReplacingOccurrencesOfString:osmPrefix withString:@""];
                additionalInfo[shortKey] = map[key];
            }
            else
            {
                NSString *shortKey = [key componentsSeparatedByString:@":"].lastObject;
                BOOL externalNamespace = [key containsString:@":"]
                        && ![key hasPrefix:OASGpxUtilities.shared.OSMAND_EXTENSIONS_PREFIX]
                        && ![key hasPrefix:OASGpxUtilities.shared.GPXTPX_PREFIX];
                BOOL hidden = [HIDDEN_EXTENSIONS containsObject:key] || (!externalNamespace && [HIDDEN_EXTENSIONS containsObject:shortKey]);
                if (!hidden && map[key].length > 0)
                    additionalInfo[key] = map[key];
            }
        }
        if (!type)
            type = [OAPOIHelper.sharedInstance getPoiType:typeStr value:subType];
        if (!type)
            type = [OAPOIHelper.sharedInstance getDefaultOtherCategoryType];
        if (type)
        {
            amenity = [[OAPOI alloc] init];
            amenity.name = name;
            amenity.type = type;
            if (subType)
                amenity.subType = subType;
            if (openingHours)
                amenity.openingHours = openingHours;
            [amenity setValues:additionalInfo];
        }
    }
    return amenity;
}

- (void) setXYPoints:(OARenderedObject *)renderedObject
{
    self.x = renderedObject.x;
    self.y = renderedObject.y;
}

- (uint64_t) getOsmId
{
    uint64_t _osmId = self.obfId;
    if (_osmId == [OAMapObject getInvalidObfId])
    {
        return [OAMapObject getInvalidObfId];
    }

    if ([ObfConstants isShiftedID:_osmId])
        return [ObfConstants getOsmId:_osmId];
    else
        return _osmId >> AMENITY_ID_RIGHT_SHIFT;
}

- (BOOL) isValidOsmId
{
    return [self getOsmId] != [OAMapObject getInvalidObfId];
}

- (NSDictionary<NSString *, NSString *> *) getAmenityExtensions:(BOOL)addPrefixes
{
    NSMutableDictionary<NSString *, NSString *> *result = [NSMutableDictionary new];
    NSMutableDictionary<NSString *, NSMutableArray<OAPOIType *> *> *categories = [NSMutableDictionary new];
    
    if (self.name)
        result[addPrefixes ? [AMENITY_PREFIX stringByAppendingString:POI_NAME] : POI_NAME] = self.name;
    
    if (self.subType)
        result[addPrefixes ? [AMENITY_PREFIX stringByAppendingString:SUBTYPE] : SUBTYPE] = self.subType;
    
    if (self.type && [self.type.category name])
        result[addPrefixes ? [AMENITY_PREFIX stringByAppendingString:TYPE] : TYPE] = [self.type.category name];
    
    if (self.openingHours)
        result[addPrefixes ? [AMENITY_PREFIX stringByAppendingString:OPENING_HOURS_TAG] : OPENING_HOURS_TAG] = self.openingHours;
    
    if (!NSDictionaryIsEmpty(self.values))
    {
        NSDictionary<NSString *,NSString *> *additionalInfo = [self getAdditionalInfoAndCollectCategories:categories addPrefixes:addPrefixes];
        [result addEntriesFromDictionary:additionalInfo];
        
        //join collected tags by category into one string
        for (NSString *entryKey in categories)
        {
            NSString *key = [COLLAPSABLE_PREFIX stringByAppendingString:entryKey];
            NSMutableArray<OAPOIType *> *categoryTypes = categories[entryKey];
            
            if (!NSArrayIsEmpty(categoryTypes))
            {
                NSString *builder = @"";
                for (OAPOIType *poiType in categoryTypes)
                {
                    if (builder.length > 0)
                        builder = [builder stringByAppendingString:SEPARATOR];
                    
                    builder = [builder stringByAppendingString:poiType.name];
                }
                result[key] = builder;
            }
        }
    }
    
    return result;
}

- (NSDictionary<NSString *, NSString *> *) getAdditionalInfoAndCollectCategories:(NSMutableDictionary<NSString *, NSMutableArray<OAPOIType *> *> *)categories addPrefixes:(BOOL)addPrefixes
{
    NSMutableDictionary<NSString *, NSString *> *result = [NSMutableDictionary new];
    
    for (NSString *k in [self getAdditionalInfoKeys])
    {
        NSString *key = k; //mutable copy
        NSString *value = [self getAdditionalInfo:key];
        
        OAPOIType *poiType = [self getPoiType:key value:value];
        if (poiType && poiType.filterOnly)
            continue;
        
        if (poiType && !poiType.isText)
        {
            if (categories)
            {
                NSString *category = poiType.poiAdditionalCategory;
                if (!NSStringIsEmpty(category))
                {
                    NSMutableArray<OAPOIType *> *types = categories[category];
                    if (!types)
                    {
                        types = [NSMutableArray new];
                        categories[category] = types;
                    }
                    [types addObject:poiType];
                    continue;
                }
            }
        }
        
        //save all other values to separate lines
        if ([key hasSuffix:OPENING_HOURS_TAG] && ![key isEqualToString:CHECK_DATE_OPENING_HOURS_TAG] && ![key isEqualToString:XMAS_OPENING_HOURS_TAG])
            continue;
        
        if (![HIDING_EXTENSIONS_AMENITY_TAGS containsObject:key] && addPrefixes)
            key = [OSM_PREFIX_KEY stringByAppendingString:key];
        
        result[key] = value;
    }
    return result;
}

- (OAPOIType *) getPoiType:(NSString *)key value:(NSString *)value
{
    OAPOIBaseType *abstractPoiType = [OAPOIHelper.sharedInstance getAnyPoiAdditionalTypeByKey:key];
    if (!abstractPoiType)
    {
        abstractPoiType = [OAPOIHelper.sharedInstance getAnyPoiAdditionalTypeByKey:[NSString stringWithFormat:@"%@_%@", key, value]];
    }
    if ([abstractPoiType isKindOfClass:OAPOIType.class])
    {
        return (OAPOIType *) abstractPoiType;
    }
    return nil;
}

- (MutableOrderedDictionary<NSString *, NSString *> *)getOsmTags
{
    MutableOrderedDictionary<NSString *, NSString *> *result = [MutableOrderedDictionary new];
    MutableOrderedDictionary<NSString *, NSString *> *amenityTags = [MutableOrderedDictionary new];
    
    for (NSString *key in [self getAdditionalInfoKeys])
        amenityTags[key] = [self getAdditionalInfo:key];
    
    NSString *amenityName = self.name;
    if (!NSStringIsEmpty(amenityName))
        result[POI_NAME] = amenityName;
    
    OAPOICategory *category = self.type.category;
    NSString *subTypesList = self.subType;
    
    if (subTypesList)
    {
        NSArray<NSString *> *separatedSubTypes = [subTypesList componentsSeparatedByString:@";"];
        for (NSString *subType : separatedSubTypes)
        {
            OAPOIType *type = [category getPoiTypeByKeyName:subType];
            if (type)
            {
                [result addEntriesFromDictionary:[type getOsmTagsValues]];
                for (OAPOIType *additional in type.poiAdditionals)
                {
                    BOOL objectExisted = amenityTags[additional.name] != nil;
                    [amenityTags removeObjectForKey:additional.name];
                    if (objectExisted)
                        [result addEntriesFromDictionary:[additional getOsmTagsValues]];
                }
            }
        }
    }
    
    [result addEntriesFromDictionary:amenityTags]; // unresolved residues
    return result;
}

- (nullable NSString *)wikiPhoto
{
    return [self getAdditionalInfo:WIKI_PHOTO_TAG];
}

- (NSString *)wikiIconUrl
{
    if (_wikiIconUrl == nil)
    {
        NSString *wikiPhoto = [self wikiPhoto];
        if (wikiPhoto != nil && wikiPhoto.length > 0)
        {
            if ([wikiPhoto hasPrefix:@"http://"] || [wikiPhoto hasPrefix:@"https://"])
            {
                _wikiIconUrl = wikiPhoto;
                _wikiImageStubUrl = wikiPhoto;
            }
            else
            {
                OASWikiImage *wikiImage = [[OASWikiHelper shared] getImageDataImageFileName:wikiPhoto];
                _wikiIconUrl = wikiImage.imageIconUrl;
                _wikiImageStubUrl = wikiImage.imageStubUrl;
            }
        }
    }
    return _wikiIconUrl;
}

- (BOOL) isEqual:(id)o
{
    if (self == o)
        return YES;
    if (!o || ![self isKindOfClass:[o class]])
        return NO;
    
    OAPOI *poi = (OAPOI *) o;
    
    if (self.obfId != poi.obfId)
        return NO;
    if (!self.type && poi.type)
        return NO;
    if (self.type && ![self.type isEqual:poi.type])
        return NO;
    if (![OAUtilities isCoordEqual:self.latitude srcLon:self.longitude destLat:poi.latitude destLon:poi.longitude upToDigits:4])
        return NO;
    
    return YES;
}

- (BOOL) strictEquals:(id)object
{
    OAPOI *o = (OAPOI *)object;
    
    if (![self isEqual:object])
    {
        return NO;
    }
    else if (self.x && o.x && self.x.count == o.x.count)
    {
        for (int i = 0; i < self.x.count; i++)
        {
            if (self.x[i] != o.x[i] || self.y[i] != o.y[i])
            {
                return NO;
            }
        }
        return YES;
    }
    else
    {
        return !self.x && !o.x;
    }
}

- (NSUInteger) hash
{
    NSUInteger result = self.obfId;
    result = 31 * result + (self.name ? [self.name hash] : 0);
    result = 31 * result + (self.type ? [self.type hash] : 0);
    result = 31 * result + [@(self.latitude) hash];
    result = 31 * result + [@(self.longitude) hash];
    return result;
}

- (NSString *)description
{
    NSString *type = NSStringIsEmpty(_type.category.name) ? @"nil" : _type.category.name;
    NSString *subtype = NSStringIsEmpty(_subType) ? @"nil" : _subType;
    NSString *name = NSStringIsEmpty(_subType) ? @"nil" : self.name;
    return [NSString stringWithFormat:@"%@:  %@  %@", type, subtype, name];
}

- (NSString *)getOsmandPoiKey
{
    return [self getAdditionalInfo][@"osmand_poi_key"];;
}

- (BOOL) isRouteArticle
{
    return [_subType isEqualToString:ROUTE_ARTICLE];
}

@end
