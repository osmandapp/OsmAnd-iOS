//
//  OAPOILayer.m
//  OsmAnd
//
//  Created by Alexey Kulish on 11/06/2017.
//  Copyright © 2017 OsmAnd. All rights reserved.
//

#import "OAPOILayer.h"
#import "OAMapViewController.h"
#import "OAMapRendererView.h"
#import "OAPOI.h"
#import "OAPOIType.h"
#import "OAPOICategory.h"
#import "OAPOILocationType.h"
#import "OAPOIMyLocationType.h"
#import "OAPOIUIFilter.h"
#import "OARenderedObject.h"
#import "OAAmenityExtendedNameFilter.h"
#import "OAPOIHelper.h"
#import "OAPOIHelper+cpp.h"
#import "OAAmenitySearcher.h"
#import "OAAmenitySearcher+cpp.h"
#import "OATargetPoint.h"
#import "Localization.h"
#import "OAPOIFiltersHelper.h"
#import "OAWikipediaPlugin.h"
#import "OAPluginsHelper.h"
#import "OAAppSettings.h"
#import "OsmAndSharedWrapper.h"
#import "OARenderedObject.h"
#import "OARenderedObject+cpp.h"
#import "OAPointDescription.h"
#import "QuadTree.h"
#import "QuadRect.h"
#import "OAMapTopPlace.h"
#import "OANativeUtilities.h"
#import "OAPOILayerTopPlacesProvider.h"
#import "OASearchResult.h"
#import "OAAddress.h"
#import "OAQuickSearchListItem.h"
#import "OAQuickSearchTableController.h"
#import "OAPOIViewController.h"
#import "OsmAnd_Maps-Swift.h"

#include "OACoreResourcesAmenityIconProvider.h"
#include <OsmAndCore/Data/Amenity.h>
#include <OsmAndCore/Data/ObfPoiSectionInfo.h>
#include <OsmAndCore/Data/ObfMapObject.h>
#include <OsmAndCore/Map/AmenitySymbolsProvider.h>
#include <OsmAndCore/Map/MapObjectsSymbolsProvider.h>
#include <OsmAndCore/ObfDataInterface.h>
#include <OsmAndCore/Map/BillboardRasterMapSymbol.h>
#include <OsmAndCore/Map/IOnPathMapSymbol.h>
#include <OsmAndCore/Map/IMapTiledSymbolsProvider.h>
#include <OsmAndCore/Map/MapMarkerBuilder.h>
#include <OsmAndCore/Map/MapMarkersCollection.h>
#include <OsmAndCore/Map/MapMarker.h>
#include <QMutex>
#include <QWaitCondition>
#include <algorithm>
#include <cmath>
#include <limits>

static const NSInteger kPoiSearchRadius = 50; // AMENITY_SEARCH_RADIUS
static const NSInteger kPoiSearchRadiusForRelation = 500; // AMENITY_SEARCH_RADIUS_FOR_RELATION
static const NSInteger START_ZOOM = 5;
static const NSTimeInterval kWikiSymbolsCacheWaitInterval = 0.05;
static const unsigned long kWikiOnlineAmenitiesWaitIntervalMs = 50;
static const uint32_t kMinPoiCacheSize = 64;
static const uint32_t kPoiVisibleTilesMargin = 2;
static const int kWikiOnlineRequestTilesMargin = 1;
static char kTopPlacesCacheQueueKey;

const QString TAG_POI_LAT_LON = QStringLiteral("osmand_poi_lat_lon");

static BOOL OAAcceptTopIndexFiltersForType(NSArray<OAPOIUIFilter *> *topIndexFilters,
                                           NSArray<OAPOIUIFilter *> *otherFilters,
                                           OAPOIType *type,
                                           const QHash<QString, QString> &values)
{
    OAPOICategory *category = type.category;
    NSString *subcategory = type.name;
    for (OAPOIUIFilter *filter in otherFilters)
    {
        if ([filter accept:category subcategory:subcategory])
            return YES;
    }
    for (OAPOIUIFilter *filter in topIndexFilters)
    {
        OATopIndexFilter *topIndexFilter = filter.additionalFilter;
        const QString value = values.value(QString::fromNSString(topIndexFilter.poiSubType));
        if ([filter accept:category subcategory:subcategory]
            && value.compare(QString::fromNSString([topIndexFilter getValue]), Qt::CaseInsensitive) == 0)
            return YES;
    }
    return NO;
}

static BOOL OAAcceptTopIndexFilters(NSArray<OAPOIUIFilter *> *topIndexFilters,
                                    NSArray<OAPOIUIFilter *> *otherFilters,
                                    OAPOIType *type,
                                    const std::shared_ptr<const OsmAnd::Amenity> &amenity,
                                    const QHash<QString, QString> &values)
{
    if (OAAcceptTopIndexFiltersForType(topIndexFilters, otherFilters, type, values))
        return YES;

    OAPOIHelper *helper = [OAPOIHelper sharedInstance];
    const auto categories = amenity->getDecodedCategories();
    for (int i = 1; i < categories.size(); i++)
    {
        NSString *category = categories[i].category.toNSString();
        NSString *subcategory = categories[i].subcategory.toNSString();
        OAPOIType *otherType = [helper getPoiTypeByCategory:category name:subcategory]
                ?: [[OAPOIType alloc] initWithName:subcategory category:[[OAPOICategory alloc] initWithName:category]];
        if (OAAcceptTopIndexFiltersForType(topIndexFilters, otherFilters, otherType, values))
            return YES;
    }
    return NO;
}

static BOOL OABoundsContainCoordinate(QuadRect *bounds, CLLocationCoordinate2D coordinate)
{
    if (!bounds || !CLLocationCoordinate2DIsValid(coordinate))
        return NO;

    const BOOL latitudeInBounds = coordinate.latitude <= bounds.top && coordinate.latitude >= bounds.bottom;
    if (!latitudeInBounds)
        return NO;

    if (bounds.left <= bounds.right)
        return coordinate.longitude >= bounds.left && coordinate.longitude <= bounds.right;

    return coordinate.longitude >= bounds.left || coordinate.longitude <= bounds.right;
}

static uint32_t OACalculatePoiCacheSize(CGSize viewSize, uint32_t rasterTileSize)
{
    if (rasterTileSize == 0)
        return kMinPoiCacheSize;

    const double diagonal = std::hypot(viewSize.width, viewSize.height);
    const double visibleTilesPerSide = std::ceil(diagonal / rasterTileSize) + kPoiVisibleTilesMargin;
    const uint32_t cacheSize = (uint32_t)(visibleTilesPerSide * visibleTilesPerSide);
    return std::max(kMinPoiCacheSize, cacheSize);
}

static uint64_t OAResolveSyntheticObjectId(uint64_t rawId, double latitude, double longitude, NSString *name, uint64_t salt)
{
    const uint64_t invalidId = [OAMapObject getInvalidObfId];
    if (rawId != 0 && rawId != invalidId)
        return rawId;

    const uint64_t latHash = static_cast<uint64_t>(llround((latitude + 90.0) * 1000000.0));
    const uint64_t lonHash = static_cast<uint64_t>(llround((longitude + 180.0) * 1000000.0));
    const uint64_t nameHash = static_cast<uint64_t>(qHash(QString::fromNSString(name ?: @"")));
    uint64_t syntheticId = (latHash << 21) ^ lonHash ^ nameHash ^ salt;
    syntheticId &= static_cast<uint64_t>(std::numeric_limits<int64_t>::max());
    return syntheticId != 0 ? syntheticId : 1;
}

static uint64_t OAResolveSyntheticAmenityId(OAPOI *poi)
{
    return OAResolveSyntheticObjectId(poi.obfId, poi.latitude, poi.longitude, poi.name, static_cast<uint64_t>([poi getTravelEloNumber]));
}

static CLLocationCoordinate2D OAAddressResultCoordinate(OASearchResult *result)
{
    if (result.location)
        return result.location.coordinate;
    OAAddress *address = (OAAddress *)result.object;
    return CLLocationCoordinate2DMake(address.latitude, address.longitude);
}

static OASearchResult *OAAddressSearchResultFromObject(id object)
{
    if ([object isKindOfClass:SelectedMapObject.class])
        object = ((SelectedMapObject *)object).object;
    if ([object isKindOfClass:OASearchResult.class] && [((OASearchResult *)object).object isKindOfClass:OAAddress.class])
        return object;
    return nil;
}

static uint64_t OAResolveSyntheticAddressId(OASearchResult *result)
{
    OAAddress *address = (OAAddress *)result.object;
    const CLLocationCoordinate2D coordinate = OAAddressResultCoordinate(result);
    return OAResolveSyntheticObjectId(address.addrId, coordinate.latitude, coordinate.longitude, address.name, 0);
}

static OsmAnd::AreaI OATileBoundsForVisibleBBox31(const OsmAnd::AreaI& visibleBBox31,
                                                  const OsmAnd::ZoomLevel zoom,
                                                  const int tilesMargin)
{
    if (zoom == OsmAnd::InvalidZoomLevel || visibleBBox31.width() <= 0 || visibleBBox31.height() <= 0)
        return OsmAnd::AreaI();

    const auto topLeftTileId = OsmAnd::Utilities::getTileId(visibleBBox31.topLeft, zoom);
    const auto bottomRightTileId = OsmAnd::Utilities::getTileId(visibleBBox31.bottomRight, zoom);
    const auto maxTileId = static_cast<int>((1u << static_cast<uint32_t>(zoom)) - 1u);
    const auto expandedTopLeftTileId = OsmAnd::TileId::fromXY(
        qBound(0, topLeftTileId.x - tilesMargin, maxTileId),
        qBound(0, topLeftTileId.y - tilesMargin, maxTileId));
    const auto expandedBottomRightTileId = OsmAnd::TileId::fromXY(
        qBound(0, bottomRightTileId.x + tilesMargin, maxTileId),
        qBound(0, bottomRightTileId.y + tilesMargin, maxTileId));

    auto result = OsmAnd::Utilities::tileBoundingBox31(expandedTopLeftTileId, zoom);
    result.enlargeToInclude(OsmAnd::Utilities::tileBoundingBox31(expandedBottomRightTileId, zoom));
    return result;
}

static OsmAnd::AreaI OATileBoundsForVisibleTiles(const QVector<OsmAnd::TileId>& visibleTiles,
                                                 const OsmAnd::ZoomLevel zoom,
                                                 const int tilesMargin)
{
    if (zoom == OsmAnd::InvalidZoomLevel || visibleTiles.isEmpty())
        return OsmAnd::AreaI();

    int minTileX = std::numeric_limits<int>::max();
    int minTileY = std::numeric_limits<int>::max();
    int maxTileX = std::numeric_limits<int>::min();
    int maxTileY = std::numeric_limits<int>::min();
    for (const auto& tileId : visibleTiles)
    {
        minTileX = std::min(minTileX, tileId.x);
        minTileY = std::min(minTileY, tileId.y);
        maxTileX = std::max(maxTileX, tileId.x);
        maxTileY = std::max(maxTileY, tileId.y);
    }

    const auto maxTileId = static_cast<int>((1u << static_cast<uint32_t>(zoom)) - 1u);
    const auto topLeftTileId = OsmAnd::TileId::fromXY(
        qBound(0, minTileX - tilesMargin, maxTileId),
        qBound(0, minTileY - tilesMargin, maxTileId));
    const auto bottomRightTileId = OsmAnd::TileId::fromXY(
        qBound(0, maxTileX + tilesMargin, maxTileId),
        qBound(0, maxTileY + tilesMargin, maxTileId));

    auto result = OsmAnd::Utilities::tileBoundingBox31(topLeftTileId, zoom);
    result.enlargeToInclude(OsmAnd::Utilities::tileBoundingBox31(bottomRightTileId, zoom));
    return result;
}

static std::shared_ptr<const OsmAnd::Amenity> OASyntheticAmenityFromPoi(OAPOI *poi)
{
    if (!poi || ![poi hasLocation])
        return nullptr;

    const BOOL hasCanonicalPoiType = poi.type != nil
        && poi.type.category != nil
        && !NSStringIsEmpty(poi.type.category.name)
        && !NSStringIsEmpty(poi.type.name);
    const QString categoryName = QString::fromNSString(
        hasCanonicalPoiType ? poi.type.category.name : (poi.type.category.name ?: OSM_WIKI_CATEGORY));
    const QString subTypeName = QString::fromNSString(
        hasCanonicalPoiType ? poi.type.name : (poi.subType.length > 0 ? poi.subType : (poi.type.name ?: @"wikiplace")));

    auto amenity = std::make_shared<OsmAnd::Amenity>(std::shared_ptr<const OsmAnd::ObfPoiSectionInfo>());
    amenity->id.id = OAResolveSyntheticAmenityId(poi);
    amenity->position31 = OsmAnd::Utilities::convertLatLonTo31(OsmAnd::LatLon(poi.latitude, poi.longitude));
    amenity->nativeName = QString::fromNSString(poi.name ?: @"");
    amenity->type = categoryName;
    amenity->subType = subTypeName;
    amenity->regionName = QString::fromNSString(poi.regionName ?: @"");
    amenity->travelElo = [poi getTravelEloNumber];

    if (poi.localizedNames.count > 0)
    {
        for (NSString *key in poi.localizedNames)
            amenity->localizedNames.insert(QString::fromNSString(key), QString::fromNSString(poi.localizedNames[key]));
    }
    if (!NSStringIsEmpty(poi.enName))
        amenity->localizedNames.insert(QStringLiteral("en"), QString::fromNSString(poi.enName));

    NSString *preferredLang = OAAppSettings.sharedManager.settingPrefMapLanguage.get;
    if (!NSStringIsEmpty(preferredLang) && !NSStringIsEmpty(poi.nameLocalized) && !poi.localizedNames[preferredLang])
        amenity->localizedNames.insert(QString::fromNSString(preferredLang), QString::fromNSString(poi.nameLocalized));

    if (hasCanonicalPoiType)
    {
        OsmAnd::Amenity::DecodedCategory decodedCategory;
        decodedCategory.category = categoryName;
        decodedCategory.subcategory = subTypeName;
        amenity->decodedCategoriesOverride.push_back(decodedCategory);
    }
    else
    {
        const auto subtypes = subTypeName.split(';', Qt::SkipEmptyParts);
        for (const auto& subtype : OsmAnd::constOf(subtypes))
        {
            OsmAnd::Amenity::DecodedCategory decodedCategory;
            decodedCategory.category = categoryName;
            decodedCategory.subcategory = subtype;
            amenity->decodedCategoriesOverride.push_back(decodedCategory);
        }
    }

    NSDictionary<NSString *, NSString *> *additionalInfo = [poi getAdditionalInfo];
    for (NSString *key in additionalInfo)
        amenity->decodedValuesOverride.insert(QString::fromNSString(key), QString::fromNSString(additionalInfo[key]));

    if (poi.type && !NSStringIsEmpty(poi.type.name))
        amenity->decodedValuesOverride.insert(QStringLiteral("osmand_poi_key"), QString::fromNSString(poi.type.name));

    return amenity;
}

static std::shared_ptr<const OsmAnd::Amenity> OASyntheticAmenityFromAddressResult(OASearchResult *result)
{
    const CLLocationCoordinate2D coordinate = OAAddressResultCoordinate(result);
    NSString *iconName = [OAQuickSearchListItem getIconName:result];
    if (!CLLocationCoordinate2DIsValid(coordinate) || NSStringIsEmpty(iconName))
        return nullptr;

    auto amenity = std::make_shared<OsmAnd::Amenity>(std::shared_ptr<const OsmAnd::ObfPoiSectionInfo>());
    amenity->id.id = OAResolveSyntheticAddressId(result);
    amenity->position31 = OsmAnd::Utilities::convertLatLonTo31(OsmAnd::LatLon(coordinate.latitude, coordinate.longitude));
    amenity->nativeName = QString::fromNSString([OAQuickSearchTableController addressTitleForSearchResult:result] ?: @"");
    amenity->decodedValuesOverride.insert(QString::fromNSString(GPX_ICON), QString::fromNSString(iconName));
    return amenity;
}

typedef NS_ENUM(NSInteger, OATopWikiOnlineAmenitiesState)
{
    OATopWikiOnlineAmenitiesStateUndefined = -1,
    OATopWikiOnlineAmenitiesStateLoading,
    OATopWikiOnlineAmenitiesStateReady,
    OATopWikiOnlineAmenitiesStateFailed,
    OATopWikiOnlineAmenitiesStateCancelled
};

@interface OATopWikiOnlineAmenitiesRequest : NSObject
{
@public
    uint64_t requestId;
    OsmAnd::AreaI visibleBBox31;
    OsmAnd::PointI center31;
    OsmAnd::ZoomLevel zoom;
    OATopWikiOnlineAmenitiesState state;
    QList<std::shared_ptr<const OsmAnd::Amenity>> amenities;
}

- (instancetype)initWithRequestId:(uint64_t)requestId
                    visibleBBox31:(const OsmAnd::AreaI&)visibleBBox31
                         center31:(const OsmAnd::PointI&)center31
                             zoom:(OsmAnd::ZoomLevel)zoom;

@end

static BOOL OAIsValidVisibleState(const OsmAnd::AreaI& visibleBBox31, const OsmAnd::ZoomLevel zoom)
{
    return zoom != OsmAnd::InvalidZoomLevel && visibleBBox31.width() > 0 && visibleBBox31.height() > 0;
}

static BOOL OAIsRequestApplicableToVisibleState(
    OATopWikiOnlineAmenitiesRequest *request,
    const BOOL hasLatestVisibleState,
    const OsmAnd::AreaI& latestVisibleTilesBBox31,
    const OsmAnd::ZoomLevel latestVisibleZoom)
{
    return request
        && hasLatestVisibleState
        && request->zoom == latestVisibleZoom
        && request->visibleBBox31.width() > 0
        && request->visibleBBox31.height() > 0
        && request->visibleBBox31.contains(latestVisibleTilesBBox31);
}

static QuadRect *OAQuadRectFromArea31(const OsmAnd::AreaI& bbox31)
{
    if (bbox31.width() <= 0 || bbox31.height() <= 0)
        return nil;

    return [[QuadRect alloc] initWithLeft:OsmAnd::Utilities::get31LongitudeX(bbox31.left())
                                      top:OsmAnd::Utilities::get31LatitudeY(bbox31.top())
                                    right:OsmAnd::Utilities::get31LongitudeX(bbox31.right())
                                   bottom:OsmAnd::Utilities::get31LatitudeY(bbox31.bottom())];
}

static QuadRect *OAExpandedVisibleQuadRect(const OsmAnd::AreaI& visibleBBox31, const OsmAnd::ZoomLevel zoom)
{
    const auto expandedBBox31 = OATileBoundsForVisibleBBox31(visibleBBox31, zoom, kWikiOnlineRequestTilesMargin);
    return OAIsValidVisibleState(expandedBBox31, zoom) ? OAQuadRectFromArea31(expandedBBox31) : nil;
}

@interface OATopWikiOnlineAmenitiesController : NSObject
{
    PoiUIFilterDataProvider *_dataProvider;
    std::weak_ptr<OsmAnd::AmenitySymbolsProvider> _symbolsProvider;
    QMutex _stateMutex;
    QWaitCondition _stateWaitCondition;
    uint64_t _nextRequestId;
    OsmAnd::AreaI _latestVisibleBBox31;
    OsmAnd::AreaI _latestVisibleTilesBBox31;
    OsmAnd::ZoomLevel _latestVisibleZoom;
    BOOL _hasLatestVisibleState;
    OATopWikiOnlineAmenitiesRequest *_activeRequest;
    BOOL _invalidated;
    void (^_dataReadyHandler)(const QList<std::shared_ptr<const OsmAnd::Amenity>>&);
    dispatch_queue_t _loadQueue;
}

- (instancetype)initWithDataProvider:(PoiUIFilterDataProvider *)dataProvider;
- (void)setSymbolsProvider:(const std::shared_ptr<OsmAnd::AmenitySymbolsProvider>&)symbolsProvider;
- (void)setDataReadyHandler:(void (^)(const QList<std::shared_ptr<const OsmAnd::Amenity>>&))dataReadyHandler;
- (void)updateVisibleBBox31:(OsmAnd::AreaI)visibleBBox31
                visibleTiles:(const QVector<OsmAnd::TileId>&)visibleTiles
                       zoom:(OsmAnd::ZoomLevel)zoom;
- (void)invalidate;
- (BOOL)obtainAmenitiesForTileId:(OsmAnd::TileId)tileId
                            zoom:(OsmAnd::ZoomLevel)zoom
                     isCancelled:(const std::function<bool()>&)isCancelled
                        response:(OsmAnd::AmenitySymbolsProvider::ExternalAmenitiesResponse&)outResponse;
- (BOOL)waitForRequest:(nullable OATopWikiOnlineAmenitiesRequest *)request
           isCancelled:(const std::function<bool()>&)isCancelled
              response:(OsmAnd::AmenitySymbolsProvider::ExternalAmenitiesResponse&)outResponse;
- (void)dispatchLoadForRequest:(OATopWikiOnlineAmenitiesRequest *)request;
- (void)completeLoadForRequest:(OATopWikiOnlineAmenitiesRequest *)request
                        loaded:(BOOL)loaded
                     amenities:(const QList<std::shared_ptr<const OsmAnd::Amenity>>&)amenities;
- (BOOL)isCurrentRequest:(nullable OATopWikiOnlineAmenitiesRequest *)request;
- (BOOL)shouldCancelLoadForRequest:(nullable OATopWikiOnlineAmenitiesRequest *)request;
- (BOOL)cancelRequest:(nullable OATopWikiOnlineAmenitiesRequest *)request;
- (BOOL)loadAmenitiesForVisibleBBox31:(const OsmAnd::AreaI&)visibleBBox31
                             center31:(const OsmAnd::PointI&)center31
                                 zoom:(OsmAnd::ZoomLevel)zoom
                          isCancelled:(const std::function<bool()>&)isCancelled
                            amenities:(QList<std::shared_ptr<const OsmAnd::Amenity>> *)amenities;
- (void)invalidateCurrentProviderTiles;

@end

@implementation OATopWikiOnlineAmenitiesRequest

- (instancetype)initWithRequestId:(uint64_t)newRequestId
                    visibleBBox31:(const OsmAnd::AreaI&)newVisibleBBox31
                         center31:(const OsmAnd::PointI&)newCenter31
                             zoom:(OsmAnd::ZoomLevel)newZoom
{
    self = [super init];
    if (self)
    {
        requestId = newRequestId;
        visibleBBox31 = newVisibleBBox31;
        center31 = newCenter31;
        zoom = newZoom;
        state = OATopWikiOnlineAmenitiesStateLoading;
        amenities.clear();
    }
    return self;
}

@end

@implementation OATopWikiOnlineAmenitiesController

- (instancetype)initWithDataProvider:(PoiUIFilterDataProvider *)dataProvider
{
    self = [super init];
    if (self)
    {
        _dataProvider = dataProvider;
        _nextRequestId = 1;
        _latestVisibleTilesBBox31 = OsmAnd::AreaI();
        _latestVisibleZoom = OsmAnd::InvalidZoomLevel;
        _hasLatestVisibleState = NO;
        _activeRequest = nil;
        _invalidated = NO;
        _loadQueue = dispatch_queue_create("com.osmand.topWikiOnlie.loadQueue", DISPATCH_QUEUE_SERIAL);
    }
    return self;
}

- (void)setSymbolsProvider:(const std::shared_ptr<OsmAnd::AmenitySymbolsProvider>&)symbolsProvider
{
    QMutexLocker scopedLocker(&_stateMutex);
    _symbolsProvider = symbolsProvider;
}

- (void)setDataReadyHandler:(void (^)(const QList<std::shared_ptr<const OsmAnd::Amenity>>&))dataReadyHandler
{
    QMutexLocker scopedLocker(&_stateMutex);
    _dataReadyHandler = [dataReadyHandler copy];
}

- (BOOL)isCurrentRequest:(nullable OATopWikiOnlineAmenitiesRequest *)request
{
    return request
        && !_invalidated
        && _activeRequest == request
        && OAIsRequestApplicableToVisibleState(request, _hasLatestVisibleState, _latestVisibleTilesBBox31, _latestVisibleZoom);
}

- (BOOL)shouldCancelLoadForRequest:(nullable OATopWikiOnlineAmenitiesRequest *)request
{
    QMutexLocker scopedLocker(&_stateMutex);
    return !request
        || _invalidated
        || request->state != OATopWikiOnlineAmenitiesStateLoading
        || ![self isCurrentRequest:request];
}

- (BOOL)cancelRequest:(nullable OATopWikiOnlineAmenitiesRequest *)request
{
    if (!request || request->state == OATopWikiOnlineAmenitiesStateCancelled)
        return NO;

    request->state = OATopWikiOnlineAmenitiesStateCancelled;
    request->amenities.clear();
    if (_activeRequest == request)
        _activeRequest = nil;
    return YES;
}

- (void)updateVisibleBBox31:(OsmAnd::AreaI)visibleBBox31
                visibleTiles:(const QVector<OsmAnd::TileId>&)visibleTiles
                       zoom:(OsmAnd::ZoomLevel)zoom
{
    BOOL shouldWakeStateWaiters = NO;
    QuadRect *rectToKeep = nil;
    {
        QMutexLocker scopedLocker(&_stateMutex);
        const auto visibleTilesBBox31 = OATileBoundsForVisibleTiles(visibleTiles, zoom, 0);
        _latestVisibleBBox31 = visibleBBox31;
        _latestVisibleTilesBBox31 = visibleTilesBBox31;
        _latestVisibleZoom = zoom;
        _hasLatestVisibleState = OAIsValidVisibleState(visibleTilesBBox31, zoom);
        if (_invalidated)
            return;

        if (_activeRequest && ![self isCurrentRequest:_activeRequest])
        {
            const BOOL shouldKeepLatestRectLoads = _activeRequest->zoom == _latestVisibleZoom;
            shouldWakeStateWaiters = [self cancelRequest:_activeRequest];
            rectToKeep = shouldKeepLatestRectLoads ? OAExpandedVisibleQuadRect(_latestVisibleTilesBBox31, _latestVisibleZoom) : nil;
        }
    }

    if (shouldWakeStateWaiters)
    {
        _stateWaitCondition.wakeAll();
        [_dataProvider cancelWikiOnlineLoadingExcept:rectToKeep];
    }
}

- (void)invalidate
{
    BOOL shouldWakeStateWaiters = NO;
    {
        QMutexLocker scopedLocker(&_stateMutex);
        if (_invalidated)
            return;

        shouldWakeStateWaiters = [self cancelRequest:_activeRequest];
        _invalidated = YES;
        _latestVisibleBBox31 = OsmAnd::AreaI();
        _latestVisibleTilesBBox31 = OsmAnd::AreaI();
        _latestVisibleZoom = OsmAnd::InvalidZoomLevel;
        _hasLatestVisibleState = NO;
        _activeRequest = nil;
    }

    if (shouldWakeStateWaiters)
        _stateWaitCondition.wakeAll();
    [_dataProvider cancelWikiOnlineLoadingExcept:nil];
    _stateWaitCondition.wakeAll();
    [self invalidateCurrentProviderTiles];
}

- (BOOL)obtainAmenitiesForTileId:(OsmAnd::TileId)tileId
                            zoom:(OsmAnd::ZoomLevel)zoom
                     isCancelled:(const std::function<bool()>&)isCancelled
                        response:(OsmAnd::AmenitySymbolsProvider::ExternalAmenitiesResponse&)outResponse
{
    outResponse.amenities.clear();
    
    OATopWikiOnlineAmenitiesRequest *request = nil;
    BOOL shouldStartLoad = NO;
    BOOL shouldWakeStateWaiters = NO;
    QuadRect *rectToKeep = nil;
    {
        QMutexLocker scopedLocker(&_stateMutex);
        if (_invalidated)
            return NO;

        if (!_hasLatestVisibleState || _latestVisibleZoom != zoom)
            return NO;

        const auto requestedTileBBox31 = OsmAnd::Utilities::tileBoundingBox31(tileId, zoom);
        if (!_latestVisibleTilesBBox31.contains(requestedTileBBox31))
            return NO;

        if (OAIsRequestApplicableToVisibleState(_activeRequest, _hasLatestVisibleState, _latestVisibleTilesBBox31, _latestVisibleZoom))
        {
            request = _activeRequest;
        }
        else
        {
            const BOOL shouldKeepLatestRectLoads = !_activeRequest || _activeRequest->zoom == _latestVisibleZoom;
            shouldWakeStateWaiters = [self cancelRequest:_activeRequest];
            rectToKeep = shouldKeepLatestRectLoads ? OAExpandedVisibleQuadRect(_latestVisibleTilesBBox31, _latestVisibleZoom) : nil;
            const auto requestVisibleBBox31 = _latestVisibleTilesBBox31;
            if (!OAIsValidVisibleState(requestVisibleBBox31, _latestVisibleZoom))
                return NO;

            request = [[OATopWikiOnlineAmenitiesRequest alloc] initWithRequestId:_nextRequestId++
                                                                   visibleBBox31:requestVisibleBBox31
                                                                        center31:_latestVisibleBBox31.center()
                                                                            zoom:_latestVisibleZoom];
            _activeRequest = request;
            shouldStartLoad = YES;
        }
    }

    if (shouldWakeStateWaiters)
    {
        _stateWaitCondition.wakeAll();
        [_dataProvider cancelWikiOnlineLoadingExcept:rectToKeep];
    }

    if (shouldStartLoad)
    {
        _stateWaitCondition.wakeAll();
        [self dispatchLoadForRequest:request];
    }

    return [self waitForRequest:request
                    isCancelled:isCancelled
                       response:outResponse];
}

- (BOOL)waitForRequest:(nullable OATopWikiOnlineAmenitiesRequest *)request
           isCancelled:(const std::function<bool()>&)isCancelled
              response:(OsmAnd::AmenitySymbolsProvider::ExternalAmenitiesResponse&)outResponse
{
    QMutexLocker scopedLocker(&_stateMutex);
    while (true)
    {
        if (_invalidated)
        {
            outResponse.amenities.clear();
            return NO;
        }

        if (!request)
        {
            outResponse.amenities.clear();
            return NO;
        }

        switch (request->state)
        {
            case OATopWikiOnlineAmenitiesStateReady:
                if (![self isCurrentRequest:request])
                {
                    outResponse.amenities.clear();
                    return NO;
                }
                outResponse.amenities = request->amenities;
                return YES;
            case OATopWikiOnlineAmenitiesStateFailed:
            case OATopWikiOnlineAmenitiesStateCancelled:
                outResponse.amenities.clear();
                return NO;
            case OATopWikiOnlineAmenitiesStateLoading:
            case OATopWikiOnlineAmenitiesStateUndefined:
                break;
        }

        if (![self isCurrentRequest:request])
        {
            outResponse.amenities.clear();
            return NO;
        }

        if (isCancelled && isCancelled())
            return NO;

        _stateWaitCondition.wait(&_stateMutex, kWikiOnlineAmenitiesWaitIntervalMs);
    }
}

- (void)dispatchLoadForRequest:(OATopWikiOnlineAmenitiesRequest *)request
{
    __weak OATopWikiOnlineAmenitiesController *weakSelf = self;
    dispatch_async(_loadQueue, ^{
        OATopWikiOnlineAmenitiesController *strongSelf = weakSelf;
        if (!strongSelf || !request)
            return;

        if ([strongSelf shouldCancelLoadForRequest:request])
            return;

        QList<std::shared_ptr<const OsmAnd::Amenity>> amenities;
        const auto requestCancelled =
            [weakSelf, request]() -> bool
            {
                OATopWikiOnlineAmenitiesController *controller = weakSelf;
                return !controller || [controller shouldCancelLoadForRequest:request];
            };
        const BOOL loaded = [strongSelf loadAmenitiesForVisibleBBox31:request->visibleBBox31
                                                             center31:request->center31
                                                                 zoom:request->zoom
                                                          isCancelled:requestCancelled
                                                            amenities:&amenities];
        [strongSelf completeLoadForRequest:request loaded:loaded amenities:amenities];
    });
}

- (void)completeLoadForRequest:(OATopWikiOnlineAmenitiesRequest *)request
                        loaded:(BOOL)loaded
                     amenities:(const QList<std::shared_ptr<const OsmAnd::Amenity>>&)amenities
{
    void (^dataReadyHandler)(const QList<std::shared_ptr<const OsmAnd::Amenity>>&) = nil;
    {
        QMutexLocker scopedLocker(&_stateMutex);
        if (!request)
            return;

        if (request->state == OATopWikiOnlineAmenitiesStateCancelled || ![self isCurrentRequest:request])
        {
            request->amenities.clear();
        }
        else if (loaded)
        {
            request->state = OATopWikiOnlineAmenitiesStateReady;
            request->amenities = amenities;
        }
        else
        {
            request->state = OATopWikiOnlineAmenitiesStateFailed;
            request->amenities.clear();
            if (_activeRequest == request)
                _activeRequest = nil;
        }

        if (loaded
            && !_invalidated
            && _activeRequest == request
            && OAIsRequestApplicableToVisibleState(request, _hasLatestVisibleState, _latestVisibleTilesBBox31, _latestVisibleZoom))
        {
            dataReadyHandler = [_dataReadyHandler copy];
        }
    }

    _stateWaitCondition.wakeAll();

    if (dataReadyHandler)
        dataReadyHandler(amenities);
}

- (BOOL)loadAmenitiesForVisibleBBox31:(const OsmAnd::AreaI&)visibleBBox31
                             center31:(const OsmAnd::PointI&)center31
                                 zoom:(OsmAnd::ZoomLevel)zoom
                          isCancelled:(const std::function<bool()>&)isCancelled
                            amenities:(QList<std::shared_ptr<const OsmAnd::Amenity>> *)amenities
{
    if (amenities)
        amenities->clear();

    if (!_dataProvider)
        return NO;

    OAResultMatcher<OAPOI *> *matcher =
        [[OAResultMatcher<OAPOI *> alloc] initWithPublishFunc:^BOOL(OAPOI *__autoreleasing *poi) {
            Q_UNUSED(poi);
            return !isCancelled || !isCancelled();
        } cancelledFunc:^BOOL{
            return isCancelled && isCancelled();
        }];

    const auto centerLatLon = OsmAnd::Utilities::convert31ToLatLon(center31);
    const double topLatitude = OsmAnd::Utilities::get31LatitudeY(visibleBBox31.top());
    const double bottomLatitude = OsmAnd::Utilities::get31LatitudeY(visibleBBox31.bottom());
    const double leftLongitude = OsmAnd::Utilities::get31LongitudeX(visibleBBox31.left());
    const double rightLongitude = OsmAnd::Utilities::get31LongitudeX(visibleBBox31.right());

    NSArray<OAPOI *> *pois = [_dataProvider searchAmenitiesWithLat:centerLatLon.latitude
                                                               lon:centerLatLon.longitude
                                                       topLatitude:topLatitude
                                                    bottomLatitude:bottomLatitude
                                                     leftLongitude:leftLongitude
                                                    rightLongitude:rightLongitude
                                                              zoom:zoom
                                                           matcher:matcher];
    if (isCancelled && isCancelled())
    {
        if (amenities)
            amenities->clear();
        return NO;
    }

    for (OAPOI *poi in pois)
    {
        if (isCancelled && isCancelled())
        {
            if (amenities)
                amenities->clear();
            return NO;
        }

        const auto amenity = OASyntheticAmenityFromPoi(poi);
        if (amenity && amenities)
            amenities->push_back(amenity);
    }

    if (amenities)
    {
        std::stable_sort(amenities->begin(), amenities->end(),
            [](const std::shared_ptr<const OsmAnd::Amenity>& left,
               const std::shared_ptr<const OsmAnd::Amenity>& right) -> bool
            {
                const bool leftHasTravelElo = left && left->travelElo >= 0;
                const bool rightHasTravelElo = right && right->travelElo >= 0;
                if (leftHasTravelElo != rightHasTravelElo)
                    return leftHasTravelElo;

                if (leftHasTravelElo && rightHasTravelElo && left->travelElo != right->travelElo)
                    return left->travelElo > right->travelElo;

                return left && right
                    ? static_cast<int64_t>(left->id.id) < static_cast<int64_t>(right->id.id)
                    : static_cast<bool>(left);
            });
    }

    return YES;
}

- (void)invalidateCurrentProviderTiles
{
    std::shared_ptr<OsmAnd::AmenitySymbolsProvider> symbolsProvider;
    {
        QMutexLocker scopedLocker(&_stateMutex);
        symbolsProvider = _symbolsProvider.lock();
    }

    if (symbolsProvider)
        symbolsProvider->invalidateTiles();
}

@end

@interface OAPOILayer ()

- (void)updateWikiOnlineAmenitiesControllerVisibleState;
- (void)invalidateWikiOnlineAmenitiesController;
- (void)resetNotifiedTiles;
- (BOOL)isOnTopPlacesCacheQueue;
- (void)resetNotifiedTilesOnTopPlacesCacheQueue;
- (void)scheduleTopPlacesCacheRefresh;
- (void)scheduleTopPlacesCacheRefreshForTileId:(OsmAnd::TileId)tileId zoom:(OsmAnd::ZoomLevel)zoom;

@end

@implementation OAPOILayer
{
    BOOL _showPoiOnMap;
    BOOL _showWikiOnMap;

    OAPOIUIFilter *_poiUiFilter;
    NSArray<OAPOIUIFilter *> *_poiUiFilters;
    OAPOIUIFilter *_wikiUiFilter;
    NSString *_poiNameFilterQuery;
    OAAmenityExtendedNameFilter *_poiUiNameFilter;
    OAAmenityExtendedNameFilter *_wikiUiNameFilter;
    NSString *_poiCategoryName;
    NSString *_poiFilterName;
    NSString *_poiTypeName;
    NSString *_poiKeyword;
    NSString *_prefLang;
    NSArray<OASearchResult *> *_customSearchResults;
    NSDictionary<NSNumber *, OASearchResult *> *_customAddressResults;
    NSDictionary<NSNumber *, OAPOI *> *_customPois;

    OAPOIFiltersHelper *_filtersHelper;
    OAPOILayerTopPlacesProvider *_topPlacesProvider;
    
    std::shared_ptr<OsmAnd::AmenitySymbolsProvider> _amenitySymbolsProvider;
    std::shared_ptr<OsmAnd::AmenitySymbolsProvider> _wikiSymbolsProvider;
    OATopWikiOnlineAmenitiesController *_wikiOnlineAmenitiesController;
    BOOL _topPlacesEnabled;
    CGFloat _topPlacesTextScale;
    EOAWikiDataSourceType _topPlacesWikiDataSourceType;
    NSSet<NSString *> *_topPlacesWikipediaResourceIds;
    QVector<OsmAnd::TileId> _notifiedTiles;
    OsmAnd::ZoomLevel _notifiedZoom;
    dispatch_queue_t _topPlacesCacheQueue;
    BOOL _topPlacesCacheRefreshScheduled;
    NSMutableSet<NSString *> *_pendingTopPlacesDirtyTileKeys;
    
    CGSize _screenSize;
}

- (void)onMapFrameAnimatorsUpdated
{
    [self updateWikiOnlineAmenitiesControllerVisibleState];
    [_topPlacesProvider drawTopPlacesIfNeeded:NO];
}

- (void)initLayer
{
    [super initLayer];

    _screenSize = CGSizeMake([OAUtilities calculateScreenWidth], [OAUtilities calculateScreenHeight]);

    _filtersHelper = [OAPOIFiltersHelper sharedInstance];
    _topPlacesTextScale = 1.f;
    _topPlacesWikipediaResourceIds = [NSSet set];
    _topPlacesProvider = [[OAPOILayerTopPlacesProvider alloc] initWithTopPlaceBaseOrder:(int)[self getTopPlaceBaseOrder]];
    _notifiedZoom = OsmAnd::InvalidZoomLevel;
    _topPlacesCacheQueue = dispatch_queue_create("com.osmand.topplaces.cacheRefresh", DISPATCH_QUEUE_SERIAL);
    dispatch_queue_set_specific(_topPlacesCacheQueue, &kTopPlacesCacheQueueKey, &kTopPlacesCacheQueueKey, NULL);
    _topPlacesCacheRefreshScheduled = NO;
    _pendingTopPlacesDirtyTileKeys = [NSMutableSet set];
}

- (NSString *) layerId
{
    return kPoiLayerId;
}

- (void)updateWikiOnlineAmenitiesControllerVisibleState
{
    if (!_wikiOnlineAmenitiesController)
        return;

    __block OsmAnd::AreaI visibleBBox31;
    __block QVector<OsmAnd::TileId> visibleTiles;
    __block OsmAnd::ZoomLevel visibleZoom = OsmAnd::InvalidZoomLevel;
    [self.mapViewController runWithRenderSync:^{
        visibleBBox31 = [self.mapView getVisibleBBox31];
        visibleTiles = self.mapView.visibleTiles;
        visibleZoom = self.mapView.zoomLevel;
    }];

    [_wikiOnlineAmenitiesController updateVisibleBBox31:visibleBBox31
                                           visibleTiles:visibleTiles
                                                  zoom:visibleZoom];
}

- (void)invalidateWikiOnlineAmenitiesController
{
    if (_wikiOnlineAmenitiesController)
    {
        [_wikiOnlineAmenitiesController invalidate];
        _wikiOnlineAmenitiesController = nil;
    }
}

- (void)resetNotifiedTiles
{
    if ([self isOnTopPlacesCacheQueue])
    {
        [self resetNotifiedTilesOnTopPlacesCacheQueue];
        return;
    }

    dispatch_async(_topPlacesCacheQueue, ^{
        [self resetNotifiedTilesOnTopPlacesCacheQueue];
    });
}

- (BOOL)isOnTopPlacesCacheQueue
{
    return dispatch_get_specific(&kTopPlacesCacheQueueKey) == &kTopPlacesCacheQueueKey;
}

- (void)resetNotifiedTilesOnTopPlacesCacheQueue
{
    _notifiedTiles.clear();
    _notifiedZoom = OsmAnd::InvalidZoomLevel;
}

- (NSString *)topPlacesDirtyTileKeyForTileId:(OsmAnd::TileId)tileId zoom:(OsmAnd::ZoomLevel)zoom
{
    return [NSString stringWithFormat:@"%d:%d:%d", zoom, tileId.x, tileId.y];
}

- (void)scheduleTopPlacesCacheRefresh
{
    dispatch_async(_topPlacesCacheQueue, ^{
        if (_topPlacesCacheRefreshScheduled)
            return;

        _topPlacesCacheRefreshScheduled = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.03 * NSEC_PER_SEC)), _topPlacesCacheQueue, ^{
            NSSet<NSString *> *dirtyTileKeys = [_pendingTopPlacesDirtyTileKeys copy];
            [_pendingTopPlacesDirtyTileKeys removeAllObjects];
            _topPlacesCacheRefreshScheduled = NO;

            if (dirtyTileKeys.count > 0)
            {
                BOOL showWikiOnMap = NO;
                std::shared_ptr<OsmAnd::AmenitySymbolsProvider> wikiSymbolsProvider;
                QVector<OsmAnd::TileId> visibleTiles;
                OsmAnd::ZoomLevel visibleZoom = OsmAnd::InvalidZoomLevel;
                [self readVisibleWikiCacheStateShowWikiOnMap:&showWikiOnMap
                                           wikiSymbolsProvider:&wikiSymbolsProvider
                                                  visibleTiles:&visibleTiles
                                                   visibleZoom:&visibleZoom];
                if (showWikiOnMap
                    && wikiSymbolsProvider
                    && visibleZoom != OsmAnd::InvalidZoomLevel)
                {
                    const auto& constVisibleTiles = visibleTiles;
                    for (auto itVisibleTileId = constVisibleTiles.cbegin();
                         itVisibleTileId != constVisibleTiles.cend();
                         ++itVisibleTileId)
                    {
                        NSString *tileKey = [self topPlacesDirtyTileKeyForTileId:*itVisibleTileId zoom:visibleZoom];
                        if ([dirtyTileKeys containsObject:tileKey])
                        {
                            [self resetNotifiedTiles];
                            break;
                        }
                    }
                }
            }
            [self notifyTopPlacesProviderIfWikiTilesCached];
        });
    });
}

- (void)scheduleTopPlacesCacheRefreshForTileId:(OsmAnd::TileId)tileId zoom:(OsmAnd::ZoomLevel)zoom
{
    NSString *tileKey = [self topPlacesDirtyTileKeyForTileId:tileId zoom:zoom];
    dispatch_async(_topPlacesCacheQueue, ^{
        [_pendingTopPlacesDirtyTileKeys addObject:tileKey];
        [self scheduleTopPlacesCacheRefresh];
    });
}

- (void) resetLayer
{
    if (_amenitySymbolsProvider)
    {
        [self.mapView removeTiledSymbolsProvider:_amenitySymbolsProvider];
        _amenitySymbolsProvider.reset();
        _showPoiOnMap = NO;
    }
    if (_wikiSymbolsProvider)
    {
        [self invalidateWikiOnlineAmenitiesController];
        [self.mapView removeTiledSymbolsProvider:_wikiSymbolsProvider];
        _wikiSymbolsProvider.reset();
        _showWikiOnMap = NO;
    }
    else
    {
        [self invalidateWikiOnlineAmenitiesController];
    }
    [self resetNotifiedTiles];
    [_topPlacesProvider resetLayer];
}

- (void) updateVisiblePoiFilter
{
    if (_showPoiOnMap && _amenitySymbolsProvider)
    {
        [self.mapViewController runWithRenderSync:^{
            [self.mapView removeTiledSymbolsProvider:_amenitySymbolsProvider];
            _amenitySymbolsProvider.reset();
        }];
        _showPoiOnMap = NO;
    }

    if (_showWikiOnMap && _wikiSymbolsProvider)
    {
        [self.mapViewController runWithRenderSync:^{
            [self invalidateWikiOnlineAmenitiesController];
            [self.mapView removeTiledSymbolsProvider:_wikiSymbolsProvider];
            _wikiSymbolsProvider.reset();
        }];
        _showWikiOnMap = NO;
        [self resetNotifiedTiles];
    }
    else
    {
        [self invalidateWikiOnlineAmenitiesController];
    }

    NSString *wikiFilterId = [OAPOIFiltersHelper getTopWikiPoiFilterId];
    OAPOIUIFilter *replacedWikiFilter = [_filtersHelper replacedPoiFilterById:wikiFilterId];
    OAPOIUIFilter *wikiFilter = replacedWikiFilter ?: [_filtersHelper getTopWikiPoiFilter];
    NSMutableArray<OAPOIUIFilter *> *filtersToExclude = [NSMutableArray array];
    if (wikiFilter)
        [filtersToExclude addObject:wikiFilter];

    BOOL isWikiEnabled = [[OAPluginsHelper getPlugin:OAWikipediaPlugin.class] isEnabled];
    NSMutableSet<OAPOIUIFilter *> *filters = [NSMutableSet setWithSet:[_filtersHelper getSelectedPoiFilters:filtersToExclude]];
    if (!replacedWikiFilter && wikiFilter && (!isWikiEnabled || ![_filtersHelper isPoiFilterSelectedByFilterId:wikiFilterId]))
    {
        [filters removeObject:wikiFilter];
        wikiFilter = nil;
    }
    [OAPOIUIFilter combineStandardPoiFilters:filters];

    dispatch_async(dispatch_get_main_queue(), ^{
        OAPOIUIFilter *visibleWikiFilter = _customSearchResults ? nil : wikiFilter;
        if (_customSearchResults)
            [filters removeAllObjects];
        [self showPoiOnMap:filters wikiOnMap:visibleWikiFilter];
        [self syncTopPlacesProviderStateWithWikiFilter:visibleWikiFilter];
    });
}

- (BOOL) updateLayer
{
    if (![super updateLayer])
        return NO;

    [self updateVisiblePoiFilter];
    
    return YES;
}

- (void) showPoiOnMap:(NSMutableSet<OAPOIUIFilter *> *)filters wikiOnMap:(OAPOIUIFilter *)wikiOnMap
{
    _showPoiOnMap = YES;
    _prefLang = [OAAppSettings sharedManager].settingPrefMapLanguage.get;

    _wikiUiFilter = wikiOnMap;
    _showWikiOnMap = wikiOnMap != nil;

    BOOL noValidByName = filters.count == 1
            && [filters.allObjects.firstObject.name isEqualToString:OALocalizedString(@"poi_filter_by_name")]
            && !filters.allObjects.firstObject.filterByName;

    _poiNameFilterQuery = nil;
    for (OAPOIUIFilter *filter in filters)
    {
        if ([filter.filterId isEqualToString:BY_NAME_FILTER_ID] && filter.filterByName.length > 0)
        {
            _poiNameFilterQuery = filter.filterByName;
            break;
        }
    }

    _poiUiFilter = noValidByName ? nil : [_filtersHelper combineSelectedFilters:filters];
    _poiUiFilters = noValidByName ? nil : filters.allObjects;
    if (noValidByName)
        [_filtersHelper removeSelectedPoiFilter:filters.allObjects.firstObject];

    NSArray<OASearchResult *> *customSearchResults = _customSearchResults;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        if (customSearchResults)
            [self doShowCustomSearchResultsOnMap:customSearchResults];
        else
            [self doShowPoiUiFilterOnMap];
    });
}

- (void)setCustomSearchResults:(NSArray<OASearchResult *> *)results
{
    _customSearchResults = [results copy];
    NSMutableDictionary<NSNumber *, OASearchResult *> *addressResults = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSNumber *, OAPOI *> *pois = [NSMutableDictionary dictionary];
    for (OASearchResult *result in _customSearchResults)
    {
        if ([result.object isKindOfClass:OAAddress.class])
            addressResults[@(OAResolveSyntheticAddressId(result))] = result;
        else if ([result.object isKindOfClass:OAPOI.class])
            pois[@(OAResolveSyntheticAmenityId((OAPOI *)result.object))] = (OAPOI *)result.object;
    }
    _customAddressResults = addressResults;
    _customPois = pois;
    [self updateVisiblePoiFilter];
}

- (OASearchResult *)customAddressResultWithAmenityId:(uint64_t)amenityId
{
    return _customAddressResults[@(amenityId)];
}

- (OAPOI *)customPoiWithAmenityId:(uint64_t)amenityId
{
    return _customPois[@(amenityId)];
}

- (void)doShowCustomSearchResultsOnMap:(NSArray<OASearchResult *> *)results
{
    __block CGFloat displayDensityFactor = UIScreen.mainScreen.scale;
    __block unsigned int rasterTileSize = 0;
    [self.mapViewController runWithRenderSync:^{
        displayDensityFactor = self.mapViewController.displayDensityFactor;
        rasterTileSize = self.mapViewController.referenceTileSizeRasterOrigInPixels;
    }];
    if (rasterTileSize == 0)
        return;

    QList<std::shared_ptr<const OsmAnd::Amenity>> amenities;
    for (OASearchResult *result in results)
    {
        std::shared_ptr<const OsmAnd::Amenity> amenity;
        if ([result.object isKindOfClass:OAPOI.class])
            amenity = OASyntheticAmenityFromPoi((OAPOI *)result.object);
        else if ([result.object isKindOfClass:OAAddress.class])
            amenity = OASyntheticAmenityFromAddressResult(result);
        if (amenity)
            amenities.push_back(amenity);
    }
    OsmAnd::AmenitySymbolsProvider::ExternalAmenitiesProvider externalAmenitiesProvider =
        [amenities]
        (const OsmAnd::TileId tileId,
         const OsmAnd::ZoomLevel tileZoom,
         const std::function<bool()>& isCancelled,
         OsmAnd::AmenitySymbolsProvider::ExternalAmenitiesResponse& outResponse) -> bool
        {
            outResponse.amenities = amenities;
            return true;
        };

    OAAppSettings *settings = OAAppSettings.sharedManager;
    const auto iconProvider = std::make_shared<OACoreResourcesAmenityIconProvider>(OsmAnd::getCoreResourcesProvider(), displayDensityFactor, 1.0, settings.textSize.get, settings.isCurrentMapNightMode, settings.mapSettingShowPoiLabel.get, QString::fromNSString(settings.settingPrefMapLanguage.get), settings.settingMapLanguageTranslit.get);
    const auto categoriesFilter = QHash<QString, QStringList>();
    std::shared_ptr<OsmAnd::AmenitySymbolsProvider> symbolsProvider(new OsmAnd::AmenitySymbolsProvider(self.app.resourcesManager->obfsCollection, displayDensityFactor, rasterTileSize, &categoriesFilter, nullptr, iconProvider, self.pointsOrder, OACalculatePoiCacheSize(_screenSize, rasterTileSize), externalAmenitiesProvider));

    [self.mapViewController runWithRenderSync:^{
        if (_customSearchResults != results)
            return;

        if (_amenitySymbolsProvider)
            [self.mapView removeTiledSymbolsProvider:_amenitySymbolsProvider];
        if (_wikiSymbolsProvider)
        {
            [self.mapView removeTiledSymbolsProvider:_wikiSymbolsProvider];
            _wikiSymbolsProvider.reset();
        }
        _poiUiNameFilter = nil;
        _wikiUiNameFilter = nil;
        _amenitySymbolsProvider = symbolsProvider;
        [self.mapView addTiledSymbolsProvider:kPOISymbolSection provider:_amenitySymbolsProvider];
    }];
}

- (void) doShowPoiUiFilterOnMap
{
    if (!_poiUiFilter && !_wikiUiFilter)
        return;

    OAPOIUIFilter *poiUiFilter = _poiUiFilter;
    NSArray<OAPOIUIFilter *> *poiUiFilters = _poiUiFilters;
    OAPOIUIFilter *wikiUiFilter = _wikiUiFilter;
    NSString *poiNameFilterQuery = _poiNameFilterQuery;
    __block CGFloat displayDensityFactorSnapshot = UIScreen.mainScreen.scale;
    __block unsigned int rasterTileSizeSnapshot = 0;
    [self.mapViewController runWithRenderSync:^{
        displayDensityFactorSnapshot = self.mapViewController.displayDensityFactor;
        rasterTileSizeSnapshot = self.mapViewController.referenceTileSizeRasterOrigInPixels;
    }];
    if (rasterTileSizeSnapshot == 0)
        return;
    const CGFloat displayDensityFactor = displayDensityFactorSnapshot;
    const unsigned int rasterTileSize = rasterTileSizeSnapshot;

    OAAmenityExtendedNameFilter *preparedPoiUiNameFilter = nil;
    OAAmenityExtendedNameFilter *preparedWikiUiNameFilter = nil;
    std::shared_ptr<OsmAnd::AmenitySymbolsProvider> preparedAmenitySymbolsProvider;
    std::shared_ptr<OsmAnd::AmenitySymbolsProvider> preparedWikiSymbolsProvider;
    OATopWikiOnlineAmenitiesController *preparedWikiOnlineAmenitiesController = nil;

    auto prepareProvider = [&](OAPOIUIFilter *f, BOOL isWiki) -> std::shared_ptr<OsmAnd::AmenitySymbolsProvider> {
        auto categoriesFilter = QHash<QString, QStringList>();
        NSMapTable<OAPOICategory *, NSMutableSet<NSString *> *> *types = [f getAcceptedTypes];
        for (OAPOICategory *category in types.keyEnumerator)
        {
            QStringList list = QStringList();
            NSSet<NSString *> *subcategories = [types objectForKey:category];
            if (subcategories != [OAPOIBaseType nullSet])
            {
                for (NSString *sub in subcategories)
                    list << QString::fromNSString(sub);
            }
            categoriesFilter.insert(QString::fromNSString(category.name), list);
        }

        OAAmenityExtendedNameFilter *nameFilter = [f getNameAmenityFilter:f.filterByName];
        if (isWiki)
            preparedWikiUiNameFilter = nameFilter;
        else
            preparedPoiUiNameFilter = nameFilter;
        NSMutableArray<OAPOIUIFilter *> *topIndexFilters = [NSMutableArray array];
        NSMutableArray<OAPOIUIFilter *> *otherFilters = [NSMutableArray array];
        if (!isWiki)
        {
            for (OAPOIUIFilter *selectedFilter in poiUiFilters)
                [(selectedFilter.additionalFilter ? topIndexFilters : otherFilters) addObject:selectedFilter];
        }
        NSArray<OAPOIUIFilter *> *brandFilters = topIndexFilters.count > 0 ? [topIndexFilters copy] : nil;
        NSArray<OAPOIUIFilter *> *typeFilters = [otherFilters copy];

        __weak OAAmenityExtendedNameFilter *weakWikiUiNameFilter = preparedWikiUiNameFilter;
        __weak OAPOIUIFilter *weakWikiUiFilter = wikiUiFilter;
        __weak OAAmenityExtendedNameFilter *weakPoiUiNameFilter = preparedPoiUiNameFilter;
        __weak OAPOIUIFilter *weakPoiUiFilter = poiUiFilter;
        OsmAnd::ObfPoiSectionReader::VisitorFunction amenityFilter =
                [=](const std::shared_ptr<const OsmAnd::Amenity> &amenity)
                {
                    OAAmenityExtendedNameFilter *wikiUiNameFilter = weakWikiUiNameFilter;
                    OAPOIUIFilter *wikiUiFilter = weakWikiUiFilter;
                    OAAmenityExtendedNameFilter *poiUiNameFilter = weakPoiUiNameFilter;
                    OAPOIUIFilter *poiUiFilter = weakPoiUiFilter;

                    OAPOIType *type = [OAAmenitySearcher parsePOITypeByAmenity:amenity];
                    QHash<QString, QString> decodedValues;
                    bool decodedValuesResolved = false;
                    const auto obtainDecodedValues =
                            [&amenity, &decodedValues, &decodedValuesResolved]() -> const QHash<QString, QString>&
                            {
                                if (!decodedValuesResolved)
                                {
                                    decodedValues = amenity->getDecodedValuesHash();
                                    decodedValuesResolved = true;
                                }
                                return decodedValues;
                            };

                    if (brandFilters && !OAAcceptTopIndexFilters(brandFilters, typeFilters, type, amenity, obtainDecodedValues()))
                        return false;

                    BOOL check = !wikiUiNameFilter && !wikiUiFilter && poiUiNameFilter
                            && poiUiFilter && poiUiFilter.filterByName && poiUiFilter.filterByName.length > 0;
                    BOOL accepted = poiUiNameFilter
                            && [poiUiNameFilter acceptAmenity:amenity values:obtainDecodedValues() type:type];

                    if (!isWiki && [type.tag isEqualToString:OSM_WIKI_CATEGORY])
                        return check ? accepted : false;

                    EOAWikiDataSourceType wikiType = OAAppSettings.sharedManager.wikiDataSourceType.get;
                    BOOL isOnline = wikiType == EOAWikiDataSourceTypeOnline;

                    if ((check && accepted)
                        || (isWiki
                            ? wikiUiNameFilter && isOnline ? YES : [wikiUiNameFilter acceptAmenity:amenity values:obtainDecodedValues() type:type]
                            : accepted))
                    {
                        const auto& amenityDecodedValues = obtainDecodedValues();
                        BOOL isClosed = amenityDecodedValues[QString::fromNSString(OSM_DELETE_TAG)] == QString::fromNSString(OSM_DELETE_VALUE);
                        return !isClosed;
                    }

                    return false;
                };

        OAAppSettings *settings = OAAppSettings.sharedManager;
        BOOL nightMode = settings.isCurrentMapNightMode;
        BOOL showLabels = settings.mapSettingShowPoiLabel.get;
        NSString *lang = settings.settingPrefMapLanguage.get;
        BOOL transliterate = settings.settingMapLanguageTranslit.get;
        float textSize = settings.textSize.get;
        OsmAnd::AmenitySymbolsProvider::ExternalAmenitiesProvider externalAmenitiesProvider = nullptr;
        OATopWikiOnlineAmenitiesController *wikiOnlineAmenitiesController = nil;
        if (isWiki && [f isTopWikiFilter] && settings.wikiDataSourceType.get == EOAWikiDataSourceTypeOnline)
        {
            PoiUIFilterDataProvider *wikiDataProvider = [[PoiUIFilterDataProvider alloc] initWithFilter:f];
            wikiOnlineAmenitiesController = [[OATopWikiOnlineAmenitiesController alloc] initWithDataProvider:wikiDataProvider];
            externalAmenitiesProvider =
                [wikiOnlineAmenitiesController]
                (const OsmAnd::TileId tileId,
                 const OsmAnd::ZoomLevel tileZoom,
                 const std::function<bool()>& isCancelled,
                 OsmAnd::AmenitySymbolsProvider::ExternalAmenitiesResponse& outResponse) -> bool
                {
                    return [wikiOnlineAmenitiesController obtainAmenitiesForTileId:tileId
                                                                              zoom:tileZoom
                                                                       isCancelled:isCancelled
                                                                          response:outResponse];
                };
            categoriesFilter.remove(QString::fromNSString(OSM_WIKI_CATEGORY));
        }

        const uint32_t cacheSize = OACalculatePoiCacheSize(_screenSize, rasterTileSize);
        const QString amenityNameFilter = !isWiki && poiNameFilterQuery.length > 0
                ? QString::fromNSString(poiNameFilterQuery)
                : QString();
        std::shared_ptr<OsmAnd::AmenitySymbolsProvider> symbolsProvider;
        if (categoriesFilter.count() > 0 || wikiOnlineAmenitiesController)
        {
            symbolsProvider.reset(new OsmAnd::AmenitySymbolsProvider(self.app.resourcesManager->obfsCollection, displayDensityFactor, rasterTileSize, &categoriesFilter, amenityFilter, std::make_shared<OACoreResourcesAmenityIconProvider>(OsmAnd::getCoreResourcesProvider(), displayDensityFactor, 1.0, textSize, nightMode, showLabels, QString::fromNSString(lang), transliterate), self.pointsOrder, cacheSize, externalAmenitiesProvider, amenityNameFilter));
        }
        else
        {
            symbolsProvider.reset(new OsmAnd::AmenitySymbolsProvider(self.app.resourcesManager->obfsCollection, displayDensityFactor, rasterTileSize, nullptr, amenityFilter, std::make_shared<OACoreResourcesAmenityIconProvider>(OsmAnd::getCoreResourcesProvider(), displayDensityFactor, 1.0, textSize, nightMode, showLabels, QString::fromNSString(lang), transliterate), self.pointsOrder, cacheSize, externalAmenitiesProvider, amenityNameFilter));
        }

        if (isWiki)
        {
            preparedWikiOnlineAmenitiesController = wikiOnlineAmenitiesController;
            if (preparedWikiOnlineAmenitiesController && symbolsProvider)
                [preparedWikiOnlineAmenitiesController setSymbolsProvider:symbolsProvider];
            if (symbolsProvider)
            {
                __weak __typeof(self) weakSelf = self;
                symbolsProvider->setDataObtainedHandler(
                    [weakSelf](const OsmAnd::TileId tileId, const OsmAnd::ZoomLevel zoom) {
                        __typeof(self) strongSelf = weakSelf;
                        if (strongSelf)
                            [strongSelf scheduleTopPlacesCacheRefreshForTileId:tileId zoom:zoom];
                    });
            }
        }

        return symbolsProvider;
    };

    if (poiUiFilter)
        preparedAmenitySymbolsProvider = prepareProvider(poiUiFilter, NO);
    if (wikiUiFilter)
        preparedWikiSymbolsProvider = prepareProvider(wikiUiFilter, YES);

    __block OATopWikiOnlineAmenitiesController *oldWikiOnlineAmenitiesController = nil;
    __block BOOL shouldResetNotifiedTiles = NO;
    __block BOOL didCommitPreparedProviders = NO;
    [self.mapViewController runWithRenderSync:^{
        if (_poiUiFilter != poiUiFilter || _wikiUiFilter != wikiUiFilter)
            return;

        didCommitPreparedProviders = YES;
        if (_amenitySymbolsProvider)
        {
            [self.mapView removeTiledSymbolsProvider:_amenitySymbolsProvider];
            _amenitySymbolsProvider.reset();
        }

        if (_wikiSymbolsProvider)
        {
            [self.mapView removeTiledSymbolsProvider:_wikiSymbolsProvider];
            _wikiSymbolsProvider.reset();
            shouldResetNotifiedTiles = YES;
        }
        oldWikiOnlineAmenitiesController = _wikiOnlineAmenitiesController;

        _poiUiNameFilter = preparedPoiUiNameFilter;
        _wikiUiNameFilter = preparedWikiUiNameFilter;
        _amenitySymbolsProvider = preparedAmenitySymbolsProvider;
        _wikiSymbolsProvider = preparedWikiSymbolsProvider;
        _wikiOnlineAmenitiesController = preparedWikiOnlineAmenitiesController;

        if (_amenitySymbolsProvider)
            [self.mapView addTiledSymbolsProvider:kPOISymbolSection provider:_amenitySymbolsProvider];
        if (_wikiSymbolsProvider)
            [self.mapView addTiledSymbolsProvider:kPOISymbolSection provider:_wikiSymbolsProvider];
    }];

    if (!didCommitPreparedProviders)
    {
        [preparedWikiOnlineAmenitiesController invalidate];
        return;
    }

    [oldWikiOnlineAmenitiesController invalidate];
    if (shouldResetNotifiedTiles || wikiUiFilter)
        [self resetNotifiedTiles];

    if (wikiUiFilter)
    {
        if (preparedWikiOnlineAmenitiesController)
            [self updateWikiOnlineAmenitiesControllerVisibleState];
        [_topPlacesProvider drawTopPlacesIfNeeded:YES];
        [self scheduleTopPlacesCacheRefresh];
    }
}

- (void)readVisibleWikiCacheStateShowWikiOnMap:(BOOL *)showWikiOnMap
                           wikiSymbolsProvider:(std::shared_ptr<OsmAnd::AmenitySymbolsProvider> *)wikiSymbolsProvider
                                  visibleTiles:(QVector<OsmAnd::TileId> *)visibleTiles
                                   visibleZoom:(OsmAnd::ZoomLevel *)visibleZoom
{
    __block BOOL localShowWikiOnMap = NO;
    __block std::shared_ptr<OsmAnd::AmenitySymbolsProvider> localWikiSymbolsProvider;
    __block QVector<OsmAnd::TileId> localVisibleTiles;
    __block OsmAnd::ZoomLevel localVisibleZoom = OsmAnd::InvalidZoomLevel;
    [self.mapViewController runWithRenderSync:^{
        localShowWikiOnMap = _showWikiOnMap;
        localWikiSymbolsProvider = _wikiSymbolsProvider;
        if (localWikiSymbolsProvider)
        {
            localVisibleTiles = self.mapView.visibleTiles;
            localVisibleTiles.detach();
            localVisibleZoom = self.mapView.zoomLevel;
        }
    }];

    if (showWikiOnMap)
        *showWikiOnMap = localShowWikiOnMap;
    if (wikiSymbolsProvider)
        *wikiSymbolsProvider = localWikiSymbolsProvider;
    if (visibleTiles)
        *visibleTiles = localVisibleTiles;
    if (visibleZoom)
        *visibleZoom = localVisibleZoom;
}

- (BOOL)areVisibleWikiTilesCached:(const QVector<OsmAnd::TileId> &)visibleTiles
                             zoom:(OsmAnd::ZoomLevel)visibleZoom
              wikiSymbolsProvider:(const std::shared_ptr<OsmAnd::AmenitySymbolsProvider> &)wikiSymbolsProvider
{
    for (const auto& tileId : visibleTiles)
    {
        if (!wikiSymbolsProvider->cache->contains(tileId, visibleZoom))
            return NO;
    }
    return YES;
}

- (void)notifyTopPlacesProviderIfWikiTilesCached
{
    if (![self isOnTopPlacesCacheQueue])
    {
        dispatch_async(_topPlacesCacheQueue, ^{
            [self notifyTopPlacesProviderIfWikiTilesCached];
        });
        return;
    }

    BOOL showWikiOnMap = NO;
    std::shared_ptr<OsmAnd::AmenitySymbolsProvider> wikiSymbolsProvider;
    QVector<OsmAnd::TileId> visibleTiles;
    OsmAnd::ZoomLevel visibleZoom = OsmAnd::InvalidZoomLevel;
    [self readVisibleWikiCacheStateShowWikiOnMap:&showWikiOnMap
                                   wikiSymbolsProvider:&wikiSymbolsProvider
                                          visibleTiles:&visibleTiles
                                           visibleZoom:&visibleZoom];

    if (!showWikiOnMap)
        return;

    if (!wikiSymbolsProvider || visibleTiles.isEmpty() || visibleZoom == OsmAnd::InvalidZoomLevel)
        return;

    if (visibleZoom < wikiSymbolsProvider->getMinZoom()
        || visibleZoom > wikiSymbolsProvider->getMaxZoom())
        return;

    if (_notifiedZoom == visibleZoom && _notifiedTiles == visibleTiles)
        return;

    if ([self areVisibleWikiTilesCached:visibleTiles zoom:visibleZoom wikiSymbolsProvider:wikiSymbolsProvider])
    {
        QList<std::shared_ptr<const OsmAnd::Amenity>> amenities;
        NSMutableSet<NSNumber *> *seenAmenityIds = [NSMutableSet set];

        const auto& constVisibleTiles = visibleTiles;
        for (auto itTileId = constVisibleTiles.cbegin();
             itTileId != constVisibleTiles.cend();
             ++itTileId)
        {
            QList<std::shared_ptr<const OsmAnd::Amenity>> cachedAmenities;
            if (!wikiSymbolsProvider->cache->obtainAmenities(*itTileId, visibleZoom, cachedAmenities))
                continue;

            for (const auto& amenity : cachedAmenities)
            {
                NSNumber *amenityId = @((uint64_t)amenity->id);
                if ([seenAmenityIds containsObject:amenityId])
                    continue;

                [seenAmenityIds addObject:amenityId];
                amenities.push_back(amenity);
            }
        }
        [_topPlacesProvider notifyAmenitiesChanged:amenities];
        _notifiedTiles = visibleTiles;
        _notifiedZoom = visibleZoom;
    }
}

- (NSSet<NSString *> *)currentWikipediaResourceIds
{
    NSArray<OAResourceSwiftItem *> *items = [OAResourcesUISwiftHelper findWikiMapRegionsAtCurrentMapLocation];
    NSArray<NSString *> *resourceIds = [items valueForKey:@"resourceId"];
    return [NSSet setWithArray:resourceIds ?: @[]];
}

- (void)syncTopPlacesProviderStateWithWikiFilter:(OAPOIUIFilter *)wikiFilter
{
    OAAppSettings *settings = OAAppSettings.sharedManager;
    BOOL enabled = wikiFilter != nil && settings.wikiShowImagePreviews.get;
    CGFloat textScale = OAAppSettings.sharedManager.textSize.get;// * self.mapViewController.displayDensityFactor;
    EOAWikiDataSourceType wikiType = settings.wikiDataSourceType.get;
    NSSet<NSString *> *resourceIds = [self currentWikipediaResourceIds];

    BOOL shouldReset = _topPlacesEnabled != enabled
        || _topPlacesWikiDataSourceType != wikiType
        || ![_topPlacesWikipediaResourceIds isEqualToSet:resourceIds];
    BOOL shouldRefreshVisiblePlaces = fabs(_topPlacesTextScale - textScale) >= 0.0001f;

    _topPlacesEnabled = enabled;
    _topPlacesTextScale = textScale;
    _topPlacesWikiDataSourceType = wikiType;
    _topPlacesWikipediaResourceIds = resourceIds;

    [_topPlacesProvider setTextScale:textScale];
    [_topPlacesProvider setEnabled:enabled];

    if (!enabled)
        return;

    if (shouldReset)
    {
        [self resetNotifiedTiles];
        [_topPlacesProvider resetLayer];
        [_topPlacesProvider drawTopPlacesIfNeeded:YES];
        [self scheduleTopPlacesCacheRefresh];
    }
    else if (shouldRefreshVisiblePlaces)
    {
        [_topPlacesProvider refreshVisiblePlaces];
    }
}

- (BOOL) beginWithOrAfterSpace:(NSString *)str text:(NSString *)text
{
    return [self beginWith:str text:text] || [self beginWithAfterSpace:str text:text];
}

- (BOOL) beginWith:(NSString *)str text:(NSString *)text
{
    return [[text lowercaseStringWithLocale:[NSLocale currentLocale]] hasPrefix:[str lowercaseStringWithLocale:[NSLocale currentLocale]]];
}

- (BOOL) beginWithAfterSpace:(NSString *)str text:(NSString *)text
{
    NSRange r = [text rangeOfString:@" "];
    if (r.length == 0 || r.location + 1 >= text.length)
        return NO;
    
    NSString *s = [text substringFromIndex:r.location + 1];
    return [[s lowercaseStringWithLocale:[NSLocale currentLocale]] hasPrefix:[str lowercaseStringWithLocale:[NSLocale currentLocale]]];
}

- (OAPOI *) getAmenity:(id)object
{
    if ([object isKindOfClass:SelectedMapObject.class])
    {
        SelectedMapObject *obj = object;
        object = obj.object;
    }
    if ([object isKindOfClass:OAPOI.class])
    {
        return (OAPOI *)object;
    }
    else if ([object isKindOfClass:BaseDetailsObject.class])
    {
        BaseDetailsObject *baseDetailsObject = object;
        return (baseDetailsObject).syntheticAmenity;
    }
    return nil;
}

- (NSString *) getAmenityName:(OAPOI *)amenity
{
    NSString *locale = [OAAppSettings sharedManager].settingPrefMapLanguage.get;
    if ([amenity.type.category isWiki])
    {
        if (!locale || NSStringIsEmpty(locale))
            locale = @"";
        
        locale = [OAPluginsHelper onGetMapObjectsLocale:amenity preferredLocale:locale];
    }
    
    return [amenity getName:locale transliterate:[OAAppSettings sharedManager].settingMapLanguageTranslit.get];
}

#pragma mark - OAContextMenuProvider

- (OATargetPoint *)getTargetPoint:(id)obj touchLocation:(CLLocation *)touchLocation
{
    return [self.class getTargetPoint:obj];
}

+ (OATargetPoint *)getTargetPoint:(id)obj
{
    if ([obj isKindOfClass:OAPOI.class])
        return [self getTargetPoint:obj renderedObject:nil placeDetailsObject:nil];
    else if ([obj isKindOfClass:OARenderedObject.class])
        return [self getTargetPoint:nil renderedObject:obj placeDetailsObject:nil];
    else if ([obj isKindOfClass:BaseDetailsObject.class])
        return [self getTargetPoint:nil renderedObject:nil placeDetailsObject:obj];
    OASearchResult *addressResult = OAAddressSearchResultFromObject(obj);
    return addressResult ? [self addressTargetPoint:addressResult] : nil;
}

+ (OATargetPoint *)addressTargetPoint:(OASearchResult *)result
{
    OAAddress *address = (OAAddress *)result.object;
    NSString *typeName = [OAQuickSearchListItem getTypeName:result];
    OATargetPoint *targetPoint = [[OATargetPoint alloc] init];
    targetPoint.type = OATargetAddress;
    targetPoint.location = OAAddressResultCoordinate(result);
    targetPoint.title = [OAQuickSearchTableController addressTitleForSearchResult:result];
    targetPoint.titleAddress = typeName.length > 0 ? typeName : [address getAddressTypeName];
    targetPoint.addressFound = YES;
    targetPoint.icon = [UIImage templateImageNamed:[OAQuickSearchListItem getIconName:result]];
    targetPoint.targetObj = address;
    targetPoint.sortIndex = (NSInteger)targetPoint.type;
    return targetPoint;
}

+ (OATargetPoint *) getTargetPoint:(OAPOI *)poi renderedObject:(OARenderedObject *)renderedObject placeDetailsObject:(BaseDetailsObject *)placeDetailsObject
{
    if (placeDetailsObject)
        poi = placeDetailsObject.syntheticAmenity;
    
    if (poi)
    {
        OATargetPoint *targetPoint = [[OATargetPoint alloc] init];
        if (poi.type)
        {
            if ([poi.type.name isEqualToString:WIKI_PLACE])
                targetPoint.type = OATargetWiki;
            else
                targetPoint.type = OATargetPOI;
        }
        else
        {
            targetPoint.type = OATargetLocation;
        }
        
        if (!poi.type)
        {
            poi.type = [[OAPOILocationType alloc] init];

            if (poi.name.length == 0)
                poi.name = poi.type.name;
            if (poi.nameLocalized.length == 0)
                poi.nameLocalized = poi.type.nameLocalized;
            
            if (targetPoint.type != OATargetWiki)
                targetPoint.type = OATargetPOI;
        }
        
        OAAppSettings *settings = [OAAppSettings sharedManager];
        NSString *name = [OAPOIViewController getNameStr:poi
                                                 lang:settings.settingPrefMapLanguage.get
                                        transliterate:settings.settingMapLanguageTranslit.get];
        targetPoint.location = CLLocationCoordinate2DMake(poi.latitude, poi.longitude);
        targetPoint.title = !NSStringIsEmpty(name) ? name : (poi.nameLocalized ?: poi.name);
        targetPoint.icon = [poi.type icon];
        
        targetPoint.values = poi.values;
        targetPoint.localizedNames = poi.localizedNames;
        targetPoint.localizedContent = poi.localizedContent;
        targetPoint.obfId = poi.obfId;
        
        targetPoint.targetObj = poi;
        
        targetPoint.sortIndex = (NSInteger)targetPoint.type;
        return targetPoint;
    }
    else if (renderedObject)
    {
        OATargetPoint *targetPoint = [[OATargetPoint alloc] init];
        targetPoint.type = OATargetRenderedObject;
        targetPoint.location = CLLocationCoordinate2DMake(renderedObject.labelLatLon.coordinate.latitude, renderedObject.labelLatLon.coordinate.longitude);
        targetPoint.values = renderedObject.tags;
        targetPoint.obfId = renderedObject.obfId;
        targetPoint.targetObj = renderedObject;
        targetPoint.sortIndex = (NSInteger)targetPoint.type;
        
        if (!poi)
            poi = [BaseDetailsObject convertRenderedObjectToAmenity:renderedObject];
        if (poi)
        {
            targetPoint.localizedNames = targetPoint.localizedNames.count > 0 ? targetPoint.localizedNames : poi.localizedNames;
            targetPoint.icon = [RenderedObjectHelper getIconWithRenderedObject:renderedObject];
            
        }
        return targetPoint;
    }
    
    return nil;
}

- (OATargetPoint *) getTargetPointCpp:(const void *)obj
{
    return nil;
}

- (BOOL) showMenuAction:(id)object
{
    OAPOI *amenity = [self getAmenity:object];
    if (amenity && ([amenity.type.name isEqualToString:ROUTES] || [amenity.type.name hasPrefix:ROUTES]))
    {
        if ([amenity.subType isEqualToString:ROUTE_ARTICLE])
        {
            NSString *lang = [OAPluginsHelper onGetMapObjectsLocale:amenity preferredLocale:[OAUtilities preferredLang]];
            lang = [amenity getContentLanguage:DESCRIPTION_TAG lang:lang defLang:@"en"];
            NSString *name = [amenity getGpxFileName:lang];
            OATravelArticle *article = [OATravelObfHelper.shared getArticleByTitleWithTitle:name lang:lang readGpx:YES callback:nil];
            if (!article)
                return YES;
            [OATravelObfHelper.shared openTrackMenuWithArticle:article gpxFileName:name latLon:[amenity getLocation] adjustMapPosition:NO];
            return YES;
        }
        else if ([amenity isRouteTrack])
        {
            // an article built from the poi carries no region name, and a gpx collection is read
            // only out of the file that name picks
            OATravelGpx *travelGpx = [OATravelObfHelper.shared searchTravelGpxWithLocation:[amenity getLocation] routeId:[amenity getRouteId]];
            if (!travelGpx)
            {
                NSLog(@"showMenuAction() searchTravelGpx() travelGpx is null");
                return NO;
            }
            [OATravelObfHelper.shared openTrackMenuWithArticle:travelGpx gpxFileName:[travelGpx getGpxFileName] latLon:[amenity getLocation] adjustMapPosition:NO];
            return YES;
        }
    }
    
    return NO;
}

- (void)collectObjectsFromPoint:(MapSelectionResult *)result
                unknownLocation:(BOOL)unknownLocation
      excludeUntouchableObjects:(BOOL)excludeUntouchableObjects
{
    const auto objects = [_topPlacesProvider displayedAmenities];
    if (objects.isEmpty())
        return;
    
    OAMapRendererView *mapView =
    (OAMapRendererView *)[OARootViewController instance]
        .mapPanel.mapViewController.view;
    
    if ([mapView zoom] < START_ZOOM)
        return;
    
    int radius = [self getScaledTouchRadius:[self getDefaultRadiusPoi]] * TOUCH_RADIUS_MULTIPLIER;
    
    QList<OsmAnd::PointI> touchPolygon31 =
    [OANativeUtilities getPolygon31FromPixelAndRadius:result.point radius:radius];
    
    if (touchPolygon31.isEmpty())
        return;
    
    const auto topPlaces = [_topPlacesProvider topPlaces];
    NSMutableSet<NSNumber *> *topPlaceIds = [NSMutableSet setWithCapacity:topPlaces.size()];
    for (const auto& topPlace : topPlaces)
        [topPlaceIds addObject:@((uint64_t)topPlace->id)];
    
    for (const auto& amenity : objects)
    {
        const auto latLon = OsmAnd::Utilities::convert31ToLatLon(amenity->position31);
        CLLocationCoordinate2D coord = CLLocationCoordinate2DMake(latLon.latitude, latLon.longitude);
        
        if (![OANativeUtilities isPointInsidePolygonLat:coord.latitude
                                                    lon:coord.longitude
                                              polygon31:touchPolygon31])
            continue;

        OAPOI *poi = [OAAmenitySearcher parsePOIByAmenity:amenity];
        if (!poi)
            continue;
        
        if ([topPlaceIds containsObject:@((uint64_t)amenity->id)])
        {
            [result collect:poi provider:self];
        }
    }
}

- (void)contextMenuDidShow:(id)targetObj
{
    [_topPlacesProvider updateSelectedTopPlaceId:[self topPlaceIdFromObject:targetObj]];
}

- (void)contextMenuDidHide
{
    [_topPlacesProvider updateSelectedTopPlaceId:nil];
}

- (BOOL) runExclusiveAction:(id)obj unknownLocation:(BOOL)unknownLocation
{
    return NO;
}

- (NSNumber *)topPlaceIdFromObject:(id)object
{
    const auto topPlaces = [_topPlacesProvider topPlaces];
    NSMutableSet<NSNumber *> *topPlaceIds = [NSMutableSet setWithCapacity:topPlaces.size()];
    for (const auto& topPlace : topPlaces)
        [topPlaceIds addObject:@((uint64_t)topPlace->id)];

    if ([object isKindOfClass:SelectedMapObject.class])
        object = ((SelectedMapObject *)object).object;

    if ([object isKindOfClass:OAPOI.class])
    {
        OAPOI *poi = (OAPOI *)object;
        NSNumber *placeId = @(OAResolveSyntheticAmenityId(poi));
        return [topPlaceIds containsObject:placeId] ? placeId : nil;
    }

    if ([object isKindOfClass:BaseDetailsObject.class])
    {
        BaseDetailsObject *baseDetailsObject = object;
        NSNumber *syntheticPlaceId = @(OAResolveSyntheticAmenityId(baseDetailsObject.syntheticAmenity));
        if ([topPlaceIds containsObject:syntheticPlaceId])
            return syntheticPlaceId;

        for (id item in baseDetailsObject.objects)
        {
            if (![item isKindOfClass:OAPOI.class])
                continue;

            OAPOI *poi = (OAPOI *)item;
            NSNumber *placeId = @(OAResolveSyntheticAmenityId(poi));
            if ([topPlaceIds containsObject:placeId])
                return placeId;
        }
    }

    return nil;
}

- (int64_t) getSelectionPointOrder:(id)selectedObject
{
    if ([self isTopPlace:selectedObject])
        return [self getTopPlaceBaseOrder];
    else
        return 0;
}

- (BOOL)isTopPlace:(id)object
{
    return [self topPlaceIdFromObject:object] != nil;
}

- (int)getTopPlaceBaseOrder
{
    return [self pointsOrder] - 100;
}

- (int)pointsOrder:(id)object
{
    return [self isTopPlace:object]
    ? [self getTopPlaceBaseOrder]
    : [self pointsOrder];
}

- (LatLon) parsePoiLatLon:(QString)value
{
    OASKGeoParsedPoint *p = [OASKMapUtils.shared decodeShortLinkStringS:value.toNSString()];
    return LatLon(p.getLatitude, p.getLongitude);
}

- (BOOL)isSecondaryProvider
{
    return NO;
}

- (CLLocation *) getObjectLocation:(id)obj
{
    OASearchResult *addressResult = OAAddressSearchResultFromObject(obj);
    if (addressResult)
    {
        const CLLocationCoordinate2D coordinate = OAAddressResultCoordinate(addressResult);
        return [[CLLocation alloc] initWithLatitude:coordinate.latitude longitude:coordinate.longitude];
    }
    OAPOI *amenity = [self getAmenity:obj];
    return amenity ? [amenity getLocation] : nil;
}

- (OAPointDescription *) getObjectName:(id)obj
{
    OASearchResult *addressResult = OAAddressSearchResultFromObject(obj);
    if (addressResult)
        return [[OAPointDescription alloc] initWithType:POINT_TYPE_ADDRESS name:[OAQuickSearchTableController addressTitleForSearchResult:addressResult]];
    OAPOI *amenity = [self getAmenity:obj];
    if (amenity)
        return [[OAPointDescription alloc] initWithType:POINT_TYPE_POI name:[self getAmenityName:amenity]];
    return nil;
}

@end
