//
//  OAPOIViewController.m
//  OsmAnd
//
//  Created by Alexey Kulish on 29/05/16.
//  Copyright © 2016 OsmAnd. All rights reserved.
//

// analog in android: AmenityMenuBuilder.java

#import "OAPOIViewController.h"
#import "OsmAndApp.h"
#import "OAPOI.h"
#import "OAPOIType.h"
#import "OAPOICategory.h"
#import "OAPOIFilter.h"
#import "OAPOIHelper.h"
#import "OAPOILocationType.h"
#import "OACollapsableLabelView.h"
#import "OAColors.h"
#import "OsmAnd_Maps-Swift.h"
#import "OATransportStopType.h"
#import "OATransportStopRoute.h"
#import "OAPlugin.h"
#import "OAOsmEditingPlugin.h"
#import "Localization.h"
#import "OAOsmAndFormatter.h"
#import "OAResourcesUIHelper.h"
#import "OALabel.h"
#import "OAWikiArticleHelper.h"
#import "OANativeUtilities.h"
#import "GeneratedAssetSymbols.h"
#import "OAPluginsHelper.h"
#import "OACollapsableLabelView.h"
#import "OARenderedObject.h"
#import "OAOSMSettings.h"
#import "OsmAndSharedWrapper.h"

#include <OsmAndCore/Utilities.h>
#include <OsmAndCore/Search/TransportStopsInAreaSearch.h>
#include <OsmAndCore/ObfDataInterface.h>

static NSString * const WIKIPEDIA_ORG_WIKI_URL_PART = @".wikipedia.org/wiki/";
static const NSString *WIKI_LINK = @".wikipedia.org/w";
static const NSString *US_MAPS_RECREATION_AREA = @"us_maps_recreation_area";

static const NSInteger WAY_MODULO_REMAINDER = 1;
static const NSInteger kOrderShortDescrRow = -10000;
static const NSInteger kOrderWikiShortDescrRow = -10001;

@interface OAPOIViewController ()

@end

@implementation OAPOIViewController
{
    OAPOIHelper *_poiHelper;
    AmenityUIHelper *_amenityUIHelper;
    std::vector<std::shared_ptr<OpeningHoursParser::OpeningHours::Info>> _openingHoursInfo;
}

static const NSArray<NSString *> *kContactUrlTags = @[@"youtube", @"facebook", @"instagram", @"twitter", @"x", @"vk", @"ok", @"webcam", @"telegram", @"linkedin", @"pinterest", @"foursquare", @"xing", @"flickr", @"email", @"mastodon", @"diaspora", @"gnusocial", @"skype"];
static const NSArray<NSString *> *kContactPhoneTags = @[PHONE_TAG, MOBILE_TAG, @"whatsapp", @"viber"];
static const NSArray<NSString *> *kPrefixTags = @[@"start_date"];

- (instancetype) init
{
    self = [super init];
    if (self)
    {
        _poiHelper = [OAPOIHelper sharedInstance];
    }
    return self;
}

- (id) initWithPOI:(OAPOI *)poi
{
    self = [self init];
    if (self)
    {
        [self setup:poi];
    }
    return self;
}

- (void) setup:(OAPOI *)poi
{
    self.poi = poi;
    if (poi.hasOpeningHours)
        _openingHoursInfo = OpeningHoursParser::getInfo([poi.openingHours UTF8String]);
    
    if ([poi.type.category.name isEqualToString:@"transportation"])
    {
        BOOL showTransportStops = NO;
        OAPOIFilter *f = [poi.type.category getPoiFilterByName:@"public_transport"];
        if (f)
        {
            for (OAPOIType *t in f.poiTypes)
            {
                if ([t.name isEqualToString:poi.type.name])
                {
                    showTransportStops = YES;
                    break;
                }
            }
        }
        if (showTransportStops)
        {
            self.transportStop = [self findNearestTransportStopForAmenity:self.poi];
            if (self.transportStop)
            {
                [self processTransportStop];
            }
        }
    }

    NSDictionary<NSString *, NSString *> *extensions = [poi getAmenityExtensions:NO];
    self.customOnlinePhotosPosition = [extensions.allKeys containsObject:WIKIDATA_TAG];
    self.infoBundle = [[OASAdditionalInfoBundle alloc] initWithPoiTypes:OAPOIHelper.sharedInstance.kPoiTypes additionalInfo:extensions];
}

- (void) viewDidLoad
{
    [super viewDidLoad];
    
    [self applyTopToolbarTargetTitle];
}

+ (NSString *) getNameStr:(OAPOI *)amenity lang:(NSString *)lang transliterate:(BOOL)transliterate
{
    return [self getNameStr:amenity name:[amenity getName:lang transliterate:transliterate]];
}

// Matches Android's AmenityMenuController.getNameStr().
+ (NSString *) getNameStr:(OAPOI *)amenity name:(NSString *)name
{
    name = amenity.nameFromType ? nil : name;
    NSString *ref = [amenity getRef];
    if (!NSStringIsEmpty(ref) && ![ref isEqualToString:name])
        return [OASKAlgorithms.shared isBlankS:name] ? ref : [NSString stringWithFormat:@"%@ (%@)", name, ref];
    name = [self getNameOrOperator:name subType:amenity.subType operatorName:[amenity getAdditionalInfo:OPERATOR_TAG]];
    if (NSStringIsEmpty(name) && [amenity isRouteTrack])
        name = [amenity getAdditionalInfo:ROUTE_ID];
    return name;
}

// Matches Android's AmenityMenuController.getNameOrOperator().
+ (NSString *) getNameOrOperator:(NSString *)name subType:(NSString *)subType operatorName:(NSString *)operatorName
{
    BOOL isAtm = subType && [subType caseInsensitiveCompare:@"atm"] == NSOrderedSame;
    return NSStringIsEmpty(name) && isAtm && !NSStringIsEmpty(operatorName) ? operatorName : name;
}

+ (NSString *) getTypeStrFor:(OAPOI *)amenity
{
    OAClickableWayHelper *clickableWayHelper = [[OAClickableWayHelper alloc] init];
    if ([amenity isRouteTrack] || [clickableWayHelper isClickableWayAmenity:amenity])
    {
        return [self getTypeWithDistanceStr:amenity];
    }
    else if (amenity.type && amenity.type.isWiki)
    {
        return [self getCommonWikiTypeStr:amenity];
    }
    return [self getTypeStr:amenity];
}

+ (NSString *)getTypeWithDistanceStr:(OAPOI *)amenity
{
    NSString *type = [self getTypeStr:amenity];
    NSString *metrics = [AmenityExtensionsHelper formattedAmenityMetrics:amenity];
    NSString *activityType = [amenity getRouteActivityType];
    if (!NSStringIsEmpty(activityType))
        type = activityType;
    
    if (metrics)
        return [NSString stringWithFormat:OALocalizedString(@"ltr_or_rtl_combine_via_comma"), type, metrics];
    else
        return type;
}

+ (NSString *)getCommonWikiTypeStr:(OAPOI *)amenity
{
    OAPOIHelper *poiTypes = [OAPOIHelper sharedInstance];
    for (NSString *additionalInfoKey : [amenity getAdditionalInfoKeys])
    {
        OAPOIType *poiType = [poiTypes getPoiTypeByKey:additionalInfoKey];
        if (poiType)
            return poiType.nameLocalized;
    }
    return [self getTypeStr:amenity];
}

+ (NSString *) getTypeStr:(OAPOI *)amenity
{
    return [amenity getMainSubtypeStr];
}

- (NSString *) getTypeStr
{
    return [self.poi getMainSubtypeStr];
}

- (UIColor *) getAdditionalInfoColor
{
    return [OANativeUtilities getOpeningHoursColor:_openingHoursInfo];
}

- (NSAttributedString *) getAdditionalInfoStr
{
    return [OANativeUtilities getOpeningHoursDescr:_openingHoursInfo];
}

- (UIImage *) getAdditionalInfoImage
{
    return nil;
}

- (id) getTargetObj
{
    return self.poi;
}

- (OAMapObject *) mapObject
{
    return self.poi;
}

- (BOOL) showNearestWiki
{
    return YES;
}

- (BOOL) showNearestPoi
{
    return YES;
}

- (BOOL) showRegionNameOnDownloadButton
{
    return YES;
}

// override
- (void) buildNearestWikiRow:(NSMutableArray<OAAmenityInfoRow *> *)rows
{
}

- (void) buildInternal:(NSMutableArray<OAAmenityInfoRow *> *)rows
{
    [self processRoutePointAmenityTags:rows];
    [self buildInternalRows:rows];
    
    [self buildNearestRowsForAmenity:rows];
    [self buildNamesRow:rows];
}

- (void)buildDescription:(NSMutableArray<OAAmenityInfoRow *> *)rows
{
    NSDictionary<NSString *,id> *filteredInfo = [self.infoBundle getFilteredLocalizedInfo];
    if (![self buildShortWikiDescription:filteredInfo allowOnlineWiki:YES rows:rows])
    {
        NullablePair *pair = [AmenityUIHelper getDescriptionWithPreferredLangWithAmenity:self.poi key:DESCRIPTION_TAG map:filteredInfo];
        if (pair)
        {
            NSString *description = pair.first;
            OAAmenityInfoRow *info = [[OAAmenityInfoRow alloc] initWithKey:SHORT_DESCRIPTION_TAG icon:nil textPrefix:nil text:description hiddenUrl:nil collapsableView:nil textColor:nil isWiki:YES isText:NO needLinks:NO isPhoneNumber:NO isUrl:NO order:kOrderShortDescrRow name:nil matchWidthDivider:NO textLinesLimit:5];
            info.typeName = kShortDescriptionRowType;
            [rows addObject:info];
            [self.infoBundle setCustomHiddenExtensionsCustomHiddenExtensions:@[DESCRIPTION_TAG]];
        }
    }
    
    if (self.customOnlinePhotosPosition)
        [self buildPhotosRow:rows];
}

- (void)buildInternalRows:(NSMutableArray<OAAmenityInfoRow *> *)rows
{
    _amenityUIHelper = [[AmenityUIHelper alloc] initWithInfoBundle:self.infoBundle];
    _amenityUIHelper.latLon = CLLocationCoordinate2DMake(self.poi.latitude, self.poi.longitude);
    if (self.genericRowKeys)
        _amenityUIHelper.genericRowKeys = self.genericRowKeys;
    NSArray<OAAmenityInfoRow *> *buildedRows = [_amenityUIHelper buildInternal];
    [rows addObjectsFromArray:buildedRows];
}

- (void)processRoutePointAmenityTags:(NSMutableArray<OAAmenityInfoRow *> *)rows
{
    // TODO: implement
}

- (void)buildNearestRowsForAmenity:(NSMutableArray<OAAmenityInfoRow *> *)rows
{
    [self buildNearestWikiForAmenity:rows];
    if ([self.poi.type.category.name isEqualToString:[OAOSMSettings getOSMKey:ADMINISTRATIVE]])
    {
        [self buildNearestPoiRowForAmenity:rows];
    }
}

- (void)buildNearestWikiForAmenity:(NSMutableArray<OAAmenityInfoRow *> *)rows
{
    [super buildNearestWikiRow:rows listener:nil];
}

- (void)buildNearestPoiRowForAmenity:(NSMutableArray<OAAmenityInfoRow *> *)rows
{
    [self buildNearestPoiRow:rows listener:nil];
}

- (void)buildNamesRow:(NSMutableArray<OAAmenityInfoRow *> *)rows
{
    if (!_amenityUIHelper)
        return;
    
    NSMutableArray<NSDictionary *> *detailsArray = [NSMutableArray new];
    NSDictionary<NSString *, NSString *> *rawTags = [self.poi getNamesMap:YES];
    NSMutableDictionary<NSString *, NSString *> *allTags = [rawTags mutableCopy];
    
    NSArray<NSString *> *keys = [rawTags allKeys];
    
    for (NSString *key in keys)
    {
        NSString *value = rawTags[key];
        
        if (NSStringIsEmpty(value))
            continue;
        
        if ([key containsString:@":"])
            continue;
        
        if ([key isEqualToString:@"name"])
            continue;
        
        NSString *newKey = [NSString stringWithFormat:@"name:%@", key];
        
        if (!allTags[newKey])
            allTags[newKey] = value;
        
        [allTags removeObjectForKey:key];
    }
    
    MutableOrderedDictionary<NSString *, NSString *> *additionalInfo = [self.poi getAdditionalInfo];
    
    for (NSString *key in additionalInfo.allKeys)
    {
        NSString *value = additionalInfo[key];
        
        if (NSStringIsEmpty(value))
            continue;
        
        BOOL isNameTag = NO;
        
        for (NSString *prefix in kNameTagPrefixes)
        {
            if ([key isEqualToString:prefix] ||
                [key hasPrefix:[prefix stringByAppendingString:@":"]])
            {
                isNameTag = YES;
                break;
            }
        }
        
        if (!isNameTag)
            continue;
        
        if (!allTags[key])
            allTags[key] = value;
    }
    
    for (NSString *prefix in kNameTagPrefixes)
    {
        for (NSString *tagKey in allTags.allKeys)
        {            
            if ([tagKey isEqualToString:prefix] ||
                [tagKey hasPrefix:[prefix stringByAppendingString:@":"]])
            {
                
                NSString *value = allTags[tagKey];
                if (!NSStringIsEmpty(value))
                {
                    [detailsArray addObject:@{
                        @"key": tagKey,
                        @"value": value,
                        @"localizedTitle": [self localizedTitleFor:prefix]
                    }];
                }
            }
        }
    }
    
    if (detailsArray.count == 0)
        return;
    
    NSString *mainName = [self.poi name] ?: detailsArray.firstObject[@"value"];
    
    OAAmenityInfoRow *row = [_amenityUIHelper buildNamesRowWithName:mainName];
    
    if (row)
    {
        row.detailsArray = detailsArray;
        row.collapsed = detailsArray.count > 1;
        [rows addObject:row];
    }
}

- (NSString *)localizedTitleFor:(NSString *)tag
{
    if (tag.length == 0)
        return @"";
    
    if ([tag hasPrefix:@"name"])
        return OALocalizedString(@"shared_string_name");
    else if ([tag hasPrefix:@"alt_name"])
        return OALocalizedString(@"shared_string_alt_name");
    else if ([tag hasPrefix:@"int_name"])
        return OALocalizedString(@"shared_string_int_name");

    NSString *spacedTag = [tag stringByReplacingOccurrencesOfString:@"_" withString:@" "];

    return [OAUtilities capitalizeFirstLetter:spacedTag];
}

- (BOOL)buildShortWikiDescription:(NSDictionary<NSString *, id> *)filteredInfo allowOnlineWiki:(BOOL)allowOnlineWiki rows:(NSMutableArray<OAAmenityInfoRow *> *)rows
{
    NSString *locale;
    NSString *description;
    NSString *wikipediaUrl;
    BOOL isOnlineURL = NO;
    
    NullablePair *pair = [AmenityUIHelper getDescriptionWithPreferredLangWithAmenity:self.poi key:SHORT_DESCRIPTION_TAG map:filteredInfo];
    if (pair)
    {
        if (pair.second && [pair.second isKindOfClass:NSString.class])
            locale = pair.second;
        
        if (pair.first && [pair.first isKindOfClass:NSString.class])
            description = pair.first;
    }
    
    if (NSStringIsEmpty(description) && allowOnlineWiki)
    {
        // Fallback logic: used only when API does not provide a short description.
        // If backend starts returning shortDescription, this path may no longer be executed.
        NullablePair *pairDescription = [AmenityUIHelper getDescriptionWithPreferredLangWithAmenity:self.poi key:DESCRIPTION_TAG map:filteredInfo];
        if (pairDescription)
        {
            if ([pairDescription.second isKindOfClass:NSString.class])
                locale = pairDescription.second;
            
            if ([pairDescription.first isKindOfClass:NSString.class])
            {
                NSArray<NSString *> *langs = [self.poi getNames:WIKI_LANG defTag:@"en"];
                NSString *lang = langs.firstObject;
                
                NSString *title = [[self.poi getName:lang] stringByReplacingOccurrencesOfString:@" " withString:@"_"];
                
                if (!NSStringIsEmpty(lang) && !NSStringIsEmpty(title))
                {
                    NSURL *baseURL = [NSURL URLWithString:[NSString stringWithFormat:@"https://%@%@", lang, WIKIPEDIA_ORG_WIKI_URL_PART]];
                    wikipediaUrl = [baseURL URLByAppendingPathComponent:title].absoluteString;
                    isOnlineURL = YES;
                }
                
                description = pairDescription.first;
                [self.infoBundle setCustomHiddenExtensionsCustomHiddenExtensions:@[DESCRIPTION_TAG]];
            }
        }
    }
    
    BOOL hasShortDescription = !NSStringIsEmpty(description);
    if (hasShortDescription)
    {
        [self.infoBundle setCustomHiddenExtensionsCustomHiddenExtensions:@[DESCRIPTION_TAG]];
    }
    if (!hasShortDescription && allowOnlineWiki)
    {
        description = [self createWikipediaArticleList:filteredInfo];
    }
    
    if (!NSStringIsEmpty(description))
    {
        UIImage *icon = [[UIImage templateImageNamed:ACImageNameIcCustomWikipedia] imageWithTintColor:[UIColor colorNamed:ACColorNameIconColorDefault]];
        
        NSString *buttonText;
        
        if (hasShortDescription)
        {
            buttonText = OALocalizedString(@"context_menu_read_full_article");
        }
        else
        {
            buttonText = [NSString stringWithFormat:OALocalizedString(@"read_on"), OALocalizedString(@"download_wikipedia_maps")];
            
            wikipediaUrl = [self.poi getAdditionalInfo:WIKIPEDIA_TAG];
            if (!wikipediaUrl && locale != nil)
            {
                NSString *title = [[self.poi getName:locale] stringByReplacingOccurrencesOfString:@" " withString:@"_"];
                wikipediaUrl = [NSString stringWithFormat:@"https://%@%@%@", locale, WIKIPEDIA_ORG_WIKI_URL_PART, title];
            }
        }
        
        OAAmenityInfoRow *info = [[OAAmenityInfoRow alloc] initWithKey:SHORT_DESCRIPTION_TAG icon:icon textPrefix:buttonText text:description hiddenUrl:wikipediaUrl collapsableView:nil textColor:nil isWiki:YES isText:NO needLinks:NO isPhoneNumber:NO isUrl:isOnlineURL order:kOrderWikiShortDescrRow name:nil matchWidthDivider:NO textLinesLimit:5];
        info.typeName = kShortDescriptionWikiRowType;
        
        [rows addObject:info];
    }
    return hasShortDescription;
}

- (NSString *)getTrimmedDescription:(NSString *)description collapsed:(BOOL)collapsed
{
    NSString *text = description;
    if (collapsed)
    {
        int length = min(200, ((int) description.length));
        text = [description substringToIndex:length];
        if (description.length > text.length)
        {
            text = [text stringByAppendingString:OALocalizedString(@"shared_string_ellipsis")];
        }
    }
    return text;
}

- (nullable NSString *)createWikipediaArticleList:(NSDictionary<NSString *, id> *)filteredInfo {
    id value = filteredInfo[WIKIPEDIA_TAG];
    if (!value)
        return nil;

    if ([value isKindOfClass:NSString.class])
    {
        NSString *url = (NSString *)value;
        NSRange range = [url rangeOfString:WIKIPEDIA_ORG_WIKI_URL_PART options:NSBackwardsSearch];
        if (range.location != NSNotFound)
            return [url substringFromIndex:range.location + range.length];
    }
    else if ([value isKindOfClass:NSDictionary.class])
    {
        NSDictionary *map = (NSDictionary *)value;
        NSDictionary<NSString *, NSString *> *localizations = map[@"localizations"];

        if (localizations.count == 0)
            return nil;

        NSSet<NSString *> *availableLocales =
            [AmenityUIHelper collectAvailableLocalesFromTags:localizations.allKeys];

        NSMutableArray<NSString *> *parts = [NSMutableArray array];

        for (NSString *key in availableLocales)
        {
            NSString *localizedKey = [NSString stringWithFormat:@"%@:%@", WIKIPEDIA_TAG, key];
            NSString *localizedValue = localizations[localizedKey];

            if (localizedValue.length > 0)
            {
                NSString *name = [NSString stringWithFormat:@"%@ (%@)", localizedValue, key];
                [parts addObject:name];
            }
        }

        return parts.count > 0 ? [parts componentsJoinedByString:@", "] : nil;
    }

    return nil;
}

- (void)configureRowValue:(id)value
                      dic:(NSDictionary *)dic
             convertedKey:(NSString *)convertedKey
                      row:(OAAmenityInfoRow *)row
{
    if ([value isKindOfClass:[NSDictionary class]])
    {
        NSMutableArray *array = [NSMutableArray array];
        NSDictionary *val = dic[convertedKey][@"localization"];
        if ([_poiHelper isNameTag:convertedKey])
        {
            row.text = self.poi.name;
            row.textPrefix = OALocalizedString(@"shared_string_name");
        }
        if (val.allKeys.count > 0)
        {
            for (NSString *key in val.allKeys)
            {
                OAPOIBaseType *poi = [_poiHelper getAnyPoiAdditionalTypeByKey:key];
                NSString *formattedKey = [key stringByReplacingOccurrencesOfString:convertedKey withString:@"name"];

                [array addObject:@{
                    @"key": formattedKey,
                    @"value": val[key],
                    @"localizedTitle": poi ? poi.nameLocalized : @""
                }];
            }
            [row setDetailsArray:array];
        }
    }
}

- (void)addRowIfNotExists:(OAAmenityInfoRow *)newRow toDestinationRows:(NSMutableArray<OAAmenityInfoRow *> *)rows
{
    if (![rows containsObject:newRow])
        [rows addObject:newRow];
}

- (NSString *)getOsmUrl
{
    return @"";
}

- (NSArray<NSString *> *)getFormattedPrefixAndText:(NSString *)key
                                            prefix:(NSString *)prefix
                                             value:(NSString *)value
                                           amenity:(OAPOI *)amenity
{
    NSNumberFormatter *numberFormatter = [[NSNumberFormatter alloc] init];
    [numberFormatter setFormatterBehavior:NSNumberFormatterBehavior10_4];
    [numberFormatter setNumberStyle:NSNumberFormatterDecimalStyle];
    numberFormatter.maximumFractionDigits = 2;
    numberFormatter.decimalSeparator = @".";

    EOAMetricsConstant metricSystem = [[OAAppSettings sharedManager].metricSystem get];

    NSString *formattedValue = value;
    NSString *formattedPrefix = prefix;
    if ([key isEqualToString:@"width"])
    {
        formattedPrefix = OALocalizedString(@"shared_string_width");
    }
    else if ([key isEqualToString:@"height"])
    {
        formattedPrefix = OALocalizedString(@"shared_string_height");
    }
    else if (([key isEqualToString:@"depth"] || [key isEqualToString:@"seamark_height"]) && [self isNumericValue:value])
    {
        double valueAsDouble = [value doubleValue];
        if (metricSystem == MILES_AND_FEET || metricSystem == NAUTICAL_MILES_AND_FEET)
        {
            valueAsDouble *= FEET_IN_ONE_METER;
            formattedValue = [NSString stringWithFormat:@"%@ %@",
                    [numberFormatter stringFromNumber:@(valueAsDouble)],
                    OALocalizedString(@"foot")];
        }
        else if (metricSystem == MILES_AND_YARDS)
        {
            valueAsDouble *= YARDS_IN_ONE_METER;
            formattedValue = [NSString stringWithFormat:@"%@ %@",
                    [numberFormatter stringFromNumber:@(valueAsDouble)],
                    OALocalizedString(@"yard")];
        }
        else
        {
            formattedValue = [NSString stringWithFormat:@"%@ %@", value, OALocalizedString(@"m")];
        }
    }
    else if ([key isEqualToString:@"distance"] && [self isNumericValue:value])
    {
        float valueAsFloatInMeters = [value floatValue] * 1000;
        if (metricSystem == KILOMETERS_AND_METERS)
            formattedValue = [NSString stringWithFormat:@"%@ %@", value, OALocalizedString(@"km")];
        else
            formattedValue = [OAOsmAndFormatter getFormattedDistance:valueAsFloatInMeters];

        formattedPrefix = [self formatPrefix:prefix units:OALocalizedString(@"shared_string_distance")];
    }
    else if ([key isEqualToString:@"capacity"] && [self isNumericValue:value] && ([amenity.subType isEqualToString:@"water_tower"] || [amenity.subType isEqualToString:@"storage_tank"]))
    {
        formattedValue = [NSString stringWithFormat:@"%@ %@", value, OALocalizedString(@"cubic_m")];
    }
    else if ([key isEqualToString:@"maxweight"] && [self isNumericValue:value])
    {
        formattedValue = [NSString stringWithFormat:@"%@ %@", value, OALocalizedString(@"metric_ton")];
    }
    else if (([key isEqualToString:@"students"] || [key isEqualToString:@"spots"] || [key isEqualToString:@"seats"]) && [self isNumericValue:value])
    {
        formattedPrefix = [self formatPrefix:prefix units:OALocalizedString(@"shared_string_capacity")];
    }
    else if ([key isEqualToString:@"wikipedia"])
    {
        formattedPrefix = OALocalizedString(@"download_wikipedia_maps");
    }
    return @[formattedPrefix, formattedValue];
}

- (NSString *)formatPrefix:(NSString *)prefix units:(NSString *)units
{
    return prefix != nil && prefix.length > 0 ? [NSString stringWithFormat:@"%@, %@", prefix, units] : units;
}

- (NSString *)encodedPoiNameForLink
{
    return [self.poi encodedPoiNameForLink];
}

- (NSString *)encodedPoiTypeForLink
{
    return [self.poi encodedPoiTypeForLink];
}

- (BOOL) isNumericValue:(NSString *)value
{
    return [value rangeOfCharacterFromSet: [ [NSCharacterSet characterSetWithCharactersInString:@"0123456789.-"] invertedSet] ].location == NSNotFound;
}

- (BOOL) hasTopToolbar
{
    return YES;
}

- (BOOL) shouldShowToolbar
{
    return YES; 
}

- (ETopToolbarType) topToolbarType
{
    return ETopToolbarTypeFloating;
}

@end
