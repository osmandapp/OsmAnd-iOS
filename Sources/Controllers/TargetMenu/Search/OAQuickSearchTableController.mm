//
//  OAQuickSearchTableController.m
//  OsmAnd
//
//  Created by Alexey Kulish on 29/01/2017.
//  Copyright © 2017 OsmAnd. All rights reserved.
//

#import "OAQuickSearchTableController.h"
#import "OAQuickSearchListItem.h"
#import "OAQuickSearchMoreListItem.h"
#import "OAQuickSearchButtonListItem.h"
#import "OAQuickSearchHeaderListItem.h"
#import "OAQuickSearchEmptyResultListItem.h"
#import "OASearchResult.h"
#import "OASearchResult+cpp.h"
#import "OASearchPhrase.h"
#import "OASearchSettings.h"
#import "OAMapLayers.h"
#import "OAPOILayer.h"
#import "OAPOI.h"
#import "OAPOIHelper.h"
#import "OARootViewController.h"
#import "OAMapPanelViewController.h"
#import "OAMapViewController.h"
#import "OAMapRendererView.h"
#import "OANativeUtilities.h"
#import "OAHistoryItem.h"
#import "OsmAndApp.h"
#import "OAUtilities.h"
#import "OAFavoriteItem.h"
#import "OAFavoriteGroup.h"
#import "OAGpxWptItem.h"
#import "OABuilding.h"
#import "OAStreet.h"
#import "OACity.h"
#import "OAGpxWptItem.h"
#import "Localization.h"
#import "OADistanceDirection.h"
#import "OAPOIUIFilter.h"
#import "OADefaultFavorite.h"
#import "OAPOILocationType.h"
#import "OAPointDescription.h"
#import "OATargetPointsHelper.h"
#import "OAReverseGeocoder.h"
#import "OsmAnd_Maps-Swift.h"
#import "OASizes.h"
#import "OAFavoritesHelper.h"
#import "OASearchMoreCell.h"
#import "OAPointDescCell.h"
#import "OASimpleTableViewCell.h"
#import "OAEmptySearchCell.h"
#import "OARightIconTableViewCell.h"
#import "GeneratedAssetSymbols.h"
#import "OATopIndexFilter.h"
#import "OAResourcesUIHelper.h"
#import "OAMapSelectionHelper.h"
#import "OAAmenitySearcher.h"
#import "OANetworkRouteDrawable.h"
#import "OAPOIType.h"
#import "OAPOICategory.h"
#import "OAWorldRegion.h"
#import "OAOsmAndFormatter.h"

#include <OsmAndCore.h>
#include <OsmAndCore/Utilities.h>
#include <OsmAndCore/Search/AmenitiesInAreaSearch.h>
#include <OsmAndCore/FunctorQueryController.h>
#include <OsmAndCore/IFavoriteLocation.h>
#include <OsmAndCore/Data/Address.h>
#include <OsmAndCore/Data/Street.h>
#include <OsmAndCore/Data/StreetGroup.h>

#define kDefaultZoomOnShow 16.0f

@interface OAQuickSearchTableController() <DownloadingCellResourceHelperDelegate>

@end

@implementation OAQuickSearchTableController
{
    NSMutableArray<NSMutableArray<OAQuickSearchListItem *> *> *_dataGroups;
    BOOL _decelerating;
    
    BOOL _showResult;
}

- (instancetype) initWithTableView:(UITableView *)tableView
{
    self = [super init];
    if (self)
    {
        _dataGroups = [NSMutableArray array];
        _tableView = tableView;
        _tableView.delegate = self;
        _tableView.dataSource = self;
        _tableView.separatorInset = UIEdgeInsetsMake(0, 62, 0, 0);
        _tableView.estimatedRowHeight = 48.0;
        _tableView.rowHeight = UITableViewAutomaticDimension;
        [self registerCels];
        [self setupDownloadingCellHelper];
    }
    return self;
}

- (void)registerCels
{
    [self.tableView registerNib:[UINib nibWithNibName:DownloadingCell.reuseIdentifier bundle:nil] forCellReuseIdentifier:DownloadingCell.reuseIdentifier];
}

- (void)setupDownloadingCellHelper
{
    __weak OAQuickSearchTableController *weakSelf = self;
    _downloadingCellResourceHelper = [SearchDownloadingCellResourceHelper new];
    _downloadingCellResourceHelper.hostViewController = OARootViewController.instance.navigationController;
    [_downloadingCellResourceHelper setHostTableView:weakSelf.tableView];
    _downloadingCellResourceHelper.delegate = weakSelf;
    _downloadingCellResourceHelper.rightIconStyle = DownloadingCellRightIconTypeHideIconAfterDownloading;
}

#pragma mark - DownloadingCellResourceHelperDelegate

- (void)onDownloadTaskFinishedWithResourceId:(NSString *)resourceId
{
    BOOL shouldReloadTable = NO;
    for (NSMutableArray<OAQuickSearchListItem *> *items in _dataGroups)
    {
        for (OAQuickSearchListItem *it in items)
        {
            if ([it isKindOfClass:[OAQuickSearchMoreListItem class]])
                continue;
            
            OASearchResult *res = [it getSearchResult];
            if (res.objectType == EOAObjectTypeIndexItem)
            {
                [items removeObject:it];
                
                shouldReloadTable = YES;
                break;
            }
        }
        
        if (shouldReloadTable)
        {
            break;
        }
    }
    
    if (shouldReloadTable)
    {
        [_downloadingCellResourceHelper cleanCellCache];
        [self.tableView reloadData];
    }
}

- (void)onDownloadingCellResourceNeedUpdate:(id<OADownloadTask>)task
{
}

- (void)onStopDownload:(OAResourceSwiftItem *)resourceItem
{
}

- (void) updateDistanceAndDirection
{
    if (!_decelerating)
        [self.tableView reloadData];
}

+ (void) goToPoint:(double)latitude longitude:(double)longitude preferredZoom:(float)preferredZoom
{
    OAMapViewController* mapVC = [OARootViewController instance].mapPanel.mapViewController;
    OATargetPoint *targetPoint = [mapVC.mapLayers.contextMenuLayer unknownTargetPoint:latitude longitude:longitude];
    targetPoint.centerMap = YES;
    [[OARootViewController instance].mapPanel showContextMenu:targetPoint saveState:NO preferredZoom:preferredZoom];
}

+ (void)goToPoint:(OAPOI *)poi preferredZoom:(float)preferredZoom
{
    OAMapSelectionHelper *mapSelectionHelper = [[OAMapSelectionHelper alloc] init];
    BOOL routeFound = [mapSelectionHelper showContextMenuForSearchResult:poi];
    if (routeFound)
        return;
    
    OAMapViewController *mapVC = [OARootViewController instance].mapPanel.mapViewController;
    OATargetPoint *targetPoint = [mapVC.mapLayers.poiLayer getTargetPoint:poi touchLocation:nil];
    targetPoint.centerMap = YES;
    targetPoint.shouldFetchAddress = YES;
    [[OARootViewController instance].mapPanel showContextMenu:targetPoint saveState:NO preferredZoom:preferredZoom];
}

+ (void) showHistoryItemOnMap:(OAHistoryItem *)item lang:(NSString *)lang transliterate:(BOOL)transliterate preferredZoom:(float)preferredZoom
{
    BOOL originFound = NO;
    if (item.hType == OAHistoryTypePOI)
    {
        OAPOI *poi = nil;
        if (item.osmId)
        {
            OAPOI *storedPoi = [[OAPOI alloc] init];
            storedPoi.obfId = item.osmId.unsignedLongLongValue;
            poi = [OAAmenitySearcher findPOIByOsmId:[ObfConstants getOsmObjectId:storedPoi] lat:item.latitude lon:item.longitude];
        }
        if (!poi)
            poi = [OAAmenitySearcher findPOIByName:item.name lat:item.latitude lon:item.longitude];
        if (poi)
        {
            [self.class goToPoint:poi preferredZoom:preferredZoom];
            originFound = YES;
        }
    }
    else if (item.hType == OAHistoryTypeFavorite)
    {
        OAFavoriteItem *nameMatch = nil;
        OAFavoriteItem *locationMatch = nil;
        NSUInteger nameMatchCount = 0;
        NSUInteger locationMatchCount = 0;
        for (OAFavoriteItem *point in [OAFavoritesHelper getFavoriteItems])
        {
            OsmAnd::LatLon latLon = point.favorite->getLatLon();
            if (![OAUtilities isCoordEqual:latLon.latitude srcLon:latLon.longitude destLat:item.latitude destLon:item.longitude])
                continue;
            
            locationMatch = point;
            locationMatchCount++;
            if ([item.name isEqualToString:[point getName]] || [item.name isEqualToString:[point getDisplayName]])
            {
                nameMatch = point;
                nameMatchCount++;
            }
        }

        if (nameMatchCount == 1 || (nameMatchCount == 0 && locationMatchCount == 1 && [locationMatch isSpecialPoint]))
        {
            [[OARootViewController instance].mapPanel openTargetViewWithFavorite:(nameMatch ?: locationMatch) pushed:NO saveState:NO];
            originFound = YES;
        }
    }
    else if (item.hType == OAHistoryTypeWpt)
    {
        CLLocationCoordinate2D point = CLLocationCoordinate2DMake(item.latitude, item.longitude);
        OAMapViewController* mapVC = [OARootViewController instance].mapPanel.mapViewController;
        if ([mapVC findWpt:point])
        {
            OASWptPt *wpt = mapVC.foundWpt;
            NSArray *foundWptGroups = mapVC.foundWptGroups;
            NSString *foundWptDocPath = mapVC.foundWptDocPath;
            
            OAGpxWptItem *wptItem = [[OAGpxWptItem alloc] init];
            wptItem.point = wpt;
            wptItem.groups = foundWptGroups;
            wptItem.docPath = foundWptDocPath;
            
            [[OARootViewController instance].mapPanel openTargetViewWithWpt:wptItem pushed:NO showFullMenu:NO saveState:NO];
            originFound = YES;
        }
    }
    if (!originFound)
        [[OARootViewController instance].mapPanel openTargetViewWithHistoryItem:item pushed:NO showFullMenu:NO];
}

- (BOOL)showTravelArticle:(OAPOI *)poi
{
    NSString *routeId = [poi getRouteId];
    if (routeId.length == 0)
        return NO;
    
    NSArray<NSString *> *locales = [[poi getSupportedContentLocales] allObjects] ?: @[];
    NSString *lang = [LocaleHelper getPreferredNameLocale:locales] ?: [OAUtilities currentLang];

    OATravelArticleIdentifier *identifier = [[OATravelArticleIdentifier alloc] initWithFile:nil
                                                                                        lat:poi.latitude
                                                                                        lon:poi.longitude
                                                                                      title:nil
                                                                                    routeId:routeId
                                                                                routeSource:nil];
    OATravelArticleDialogViewController *vc = [[OATravelArticleDialogViewController alloc] initWithArticleId:identifier lang:lang];
    [OARootViewController.instance.navigationController pushViewController:vc animated:YES];
    return YES;
}

- (BOOL) isShowResult
{
    return _showResult;
}

- (void) setMapCenterCoordinate:(CLLocationCoordinate2D)mapCenterCoordinate
{
    _mapCenterCoordinate = mapCenterCoordinate;
    _searchNearMapCenter = YES;
    for (NSMutableArray<OAQuickSearchListItem *> *items in _dataGroups)
        for (OAQuickSearchListItem *item in items)
            [item setMapCenterCoordinate:mapCenterCoordinate];
}

- (void) resetMapCenterSearch
{
    _searchNearMapCenter = NO;
    for (NSMutableArray<OAQuickSearchListItem *> *items in _dataGroups)
        for (OAQuickSearchListItem *item in items)
            [item resetMapCenterSearch];
}

- (BOOL)isEqualFirstItemDataSource:(NSArray<NSArray<OAQuickSearchListItem *> *> *)data
{
    if (_dataGroups.count > 0
        && _dataGroups[0].count > 0
        && data.count > 0
        && data[0].count > 0
        && data[0].count == _dataGroups[0].count)
    {
        return [_dataGroups[0].firstObject isEqual:data[0].firstObject];
    }
    return NO;
}

- (void) updateData:(NSArray<NSArray<OAQuickSearchListItem *> *> *)data append:(BOOL)append
{
    BOOL needUpdateScrollPosition = ![self isEqualFirstItemDataSource:data];
    _dataGroups = [NSMutableArray arrayWithCapacity:data.count];
    for (NSArray<OAQuickSearchListItem *> *items in data)
        [_dataGroups addObject:[items mutableCopy]];
    if (self.searchNearMapCenter)
    {
        for (NSMutableArray<OAQuickSearchListItem *> *items in _dataGroups)
            for (OAQuickSearchListItem *item in items)
                [item setMapCenterCoordinate:self.mapCenterCoordinate];
    }
    _tableView.separatorInset = UIEdgeInsetsMake(0, 62, 0, 0);
    [_tableView reloadData];
    if (!append && _dataGroups.count > 0 && _dataGroups[0].count > 0 && needUpdateScrollPosition)
        [self.tableView setContentOffset:CGPointMake(0, -self.tableView.adjustedContentInset.top) animated:NO];
}

- (void) addItem:(OAQuickSearchListItem *)item groupIndex:(NSInteger)groupIndex
{
    if (item)
    {
        if ([item isKindOfClass:[OAQuickSearchMoreListItem class]])
        {
            for (NSMutableArray<OAQuickSearchListItem *> *items in _dataGroups)
                for (OAQuickSearchListItem *it in items)
                    if ([it isKindOfClass:[OAQuickSearchMoreListItem class]])
                        return;
        }
        if ([item isKindOfClass:[OAQuickSearchEmptyResultListItem class]])
            _tableView.separatorInset = UIEdgeInsetsMake(0, 0, 0, 0);

        if (groupIndex < _dataGroups.count)
            [_dataGroups[groupIndex] addObject:item];
    }
}

- (OAQuickSearchListItem *)itemAtIndexPath:(NSIndexPath *)indexPath
{
    if (indexPath.section >= _dataGroups.count || indexPath.row >= _dataGroups[indexPath.section].count)
        return nil;
    return _dataGroups[indexPath.section][indexPath.row];
}

- (void) reloadData
{
    [self.tableView reloadData];
}

- (void) showOnMap:(OASearchResult *)searchResult searchType:(OAQuickSearchType)searchType delegate:(id<OAQuickSearchTableDelegate>)delegate
{
    _showResult = NO;
    if (searchResult.location)
    {
        double latitude = DBL_MAX;
        double longitude = DBL_MAX;
        OAPointDescription *pointDescription = nil;
        
        switch (searchResult.objectType)
        {
            case EOAObjectTypePoi:
            {
                OAPOI *poi = (OAPOI *)searchResult.object;
                if (searchType == OAQuickSearchType::REGULAR)
                {
                    if ([poi isRouteArticle] && [self showTravelArticle:poi])
                    {
                        if (delegate)
                            [delegate closeSearch];
                        return;
                    }
                    [self.class goToPoint:poi preferredZoom:searchResult.preferredZoom];
                }
                else if (searchType == OAQuickSearchType::START_POINT || searchType == OAQuickSearchType::DESTINATION || searchType == OAQuickSearchType::INTERMEDIATE || searchType == OAQuickSearchType::HOME || searchType == OAQuickSearchType::WORK)
                {
                    latitude = poi.latitude;
                    longitude = poi.longitude;
                    pointDescription = [[OAPointDescription alloc] initWithType:POINT_TYPE_POI typeName:poi.type.name name:poi.name];
                }
                break;
            }
            case EOAObjectTypeRecentObj:
            {
                OAHistoryItem *item = (OAHistoryItem *) searchResult.object;
                if (searchType == OAQuickSearchType::REGULAR)
                {
                    NSString *lang = [[searchResult.requiredSearchPhrase getSettings] getLang];
                    BOOL transliterate = [[searchResult.requiredSearchPhrase getSettings] isTransliterate];
                    [self.class showHistoryItemOnMap:item lang:lang transliterate:transliterate preferredZoom:searchResult.preferredZoom];
                }
                else if (searchType == OAQuickSearchType::START_POINT || searchType == OAQuickSearchType::DESTINATION || searchType == OAQuickSearchType::INTERMEDIATE || searchType == OAQuickSearchType::HOME || searchType == OAQuickSearchType::WORK)
                {
                    latitude = item.latitude;
                    longitude = item.longitude;
                    pointDescription = [[OAPointDescription alloc] initWithType:POINT_TYPE_LOCATION typeName:item.typeName name:item.name];
                }
                break;
            }
            case EOAObjectTypeFavorite:
            {
                auto favorite = std::const_pointer_cast<OsmAnd::IFavoriteLocation>(searchResult.favorite);
                OAFavoriteItem *fav = [[OAFavoriteItem alloc] initWithFavorite:favorite];
                
                if (searchType == OAQuickSearchType::REGULAR)
                {
                    [[OARootViewController instance].mapPanel openTargetViewWithFavorite:fav pushed:NO saveState:NO];
                }
                else if (searchType == OAQuickSearchType::START_POINT || searchType == OAQuickSearchType::DESTINATION || searchType == OAQuickSearchType::INTERMEDIATE || searchType == OAQuickSearchType::HOME || searchType == OAQuickSearchType::WORK)
                {
                    latitude = fav.favorite->getLatLon().latitude;
                    longitude = fav.favorite->getLatLon().longitude;
                    pointDescription = [[OAPointDescription alloc] initWithType:POINT_TYPE_FAVORITE name:[fav getDisplayName]];
                }
                break;
            }
            case EOAObjectTypeCity:
            case EOAObjectTypeStreet:
            case EOAObjectTypeVillage:
            case EOAObjectTypeBoundary:
            {
                OAAddress *address = (OAAddress *)searchResult.object;
                if (searchType == OAQuickSearchType::REGULAR)
                {
                    [[OARootViewController instance].mapPanel openTargetViewWithAddress:address name:[OAQuickSearchListItem getName:searchResult] typeName:[OAQuickSearchListItem getTypeName:searchResult] pushed:NO preferredZoom:searchResult.preferredZoom];
                }
                else if (searchType == OAQuickSearchType::START_POINT || searchType == OAQuickSearchType::DESTINATION || searchType == OAQuickSearchType::INTERMEDIATE || searchType == OAQuickSearchType::HOME || searchType == OAQuickSearchType::WORK)
                {
                    latitude = address.latitude;
                    longitude = address.longitude;
                    pointDescription = [[OAPointDescription alloc] initWithType:POINT_TYPE_ADDRESS typeName:[OAQuickSearchListItem getTypeName:searchResult] name:[OAQuickSearchListItem getName:searchResult]];
                }
                break;
            }
            case EOAObjectTypeHouse:
            {
                OABuilding *building = (OABuilding *)searchResult.object;
                NSString *typeNameHouse;
                NSString *name = searchResult.localeName;
                if ([searchResult.relatedObject isKindOfClass:[OACity class]])
                {
                    OACity *city = (OACity * )searchResult.relatedObject;
                    name = [NSString stringWithFormat:@"%@ %@", [city getName:[[searchResult.requiredSearchPhrase getSettings] getLang] transliterate:[[searchResult.requiredSearchPhrase getSettings] isTransliterate]], name];
                }
                else if ([searchResult.relatedObject isKindOfClass:[OAStreet class]])
                {
                    OAStreet *street = (OAStreet * )searchResult.relatedObject;
                    NSString *s = [street getName:[[searchResult.requiredSearchPhrase getSettings] getLang] transliterate:[[searchResult.requiredSearchPhrase getSettings] isTransliterate]];
                    typeNameHouse = [street.city getName:[[searchResult.requiredSearchPhrase getSettings] getLang] transliterate:[[searchResult.requiredSearchPhrase getSettings] isTransliterate]];
                    name = [NSString stringWithFormat:@"%@ %@", s, name];
                }
                else if (searchResult.localeRelatedObjectName)
                {
                    name = [NSString stringWithFormat:@"%@ %@", searchResult.localeRelatedObjectName, name];
                }
                
                if (searchType == OAQuickSearchType::REGULAR)
                {
                    [[OARootViewController instance].mapPanel openTargetViewWithAddress:building name:name typeName:typeNameHouse pushed:NO saveState:NO preferredZoom:searchResult.preferredZoom icon:nil];
                }
                else if (searchType == OAQuickSearchType::START_POINT || searchType == OAQuickSearchType::DESTINATION || searchType == OAQuickSearchType::INTERMEDIATE || searchType == OAQuickSearchType::HOME || searchType == OAQuickSearchType::WORK)
                {
                    latitude = building.latitude;
                    longitude = building.longitude;
                    pointDescription = [[OAPointDescription alloc] initWithType:POINT_TYPE_ADDRESS typeName:typeNameHouse name:name];
                }
                break;
            }
            case EOAObjectTypeStreetIntersection:
            {
                OAStreet *streetIntersection = (OAStreet *)searchResult.object;
                NSString *typeNameIntersection = [OAQuickSearchListItem getTypeName:searchResult];
                if (typeNameIntersection.length == 0)
                    typeNameIntersection = nil;
                
                if (searchType == OAQuickSearchType::REGULAR)
                {
                    [[OARootViewController instance].mapPanel openTargetViewWithAddress:streetIntersection name:[OAQuickSearchListItem getName:searchResult] typeName:typeNameIntersection pushed:NO saveState:NO preferredZoom:searchResult.preferredZoom icon:[UIImage templateImageNamed:[OAQuickSearchListItem getIconName:searchResult]]];
                }
                else if (searchType == OAQuickSearchType::START_POINT || searchType == OAQuickSearchType::DESTINATION || searchType == OAQuickSearchType::INTERMEDIATE || searchType == OAQuickSearchType::HOME || searchType == OAQuickSearchType::WORK)
                {
                    latitude = streetIntersection.latitude;
                    longitude = streetIntersection.longitude;
                    pointDescription = [[OAPointDescription alloc] initWithType:POINT_TYPE_ADDRESS typeName:typeNameIntersection name:[OAQuickSearchListItem getName:searchResult]];
                }
                break;
            }
            case EOAObjectTypeLocation:
            {
                if (searchResult.location)
                {
                    if (searchType == OAQuickSearchType::REGULAR)
                    {
                        [self.class goToPoint:searchResult.location.coordinate.latitude longitude:searchResult.location.coordinate.longitude preferredZoom:searchResult.preferredZoom];
                    }
                    else if (searchType == OAQuickSearchType::START_POINT || searchType == OAQuickSearchType::DESTINATION || searchType == OAQuickSearchType::INTERMEDIATE || searchType == OAQuickSearchType::HOME || searchType == OAQuickSearchType::WORK)
                    {
                        latitude = searchResult.location.coordinate.latitude;
                        longitude = searchResult.location.coordinate.longitude;
                        pointDescription = [[OAPointDescription alloc] initWithLatitude:latitude longitude:longitude];
                    }
                }
                break;
            }
            case EOAObjectTypeWpt:
            {
                if (searchResult.wpt)
                {
                    OASWptPt *wpt = searchResult.wpt;
                    OAGpxWptItem *wptItem = [[OAGpxWptItem alloc] init];
                    wptItem.point = wpt;

                    if (searchType == OAQuickSearchType::REGULAR)
                    {
                        [[OARootViewController instance].mapPanel openTargetViewWithWpt:wptItem pushed:NO showFullMenu:NO saveState:NO];
                    }
                    else if (searchType == OAQuickSearchType::START_POINT || searchType == OAQuickSearchType::DESTINATION || searchType == OAQuickSearchType::INTERMEDIATE || searchType == OAQuickSearchType::HOME || searchType == OAQuickSearchType::WORK)
                    {
                        latitude = wpt.position.latitude;
                        longitude = wpt.position.longitude;
                        pointDescription = [[OAPointDescription alloc] initWithType:POINT_TYPE_WPT typeName:wpt.category name:wpt.name];
                    }
                }
                break;
            }
            default:
                break;
        }
                
        if (delegate)
            [delegate didShowOnMap:searchResult];
        
        if ((searchType == OAQuickSearchType::START_POINT || searchType == OAQuickSearchType::DESTINATION || searchType == OAQuickSearchType::INTERMEDIATE) && latitude != DBL_MAX)
        {
            [[OARootViewController instance].mapPanel setRouteTargetPoint:searchType == OAQuickSearchType::DESTINATION intermediate:searchType == OAQuickSearchType::INTERMEDIATE latitude:latitude longitude:longitude pointDescription:pointDescription];
        }
        else if (searchType == OAQuickSearchType::HOME && latitude != DBL_MAX)
        {
            [[OATargetPointsHelper sharedInstance] setHomePoint:[[CLLocation alloc] initWithLatitude:latitude longitude:longitude] description:pointDescription];
            [[OARootViewController instance].mapPanel updateRouteInfo];
        }
        else if (searchType == OAQuickSearchType::WORK && latitude != DBL_MAX)
        {
            [[OATargetPointsHelper sharedInstance] setWorkPoint:[[CLLocation alloc] initWithLatitude:latitude longitude:longitude] description:pointDescription];
            [[OARootViewController instance].mapPanel updateRouteInfo];
        }
    }
    else
    {
        if (searchResult.objectType == EOAObjectTypeGpxTrack)
        {
            OASGpxDataItem *dataItem = (OASGpxDataItem *)searchResult.relatedObject;
            if (dataItem)
            {
                if (searchType == OAQuickSearchType::REGULAR)
                {
                    auto trackItem = [[OASTrackItem alloc] initWithFile:dataItem.file];
                    trackItem.dataItem = dataItem;
                    [[OARootViewController instance].mapPanel openTargetViewWithGPX:trackItem];
                }
                
                if (delegate)
                    [delegate didShowOnMap:searchResult];
            }
        }
    }
}

- (OAPointDescCell *) getPointDescCell
{
    OAPointDescCell* cell;
    cell = (OAPointDescCell *)[self.tableView dequeueReusableCellWithIdentifier:[OAPointDescCell getCellIdentifier]];
    if (cell == nil)
    {
        NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OAPointDescCell getCellIdentifier] owner:self options:nil];
        cell = (OAPointDescCell *)[nib objectAtIndex:0];
    }
    return cell;
}

- (void) setCellDistanceDirection:(OAPointDescCell *)cell item:(OAQuickSearchListItem *)item
{
    OADistanceDirection *distDir = [item getEvaluatedDistanceDirection:_decelerating];
    [cell.distanceView setText:distDir.distance];
    if (self.searchNearMapCenter)
    {
        cell.directionImageView.hidden = YES;
        cell.distanceViewLeadingOutlet.constant = 16;
    }
    else
    {
        cell.directionImageView.hidden = NO;
        cell.distanceViewLeadingOutlet.constant = 34;
        cell.directionImageView.transform = CGAffineTransformMakeRotation(distDir.direction);
    }
}

+ (OASimpleTableViewCell *) getIconTextDescCell:(NSString *)name tableView:(UITableView *)tableView typeName:(NSString *)typeName icon:(UIImage *)icon
{
    OASimpleTableViewCell *cell;
    cell = (OASimpleTableViewCell *)[tableView dequeueReusableCellWithIdentifier:[OASimpleTableViewCell getCellIdentifier]];
    if (cell == nil)
    {
        NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OASimpleTableViewCell getCellIdentifier] owner:self options:nil];
        cell = (OASimpleTableViewCell *)[nib objectAtIndex:0];
        cell.titleLabel.numberOfLines = 0;
    }
    if (cell)
    {
        [cell.titleLabel setText:name];
        if (typeName.length == 0)
        {
            [cell descriptionVisibility:NO];
        }
        else
        {
            cell.descriptionLabel.attributedText = nil;
            [cell.descriptionLabel setText:typeName];
            [cell descriptionVisibility:YES];
        }
        [cell.leftIconView setImage:icon];
        cell.leftIconView.image = [cell.leftIconView.image imageFlippedForRightToLeftLayoutDirection];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    }
    return cell;
}

+ (UIImage *)iconForSearchResult:(OASearchResult *)searchResult
{
    switch (searchResult.objectType)
    {
        case EOAObjectTypeFavorite:
        {
            auto favorite = std::const_pointer_cast<OsmAnd::IFavoriteLocation>(searchResult.favorite);
            return favorite ? [[[OAFavoriteItem alloc] initWithFavorite:favorite] getCompositeIcon] : nil;
        }
        case EOAObjectTypeWpt:
            return [[OAGpxWptItem withGpxWpt:(OASWptPt *)searchResult.object] compositeIconWithDefaultColor];
        case EOAObjectTypeCity:
        case EOAObjectTypeVillage:
        case EOAObjectTypePostcode:
        case EOAObjectTypeStreet:
        case EOAObjectTypeHouse:
        case EOAObjectTypeBoundary:
            return [(OAAddress *)searchResult.object icon];
        case EOAObjectTypePoi:
            return [(OAPOI *)searchResult.object icon];
        case EOAObjectTypeRecentObj:
            return [(OAHistoryItem *)searchResult.object icon];
        case EOAObjectTypeLocation:
        case EOAObjectTypePartialLocation:
            return [UIImage templateImageNamed:ACImageNameIcActionWorldGlobe];
        default:
            return [UIImage templateImageNamed:[OAQuickSearchListItem getIconName:searchResult]];
    }
}

+ (UIImage *)routeShieldForSearchResult:(OASearchResult *)searchResult
{
    if (searchResult.objectType != EOAObjectTypePoi || ![searchResult.object isKindOfClass:OAPOI.class])
        return nil;
    OAPOI *poi = (OAPOI *)searchResult.object;
    return [poi isRouteTrack] ? [OANetworkRouteDrawable getIconByAmenityShieldTags:poi textSize:18] : nil;
}

+ (NSString *)poiTypeNameForSearchResult:(OASearchResult *)searchResult
{
    id object = searchResult.object;
    if ([object isKindOfClass:OAPOI.class])
        return [self poiTypeNameForPoi:(OAPOI *)object];
    if ([object isKindOfClass:OAPOIType.class])
        return [PoiAdditionalLabels getSearchName:(OAPOIType *)object];
    if ([object isKindOfClass:OACity.class])
        return [OACity getLocalizedTypeStr:((OACity *)object).type];
    if ([object isKindOfClass:OAStreet.class])
        return OALocalizedString(@"search_address_street");
    if ([object isKindOfClass:OABuilding.class])
        return OALocalizedString(@"search_address_building_option");
    return nil;
}

+ (NSString *)poiTypeNameForPoi:(OAPOI *)poi
{
    OAPOICategory *category = poi.type.category;
    if (!category || poi.subType.length == 0)
        return nil;
    for (NSString *subType in [poi.subType componentsSeparatedByString:@";"])
    {
        OAPOIType *poiType = [category getPoiTypeByKeyName:subType];
        if (poiType && ![poiType isAdditional])
            return poiType.nameLocalized;
    }
    return nil;
}

+ (NSString *)addressTitleForSearchResult:(OASearchResult *)searchResult
{
    return [self addressTitleForSearchResult:searchResult title:[OAQuickSearchListItem getName:searchResult]];
}

+ (NSString *)addressTitleForSearchResult:(OASearchResult *)searchResult title:(NSString *)title
{
    if (![searchResult.object isKindOfClass:OABuilding.class] || ![searchResult.relatedObject isKindOfClass:OAStreet.class])
        return title;
    NSString *streetName = [self nameWithoutCityPart:[self localizedNameOfAddress:(OAStreet *)searchResult.relatedObject searchResult:searchResult]];
    if (streetName.length == 0)
        return title;
    return title.length > 0 ? [NSString stringWithFormat:@"%@, %@", title, streetName] : streetName;
}

+ (BOOL)isInterpolatedBuildingSearchResult:(OASearchResult *)searchResult
{
    return [searchResult.object isKindOfClass:OABuilding.class] && ((OABuilding *)searchResult.object).isInterpolation;
}

+ (NSString *)addressDescriptionForSearchResult:(OASearchResult *)searchResult
{
    id object = searchResult.object;
    NSString *description = searchResult.addressName;
    if ([object isKindOfClass:OACity.class])
    {
        NSString *regionName = [self regionNameForResourceId:searchResult.resourceId ?: searchResult.relatedResourceId];
        if (regionName.length > 0)
            description = regionName;
    }
    else if ([object isKindOfClass:OAStreet.class])
    {
        NSMutableArray<NSString *> *parts = [NSMutableArray array];
        NSString *cityPart = [self cityPartOfName:searchResult.localeName];
        if (cityPart.length > 0)
            [parts addObject:cityPart];
        NSString *cityName = [self localizedNameOfAddress:((OAStreet *)object).city searchResult:searchResult];
        if (cityName.length > 0)
            [parts addObject:cityName];
        description = [parts componentsJoinedByString:@", "];
    }
    else if ([object isKindOfClass:OABuilding.class] && [searchResult.relatedObject isKindOfClass:OAStreet.class])
    {
        OAStreet *street = (OAStreet *)searchResult.relatedObject;
        NSMutableArray<NSString *> *parts = [NSMutableArray array];
        NSString *cityName = [self localizedNameOfAddress:street.city searchResult:searchResult];
        if (cityName.length > 0)
            [parts addObject:cityName];
        NSString *cityPart = [self cityPartOfName:[self localizedNameOfAddress:street searchResult:searchResult]];
        if (cityPart.length > 0)
            [parts addObject:cityPart];
        description = [parts componentsJoinedByString:@", "];
    }
    return description.length > 0 ? description : nil;
}

+ (NSString *)distanceToCityForSearchResult:(OASearchResult *)searchResult
{
    if (searchResult.objectType != EOAObjectTypeVillage
        || ![searchResult.object isKindOfClass:OACity.class]
        || searchResult.localeRelatedObjectName.length == 0
        || searchResult.distRelatedObjectName <= 0)
        return nil;
    EOACityType type = ((OACity *)searchResult.object).type;
    if (type != CITY_TYPE_VILLAGE && type != CITY_TYPE_HAMLET)
        return nil;
    return [NSString stringWithFormat:@"%@ %@ %@",
            [OAOsmAndFormatter getFormattedDistance:(float) searchResult.distRelatedObjectName],
            OALocalizedString(@"shared_string_from"),
            searchResult.localeRelatedObjectName];
}

+ (NSString *)localizedNameOfAddress:(OAAddress *)address searchResult:(OASearchResult *)searchResult
{
    if (!address)
        return nil;
    OASearchSettings *settings = [searchResult.requiredSearchPhrase getSettings];
    NSString *name = settings ? [address getName:[settings getLang] transliterate:[settings isTransliterate]] : address.name;
    return name.length > 0 ? name : address.name;
}

+ (NSRange)cityPartRangeOfName:(NSString *)name
{
    if (![name hasSuffix:@")"])
        return NSMakeRange(NSNotFound, 0);
    NSRange openingBracket = [name rangeOfString:@"("];
    if (openingBracket.location == NSNotFound || openingBracket.location == 0)
        return NSMakeRange(NSNotFound, 0);
    return NSMakeRange(openingBracket.location, name.length - openingBracket.location);
}

+ (NSString *)cityPartOfName:(NSString *)name
{
    NSRange range = [self cityPartRangeOfName:name];
    if (range.location == NSNotFound)
        return nil;
    NSString *cityPart = [name substringWithRange:NSMakeRange(range.location + 1, range.length - 2)];
    return [cityPart stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
}

+ (NSString *)nameWithoutCityPart:(NSString *)name
{
    NSRange range = [self cityPartRangeOfName:name];
    if (range.location == NSNotFound)
        return name;
    return [[name substringToIndex:range.location] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
}

+ (NSString *)regionNameForResourceId:(NSString *)resourceId
{
    if (resourceId.length == 0)
        return nil;
    static NSCache<NSString *, NSString *> *regionNames;
    static __weak OAWorldRegion *cachedWorldRegion;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        regionNames = [[NSCache alloc] init];
    });
    OAWorldRegion *worldRegion = [OsmAndApp instance].worldRegion;
    @synchronized (regionNames)
    {
        if (cachedWorldRegion != worldRegion)
        {
            [regionNames removeAllObjects];
            cachedWorldRegion = worldRegion;
        }
    }
    NSString *cachedName = [regionNames objectForKey:resourceId];
    if (cachedName)
        return cachedName.length > 0 ? cachedName : nil;

    NSString *downloadName = resourceId.lowercaseString;
    NSRange extension = [downloadName rangeOfString:@"."];
    if (extension.location != NSNotFound)
        downloadName = [downloadName substringToIndex:extension.location];
    NSRange version = [downloadName rangeOfString:@"_[0-9]+$" options:NSRegularExpressionSearch];
    if (version.location != NSNotFound)
        downloadName = [downloadName substringToIndex:version.location];

    NSMutableArray<NSString *> *names = [NSMutableArray array];
    OAWorldRegion *region = [worldRegion getRegionDataByDownloadName:downloadName];
    for (; region.superregion && ![region isContinent]; region = region.superregion)
    {
        if (region.localizedName.length > 0)
            [names addObject:region.localizedName];
    }
    NSString *regionName = [names componentsJoinedByString:@", "];
    [regionNames setObject:regionName forKey:resourceId];
    return regionName.length > 0 ? regionName : nil;
}

- (NSInteger) getPoiFiltersCount:(NSArray<OAQuickSearchListItem *> *)dataArray
{
    NSInteger count = 0;
    for (OAQuickSearchListItem *res in dataArray)
    {
        if (res.getSearchResult.objectType == EOAObjectTypePoiType)
            count++;
    }
    return count;
}

#pragma mark - Table view data source

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView
{
    return _dataGroups.count;
}

-(CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section
{
    return 16.0;
}

-(CGFloat)tableView:(UITableView *)tableView heightForFooterInSection:(NSInteger)section
{
    return section == _dataGroups.count - 1 ? 16.0 : 0.01;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section
{
    if (section < _dataGroups.count)
        return _dataGroups[section].count;
    else
        return 0;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath
{
    NSInteger row = indexPath.row;
    NSArray<OAQuickSearchListItem *> *dataArray = nil;
    if (indexPath.section < _dataGroups.count)
        dataArray = _dataGroups[indexPath.section];
    
    if (!dataArray || row >= dataArray.count)
        return nil;
    
    OAQuickSearchListItem *item = dataArray[indexPath.row];
    OASearchResult *res = [item getSearchResult];
    
    if (res)
    {
        switch (res.objectType)
        {
            case EOAObjectTypeSuggestion:
            {
                OASimpleTableViewCell *cell = [OAQuickSearchTableController getIconTextDescCell:[item getName]
                    tableView:tableView typeName:@"" icon:[UIImage templateImageNamed:[OAQuickSearchListItem getIconName:res]]];
                cell.leftIconView.tintColor = [UIColor colorNamed:ACColorNameIconColorSelected];
                return cell;
            }
            case EOAObjectTypeLocation:
            case EOAObjectTypeGpxTrack:
            {
                OASGpxDataItem *dataItem = (OASGpxDataItem *)res.relatedObject;
                if (dataItem)
                {
                    OASimpleTableViewCell *cell;
                    cell = (OASimpleTableViewCell *)[tableView dequeueReusableCellWithIdentifier:[OASimpleTableViewCell getCellIdentifier]];
                    if (cell == nil)
                    {
                        NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OASimpleTableViewCell getCellIdentifier] owner:self options:nil];
                        cell = (OASimpleTableViewCell *)[nib objectAtIndex:0];
                        [cell descriptionVisibility:YES];
                    }
                    if (cell)
                    {
                        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
                        [cell.titleLabel setTextColor:[UIColor colorNamed:ACColorNameTextColorPrimary]];
                        [cell.titleLabel setText:[item getName]];
                        cell.leftIconView.image = [UIImage imageNamed:ACImageNameIcCustomTrip];
                        
                    }
                    cell.descriptionLabel.text = nil;
                    cell.descriptionLabel.attributedText = [TracksSortModeHelper getTrackDescriptionWithTrack:dataItem sortMode:TracksSortModeLastModified includeFolderInfo:YES];
                    BOOL isVisible = [[OAAppSettings sharedManager] isGpxVisible:dataItem.gpxFilePath];
                    cell.leftIconView.tintColor = [UIColor colorNamed:isVisible ? ACColorNameIconColorActive : ACColorNameIconColorDefault];
                    return cell;
                }
                else
                {
                    OAPointDescCell *cell = [self getPointDescCell];
                    if (cell)
                    {
                        [cell.titleView setText:[item getName]];
                        cell.titleIcon.image = [UIImage templateImageNamed:ACImageNameIcActionWorldGlobe];
                        [cell.descView setText:[OAQuickSearchListItem getTypeName:res]];
                        cell.openingHoursView.hidden = YES;
                        cell.timeIcon.hidden = YES;
                        
                        [self setCellDistanceDirection:cell item:item];
                    }
                    return cell;
                }
            }
            case EOAObjectTypeIndexItem: {
                DownloadingCell *downloadingCell = [tableView dequeueReusableCellWithIdentifier:DownloadingCell.reuseIdentifier];
                OAResourceItem *obj = (OAResourceItem *)res.relatedObject;
                OAResourceSwiftItem *mapItem = [[OAResourceSwiftItem alloc] initWithItem:obj];
                [_downloadingCellResourceHelper configureWithResourceItem:mapItem cell:downloadingCell];

                return downloadingCell;
            }
            case EOAObjectTypePartialLocation:
            {
                OAPointDescCell* cell = [self getPointDescCell];
                if (cell)
                {
                    [cell.titleView setText:[item getName]];
                    cell.titleIcon.image = [UIImage templateImageNamed:ACImageNameIcActionWorldGlobe];
                    [cell.descView setText:[OAQuickSearchListItem getTypeName:res]];
                    cell.openingHoursView.hidden = YES;
                    cell.timeIcon.hidden = YES;
                    
                    [self setCellDistanceDirection:cell item:item];
                }
                return cell;
            }
            case EOAObjectTypeFavorite:
            {
                OAPointDescCell* cell = [self getPointDescCell];
                if (cell)
                {
                    auto favorite = std::const_pointer_cast<OsmAnd::IFavoriteLocation>(res.favorite);
                    OAFavoriteItem *favItem = [[OAFavoriteItem alloc] initWithFavorite:favorite];
                    [cell.titleView setText:[item getName]];
                    cell.titleIcon.image = favItem.getCompositeIcon;
                    [cell.descView setText:[OAQuickSearchListItem getTypeName:res]];
                    cell.openingHoursView.hidden = YES;
                    cell.timeIcon.hidden = YES;
                    
                    [self setCellDistanceDirection:cell item:item];
                }
                return cell;
            }
            case EOAObjectTypeWpt:
            {
                OAPointDescCell* cell = [self getPointDescCell];
                if (cell)
                {
                    [cell.titleView setText:[item getName]];
                    [cell.descView setText:[OAQuickSearchListItem getTypeName:res]];
                    cell.openingHoursView.hidden = YES;
                    cell.timeIcon.hidden = YES;
                    
                    OASWptPt *wpt = (OASWptPt *) res.object;
                    OAGpxWptItem *wptItem = [OAGpxWptItem withGpxWpt:wpt];
                    cell.titleIcon.image = [wptItem getCompositeIcon];
                    [self setCellDistanceDirection:cell item:item];
                }
                return cell;
            }
            case EOAObjectTypeCity:
            case EOAObjectTypeVillage:
            case EOAObjectTypePostcode:
            case EOAObjectTypeStreet:
            case EOAObjectTypeHouse:
            case EOAObjectTypeStreetIntersection:
            case EOAObjectTypeBoundary:
            {
                OAPointDescCell* cell = [self getPointDescCell];
                if (cell)
                {
                    OAAddress *address = (OAAddress *)res.object;
                    [cell.titleView setText:[item getName]];
                    
                    if (res.objectType == EOAObjectTypeStreetIntersection)
                        cell.titleIcon.image = [UIImage templateImageNamed:[OAQuickSearchListItem getIconName:res]];
                    else
                        cell.titleIcon.image = [address icon];
                    
                    [cell.descView setText:[OAQuickSearchListItem getTypeName:res]];
                    cell.openingHoursView.hidden = YES;
                    cell.timeIcon.hidden = YES;
                    
                    [self setCellDistanceDirection:cell item:item];
                }
                return cell;
            }
            case EOAObjectTypePoi:
            {
                OAPointDescCell* cell = [self getPointDescCell];
                if (cell)
                {
                    OAPOI *poi = (OAPOI *)res.object;
                    [cell.titleView setText:[item getName]];
                    cell.titleIcon.image = [poi icon];
                    
                    if ([poi isRouteTrack])
                    {
                        UIImage *shieldIcon = [OANetworkRouteDrawable getIconByAmenityShieldTags:poi textSize:18];
                        if (shieldIcon)
                            cell.titleIcon.image = shieldIcon;
                    }
                    
                    NSString *address = res.addressName;
                    [cell.descView setText:address.length > 0 ? [OAQuickSearchListItem getPoiTypeNameWithoutAddress:res] : [OAQuickSearchListItem getTypeName:res]];
                    cell.addressView.text = address;
                    if (poi.hasOpeningHours)
                    {
                        [cell.openingHoursView setText:poi.openingHours];
                        cell.timeIcon.hidden = NO;
                        [cell updateOpeningTimeInfo:poi];
                    }
                    else
                    {
                        cell.openingHoursView.hidden = YES;
                        cell.timeIcon.hidden = YES;
                    }
                    
                    [self setCellDistanceDirection:cell item:item];
                }
                return cell;
            }
            case EOAObjectTypeRecentObj:
            {
                OAPointDescCell* cell = [self getPointDescCell];
                if (cell)
                {
                    OAHistoryItem* historyItem = (OAHistoryItem *)res.object;
                    [cell.titleView setText:[item getName]];
                    cell.titleIcon.image = historyItem.icon;
                    [cell.descView setText:[OAQuickSearchListItem getTypeName:res]];
                    cell.openingHoursView.hidden = YES;
                    cell.timeIcon.hidden = YES;
                    
                    [self setCellDistanceDirection:cell item:item];
                }
                return cell;
            }
            case EOAObjectTypeFavoriteGroup:
            {
                OAFavoriteGroup *group = (OAFavoriteGroup *)res.object;
                OASimpleTableViewCell *cell = [OAQuickSearchTableController getIconTextDescCell:[item getName]
                    tableView:self.tableView typeName:[OAQuickSearchListItem getTypeName:res]
                    icon:[UIImage templateImageNamed:[OAQuickSearchListItem getIconName:res]]];
                cell.leftIconView.tintColor = group.color;
                return cell;
            }
            case EOAObjectTypePoiType:
            {
                BOOL isLast = [dataArray indexOfObject:item] == [self getPoiFiltersCount:dataArray] - 1;
                if ([res.object isKindOfClass:[OACustomSearchPoiFilter class]])
                {
                    OACustomSearchPoiFilter *filter = (OACustomSearchPoiFilter *) res.object;
                    NSString *name = [item getName];
                    UIImage *icon;
                    NSObject *res = [filter getIconResource];
                    if ([res isKindOfClass:[NSString class]])
                    {
                        NSString *iconName = (NSString *)res;
                        icon = [OAUtilities getMxIcon:iconName];
                    }
                    if (!icon && [filter isKindOfClass:[OAPOIUIFilter class]])
                        icon = [OAPOIHelper getCustomFilterIcon:(OAPOIUIFilter *) filter];
                    OASimpleTableViewCell *cell = [OAQuickSearchTableController getIconTextDescCell:name tableView:self.tableView typeName:@"" icon:icon];
                    cell.leftIconView.tintColor = [UIColor colorNamed:ACColorNameIconColorSelected];
                    return cell;
                }
                else if ([res.object isKindOfClass:[OAPOIBaseType class]])
                {
                    NSString *name = [item getName];
                    NSString *typeName = [OAQuickSearchTableController applySynonyms:res];
                    UIImage *icon = [((OAPOIBaseType *)res.object) icon];
                    
                    OASimpleTableViewCell *cell = [OAQuickSearchTableController getIconTextDescCell:name tableView:self.tableView typeName:typeName icon:icon];
                    cell.leftIconView.tintColor = [UIColor colorNamed:ACColorNameIconColorSelected];
                    
                    return cell;
                }
                else if ([res.object isKindOfClass:[OATopIndexFilter class]])
                {
                    NSString *name = [item getName];
                    if (res.alternateName.length > 0 && ![res.alternateName isEqualToString:name])
                        name = [NSString stringWithFormat:@"%@ (%@)", name, res.alternateName];
                    NSString *typeName = [((OATopIndexFilter *)res.object) getName];
                    UIImage *icon = [UIImage imageNamed:[((OATopIndexFilter *)res.object) getIconResource]];
                    OASimpleTableViewCell *cell = [OAQuickSearchTableController getIconTextDescCell:name tableView:self.tableView typeName:typeName icon:icon];
                    return cell;
                }
                else if ([res.object isKindOfClass:[OAPOICategory class]])
                {
                    OASimpleTableViewCell* cell;
                    cell = (OASimpleTableViewCell *)[tableView dequeueReusableCellWithIdentifier:[OASimpleTableViewCell getCellIdentifier]];
                    if (cell == nil)
                    {
                        NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OASimpleTableViewCell getCellIdentifier] owner:self options:nil];
                        cell = (OASimpleTableViewCell *)[nib objectAtIndex:0];
                        [cell descriptionVisibility:NO];
                    }
                    if (cell)
                    {
                        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
                        [cell.titleLabel setTextColor:[UIColor colorNamed:ACColorNameTextColorPrimary]];
                        [cell.titleLabel setText:[item getName]];
                        [cell.leftIconView setImage:[((OAPOICategory *)res.object) icon]];
                        [cell setCustomLeftSeparatorInset:isLast];
                        cell.separatorInset = UIEdgeInsetsMake(0., 0., 0., 0.);
                    }
                    return cell;
                }
            }
            default:
                break;
        }
    }
    else
    {
        if ([item getType] == ACTION_BUTTON)
        {
            OARightIconTableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:[OARightIconTableViewCell getCellIdentifier]];
            if (cell == nil)
            {
                NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OARightIconTableViewCell getCellIdentifier] owner:self options:nil];
                cell = (OARightIconTableViewCell *) nib[0];
                [cell leftIconVisibility:NO];
                [cell descriptionVisibility:NO];
                cell.titleLabel.textColor = [UIColor colorNamed:ACColorNameTextColorActive];
                cell.titleLabel.font = [UIFont scaledSystemFontOfSize:17. weight:UIFontWeightMedium];
                cell.rightIconView.tintColor = [UIColor colorNamed:ACColorNameIconColorActive];
            }
            if (cell)
            {
                cell.separatorInset = UIEdgeInsetsMake(0., [OAUtilities getLeftMargin] + kPaddingOnSideOfContent, 0., 0.);
                OAQuickSearchButtonListItem *buttonItem = (OAQuickSearchButtonListItem *) item;
                cell.rightIconView.image = [buttonItem.icon imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
                cell.titleLabel.text = [buttonItem getName];
            }
            return cell;
        }
        if ([item getType] == BUTTON)
        {
            OASimpleTableViewCell* cell;
            cell = (OASimpleTableViewCell *)[tableView dequeueReusableCellWithIdentifier:[OASimpleTableViewCell getCellIdentifier]];
            if (cell == nil)
            {
                NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OASimpleTableViewCell getCellIdentifier] owner:self options:nil];
                cell = (OASimpleTableViewCell *)[nib objectAtIndex:0];
                [cell descriptionVisibility:NO];
            }
            
            if (cell)
            {
                OAQuickSearchButtonListItem *buttonItem = (OAQuickSearchButtonListItem *) item;
                [cell leftIconVisibility:YES];
                cell.leftIconView.image = [buttonItem.icon imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate].imageFlippedForRightToLeftLayoutDirection;
                cell.leftIconView.contentMode = UIViewContentModeCenter;
                if ([buttonItem getName])
                {
                    cell.titleLabel.attributedText = nil;
                    [cell.titleLabel setText:[item getName]];
                }
                else if ([buttonItem getAttributedName])
                {
                    cell.titleLabel.text = nil;
                    [cell.titleLabel setAttributedText:[buttonItem getAttributedName]];
                }
                else
                {
                    cell.titleLabel.attributedText = nil;
                    [cell.titleLabel setText:@""];
                }
                cell.titleLabel.textColor = [UIColor colorNamed:ACColorNameTextColorActive];
            }
            return cell;
        }
        else if ([item getType] == SEARCH_MORE)
        {
            OASearchMoreCell* cell;
            cell = (OASearchMoreCell *)[tableView dequeueReusableCellWithIdentifier:[OASearchMoreCell getCellIdentifier]];
            if (cell == nil)
            {
                NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OASearchMoreCell getCellIdentifier] owner:self options:nil];
                cell = (OASearchMoreCell *)[nib objectAtIndex:0];
            }
            cell.textView.text = [item getName];
            return cell;
        }
        else if ([item getType] == EMPTY_SEARCH)
        {
            OAEmptySearchCell* cell;
            cell = (OAEmptySearchCell *)[tableView dequeueReusableCellWithIdentifier:[OAEmptySearchCell getCellIdentifier]];
            if (cell == nil)
            {
                NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OAEmptySearchCell getCellIdentifier] owner:self options:nil];
                cell = (OAEmptySearchCell *)[nib objectAtIndex:0];
            }
            if (cell)
            {
                OAQuickSearchEmptyResultListItem *emptyResultItem = (OAQuickSearchEmptyResultListItem *) item;
                cell.titleView.text = emptyResultItem.title;
                cell.messageView.text = emptyResultItem.message;
            }
            return cell;
        }
        else if ([item getType] == HEADER)
        {
            OASimpleTableViewCell *cell;
            cell = (OASimpleTableViewCell *)[tableView dequeueReusableCellWithIdentifier:[OASimpleTableViewCell getCellIdentifier]];
            if (cell == nil)
            {
                NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OASimpleTableViewCell getCellIdentifier] owner:self options:nil];
                cell = (OASimpleTableViewCell *)[nib objectAtIndex:0];
                [cell descriptionVisibility:NO];
            }
            if (cell)
            {
                [cell leftIconVisibility:NO];
                cell.leftIconView.image = nil;
                cell.titleLabel.attributedText = nil;
                cell.titleLabel.textColor = [UIColor colorNamed:ACColorNameTextColorPrimary];
                [cell.titleLabel setText:[item getName]];
            }
            return cell;
        }
    }
    return nil;
}

+ (NSString *) applySynonyms:(OASearchResult *)res
{
    NSString *typeName = [OAQuickSearchListItem getTypeName:res];
    OAPOIBaseType *basePoiType = (OAPOIBaseType *)res.object;
    NSArray<NSString *> *synonyms = [basePoiType.nameSynonyms componentsSeparatedByString:@";"];
    OANameStringMatcher *nm = [res.requiredSearchPhrase getMainUnknownNameStringMatcher];
    if (![res.requiredSearchPhrase isEmpty] && ![nm matches:basePoiType.nameLocalized])
    {
        if ([nm matches:basePoiType.nameLocalizedEN])
        {
            typeName = [NSString stringWithFormat:@"%@ (%@)", typeName, basePoiType.nameLocalizedEN];
        }
        else
        {
            for (NSString *syn in synonyms)
            {
                if ([nm matches:syn])
                {
                    typeName = [NSString stringWithFormat:@"%@ (%@)", typeName, syn];
                    break;
                }
            }
        }
    }
    return typeName;
}

#pragma mark - Table view delegate

- (BOOL)tableView:(UITableView *)tableView shouldHighlightRowAtIndexPath:(NSIndexPath *)indexPath
{
    NSInteger row = indexPath.row;
    NSArray<OAQuickSearchListItem *> *dataArray = nil;
    if (indexPath.section < _dataGroups.count)
        dataArray = _dataGroups[indexPath.section];
    
    if (dataArray && row < dataArray.count)
    {
        OAQuickSearchListItem *item = dataArray[row];
        return item && item.getType != HEADER && item.getType != EMPTY_SEARCH;
    }
    return NO;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath
{
    NSInteger row = indexPath.row;
    NSArray<OAQuickSearchListItem *> *dataArray = nil;
    if (indexPath.section < _dataGroups.count)
        dataArray = _dataGroups[indexPath.section];

    if (dataArray && row < dataArray.count)
    {
        OAQuickSearchListItem *item = dataArray[row];
        if (item)
        {
            if ([item getType] == SEARCH_MORE)
            {
                ((OAQuickSearchMoreListItem *) item).onClickFunction(item);
            }
            else if ([item getType] == BUTTON || [item getType] == ACTION_BUTTON)
            {
                ((OAQuickSearchButtonListItem *) item).onClickFunction(item);
            }
            else
            {
                OASearchResult *sr = [item getSearchResult];
                
                if (sr.objectType == EOAObjectTypePoi
                    || sr.objectType == EOAObjectTypeLocation
                    || sr.objectType == EOAObjectTypeHouse
                    || sr.objectType == EOAObjectTypeFavorite
                    || sr.objectType == EOAObjectTypeRecentObj
                    || sr.objectType == EOAObjectTypeWpt
                    || sr.objectType == EOAObjectTypeGpxTrack
                    || sr.objectType == EOAObjectTypeStreetIntersection)
                {
                    [self showOnMap:sr searchType:self.searchType delegate:self.delegate];
                }
                else if (sr.objectType == EOAObjectTypePartialLocation)
                {
                    // nothing
                }
                else if (sr.objectType == EOAObjectTypeIndexItem)
                {
                    OAResourceItem *resourceItem = (OAResourceItem *)sr.relatedObject;
                    [_downloadingCellResourceHelper onCellClicked:resourceItem.resourceId.toNSString()];
                }
                else
                {
                    if (sr.objectType == EOAObjectTypeCity || sr.objectType == EOAObjectTypeVillage || sr.objectType == EOAObjectTypeStreet)
                        _showResult = YES;
                    [self.delegate didSelectResult:[item getSearchResult]];
                }
            }
        }
    }    
}

#pragma mark - UIScrollViewDelegate

- (void)scrollViewWillBeginDragging:(UIScrollView *)scrollView
{
    _decelerating = YES;
}

// Load images for all onscreen rows when scrolling is finished
- (void)scrollViewDidEndDragging:(UIScrollView *)scrollView willDecelerate:(BOOL)decelerate
{
    if (!decelerate)
        _decelerating = NO;
}

- (void)scrollViewDidEndDecelerating:(UIScrollView *)scrollView
{
    _decelerating = NO;
}

@end
