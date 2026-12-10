//
//  OASearchUICore.m
//  OsmAnd
//
//  Created by Alexey Kulish on 11/01/2017.
//  Copyright © 2017 OsmAnd. All rights reserved.
//
//  OsmAnd-java/src/net/osmand/search/core/SearchUICore.java
//  git revision aea6f3ff8842b91fda4b471e24015e4142c52d13

#import "OASearchUICore.h"

#import "OASearchPhrase.h"
#import "OASearchWord.h"
#import "OASearchSettings.h"
#import "OASearchResult+cpp.h"
#import "OAAtomicInteger.h"
#import "OASearchCoreAPI.h"
#import "OAPOIHelper.h"
#import "OAUtilities.h"
#import "OAMapUtils.h"
#import "OASearchResultMatcher.h"
#import "OASearchCoreFactory.h"
#import "OACustomSearchPoiFilter.h"
#import "OAPOIBaseType.h"
#import "OAStreet.h"
#import "OAResultMatcher.h"
#import "OABuilding.h"
#import "OAPOI.h"
#import "OsmAnd_Maps-Swift.h"
#import "OAMemoryLog.h"
#import "OASharedSearchUICore.h"

#include <OsmAndCore.h>
#include <OsmAndCore/Utilities.h>
#include <OsmAndCore/ICU.h>
#include <OsmAndCore/Data/Building.h>

static const double TIMEOUT_BETWEEN_CHARS = 0.7;  // seconds
static const double TIMEOUT_BEFORE_SEARCH = 0.05; // seconds
static const double TIMEOUT_BEFORE_FILTER = 0.02; // seconds
static const int DEPTH_TO_CHECK_SAME_SEARCH_RESULTS = 20;
static const int DOMINATED_CITY_CRITERIA = 5;
static const NSSet<NSString *> *FILTER_DUPLICATE_POI_SUBTYPE = [NSSet setWithArray: @[@"building", @"internet_access_yes"]];

typedef NS_ENUM(NSInteger, EOAResultCompareStep) {
    EOATopVisible = 0,
    EOAFoundWordCount, // more is better (top)
    EOAUnknownPhraseMatchWeight, // more is better (top)
    EOACompareAmenityTypeAdditional,
    EOASearchDistanceIfNotByName,
    EOACompareFirstNumberInName,
    EOACompareIntepolated,
    EOACompareDistanceToParentSearchResult, // makes sense only for inner subqueries
    EOACompareByName,
    EOACompareByDistance,
    EOAAmenityLastAndSortBySubtype
};

@interface OASearchUICore ()

- (OASearchResultCollection *)performShallowSearch:(Class)cl text:(NSString *)text matcher:(OAResultMatcher<OASearchResult *> *)matcher resortAll:(BOOL)resortAll removeDuplicates:(BOOL)removeDuplicates searchSettings:(OASearchSettings *)searchSettings;

@end

const static NSArray<NSNumber *> *compareStepValues = @[@(EOATopVisible),
                                                        @(EOAFoundWordCount),
                                                        @(EOAUnknownPhraseMatchWeight),
                                                        @(EOACompareAmenityTypeAdditional),
                                                        @(EOASearchDistanceIfNotByName),
                                                        @(EOACompareFirstNumberInName),
                                                        @(EOACompareIntepolated),
                                                        @(EOACompareDistanceToParentSearchResult),
                                                        @(EOACompareByName),
                                                        @(EOACompareByDistance),
                                                        @(EOAAmenityLastAndSortBySubtype)];

@interface OASearchResultComparator ()

@property (nonatomic) NSComparator comparator;
@property (nonatomic) OASearchPhrase *phrase;
@property (nonatomic) CLLocation *loc;
@property (nonatomic) BOOL sortByName;
@property (nonatomic) OASearchSortType sortType;

@end

@implementation OASearchResultComparator

- (instancetype) initWithPhrase:(OASearchPhrase *)phrase
{
    self = [super init];
    if (self)
    {
        _phrase = phrase;
        _loc = [phrase getLastTokenLocation];
        _sortByName = [phrase isSortByName];
        _sortType = [[phrase getSettings] getSortType];

        __weak OASearchResultComparator *weakSelf = self;
        _comparator = ^NSComparisonResult(OASearchResult * _Nonnull o1, OASearchResult * _Nonnull o2)
        {
            if (weakSelf.sortType == OASearchSortTypeOnlyByDistance)
            {
                NSComparisonResult r = [weakSelf compareDistance:o1 o2:o2];
                if (r != NSOrderedSame)
                    return r;
            }
            for (NSNumber *stepN in compareStepValues)
            {
                EOAResultCompareStep step = (EOAResultCompareStep) stepN.integerValue;
                NSComparisonResult r = [weakSelf compare:o1 o2:o2 comparator:weakSelf step:step];
                if (r != NSOrderedSame)
                    return r;
            }
            return NSOrderedSame;
        };
    }
    return self;
}

- (NSComparisonResult)compareDistance:(OASearchResult *)o1 o2:(OASearchResult *)o2
{
    if (!o1.location || !o2.location)
    {
        if (o1.location == o2.location)
            return NSOrderedSame;
        return o1.location ? NSOrderedDescending : NSOrderedAscending;
    }
    if (!_loc)
        return NSOrderedSame;
    double distance1 = [OAMapUtils getDistance:_loc.coordinate second:o1.location.coordinate];
    double distance2 = [OAMapUtils getDistance:_loc.coordinate second:o2.location.coordinate];
    return [OAUtilities compareDouble:distance1 y:distance2];
}

// -1 - means 1st is less (higher) than 2nd
- (NSComparisonResult) compare:(OASearchResult *)o1 o2:(OASearchResult *)o2 comparator:(OASearchResultComparator *)c step:(EOAResultCompareStep)step
{
    switch(step)
    {
        case EOATopVisible:
        {
            BOOL topVisible1 = [OAObjectType isTopVisible:o1.objectType];
            BOOL topVisible2 = [OAObjectType isTopVisible:o2.objectType];
            if (topVisible1 != topVisible2)
            {
                // NSOrderedAscending - means 1st is less than 2nd
                return topVisible1 ? NSOrderedAscending : NSOrderedDescending;
            }
            break;
        }
        case EOAFoundWordCount:
        {
            if (o1.getFoundWordCount != o2.getFoundWordCount)
                return [OAUtilities compareInt:o2.getFoundWordCount y:o1.getFoundWordCount];

            break;
        }
        case EOAUnknownPhraseMatchWeight:
        {
            // here we check how much each sub search result matches the phrase
            // also we sort it by type house -> street/poi -> city/postcode/village/other
            OASearchPhrase *ph = o1.requiredSearchPhrase;
            double o1PhraseWeight = o1.unknownPhraseMatchWeight;
            double o2PhraseWeight = o2.unknownPhraseMatchWeight;
            if (o1PhraseWeight == o2PhraseWeight && o1PhraseWeight / MAX_PHRASE_WEIGHT_TOTAL > 1.0)
            {
                if (![[ph getUnknownWordToSearchBuildingNameMatcher] matches:[OASearchPhrase stripBraces:o1.localeName]])
                    o1PhraseWeight--;
                if (![[ph getUnknownWordToSearchBuildingNameMatcher] matches:[OASearchPhrase stripBraces:o2.localeName]])
                    o2PhraseWeight--;
            }
            if (o1PhraseWeight != o2PhraseWeight)
                return [OAUtilities compareDouble:o2PhraseWeight y:o1PhraseWeight];

            break;
        }
        case EOASearchDistanceIfNotByName:
        {
            if (!c.sortByName) {
                double s1 = [o1 getSearchDistance:c.loc];
                double s2 = [o2 getSearchDistance:c.loc];
                if (s1 == s2)
                    break;
                else
                    return [OAUtilities compareDouble:s1 y:s2];
            }
            break;
        }
        case EOACompareFirstNumberInName:
        {
            NSString *localeName1 = o1.localeName == nil ? @"" : o1.localeName;
            NSString *localeName2 = o2.localeName == nil ? @"" : o2.localeName;
            int st1 = [OAUtilities extractFirstIntegerNumber:localeName1];
            int st2 = [OAUtilities extractFirstIntegerNumber:localeName2];
            if (st1 != st2)
                return [OAUtilities compareInt:st1 y:st2];

            break;
        }
        case EOACompareAmenityTypeAdditional:
        {
            if([o1.object isKindOfClass:OAPOIBaseType.class] && [o2.object isKindOfClass:OAPOIBaseType.class]) {
                BOOL additional1 = ((OAPOIBaseType *) o1.object).isAdditional;
                BOOL additional2 = ((OAPOIBaseType *) o2.object).isAdditional;
                if (additional1 != additional2)
                {
                    // NSOrderedAscending - means 1st is less than 2nd
                    return additional1 ? NSOrderedDescending : NSOrderedAscending;
                }
            }
            break;
        }
        case EOACompareIntepolated:
            if ([o1.object isKindOfClass:OABuilding.class] && [o2.object isKindOfClass:OABuilding.class])
            {
                OABuilding * building1 = (OABuilding *) o1.object;
                OABuilding * building2 = (OABuilding *) o2.object;
                bool interpolated1 = building1.building->interpolation != OsmAnd::Building::Interpolation::Disabled;
                bool interpolated2 = building2.building->interpolation != OsmAnd::Building::Interpolation::Disabled;
                if (interpolated1 != interpolated2)
                {
                    // interpolated second
                    return interpolated1 ? NSOrderedDescending : NSOrderedAscending;
                }
            }
            break;
        case EOACompareDistanceToParentSearchResult:
        {
            double s1 = o1.parentSearchResult == nil ? 0 : [o1.parentSearchResult getSearchDistance:c.loc];
            double s2 = o2.parentSearchResult == nil ? 0 : [o2.parentSearchResult getSearchDistance:c.loc];
            if (s1 == s2)
                break;
            else
                return [OAUtilities compareDouble:s1 y:s2];
        }
        case EOACompareByName:
        {
            NSString *localeName1 = o1.localeName == nil ? @"" : o1.localeName;
            NSString *localeName2 = o2.localeName == nil ? @"" : o2.localeName;
            QString qStr1 = QString::fromNSString(localeName1);
            QString qStr2 = QString::fromNSString(localeName2);
            qStr1.replace('-', ' ');
            qStr2.replace('-', ' ');
            int cmp = OsmAnd::ICU::ccompare(qStr1, qStr2);
            if (cmp != 0)
                return (NSComparisonResult)cmp;
            
            break;
        }
        case EOACompareByDistance:
        {
            double s1 = [o1 getSearchDistance:c.loc pd:1];
            double s2 = [o2 getSearchDistance:c.loc pd:1];
            if (s1 == s2)
                break;
            else
                return [OAUtilities compareDouble:s1 y:s2];
        }
        case EOAAmenityLastAndSortBySubtype:
        {
            BOOL am1 = std::dynamic_pointer_cast<const OsmAnd::Amenity>(o1.amenity) != nullptr;
            BOOL am2 = std::dynamic_pointer_cast<const OsmAnd::Amenity>(o2.amenity) != nullptr;
            if (am1 != am2)
            {
                return am1 ? NSOrderedDescending : NSOrderedAscending;
            }
            break;
        }
    }
    return NSOrderedSame;
}

@end


@interface OASearchResultCollection ()

@end

@implementation OASearchResultCollection
{
    NSMutableArray<OASearchResult *> *_searchResults;
}

- (instancetype)initWithPhrase:(OASearchPhrase *)phrase
{
    // a collection of results of the shared search is one as well
    if (![self isKindOfClass:OASharedSearchResultCollection.class] && [phrase isKindOfClass:OASharedSearchPhrase.class])
        return [[OASharedSearchResultCollection alloc] initWithPhrase:phrase];

    self = [super init];
    if (self)
    {
        _searchResults = [NSMutableArray array];
        _phrase = phrase;
        
    }
    return self;
}

- (NSMutableArray<OASearchResult *> *) getSearchResults
{
    return _searchResults;
}

- (OASearchResultCollection *) combineWithCollection:(OASearchResultCollection *)collection resort:(BOOL)resort removeDuplicates:(BOOL)removeDuplicates
{
    OASearchResultCollection *src = [[OASearchResultCollection alloc] initWithPhrase:_phrase];
    [src addSearchResults:_searchResults resortAll:NO removeDuplicates:NO];
    [src addSearchResults:[collection getSearchResults] resortAll:resort removeDuplicates:removeDuplicates];
    return src;
}

- (OASearchResultCollection *) addSearchResults:(NSArray<OASearchResult *> *)sr resortAll:(BOOL)resortAll removeDuplicates:(BOOL)removeDuplicates
{
    if (resortAll)
    {
        [_searchResults addObjectsFromArray:sr];
        [self uniteSearchResultsByOsmIdOrWikidata:_searchResults];
        [self sortSearchResults];
        if (removeDuplicates)
            [self filterSearchDuplicateResults];
    }
    else
    {
        if (!removeDuplicates)
        {
            [_searchResults addObjectsFromArray:sr];
        }
        else
        {
            NSMutableArray<OASearchResult *> *addedResults = [NSMutableArray arrayWithArray:sr];
            OASearchResultComparator *cmp = [[OASearchResultComparator alloc] initWithPhrase:_phrase];
            [addedResults sortUsingComparator:cmp.comparator];
            [self filterSearchDuplicateResults:addedResults];
            int i = 0;
            int j = 0;
            while(j < addedResults.count)
            {
                OASearchResult *addedResult = addedResults[j];
                if (i >= _searchResults.count)
                {
                    int k = 0;
                    bool same = false;
                    while (_searchResults.count > k && k < DEPTH_TO_CHECK_SAME_SEARCH_RESULTS)
                    {
                        if ([self sameSearchResult:addedResult r2:_searchResults[_searchResults.count - k - 1]])
                        {
                            same = true;
                            break;
                        }
                        k++;
                    }
                    if (!same)
                        [_searchResults addObject:addedResult];
                    
                    j++;
                    continue;
                }
                OASearchResult *existingResult = _searchResults[i];
                if ([self sameSearchResult:addedResult r2:existingResult])
                {
                    j++;
                    continue;
                }
                int compare = cmp.comparator(existingResult, addedResult);
                if (compare == 0)
                {
                    // existingResult == addedResult
                    j++;
                }
                else if(compare > 0)
                {
                    // existingResult > addedResult
                    [_searchResults addObject:addedResults[j]];
                    j++;
                }
                else
                {
                    // existingResult < addedResult
                    i++;
                }
            }
        }
    }
    [self calculateAddressString];
    return self;
}

- (void)uniteSearchResultsByOsmIdOrWikidata:(NSMutableArray<OASearchResult *> *)input
{
    NSMutableArray<OASearchResult *> *output = [NSMutableArray array];
    NSMutableDictionary<NSNumber *, NSNumber *> *osmIdMap = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, NSNumber *> *wikidataMap = [NSMutableDictionary dictionary];

    NSMutableDictionary<NSNumber *, NSMutableArray<OASearchResult *> *> *copyDataMap = [NSMutableDictionary dictionary];
    for (OASearchResult *sr in input)
    {
        if ([sr.object isKindOfClass:OAPOI.class])
        {
            OAPOI *that = (OAPOI *)sr.object;
            uint64_t osmId = [that getOsmId];
            NSNumber *osmIdObj = (that.obfId == [OAMapObject getInvalidObfId] || (int64_t)that.obfId < 0) ? nil : @(osmId);
            NSString *wikidata = [that getWikidata];

            if (that.isRouteTrack || that.isSuperRoute)
            {
                osmIdObj = nil;
                wikidata = nil; // do not merge routes
            }

            NSNumber *foundOsmIdIndexObj = osmIdObj != nil ? osmIdMap[osmIdObj] : nil;
            NSNumber *foundWikidataIndexObj = wikidata != nil ? wikidataMap[wikidata] : nil;

            int indexToUpdate = -1; // unique

            BOOL osmIdFound = (foundOsmIdIndexObj != nil);
            BOOL wikidataFound = (foundWikidataIndexObj != nil);
            if (osmIdFound && wikidataFound && ![foundOsmIdIndexObj isEqualToNumber:foundWikidataIndexObj])
            {
                NSLog(@"Warning: foundOsmIdIndex != foundWikidataIndex (should never happens)");
                indexToUpdate = [foundOsmIdIndexObj intValue];
            }
            else if (osmIdFound || wikidataFound)
            {
                indexToUpdate = osmIdFound ? [foundOsmIdIndexObj intValue] : [foundWikidataIndexObj intValue];
            }

            if (indexToUpdate == -1)
            {
                [output addObject:sr];
                indexToUpdate = (int)(output.count - 1);
            }
            else
            {
                NSNumber *idxKey = @(indexToUpdate);
                if (!copyDataMap[idxKey]) {
                    copyDataMap[idxKey] = [NSMutableArray array];
                }
                [copyDataMap[idxKey] addObject:sr];
            }

            NSNumber *indexObj = @(indexToUpdate);
            if (osmIdObj != nil)
            {
                osmIdMap[osmIdObj] = indexObj;
            }
            if (wikidata != nil)
            {
                wikidataMap[wikidata] = indexObj;
            }
        }
        else
        {
            [output addObject:sr];
        }
    }

    if (copyDataMap.count > 0)
    {
        NSString *lang = [[_phrase getSettings] getLang];
        for (NSNumber *indexKey in copyDataMap)
        {
            NSMutableArray<OASearchResult *> *sr = copyDataMap[indexKey];
            int indexToUpdate = [indexKey intValue];
            OASearchResult *r = output[indexToUpdate];
            [sr insertObject:r atIndex:0];
            [sr sortUsingComparator:^NSComparisonResult(OASearchResult *s1, OASearchResult *s2) {
                double w1 = [s1 resourceWeight];
                double w2 = [s2 resourceWeight];

                if (w1 != w2) {
                    return w1 > w2 ? NSOrderedAscending : NSOrderedDescending;
                }

                if ([s1.object isKindOfClass:OAPOI.class] && [(OAPOI *)s1.object isRouteArticle] &&
                    [s2.object isKindOfClass:OAPOI.class] && [(OAPOI *)s2.object isRouteArticle])
                {
                    NSString *l1 = [BaseDetailsObject getLangForTravel:(OAPOI *)s1.object];
                    NSString *l2 = [BaseDetailsObject getLangForTravel:(OAPOI *)s2.object];
                    if (![l1 isEqualToString:l2])
                    {
                        return [l1 isEqualToString:lang] ? NSOrderedAscending : NSOrderedDescending;
                    }
                }
                return NSOrderedSame;
            }];

            output[indexToUpdate] = [self uniteData:sr];
        }
    }

    if (input.count != output.count)
    {
        [input removeAllObjects];
        [input addObjectsFromArray:output];
    }
}

- (OASearchResult *) uniteData:(NSMutableArray<OASearchResult *> *)list
{
    OASearchResult *unique = list[0];
    [list removeObjectAtIndex:0];

    BaseDetailsObject *base = [[BaseDetailsObject alloc] initWithObject:unique.object lang:[[_phrase getSettings] getLang]];
    for (OASearchResult *iterated in list)
    {
        [base addObject:iterated.object];
        unique.object = [base syntheticAmenity];
        if (iterated.otherNames != nil)
        {
            if (![iterated.localeName isEqualToString:unique.localeName])
            {
                [iterated.otherNames addObject:iterated.localeName];
            }
            if (unique.otherNames == nil)
            {
                unique.otherNames = [NSMutableArray array];
            }
            else if (![unique.otherNames isKindOfClass:[NSMutableArray class]])
            {
                unique.otherNames = [unique.otherNames mutableCopy];
            }
            for (NSString *name in iterated.otherNames)
            {
                if (![unique.otherNames containsObject:name])
                {
                    [(NSMutableArray *)unique.otherNames addObject:name];
                }
            }
        }

        if (iterated.otherWordsMatch != nil)
        {
            if (unique.otherWordsMatch == nil)
            {
                unique.otherWordsMatch = [NSMutableSet set];
            }
            [unique.otherWordsMatch addObjectsFromArray:[iterated.otherWordsMatch allObjects]];
        }

        if (iterated.unknownPhraseMatchWeight > unique.unknownPhraseMatchWeight)
        {
            unique.unknownPhraseMatchWeight = iterated.unknownPhraseMatchWeight;
        }
    }
    return unique;
}

- (NSArray<OASearchResult *> *)getVisibleSpatialSearchResults
{
    return [self getCurrentSearchResults];
}

- (BOOL)isSkipSorting
{
    return NO;
}

- (BOOL)hasMoreSpatialSearchResults
{
    return NO;
}

- (BOOL)showMoreSpatialSearchResults
{
    return NO;
}

- (NSArray<OASearchResult *> *) getCurrentSearchResults
{
    return [NSArray arrayWithArray:_searchResults];
}

- (void) calculateAddressString
{
    NSString *dominatedCity = @"";
    NSMutableDictionary<NSString *, NSNumber *> *cities = [NSMutableDictionary dictionary];

    for (OASearchResult *s in _searchResults) {
        if (s.cityName.length > 0) {
            NSInteger freq = cities[s.cityName].integerValue + 1;
            cities[s.cityName] = @(freq);
            if (freq >= DOMINATED_CITY_CRITERIA) {
                dominatedCity = s.cityName;
                break;
            }
        }
    }

    for (OASearchResult *s in _searchResults) {
        const auto amenity = std::dynamic_pointer_cast<const OsmAnd::Amenity>(s.amenity);
        if (!amenity || s.addressName.length > 0) {
            continue;
        }
        [OASearchResultCollection updateSearchResultAddress:s amenity:amenity dominatedCity:dominatedCity];
    }
}

- (void) sortSearchResults
{
    OASearchResultComparator *cmp = [[OASearchResultComparator alloc] initWithPhrase:_phrase];
    [_searchResults sortUsingComparator:cmp.comparator];
}

- (void) filterSearchDuplicateResults
{
    [self filterSearchDuplicateResults:_searchResults];
}

- (void) filterSearchDuplicateResults:(NSMutableArray<OASearchResult *> *)lst
{
    for (NSInteger i = 0; i < (NSInteger)lst.count; )
    {
        OASearchResult *current = lst[i];
        BOOL duplicate = NO;
        NSInteger startCheck = MAX(i - DEPTH_TO_CHECK_SAME_SEARCH_RESULTS, 0);
        for (NSInteger j = i - 1; j >= startCheck; j--)
        {
            OASearchResult *prevAdded = lst[j];
            if ([self sameSearchResult:prevAdded r2:current])
            {
                duplicate = YES;
                double wDiff = fabs(current.unknownPhraseMatchWeight - prevAdded.unknownPhraseMatchWeight);
                if ([OAObjectType getTypeWeight:current.objectType] > [OAObjectType getTypeWeight:prevAdded.objectType] && wDiff <= 1)
                {
                    [lst replaceObjectAtIndex:j withObject:current];
                }
                break;
            }
        }
        if (duplicate)
        {
            [lst removeObjectAtIndex:i];
        }
        else
        {
            i++;
        }
    }
}

+ (long) getOsmId:(std::shared_ptr<const OsmAnd::Amenity>)amenity
{
    OsmAnd::ObfObjectId initAmenityId = amenity->id;
    if (initAmenityId.isShiftedID())
        return initAmenityId.getOsmId();
    else
        return initAmenityId.makeAmenityRightShift();
}

+ (QString)getAdditionalInfo:(std::shared_ptr<const OsmAnd::Amenity>)amenity key:(QString)key
{
    QHash<QString, QString> decodedValues = amenity->getDecodedValuesHash();
    return decodedValues.value(key); // Returns empty QString if not found
}

- (BOOL) sameSearchResult:(OASearchResult *)r1 r2:(OASearchResult *)r2
{
    BOOL isSameType = r1.objectType == r2.objectType;
    bool interpolated = false;
    if (isSameType)
    {
        if (r1.objectType == EOAObjectTypeIndexItem || r1.objectType == EOAObjectTypeGpxTrack)
        {
            return [r1.localeName isEqualToString:r2.localeName];
        }
        if (r2.objectType == EOAObjectTypeHouse && [r2.object isKindOfClass:OABuilding.class])
        {
            OABuilding * building = (OABuilding *) r2.object;
            bool streetEquals = [r1.localeRelatedObjectName isEqualToString:r2.localeRelatedObjectName];
            interpolated = streetEquals && building.building->interpolation != OsmAnd::Building::Interpolation::Disabled;
        }
    }
    if (r1.location && r2.location && ![OAObjectType isTopVisible:r1.objectType] && ![OAObjectType isTopVisible:r2.objectType])
    {
        if (r1.objectType == r2.objectType && r1.objectType == EOAObjectTypeStreet)
        {
            return [OAMapUtils areLocationEqual:r1.location l2:r2.location];
        }
        std::shared_ptr<const OsmAnd::Amenity> a1;
        if (r1.objectType == EOAObjectTypePoi)
            a1 = r1.amenity;

        std::shared_ptr<const OsmAnd::Amenity> a2;
        if (r2.objectType == EOAObjectTypePoi)
            a2 = r2.amenity;

        if ([r1.localeName isEqualToString:r2.localeName])
        {
            double similarityRadius = 30;
            if (a1 && a2)
            {
                // here 2 points are amenity
                BOOL isEqualId = [OASearchResultCollection getOsmId:a1] == [OASearchResultCollection getOsmId:a2];
                if (isEqualId && ([FILTER_DUPLICATE_POI_SUBTYPE containsObject:a1->subType.toNSString()] || [FILTER_DUPLICATE_POI_SUBTYPE containsObject:a2->subType.toNSString()]))
                    return true;
                else if (a1->type != a2->type)
                    return false;
                
                if (a1->type == QStringLiteral("natural"))
                {
                    similarityRadius = 50000;
                }
                else if (a1->subType == a2->subType)
                {
                    if (a1->subType.contains(QStringLiteral("cn_ref")) || a1->subType.contains(QStringLiteral("wn_ref"))
                        || (a1->subType.startsWith(QStringLiteral("route_hiking_")) && a1->subType.endsWith(QStringLiteral("n_poi"))))
                    {
                        similarityRadius = 50000;
                    }
                    QString routeId = [OASearchResultCollection getAdditionalInfo:a1 key:"route_id"];
                    if (!routeId.isEmpty() && routeId == [OASearchResultCollection getAdditionalInfo:a2 key:"route_id"]) {
                        similarityRadius = 1000000;
                    }
                }
            }
            else if([OAObjectType isAddress:r1.objectType] && [OAObjectType isAddress:r2.objectType])
            {
                if (interpolated)
                {
                    similarityRadius = 1000;
                }
                else
                {
                    similarityRadius = 100;
                }
            }
            return [r1.location distanceFromLocation:r2.location] < similarityRadius;
        }
    }
    else if (r1.object && r2.object)
    {
        return [r1.object isEqual:r2.object];
    }
    return false;
}

+ (NSString *) getMainCityName:(NSString *)cityName
{
    NSString *mainCity = cityName;
    if ([cityName containsString:@","])
    {
        NSRange range = [cityName rangeOfString:@","];
        mainCity = [cityName substringToIndex:range.location];
        mainCity = [mainCity stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    }
    return mainCity;
}

+ (NSString *) createAddressString:(NSString *)cityName mainCity:(NSString *)mainCity dominatedCity:(NSString *)dominatedCity addr:(NSString *)addr
{
    BOOL isCityEmpty = (cityName == nil || cityName.length == 0);
    if (dominatedCity != nil && [dominatedCity isEqualToString:mainCity])
    {
        NSString *suffix = isCityEmpty ? @"" : [NSString stringWithFormat:@", %@", cityName];
        return [NSString stringWithFormat:@"%@%@", addr, suffix];
    }
    else
    {
        NSString *prefix = isCityEmpty ? @"" : [NSString stringWithFormat:@"%@, ", cityName];
        return [NSString stringWithFormat:@"%@%@", prefix, addr];
    }
}

+ (OASearchResult *)searchResultWithPoi:(OAPOI *)poi phrase:(OASearchPhrase *)phrase
{
    OASearchSettings *settings = [phrase getSettings];
    OASearchResult *result = [[OASearchResult alloc] initWithPhrase:phrase];
    result.object = poi;
    result.objectType = EOAObjectTypePoi;
    result.location = [[CLLocation alloc] initWithLatitude:poi.latitude longitude:poi.longitude];
    result.preferredZoom = PREFERRED_POI_ZOOM;
    NSString *name = [poi getName:[settings getLang] transliterate:[settings isTransliterate]];
    result.localeName = name.length > 0 ? name : [poi getSubTypeStr];
    result.cityName = poi.cityName;

    NSString *city = result.cityName ?: @"";
    NSString *street = [poi getAdditionalInfo:@"addr_street"];
    if (street.length == 0)
    {
        result.addressName = city;
    }
    else
    {
        NSString *houseNumber = [poi getAdditionalInfo:@"addr_housenumber"];
        NSString *addr = houseNumber.length > 0 ? [NSString stringWithFormat:@"%@ %@", street, houseNumber] : street;
        result.addressName = [self createAddressString:result.cityName mainCity:[self getMainCityName:city] dominatedCity:nil addr:addr];
    }
    return result;
}

+ (void) updateSearchResultAddress:(OASearchResult *)s amenity:(std::shared_ptr<const OsmAnd::Amenity>)amenity dominatedCity:(NSString *)dominatedCity
{
    NSString *city = s.cityName ?: @"";
    NSString *mainCity = [self getMainCityName:city];
    QString qStreetName = [OASearchResultCollection getAdditionalInfo:amenity key:"addr_street"];
    if (qStreetName.isEmpty())
    {
        s.addressName = city;
    }
    else
    {
        QString qHouseNumber = [OASearchResultCollection getAdditionalInfo:amenity key:"addr_housenumber"];
        NSString *hno = qHouseNumber.toNSString();
        NSString *streetName = qStreetName.toNSString();
        NSString *addr = streetName;
        if (hno != nil && hno.length > 0)
        {
            addr = [NSString stringWithFormat:@"%@ %@", streetName, hno];
        }
        s.addressName = [self createAddressString:s.cityName mainCity:mainCity dominatedCity:dominatedCity addr:addr];
    }
}

@end


@implementation OASearchUICore
{
    OASearchPhrase *_phrase;
    OASearchResultCollection *_currentSearchResult;
    
    dispatch_queue_t _taskQueue;
    OAAtomicInteger *_requestNumber;
    int totalLimit; // -1 unlimited - not used
    BOOL _searchActive;

    NSMutableArray<OASearchCoreAPI *> *_apis;
    OASearchSettings *_searchSettings;
    OAPOIHelper *_poiTypes;
}

- (instancetype)initWithLang:(NSString *)lang transliterate:(BOOL)transliterate
{
    self = [super init];
    if (self)
    {
        _taskQueue = dispatch_queue_create("OASearchUICore_taskQueue", DISPATCH_QUEUE_SERIAL);
        _requestNumber = [OAAtomicInteger atomicInteger:0];
        totalLimit = -1;
        _apis = [NSMutableArray array];
        _poiTypes = [OAPOIHelper sharedInstance];
        
        _searchSettings = [[OASearchSettings alloc] init];
        _searchSettings = [_searchSettings setLang:lang transliterateIfMissing:transliterate];
        _phrase = [OASearchPhrase emptyPhrase:_searchSettings];
        _currentSearchResult = [[OASearchResultCollection alloc] initWithPhrase:_phrase];
    }
    return self;
}

- (OASearchCoreAPI *) getApiByClass:(Class)cl
{
    for (OASearchCoreAPI *a in _apis)
        if ([a isKindOfClass:cl])
            return a;
    return nil;
}

- (void)shallowSearchAsync:(Class)cl text:(NSString *)text matcher:(OAResultMatcher<OASearchResult *> *)matcher completion:(void (^)(OASearchResultCollection *))completion
{
    [self shallowSearchAsync:cl text:text matcher:matcher resortAll:YES removeDuplicates:YES completion:completion];
}

- (void)shallowSearchAsync:(Class)cl text:(NSString *)text matcher:(OAResultMatcher<OASearchResult *> *)matcher resortAll:(BOOL)resortAll removeDuplicates:(BOOL)removeDuplicates completion:(void (^)(OASearchResultCollection *))completion
{
    [self shallowSearchAsync:cl text:text matcher:matcher resortAll:resortAll removeDuplicates:removeDuplicates searchSettings:[self getSearchSettings] completion:completion];
}

- (void)shallowSearchAsync:(Class)cl text:(NSString *)text matcher:(OAResultMatcher<OASearchResult *> *)matcher resortAll:(BOOL)resortAll removeDuplicates:(BOOL)removeDuplicates searchSettings:(OASearchSettings *)searchSettings completion:(void (^)(OASearchResultCollection *))completion
{
    OASearchSettings *settings = [[OASearchSettings alloc] initWithSettings:searchSettings];
    dispatch_async(_taskQueue, ^{
        OASearchResultCollection *collection = nil;
        @try
        {
            collection = [self performShallowSearch:cl text:text matcher:matcher resortAll:resortAll removeDuplicates:removeDuplicates searchSettings:settings];
        }
        @catch (NSException *error)
        {
            NSLog(@"OASearchUICore.shallowSearchAsync error %@", error);
        }
        if (completion)
            completion(collection);
    });
}

- (OASearchResultCollection *) performShallowSearch:(Class)cl text:(NSString *)text matcher:(OAResultMatcher<OASearchResult *> *)matcher resortAll:(BOOL)resortAll removeDuplicates:(BOOL)removeDuplicates searchSettings:(OASearchSettings *)searchSettings
{
    OASearchCoreAPI *api = [self getApiByClass:cl];
    if (api)
    {
        OASearchPhrase *sphrase = [_phrase generateNewPhrase:text settings:searchSettings];
        [self preparePhrase:sphrase];
        OAAtomicInteger *ai = [OAAtomicInteger atomicInteger:0];
        OASearchResultMatcher *rm = [[OASearchResultMatcher alloc] initWithMatcher:matcher phrase:sphrase request:[ai get] requestNumber:ai totalLimit:totalLimit];
        [api search:sphrase resultMatcher:rm];
        
        OASearchResultCollection *collection = [[OASearchResultCollection alloc] initWithPhrase:sphrase];
        [collection addSearchResults:[rm getRequestResults] resortAll:resortAll removeDuplicates:removeDuplicates];

        NSLog(@">> Shallow Search phrase %@ %d", [_phrase toString], (int)([rm getRequestResults].count));

        return collection;
    }
    return nil;
}

- (void) initApi
{
    OASearchAmenityByNameAPI *amenitiesApi = [[OASearchAmenityByNameAPI alloc] init];
    [_apis addObject:[[OASearchLocationAndUrlAPI alloc] initWithAPI:amenitiesApi]];
    OASearchAmenityTypesAPI *searchAmenityTypesAPI = [[OASearchAmenityTypesAPI alloc] init];
    [_apis addObject:searchAmenityTypesAPI];
    [_apis addObject:[[OASearchAmenityByTypeAPI alloc] initWithTypesAPI:searchAmenityTypesAPI]];
    [_apis addObject:amenitiesApi];
    OASearchBuildingAndIntersectionsByStreetAPI *streetsApi = [[OASearchBuildingAndIntersectionsByStreetAPI alloc] init];
    [_apis addObject:streetsApi];
    OASearchStreetByCityAPI *cityApi = [[OASearchStreetByCityAPI alloc] initWithAPI:streetsApi];
    [_apis addObject:cityApi];
    OATownCitiesCache *townCitiesCache = [[OATownCitiesCache alloc] init];
    [_apis addObject:[[OASearchAddressByNameAPI alloc] initWithCityApi:cityApi streetsApi:streetsApi longDistance:FALSE townCitiesCache:townCitiesCache]];
    [_apis addObject:[[OASearchAddressByNameAPI alloc] initWithCityApi:cityApi streetsApi:streetsApi longDistance:TRUE townCitiesCache:townCitiesCache]];
}

- (void) clearCustomSearchPoiFilters
{
    for (OASearchCoreAPI *capi in _apis)
        if ([capi isKindOfClass:[OASearchAmenityTypesAPI class]])
            [((OASearchAmenityTypesAPI *) capi) clearCustomFilters];
}

- (void) addCustomSearchPoiFilter:(OACustomSearchPoiFilter *)poiFilter priority:(int)priority
{
    for (OASearchCoreAPI *capi in _apis)
        if ([capi isKindOfClass:[OASearchAmenityTypesAPI class]])
            [((OASearchAmenityTypesAPI *) capi) addCustomFilter:poiFilter priority:priority];
}

- (void) setActivePoiFiltersByOrder:(NSArray<NSString *> *)filterOrders
{
    for (OASearchCoreAPI *capi : _apis)
    {
        if ([capi isKindOfClass:[OASearchAmenityTypesAPI class]])
            [((OASearchAmenityTypesAPI *) capi) setActivePoiFiltersByOrder:filterOrders];
    }
}

- (void) registerAPI:(OASearchCoreAPI *)api
{
    [_apis addObject:api];
}


- (OASearchResultCollection *)createResultCollectionForPhrase:(OASearchPhrase *)phrase api:(id)api
{
    return [[OASearchResultCollection alloc] initWithPhrase:phrase];
}

- (OASearchResultCollection *) getCurrentSearchResult
{
    return _currentSearchResult;
}

- (OASearchPhrase *) getPhrase
{
    return _phrase;
}

- (OASearchSettings *) getSearchSettings
{
    return _searchSettings;
}

- (void) updateSettings:(OASearchSettings *)settings
{
    _searchSettings = settings;
}

- (void) filterCurrentResults:(OASearchPhrase *)phrase matcher:(OAResultMatcher<OASearchResult *> *)matcher
{
    if (!matcher)
        return;
    
    NSArray<OASearchResult *> *l = [_currentSearchResult getSearchResults];
    for (OASearchResult *r in l)
    {
        if ([self filterOneResult:r phrase:phrase])
            [matcher publish:r];
        
        if ([matcher isCancelled])
            return;
    }
}

- (BOOL) filterOneResult:(OASearchResult *)object phrase:(OASearchPhrase *)phrase
{
    if (![phrase isSearchTypeAllowed:object.objectType])
        return NO;

    OANameStringMatcher *nameStringMatcher = [phrase getFirstUnknownNameStringMatcher];
    return [nameStringMatcher matches:object.localeName] || [nameStringMatcher matchesMap:object.otherNames];
}

- (BOOL) selectSearchResult:(OASearchResult *)r
{
    _phrase = [_phrase selectWord:r];
    return YES;
}

- (OASearchPhrase *) resetPhrase
{
    _phrase = [_phrase generateNewPhrase:@"" settings:_searchSettings];
    return _phrase;
}

- (OASearchPhrase *) resetPhrase:(NSString *)text
{
    _phrase = [_phrase generateNewPhrase:text settings:_searchSettings];
    return _phrase;
}

- (void) cancelSearch:(BOOL)sync
{
    [_requestNumber incrementAndGet];
    while (sync && _searchActive)
        [NSThread sleepForTimeInterval:0.01];
}

- (void) search:(NSString *)text delayedExecution:(BOOL)delayedExecution matcher:(OAResultMatcher<OASearchResult *> *)matcher
{
    int request = [_requestNumber incrementAndGet];
    _searchActive = YES;
    OASearchPhrase *phrase = [_phrase generateNewPhrase:text settings:_searchSettings];
    _phrase = phrase;
    NSLog(@"> Search phrase %@", [_phrase toString]);
    
    dispatch_async(_taskQueue, ^{
        @try
        {
            if (_onSearchStart)
                _onSearchStart();
            
            OASearchResultMatcher *rm = [[OASearchResultMatcher alloc] initWithMatcher:matcher phrase:phrase request:request requestNumber:_requestNumber totalLimit:totalLimit];
            [rm searchStarted:phrase];
            if (delayedExecution)
            {
                NSTimeInterval startTime = CACurrentMediaTime();
                BOOL filtered = NO;
                while (CACurrentMediaTime() - startTime <= TIMEOUT_BETWEEN_CHARS)
                {
                    if ([rm isCancelled])
                        return;
                    
                    [NSThread sleepForTimeInterval:TIMEOUT_BEFORE_FILTER];
                    
                    if (!filtered)
                    {
                        OASearchResultCollection *quickRes = [[OASearchResultCollection alloc] initWithPhrase:phrase];
                        [self filterCurrentResults:phrase matcher:[[OAResultMatcher alloc] initWithPublishFunc:^BOOL(OASearchResult *__autoreleasing *searchResult) {
                            [[quickRes getSearchResults] addObject:*searchResult];
                            return YES;
                        } cancelledFunc:^BOOL{
                            return [rm isCancelled];
                        }]];
                        
                        if (![rm isCancelled])
                        {
                            _currentSearchResult = quickRes;
                            [rm filterFinished:phrase];
                        }
                        filtered = YES;
                    }
                }
            }
            else
            {
                [NSThread sleepForTimeInterval:TIMEOUT_BEFORE_SEARCH];
            }
            
            if ([rm isCancelled])
                return;
            
            [OAMemoryLog.sharedInstance onSearchRun];
            [self searchInBackground:phrase matcher:rm];
            if (![rm isCancelled])
            {
                OASearchResultCollection *collection = [[OASearchResultCollection alloc] initWithPhrase:phrase];
                [collection addSearchResults:[rm getRequestResults] resortAll:YES removeDuplicates:YES];
                NSLog(@">> Search phrase %@ %d", [phrase toString], (int)([rm getRequestResults].count));
                _currentSearchResult = collection;
                [rm searchFinished:phrase];
                if (_onResultsComplete)
                    _onResultsComplete();
            }
        }
        @catch (NSException *e)
        {
            NSLog(@"OASearchUICore.search error %@", e);
        }
        @finally
        {
            _searchActive = NO;
        }
    });
}

- (BOOL) isSearchMoreAvailable:(OASearchPhrase *)phrase
{
    for (OASearchCoreAPI *api in _apis)
        if ([api isSearchAvailable:phrase] && [api getSearchPriority:phrase] >= 0 && [api isSearchMoreAvailable:phrase])
            return YES;

    return NO;
}

- (int) getMinimalSearchRadius:(OASearchPhrase *)phrase
{
    int radius = INT_MAX;
    for (OASearchCoreAPI *api in _apis)
    {
        if ([api isSearchAvailable:phrase] && [api getSearchPriority:phrase] != -1)
        {
            int apiMinimalRadius = [api getMinimalSearchRadius:phrase];
            if (apiMinimalRadius > 0 && apiMinimalRadius < radius)
                radius = apiMinimalRadius;
        }
    }
    return radius;
}

- (int) getNextSearchRadius:(OASearchPhrase *)phrase
{
    int radius = INT_MAX;
    for (OASearchCoreAPI *api in _apis)
    {
        if ([api isSearchAvailable:phrase] && [api getSearchPriority:phrase] != -1)
        {
            int apiNextSearchRadius = [api getNextSearchRadius:phrase];
            if (apiNextSearchRadius > 0 && apiNextSearchRadius < radius)
                radius = apiNextSearchRadius;
        }
    }
    return radius;
}

- (BOOL) isSpatialSearchRadius:(OASearchPhrase *)phrase
{
    return NO;
}
    
- (OAPOIBaseType *) getUnselectedPoiType
{
    for (OASearchCoreAPI *capi in _apis)
    {
        if ([capi isKindOfClass:OASearchAmenityByTypeAPI.class]) {
            return [((OASearchAmenityByTypeAPI *) capi) getUnselectedPoiType];
        }
    }
    return nil;
}

- (NSString *) getCustomNameFilter
{
    for (OASearchCoreAPI *capi : _apis)
    {
        if ([capi isKindOfClass:OASearchAmenityByTypeAPI.class]) {
            return [((OASearchAmenityByTypeAPI *) capi) getNameFilter];
        }
    }
    return nil;
}

- (void) searchInBackground:(OASearchPhrase *)phrase matcher:(OASearchResultMatcher *)matcher
{
    [self preparePhrase:phrase];
    NSMutableArray<OASearchCoreAPI *> *lst = [NSMutableArray arrayWithArray:_apis];
    [lst sortUsingComparator:^NSComparisonResult(OASearchCoreAPI * _Nonnull o1, OASearchCoreAPI * _Nonnull o2) {
        return [OAUtilities compareInt:[o1 getSearchPriority:phrase] y:[o2 getSearchPriority:phrase]];
    }];

    for (OASearchCoreAPI *api in lst)
    {
        if ([matcher isCancelled])
            break;
        
        if (![api isSearchAvailable:phrase] || [api getSearchPriority:phrase] == -1)
            continue;
        
        try
        {
            @autoreleasepool {
                [api search:phrase resultMatcher:matcher];
            }
            if (![matcher isCancelled])
                [matcher apiSearchFinished:api phrase:phrase];
        }
        catch (NSException *e)
        {
            NSLog(@"OASearchUICore.searchInBackground error %@", e);
        }

        if ([api isSearchDone:phrase])
            break;
    }
}

- (void) preparePhrase:(OASearchPhrase *)phrase
{
    for (OASearchWord *sw in [phrase getWords])
        if (sw.result && sw.result.resourceId)
            [phrase selectFile:sw.result.resourceId];

    [phrase sortFiles];
}

@end
