//
//  OAQuickSearchHelper.h
//  OsmAnd
//
//  Created by Alexey Kulish on 27/01/2017.
//  Copyright © 2017 OsmAnd. All rights reserved.
//

#import <Foundation/Foundation.h>
#import "OASearchCoreFactory.h"

@class OASearchUICore, OASearchResultCollection, OASearchResult, QuadRect, OAHistoryItem;
@class OASGpxFile, OAObservable;

@interface SearchIndexItemAPI : OASearchBaseAPI

@end

@interface OASearchFavoritesAPI : OASearchBaseAPI

@end

@interface OASearchFavoritesCategoryAPI : OASearchBaseAPI

@end

@interface OASearchGpxAPI : OASearchBaseAPI

@end

@interface OASearchWptAPI : OASearchBaseAPI

- (void)setWptData:(NSArray<OASGpxFile *> *)geoDocList paths:(NSArray *)paths;

@end

@interface OASearchHistoryAPI : OASearchBaseAPI

+ (OASearchResult *)searchResultForHistoryItem:(OAHistoryItem *)item NS_SWIFT_NAME(searchResult(for:));

@end


@interface OAQuickSearchHelper : NSObject

+ (OAQuickSearchHelper *)instance;
+ (void)refreshCustomPoiFiltersWhenReady;

@property (nonatomic, readonly) OAObservable *mapsWithoutSpatialSearchChangedObservable;

- (OASearchUICore *) getCore;
- (OASearchResultCollection *) getResultCollection;
- (void) setResultCollection:(OASearchResultCollection *)resultCollection;
- (void) refreshCustomPoiFilters;
- (void) cancelSearch:(BOOL)sync;
- (void)setResourcesForSearchUICore;
// again only for the shared search: the C++ one adds its apis to those it has
- (void) initSearchUICore;
- (BOOL)updateSearchEngine:(CLLocation *)location;
- (NSArray<NSString *> *)mapsWithoutSpatialSearch;

- (void) searchCityLocations:(NSString *)text
          searchLocation:(CLLocation *)searchLocation
            searchBBox31:(QuadRect *)searchBBox31
            allowedTypes:(NSArray<NSString *> *)allowedTypes
                   limit:(NSInteger)limit
              onComplete:(void (^)(NSArray<OASearchResult *> *searchResults))onComplete;


- (void)cancelSearchCities;
// Completes on the main queue for the latest active request; cancellation suppresses the callback.
- (void)searchCitiesAsync:(NSString *)text
             allowedTypes:(NSArray<NSString *> *)allowedTypes
                cityLimit:(NSInteger)cityLimit
               onComplete:(void (^)(NSMutableArray *amenities))onComplete;

@end
