//
//  OATargetInfoViewController.m
//  OsmAnd
//
//  Created by Alexey Kulish on 29/05/16.
//  Copyright © 2016 OsmAnd. All rights reserved.
//

// analog in android: MenuBuilder.java

#import "OATargetInfoViewController.h"
#import "OsmAndApp.h"
#import "OANativeUtilities.h"
#import "OATargetInfoViewCell.h"
#import "OATargetInfoCollapsableViewCell.h"
#import "OATargetInfoCollapsableCoordinatesViewCell.h"
#import "OAWebViewCell.h"
#import "OAEditDescriptionViewController.h"
#import "Localization.h"
#import "OAPOIHelper.h"
#import "OAPOIHelper+cpp.h"
#import "OAAmenitySearcher.h"
#import "OAAmenitySearcher+cpp.h"
#import "OAPOI.h"
#import "OAPOIType.h"
#import "OALocationServices.h"
#import "OAPOICategory.h"
#import "OATransportStop.h"
#import "OACollapsableNearestPoiWikiView.h"
#import "OATransportStopRoute.h"
#import "OACollapsableTransportStopRoutesView.h"
#import <AFNetworking/AFNetworkReachabilityManager.h>
#import "OAPointDescription.h"
#import "OACollapsableCoordinatesView.h"
#import "OAIAPHelper.h"
#import "OAProducts.h"
#import "OAPluginPopupViewController.h"
#import "OAWikiArticleHelper.h"
#import "OAColors.h"
#import "OAPOIFiltersHelper.h"
#import "OAMapUtils.h"
#import "OAWikiImageHelper.h"
#import "OAWikipediaPlugin.h"
#import "OAOsmAndFormatter.h"
#import "OASimpleTableViewCell.h"
#import "OAMapillaryOsmTagHelper.h"
#import "OACollapsableWaypointsView.h"
#import "OATextMultilineTableViewCell.h"
#import "OAEditDescriptionViewController.h"
#import "OsmAnd_Maps-Swift.h"
#import "GeneratedAssetSymbols.h"
#import "OAPluginsHelper.h"
#import "OACollapsableView.h"
#import "OAMapRendererEnvironment.h"
#import "OARootViewController.h"
#import "OAMapPanelViewController.h"
#import "OAMapViewController.h"
#import "OAMapRendererView.h"
#import "OAMapLayers.h"
#import "OrderedDictionary.h"
#import "OARenderedObject.h"
#import "OARenderedObject+cpp.h"
#import "OAResourcesUIHelper.h"

#include <OsmAndCore/Utilities.h>

// Links
static NSString *kWikiLink = @".wikipedia.org/w";
static NSString *kWhatsAppLink = @"https://wa.me/%@";
static NSString *kViberLink = @"viber://contact?number=%@";
static NSString *kSkypeLink = @"skype:%@";
static NSString *kMailLink = @"mailto:%@";
static NSString *kInstagramLink = @"https://www.instagram.com/%@";
static NSString *kFacebookLink = @"https://www.facebook.com/%@";

NSString * const TYPE_MAPILLARY_PHOTO = @"mapillary-photo";
NSString * const TYPE_MAPILLARY_CONTRIBUTE = @"mapillary-contribute";
NSString * const TYPE_MAPILLARY_EMPTY = @"mapillary-empty";
NSString * const TYPE_URL_PHOTO = @"url-photo";
NSString * const TYPE_WIKIMEDIA_PHOTO = @"wikimedia-photo";
NSString * const TYPE_WIKIDATA_PHOTO = @"wikidata-photo";

static NSString *WITHIN_POLYGONS_ROW_KEY = @"within_polygons";
static NSString * const ROUTE_MEMBERS_ROW_KEY = @"route_members_row_key";
static NSString * const ROUTE_PART_OF_ROW_KEY = @"route_part_of_row_key";
static NSString * const ROUTE_RELATED_ROUTES_ROW_KEY = @"route_related_routes_row_key";

// HTML for ViewPort
static NSString *const kViewPortHtml = @"<header><meta name='viewport' content='width=device-width, initial-scale=1.0, maximum-scale=1.0, minimum-scale=1.0, user-scalable=no'></header>";

// Constants for Nearby POI
static const NSInteger kNearbyPoiMaxCount = 10;
static const NSInteger kNearbyPoiMinRadius = 250;
static const NSInteger kNearbyPoiMaxRadius = 1000;
static const NSInteger kNearbyPoiSearchFactory = 2;

static const CGFloat kBackButtonOffsetLeftFromFrame = 6.0;

static const CGFloat kTextMaxHeight = 150.0;

static const NSInteger kTitleLimit = 60;

static const NSInteger kOrderShortDescrRow = -10000;
static const NSInteger kOrderDetailsRow = -105;
static const NSInteger kOrderPhotoRow = -104;
static const NSInteger kOrderWithinRow = -101;
static const NSInteger kOrderTopInternalRow = 0;
static const NSInteger kOrderDescriptionRow = 0;
static const NSInteger kOrderInternalRow = 0;
static const NSInteger kOrderTitleRow = 0;
static const NSInteger kOrderDateRow = 3;
static const NSInteger kOrderCoommentRow = 4;
static const NSInteger kOrderNearestWikiRow = 1000;
static const NSInteger kOrderNearestPoiRow = 1001;
static const NSInteger kOrderNamesRow = 18000;
static const NSInteger kOrderOsmRow = 19000;
static const NSInteger kOrderCoordinatesRow = 20000;
static const NSInteger kOrderLastPhotoRow = 30000;

@interface OATargetInfoViewController() <CollapsableCardViewDelegate, OAEditDescriptionViewControllerDelegate>

@property (nonatomic) BOOL wikiCardsReady;
@property (nonatomic, strong) NSURLSession *onlineAndMapillarySession;

- (NoInternetCard *)createOnlinePhotosNoInternetCard;

@end

@implementation OATargetInfoViewController
{
    NSMutableArray<OAAmenityInfoRow *> *_rows;
    CGFloat _contentHeight;
    UIColor *_contentColor;
    NSArray<OAPOI *> *_nearestWiki;
    NSArray<OAPOI *> *_nearestPoi;
    CGFloat _calculatedWidth;
    
    OAAmenityInfoRow *_onlinePhotoCardsRowInfo;
    OAAmenityInfoRow *_mapillaryCardsRowInfo;

    BOOL _otherCardsReady;
    BOOL _wikiCardsRequestFailed;
    BOOL _cmPlaceRequestFailed;
    NSUInteger _imagesLoadGeneration;
    MapillaryAmenityImageCard *_mapillaryAmenityCard;
    NSMutableArray<AbstractCard *> *_otherCards;
    BOOL _isFetchingNearestPoi;
    BOOL _isFetchingNearestWiki;
}

- (instancetype)init
{
    self = [super init];
    if (self)
    {
        _showTitleIfTruncated = YES;
    }
    return self;
}

- (void) setInfoRows:(NSMutableArray<OAAmenityInfoRow *> *)rows
{
    _rows = rows;
}

- (void) appendInfoRow:(OAAmenityInfoRow *)row
{
    if (!_rows)
        _rows = [NSMutableArray new];
    
    [_rows addObject:row];
    
    [self updateInfoRows];
}

- (void) updateInfoRows
{
    [self sortInfoRows];
    _calculatedWidth = 0;
    [self.tableView reloadData];
    [self contentHeight:self.tableView.bounds.size.width];
}

- (BOOL) needBuildCoordinatesRow
{
    return YES;
}

- (BOOL) supportMapInteraction
{
    return YES;
}

- (BOOL) supportsForceClose
{
    return YES;
}

- (BOOL)shouldEnterContextModeManually
{
    return YES;
}

+ (UIImage *) getIcon:(NSString *)fileName
{
    UIImage *img = nil;
    if ([fileName hasPrefix:@"mx_"])
        img = [UIImage mapSvgImageNamed:fileName];
    else
        img = [UIImage imageNamed:fileName];

    return img;
}

+ (UIImage *) getIcon:(NSString *)fileName size:(CGSize)size
{
    UIImage *img = nil;
    if ([fileName hasPrefix:@"mx_"])
        img = [UIImage mapSvgImageNamed:fileName width:size.width height:size.height];
    else
        img = [UIImage imageNamed:fileName];

    return img;
}

- (OAPOI *) getTargetPoiIfExisted
{
    id obj = [self getTargetObj];
    if (obj && [[self getTargetObj] isKindOfClass:OAPOI.class])
    {
        return ((OAPOI *) obj);
    }
    return nil;
}

- (void) buildTopInternal:(NSMutableArray<OAAmenityInfoRow *> *)rows
{
    [self buildDescription:rows];
    
    NSArray<OATransportStopRoute *> *localTransportRoutes = [self getLocalTransportStopRoutes];
    NSArray<OATransportStopRoute *> *nearbyTransportRoutes = [self getNearbyTransportStopRoutes];
    if (localTransportRoutes.count > 0)
    {
        OAAmenityInfoRow *rowInfo = [[OAAmenityInfoRow alloc] initWithKey:nil icon:nil textPrefix:nil text:OALocalizedString(@"transport_Routes") textColor:nil isText:NO needLinks:NO order:kOrderTopInternalRow typeName:@"" isPhoneNumber:NO isUrl:NO];
        rowInfo.collapsed = NO;
        rowInfo.collapsableView = [[OACollapsableTransportStopRoutesView alloc] initWithFrame:CGRectMake([OAUtilities getLeftMargin], 0, 320, 100)];
        ((OACollapsableTransportStopRoutesView *)rowInfo.collapsableView).routes = localTransportRoutes;
        [rows addObject:rowInfo];
    }
    if (nearbyTransportRoutes.count > 0)
    {
        NSString *routesWithingDistance = [NSString stringWithFormat:@"%@ %@",  OALocalizedString(@"transport_nearby_routes_within"), [OAOsmAndFormatter getFormattedDistance:kShowStopsRadiusMeters]];
        OAAmenityInfoRow *rowInfo = [[OAAmenityInfoRow alloc] initWithKey:nil icon:nil textPrefix:nil text:routesWithingDistance textColor:nil isText:NO needLinks:NO order:kOrderTopInternalRow typeName:@"" isPhoneNumber:NO isUrl:NO];
        rowInfo.collapsed = NO;
        rowInfo.collapsableView = [[OACollapsableTransportStopRoutesView alloc] initWithFrame:CGRectMake([OAUtilities getLeftMargin], 0, 320, 100)];
        ((OACollapsableTransportStopRoutesView *)rowInfo.collapsableView).routes = nearbyTransportRoutes;
        [rows addObject:rowInfo];
    }
}

- (void) buildDescription:(NSMutableArray<OAAmenityInfoRow *> *)rows
{
    [NSException exceptionWithName:@"Not implented Error" reason:@"OATargetInfoViewController buildDescription is not implemented" userInfo:nil];
}

- (void) buildInternal:(NSMutableArray<OAAmenityInfoRow *> *)rows
{
    [NSException exceptionWithName:@"Not implented Error" reason:@"OATargetInfoViewController buildInternal is not implemented" userInfo:nil];
}

- (void) appendDetailsButtonRow:(NSMutableArray<OAAmenityInfoRow *> *)rows
{
    if ([self showDetailsButton])
    {
        OAAmenityInfoRow *collapseDetailsRowCell = [[OAAmenityInfoRow alloc] initWithKey:nil icon:nil textPrefix:nil text:@"" textColor:nil isText:NO needLinks:NO order:kOrderDetailsRow typeName:kCollapseDetailsRowType isPhoneNumber:NO isUrl:NO];
        [collapseDetailsRowCell setHeight:[self detailsButtonHeight]];
        [rows addObject:collapseDetailsRowCell];
    }
}

- (void) buildMenu:(NSMutableArray<OAAmenityInfoRow *> *)rows
{
    _rows = rows;

    [self appendDetailsButtonRow:rows];
    [self buildTopInternal:rows];

    if (_showTitleIfTruncated)
        [self buildTitleRow:rows];
    
    [self buildWithinRow:rows];
    [self buildNearestRows:rows];
    
    // don't exist in android
    if (self.additionalRows)
        [rows addObjectsFromArray:self.additionalRows];
    
    [self buildInternal:rows];
    
    [self buildPluginRows:rows];

    if ([self needBuildCoordinatesRow])
        [self buildCoordinateRows:rows];
    
    if (!_customOnlinePhotosPosition)
        [self buildPhotosRow:rows];
    
    [self handleOnlineAndMapillaryLoadingIfNeeded];
    
    [self updateInfoRows];
}

- (void) sortInfoRows
{
    [_rows sortUsingComparator:^NSComparisonResult(OAAmenityInfoRow *row1, OAAmenityInfoRow *row2) {
        if (row1.order < row2.order)
            return NSOrderedAscending;
        else if (row1.order == row2.order)
            return [row1.typeName localizedCompare:row2.typeName];
        else
            return NSOrderedDescending;
    }];
}

- (void)handleOnlineAndMapillaryLoadingIfNeeded {
    if (!_onlinePhotoCardsRowInfo.collapsed
        || (_mapillaryCardsRowInfo && !_mapillaryCardsRowInfo.collapsed))
    {
        _otherCardsReady = NO;
        _wikiCardsReady = NO;
        
        [_onlineAndMapillarySession invalidateAndCancel];
        _onlineAndMapillarySession = nil;
        
        [self startLoadingImages];
    }
}

- (void)buildTitleRow:(NSMutableArray<OAAmenityInfoRow *> *)rows
{
    if (self.delegate)
    {
        NSString *title = [self.delegate getTargetTitle];
        if (title.length > kTitleLimit)
        {
            OAAmenityInfoRow *row = [[OAAmenityInfoRow alloc] initWithKey:@"title" icon:[UIImage templateImageNamed:ACImageNameIcDescription] textPrefix:nil text:title textColor:nil isText:YES needLinks:NO order:kOrderTitleRow typeName:@"title" isPhoneNumber:NO isUrl:NO];
            [rows addObject:row];
        }
    }
}

- (void)buildWithinRow:(NSMutableArray<OAAmenityInfoRow *> *)rows
{
    if (![[self getTargetObj] isKindOfClass:OAMapObject.class])
        return;
    
    OAMapViewController *mapViewController = OARootViewController.instance.mapPanel.mapViewController;
    NSArray<OARenderedObject *> *polygons = [mapViewController.mapLayers.contextMenuLayer retrievePolygonsAroundMapObject:self.location.latitude lon:self.location.longitude mapObject:[self getTargetObj]];
    
    polygons = [polygons sortedArrayUsingComparator:^NSComparisonResult(OARenderedObject *obj1, OARenderedObject *obj2) {
        long area1 = [obj1 estimatedArea];
        long area2 = [obj2 estimatedArea];
        if (area1 > area2)
            return NSOrderedDescending;
        else if (area1 < area2)
            return NSOrderedAscending;
        return NSOrderedSame;
    }];
    
    if (polygons.count > 0)
    {
        NSString *title = OALocalizedString(@"transport_nearby_routes");
        
        NSMutableArray<NSString *> *names = [NSMutableArray new];
        for (OARenderedObject *polygon in polygons)
        {
            OAPOI *syntheticAmenity = [BaseDetailsObject convertRenderedObjectToAmenity:polygon];
            NSString *name = [OAUtilities capitalizeFirstLetter:[RenderedObjectHelper getFirstNonEmptyNameFor:syntheticAmenity withRenderedObject:polygon]];
            [names addObject:name];
        }
        NSString *rowSummary = [self getMenuObjectsNamesByComma:names];
        
        NSMutableArray *detailsArray = [self getWithinCollapsableContent:polygons];
        
        OAAmenityInfoRow *row = [[OAAmenityInfoRow alloc] initWithKey:WITHIN_POLYGONS_ROW_KEY
                                        icon:[UIImage imageNamed:ACImageNameIcCustomPinLocation]
                                  textPrefix:title
                                        text:rowSummary
                                   textColor:nil
                                      isText:YES
                                   needLinks:YES
                                       order:kOrderWithinRow
                                    typeName:WITHIN_POLYGONS_ROW_KEY
                               isPhoneNumber:NO
                                       isUrl:NO];
        
        [row setDetailsArray:detailsArray];
        row.collapsed = YES;
        row.collapsableView = nil;
        [rows addObject:row];
    }
}

- (NSMutableArray<NSDictionary<NSString *, NSString *> *> *) getWithinCollapsableContent:(NSArray<OARenderedObject *> *)renderedObjects
{
    NSMutableArray<NSDictionary<NSString *, NSString *> *> *array = [NSMutableArray new];
    NSString *sectionHeader = OALocalizedString(@"transport_nearby_routes");
    
    for (int i = 0; i < renderedObjects.count; i++)
    {
        OARenderedObject *renderedObject = renderedObjects[i];
        OAPOI *syntheticAmenity = [BaseDetailsObject convertRenderedObjectToAmenity:renderedObject];

        NSString *key;
        NSString *translatedType = [RenderedObjectHelper getTranslatedTypeWithRenderedObject:renderedObject];
        NSString *value = [RenderedObjectHelper getFirstNonEmptyNameFor:syntheticAmenity withRenderedObject:renderedObject];

        if ([translatedType containsString:@":"] && (value.length == 0 || [translatedType isEqualToString:value]))
        {
            int firstCommaIndex = [translatedType indexOf:@":"];
            key = [translatedType substringToIndex:firstCommaIndex];
            value = [[[translatedType substringFromIndex:firstCommaIndex + 1] trim] capitalizedString];
        }
        else
        {
            key = translatedType.length > 0 ? translatedType : syntheticAmenity.type.nameLocalized;
            if (value.length == 0)
            {
                value = key;
                key = OALocalizedString(@"shared_string_location");
            }
            if ([[key lowercaseString] isEqualToString:[value lowercaseString]])
            {
                key = OALocalizedString(@"shared_string_location");
            }
        }
        
        [array addObject:@{
            @"key": [NSString stringWithFormat:@"within:%@:%@", key, value],
            @"value": value,
            @"localizedTitle": sectionHeader,
            @"renderedObject": renderedObject
        }];
    }
    return array;
}

- (NSString *) getMenuObjectsNamesByComma:(NSArray<NSString *> *)menuObjects
{
    return menuObjects.count == 0 ? @"" : [menuObjects componentsJoinedByString:@", "];
}



- (void) buildDateRow:(NSMutableArray<OAAmenityInfoRow *> *)rows timestamp:(NSDate *)timestamp
{
    if (timestamp)
    {
        NSDateFormatter *dateFormatter = [[NSDateFormatter alloc] init];
        dateFormatter.dateStyle = NSDateFormatterMediumStyle;
        dateFormatter.timeStyle = NSDateFormatterShortStyle;
        NSString *formattedDate = [dateFormatter stringFromDate:timestamp];
        OAAmenityInfoRow *dateRowCell = [[OAAmenityInfoRow alloc] initWithKey:nil icon:[OATargetInfoViewController getIcon:ACImageNameIcCustomDate] textPrefix:nil text:formattedDate textColor:nil isText:NO needLinks:NO order:kOrderDateRow typeName:kTimestampRowType isPhoneNumber:NO isUrl:NO];
        [rows addObject:dateRowCell];
    }
}

- (void) buildCommentRow:(NSMutableArray<OAAmenityInfoRow *> *)rows comment:(NSString *)comment
{
    if (comment.length > 0)
    {
        OAAmenityInfoRow *commentRow = [[OAAmenityInfoRow alloc] initWithKey:nil icon:[UIImage imageNamed:ACImageNameIcDescription] textPrefix:nil text:comment textColor:nil isText:YES needLinks:NO order:kOrderCoommentRow typeName:kCommentRowType isPhoneNumber:NO isUrl:NO];
        [rows addObject:commentRow];
    }
}

- (void)buildCoordinateRows:(NSMutableArray<OAAmenityInfoRow *> *)rows
{
    OAAmenityInfoRow *coordinatesRow = [[OAAmenityInfoRow alloc] initWithKey:nil icon:nil textPrefix:nil text:@"" textColor:nil isText:NO needLinks:NO order:kOrderCoordinatesRow typeName:@"" isPhoneNumber:NO isUrl:NO];
    coordinatesRow.collapsed = YES;
    OACollapsableCoordinatesView *collapsableView = [[OACollapsableCoordinatesView alloc] initWithFrame:CGRectMake(0, 0, 320, 100) lat:self.location.latitude lon:self.location.longitude];
    coordinatesRow.collapsableView = collapsableView;
    [rows addObject:coordinatesRow];
}

- (void)buildNearestRows:(NSMutableArray<OAAmenityInfoRow *> *)rows
{
    [self buildNearestWikiRow:rows];
    [self buildNearestPoiRow:rows];
    [self buildRouteRows:rows];
}

- (void)buildNearestWikiRow:(NSMutableArray<OAAmenityInfoRow *> *)rows
{
    if ([self showNearestWiki] && !OAIAPHelper.sharedInstance.wiki.disabled && [OAPluginsHelper getEnabledPlugin:OAWikipediaPlugin.class])
        [self buildNearestWikiRow:rows listener:nil];
}

- (void)buildNearestWikiRow:(NSMutableArray<OAAmenityInfoRow *> *)rows listener:(id)listener
{
    if (![OAPluginsHelper getEnabledPlugin:OAWikipediaPlugin.class])
        return;

    if (OAIAPHelper.sharedInstance.wiki.disabled)
    {
        [self buildGetWikipediaBanner:rows];
        return;
    }

    if (OARowsContainKey(rows, @"nearest_wiki"))
        return;

    if (_isFetchingNearestWiki)
        return;

    OAPOI *poi = [self getTargetPoiIfExisted];
    if (!poi)
        return;

    OAPOIUIFilter *wikiFilter = [self getPoiFilterForType:poi isWiki:YES];
    if (!wikiFilter)
        return;

    if (_nearestWiki)
    {
        [self addNearestWikiRowIfNeeded:rows poi:poi filter:wikiFilter];
        return;
    }

    OAWikipediaPlugin *wikiPlugin = (OAWikipediaPlugin *) [OAPluginsHelper getEnabledPlugin:OAWikipediaPlugin.class];
    BOOL (^acceptByLanguage)(OAPOI *) = nil;
    if (wikiPlugin && ![wikiPlugin isShowAllLanguages] && [wikiPlugin hasLanguagesFilter])
    {
        NSMutableArray<NSString *> *languagesToShow = [[wikiPlugin getLanguagesToShow] mutableCopy];
        NSUInteger enIndex = [languagesToShow indexOfObject:@"en"];
        if (enIndex != NSNotFound)
            [languagesToShow replaceObjectAtIndex:enIndex withObject:@""];
        acceptByLanguage = ^BOOL(OAPOI *w) {
            return [w.localizedContent.allKeys firstObjectCommonWithArray:languagesToShow] != nil;
        };
    }

    _isFetchingNearestWiki = YES;
    __weak __typeof(self) weakSelf = self;
    [self fetchNearestWiki:poi accept:acceptByLanguage completion:^(NSArray<OAPOI *> *results) {
        __strong __typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf)
            return;

        strongSelf->_nearestWiki = [results copy];

        NSMutableArray<OAAmenityInfoRow *> *currentRows = strongSelf->_rows;
        if (results.count > 0 && currentRows && !OARowsContainKey(currentRows, @"nearest_wiki"))
        {
            [strongSelf addNearestWikiRowIfNeeded:currentRows poi:poi filter:wikiFilter];
            [strongSelf updateInfoRows];
        }
        strongSelf->_isFetchingNearestWiki = NO;
    }];
}

- (void)buildGetWikipediaBanner:(NSMutableArray<OAAmenityInfoRow *> *)rows
{
    // TODO: implement
}

- (void)buildNearestPoiRow:(NSMutableArray<OAAmenityInfoRow *> *)rows
{
    id targetObj = [self getTargetObj];
    if (targetObj)
    {
        [self buildNearestPoiRow:rows listener:nil];
    }
}

- (void)buildNearestPoiRow:(NSMutableArray<OAAmenityInfoRow *> *)rows listener:(id)listener
{
    if (OARowsContainKey(rows, @"nearest_poi"))
        return;
    
    if (_isFetchingNearestPoi)
        return;

    OAPOI *poi = [self getTargetPoiIfExisted];
    if (!poi || ![self showNearestPoi])
        return;

    if (poi.type.category.isWiki)
        return;

    OAPOIUIFilter *filter = [self getPoiFilterForType:poi isWiki:NO];
    if (!filter)
        return;

    if (_nearestPoi)
    {
        [self addNearestPoiRowIfNeeded:rows poi:poi filter:filter];
        return;
    }
    _isFetchingNearestPoi = YES;
    __weak __typeof(self) weakSelf = self;
    [self fetchNearestPoi:poi filter:filter accept:nil completion:^(NSArray<OAPOI *> *results) {
        __strong __typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf)
            return;

        strongSelf->_nearestPoi = [results copy];

        NSMutableArray<OAAmenityInfoRow *> *currentRows = strongSelf->_rows;
        if (results.count > 0 && currentRows && !OARowsContainKey(currentRows, @"nearest_poi"))
        {
            [strongSelf addNearestPoiRowIfNeeded:currentRows poi:poi filter:filter];
            [strongSelf updateInfoRows];
        }
        strongSelf->_isFetchingNearestPoi = NO;
    }];
}

- (void)addNearestPoiRowIfNeeded:(NSMutableArray<OAAmenityInfoRow *> *)rows
                             poi:(OAPOI *)poi
                          filter:(OAPOIUIFilter *)filter
{
    NSArray<OAPOI *> *nearest = _nearestPoi;
    if (nearest.count == 0)
        return;

    NSString *rowText = [NSString stringWithFormat:@"%@ \"%@\" (%d)",
                         OALocalizedString(@"speak_poi"),
                         poi.type.nameLocalized,
                         (int)nearest.count];

    OAAmenityInfoRow *rowInfo = [[OAAmenityInfoRow alloc]
        initWithKey:@"nearest_poi"
              icon:poi.icon
        textPrefix:nil
              text:rowText
         textColor:nil
            isText:NO
         needLinks:NO
             order:kOrderNearestPoiRow
          typeName:@""
     isPhoneNumber:NO
             isUrl:NO];

    rowInfo.collapsed = YES;
    rowInfo.order = kOrderNearestPoiRow;

    OACollapsableNearestPoiWikiView *view =
        [[OACollapsableNearestPoiWikiView alloc] initWithFrame:CGRectMake(0, 0, 320, 100)];

    [view setData:nearest
         hasItems:YES
         latitude:self.location.latitude
        longitude:self.location.longitude
           filter:filter];

    rowInfo.collapsableView = view;

    [rows addObject:rowInfo];
}

- (void)addNearestWikiRowIfNeeded:(NSMutableArray<OAAmenityInfoRow *> *)rows
                              poi:(OAPOI *)poi
                           filter:(OAPOIUIFilter *)filter
{
    NSArray<OAPOI *> *nearest = _nearestWiki;
    if (nearest.count == 0)
        return;

    NSString *rowText = [NSString stringWithFormat:@"%@ (%d)",
                         OALocalizedString(@"wiki_around"),
                         (int)nearest.count];

    OAAmenityInfoRow *rowInfo = [[OAAmenityInfoRow alloc]
        initWithKey:@"nearest_wiki"
              icon:[UIImage mapSvgImageNamed:@"mx_wiki_place"]
        textPrefix:nil
              text:rowText
         textColor:nil
            isText:NO
         needLinks:NO
             order:kOrderNearestWikiRow
          typeName:@""
     isPhoneNumber:NO
             isUrl:NO];

    rowInfo.collapsed = YES;
    rowInfo.order = kOrderNearestWikiRow;

    OACollapsableNearestPoiWikiView *view =
        [[OACollapsableNearestPoiWikiView alloc] initWithFrame:CGRectMake(0, 0, 320, 100)];

    [view setData:nearest
         hasItems:YES
         latitude:self.location.latitude
        longitude:self.location.longitude
           filter:filter];

    rowInfo.collapsableView = view;

    [rows addObject:rowInfo];
}

static inline BOOL OARowsContainKey(NSArray<OAAmenityInfoRow *> *rows, NSString *key)
{
    for (OAAmenityInfoRow *row in rows)
    {
        if ([row.key isEqualToString:key])
            return YES;
    }
    return NO;
}

- (void)buildRouteRows:(NSMutableArray<OAAmenityInfoRow *> *)rows
{
    OAPOI *amenity = [self getTargetPoiIfExisted];
    if (!amenity)
        return;
    
    if (!NSStringIsEmpty([amenity getAdditionalInfo:ROUTE_MEMBERS_IDS]))
    {
        [self buildRouteRow:rows tag:ROUTE_MEMBERS_ROW_KEY searchType:EOASearchByRouteIdTaskSearchTypeMembers completionHandler:^(NSArray<OAPOI *> *  _Nullable amenities) {
            if (!NSArrayIsEmpty(amenities))
            {
                NSString *title = OALocalizedString(@"route_members");
                OAAmenityInfoRow *row = [self buildRouteRow:rows amenities:amenities key:ROUTE_MEMBERS_ROW_KEY title:title];
                [rows addObject:row];
                [self updateInfoRows];
            }
        }];
    }
    
    if (!NSStringIsEmpty([amenity getAdditionalInfo:ROUTE_ID]))
    {
        [self buildRouteRow:rows tag:ROUTE_PART_OF_ROW_KEY searchType:EOASearchByRouteIdTaskSearchTypePartOf completionHandler:^(NSArray<OAPOI *> *  _Nullable amenities) {
            if (!NSArrayIsEmpty(amenities))
            {
                NSString *title = OALocalizedString(@"route_part_of");
                OAAmenityInfoRow *row = [self buildRouteRow:rows amenities:amenities key:ROUTE_PART_OF_ROW_KEY title:title];
                [rows addObject:row];
                [self updateInfoRows];
            }
        }];
        
        [self buildRouteRow:rows tag:ROUTE_RELATED_ROUTES_ROW_KEY searchType:EOASearchByRouteIdTaskSearchTypeRelated completionHandler:^(NSArray<OAPOI *> * _Nullable amenities) {
            if (!NSArrayIsEmpty(amenities))
            {
                NSString *title = OALocalizedString(@"multipoligon_related");
                OAAmenityInfoRow *row = [self buildRouteRow:rows amenities:amenities key:ROUTE_RELATED_ROUTES_ROW_KEY title:title];
                [rows addObject:row];
                [self updateInfoRows];
            }
        }];
    }
}

- (void)buildRouteRow:(NSMutableArray<OAAmenityInfoRow *> *)rows tag:(NSString *)tag searchType:(EOASearchByRouteIdTaskSearchType)searchType completionHandler:(void (^ _Nullable)(NSArray<OAPOI *> * _Nullable amenities))completionHandler
{
    OAPOI *amenity = [self getTargetPoiIfExisted];
    if (amenity)
    {
        SearchByRouteIdTask *task = [[SearchByRouteIdTask alloc] initWithAmenity:amenity searchType:searchType completionHandler:completionHandler];
        [task execute];
    }
}

- (OAAmenityInfoRow *)buildRouteRow:(NSMutableArray<OAAmenityInfoRow *> *)rows amenities:(NSArray<OAPOI *> *)amenities key:(NSString *)key title:(NSString *)title
{
    OAPOI *amenity = [self getTargetPoiIfExisted];
    NSString *type = amenity ? [OAPOIViewController getTypeStrFor:amenity] : [self getTypeStr];
    
    type = [NSString stringWithFormat:@"\"%@\"", type];
    NSString *count = [NSString stringWithFormat:@"(%lu)", amenities.count];
    NSString *text = [NSString stringWithFormat:OALocalizedString(@"ltr_or_rtl_triple_combine_via_space"), title, type, count];
    
    UIImage *icon = [self getIcon];
    if (!icon && [self getTargetObj])
        icon = [[OAPOILayer getTargetPoint:[self getTargetObj]] icon];
   
    OAAmenityInfoRow *row = [[OAAmenityInfoRow alloc] initWithKey:key icon:icon textPrefix:nil text:text textColor:nil isText:YES needLinks:NO order:0 typeName:nil isPhoneNumber:NO isUrl:NO];
    
    NSMutableArray<NSString *> *titles = [NSMutableArray new];
    NSMutableArray<NSString *> *distances = [NSMutableArray new];
    for (OAPOI *member in amenities)
    {
        NSString *name = [[OAPOILayer getTargetPoint:member] title];
        if (NSStringIsEmpty([name trim]))
            name = [OAPOIViewController getTypeStrFor:member];
        [titles addObject:name ?: @""];
        const auto distance = OsmAnd::Utilities::distance(member.longitude, member.latitude, self.location.longitude, self.location.latitude);
        [distances addObject:[NSString stringWithFormat:@"(%@)", [OAOsmAndFormatter getFormattedDistance:distance]]];
    }
    
    OACollapsablePoiView *collapsableView = [[OACollapsablePoiView alloc] init];
    [collapsableView setDataWithTitles:titles distances:distances amenities:amenities];
    collapsableView.collapsed = YES;
    row.collapsableView = collapsableView;
    row.collapsed = YES;

    return row;
}

- (void)buildPluginRows:(NSMutableArray<OAAmenityInfoRow *> *)rows
{
    [self addOsmRowInfoIfNeeded:rows];
    [self addMapillaryCardsRowInfoIfNeeded:rows];
}

- (void) calculateRowsHeight:(CGFloat)width
{
    CGFloat regularTextWidth = width - kMarginLeft - kMarginRight;
    CGFloat collapsableTitleWidth = width - kMarginLeft - kCollapsableTitleMarginRight;
    for (OAAmenityInfoRow *row in _rows)
    {
        CGFloat textWidth = row.collapsable ? collapsableTitleWidth : regularTextWidth;
        CGFloat rowHeight;
        if ([row.typeName isEqualToString:kCollapseDetailsRowType])
            continue;

        if (row.isHtml)
        {
            rowHeight = 230.0;
            row.height = rowHeight;
            row.moreText = YES;
        }
        else
        {
            NSString *text = row.textPrefix.length == 0 ? row.text : [NSString stringWithFormat:@"%@: %@", row.textPrefix, row.text];
            CGSize fullBounds = [OAUtilities calculateTextBounds:text width:textWidth font:[row getFont]];
            CGSize bounds = [OAUtilities calculateTextBounds:text width:textWidth height:kTextMaxHeight font:[row getFont]];
            
            rowHeight = MAX(bounds.height, 28.0) + 11.0 + 11.0;
            row.height = rowHeight;
            row.moreText = fullBounds.height > bounds.height;
        }
        if (row.collapsable)
            [row.collapsableView adjustHeightForWidth:width];
    }
}

- (CGFloat) contentHeight
{
    return _contentHeight;
}

- (CGFloat) contentHeight:(CGFloat)width
{
    if (_calculatedWidth != width)
    {
        [self calculateRowsHeight:width];
        _calculatedWidth = width;
    }
    // Cell configuration can update row heights without changing the width.
    [self calculateContentHeight];
    return _contentHeight;
}

- (void) calculateContentHeight
{
    CGFloat h = 0;
    for (OAAmenityInfoRow *row in _rows)
        h += [self heightForInfoRow:row];

    _contentHeight = h;
}

- (CGFloat)heightForInfoRow:(OAAmenityInfoRow *)info
{
    if ([info.typeName isEqualToString:kGroupRowType])
        return info.height + 16;
    if ([info.typeName isEqualToString:kCollapseDetailsRowType] && !self.delegate.isInFullMode && !OAUtilities.isLandscape)
        return info.height + OAUtilities.getBottomMargin;
    return info.height;
}

- (void)cancelPressed
{
    [self.delegate btnCancelPressed];
}

- (void) viewDidLoad
{
    [super viewDidLoad];
    
    [self setupTableView];
    
    _calculatedWidth = 0;
    [self buildMenu:[NSMutableArray array]];
}

- (void) didReceiveMemoryWarning
{
    [super didReceiveMemoryWarning];
}

- (UIStatusBarStyle) preferredStatusBarStyle
{
    return UIStatusBarStyleLightContent;
}

- (void) setupTableView
{
    self.tableView.separatorInset = UIEdgeInsetsMake(0, 60, 0, 0);
    self.tableView.separatorColor = [SeparatorAppearance color];
    
    UIView *view = [[UIView alloc] init];
    view.backgroundColor = [UIColor colorNamed:ACColorNameGroupBg];
    self.tableView.backgroundView = view;
    self.tableView.scrollEnabled = NO;
    
    [self.tableView registerClass:WikipediaContextMenuCell.self forCellReuseIdentifier:[WikipediaContextMenuCell reuseIdentifier]];
}

- (void)viewWillTransitionToSize:(CGSize)size withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)coordinator {
    [super viewWillTransitionToSize:size withTransitionCoordinator:coordinator];
    __weak __typeof(self) weakSelf = self;
    [coordinator animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> context) {
        __strong __typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf)
            return;
        // Reload at the final width, then update the outer scroll extent using the laid-out rows.
        [strongSelf contentHeight:strongSelf.tableView.bounds.size.width];
        [strongSelf.tableView reloadData];
        [strongSelf.tableView layoutIfNeeded];
        [strongSelf.delegate contentHeightChanged];
    }];
}

- (void)updateNavBarSubviewsLayout
{
    [super updateNavBarSubviewsLayout];
    [self adjustCancelButtonPosition];
    [self adjustTitleViewPosition];
}

- (void)adjustCancelButtonPosition
{
    CGRect buttonFrame = self.buttonCancel.frame;
    buttonFrame.origin.x = [OAUtilities isLandscape] ? kBackButtonOffsetLeftFromFrame + [OAUtilities getLeftMargin] : 0.0;
    self.buttonCancel.frame = buttonFrame;
}

- (void)adjustTitleViewPosition
{
    CGRect frame = self.titleView.frame;
    frame.origin.x = self.buttonCancel.frame.origin.x + self.buttonCancel.frame.size.width;
    frame.size.width = self.navBar.frame.size.width - frame.origin.x;
    self.titleView.frame = frame;
}

- (void) setContentBackgroundColor:(UIColor *)color
{
    [super setContentBackgroundColor:color];
    self.tableView.backgroundColor = color;
    _contentColor = color;
}

- (void) rebuildRows
{
    [self buildMenu:[NSMutableArray array]];
}

- (void)fetchNearestPoi:(OAPOI *)poi
                 filter:(OAPOIUIFilter *)filter
                 accept:(BOOL (^)(OAPOI *poi))accept
             completion:(void(^)(NSArray<OAPOI *> *results))completion
{
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0), ^{
        
        NSMutableArray<OAPOI *> *amenities = [NSMutableArray new];
        
        int radius = kNearbyPoiMinRadius;
        OsmAnd::PointI pointI = OsmAnd::Utilities::convertLatLonTo31(OsmAnd::LatLon(self.location.latitude, self.location.longitude));
        
        while (amenities.count < kNearbyPoiMaxCount && radius <= kNearbyPoiMaxRadius)
        {
            const auto rect = OsmAnd::Utilities::boundingBox31FromAreaInMeters(radius, pointI);
            
            NSArray<OAPOI *> *found = [filter searchAmenities:OsmAnd::Utilities::get31LatitudeY(rect.top())
                                                        left:OsmAnd::Utilities::get31LongitudeX(rect.left())
                                                      bottom:OsmAnd::Utilities::get31LatitudeY(rect.bottom())
                                                       right:OsmAnd::Utilities::get31LongitudeX(rect.right())
                                                        zoom:-1 matcher:nil filterUnique:YES];
            
            if (found.count > 0)
            {
                for (OAPOI *a in found)
                {
                    if (accept && !accept(a))
                        continue;
                    if (![amenities containsObject:a]) {
                        [amenities addObject:a];
                    }
                }
            }
            
            if (amenities.count >= kNearbyPoiMaxCount)
                break;
            radius *= kNearbyPoiSearchFactory;
        }
        
        NSMutableArray<OAPOI *> *filteredAmenities = [NSMutableArray new];
        NSInteger osmObfId = [ObfConstants getOsmObjectId:poi];
        for (OAPOI *amenity in amenities)
        {
            if ([ObfConstants getOsmObjectId:amenity] != osmObfId)
                [filteredAmenities addObject:amenity];
        }
        
        NSArray *sorted = [OAMapUtils sortPOI:filteredAmenities lat:self.location.latitude lon:self.location.longitude];
        
        NSUInteger finalCount = MIN(kNearbyPoiMaxCount, sorted.count);
        amenities = [[sorted subarrayWithRange:NSMakeRange(0, finalCount)] mutableCopy];
        
        dispatch_async(dispatch_get_main_queue(), ^{
            if (completion) {
                completion([amenities copy]);
            }
        });
    });
}

- (void)fetchNearestWiki:(OAPOI *)poi
                  accept:(BOOL (^)(OAPOI *poi))accept
              completion:(void(^)(NSArray<OAPOI *> *results))completion
{
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0), ^{

        NSMutableArray<OAPOI *> *osmwiki = [NSMutableArray new];
        int radius = kNearbyPoiMinRadius;
        OsmAnd::PointI locI = OsmAnd::Utilities::convertLatLonTo31(OsmAnd::LatLon(self.location.latitude, self.location.longitude));

        while (osmwiki.count < kNearbyPoiMaxCount && radius <= kNearbyPoiMaxRadius)
        {
            osmwiki = [[OAAmenitySearcher findPOIsByTagName:nil
                                                       name:nil
                                                   location:locI
                                               categoryName:OSM_WIKI_CATEGORY
                                                poiTypeName:nil
                                                     radius:radius] mutableCopy];
            [osmwiki removeObject:poi];

            if (accept)
            {
                NSMutableArray<OAPOI *> *itemsToRemove = [NSMutableArray new];
                for (OAPOI *w in osmwiki)
                {
                    if (!accept(w))
                        [itemsToRemove addObject:w];
                }
                [osmwiki removeObjectsInArray:itemsToRemove];
            }

            radius *= kNearbyPoiSearchFactory;
        }

        NSArray *sorted = [OAMapUtils sortPOI:osmwiki lat:self.location.latitude lon:self.location.longitude];
        NSUInteger finalCount = MIN(kNearbyPoiMaxCount, sorted.count);
        NSArray<OAPOI *> *result = [sorted subarrayWithRange:NSMakeRange(0, finalCount)];

        dispatch_async(dispatch_get_main_queue(), ^{
            if (completion) {
                completion(result);
            }
        });
    });
}

- (BOOL) showNearestWiki
{
    return YES;
}

- (BOOL) showNearestPoi
{
    return YES;
}

- (OAPOIUIFilter *) getPoiFilterForType:(OAPOI *)target isWiki:(BOOL)isWiki
{
    if (target)
    {
        OAPOIFiltersHelper *helper = [OAPOIFiltersHelper sharedInstance];
        return isWiki ? [helper getTopWikiPoiFilter] : [helper getFilterById:[NSString stringWithFormat:@"std_%@", target.type.name]];
    }
    return nil;
}

- (NSArray<OATransportStopRoute *> *) getSubTransportStopRoutes:(BOOL)nearby
{
    return nearby ? self.nearbyRoutes : self.localRoutes;
}

- (void)sendNearbyOtherImagesRequest:(NSMutableArray <AbstractCard *> *)cards
                    onFailureNoCache:(void (^)(void))onFailureNoCache
{
    if (!_onlinePhotoCardsRowInfo)
        return;

    NSString *openPlaceReviewsTagContent = nil;
    OAPOI *poi = [self getTargetPoiIfExisted];
    if (poi)
    {
        openPlaceReviewsTagContent = @(poi.obfId >> 1).stringValue;
    }
    
    NSMutableDictionary<NSString *, NSString *> *extensions = [[self additionalCardParams] mutableCopy];
    [extensions removeObjectForKey:MAPILLARY_TAG];
    _otherCardsReady = NO;
    [self addOtherCards:extensions cards:cards rowInfo:_onlinePhotoCardsRowInfo onFailureNoCache:onFailureNoCache];
}

- (void)loadMapillaryAmenityCard
{
    NSString *mapillaryKey = [self additionalCardParams][MAPILLARY_TAG];
    if (!_onlinePhotoCardsRowInfo || mapillaryKey.length == 0)
        return;

    NSUInteger loadGeneration = _imagesLoadGeneration;
    __weak __typeof(self) weakSelf = self;
    [OAMapillaryOsmTagHelper downloadImageByKey:mapillaryKey
                                        session:[self onlineAndMapillarySession]
                               onDataDownloaded:^(NSDictionary *result) {
        __strong __typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf || !result || loadGeneration != strongSelf->_imagesLoadGeneration)
            return;

        strongSelf->_mapillaryAmenityCard = [[MapillaryAmenityImageCard alloc] initWithData:result];
        if (strongSelf->_otherCardsReady || strongSelf->_cmPlaceRequestFailed)
            [strongSelf onOtherCardsReady:strongSelf->_otherCards ?: [NSMutableArray array] rowInfo:strongSelf->_onlinePhotoCardsRowInfo];
    }];
}

- (NSDictionary<NSString *, NSString *> *)additionalCardParams
{
    return [AmenityExtensionsHelper imageParamsFrom:self.infoBundle.additionalInfo];
}

- (void)getCard:(NSDictionary *)feature
     onComplete:(void (^)(AbstractCard *card))onComplete
{
    NSString *type = feature[@"type"];

    BOOL isMapillaryEnabled = !OAIAPHelper.sharedInstance.mapillary.disabled;

    if ([TYPE_MAPILLARY_PHOTO isEqualToString:type] && isMapillaryEnabled)
    {
        if ([feature[@"imageUrl"] length] == 0 || [feature[@"imageHiresUrl"] length] == 0) {
            [OAMapillaryOsmTagHelper downloadImageByKey:feature[@"key"]
                                                session:[self onlineAndMapillarySession]
                                       onDataDownloaded:^(NSDictionary *result) {
                if (result && onComplete)
                {
                    onComplete([[MapillaryImageCard alloc] initWithData:result]);
                }
                else
                {
                    if (onComplete)
                        onComplete(nil);
                }
            }];
        }
        else
        {
            if (onComplete)
                onComplete([[MapillaryImageCard alloc] initWithData:feature]);
        }
    }
    else if ([TYPE_MAPILLARY_CONTRIBUTE isEqualToString:type] && isMapillaryEnabled)
    {
        if (onComplete)
            onComplete([[MapillaryContributeCard alloc] init]);
    }
    else if ([TYPE_URL_PHOTO isEqualToString:type])
    {
        if (onComplete)
            onComplete([[UrlImageCard alloc] initWithData:feature]);
    }
    else
    {
        if (onComplete)
            onComplete(nil);
    }
}

- (void)addOtherCards:(NSDictionary<NSString *, NSString *> *)imageParams
                cards:(NSMutableArray<AbstractCard *> *)cards
              rowInfo:(OAAmenityInfoRow *)nearbyImagesRowInfo
     onFailureNoCache:(void (^)(void))onFailureNoCache
{
    NSString *urlString = [self buildCMPlaceURLWithImageParams:imageParams];
    
    NSURL *urlObj = [NSURL URLWithString:urlString];
    NSURLRequest *request = [NSURLRequest requestWithURL:urlObj
                                             cachePolicy:NSURLRequestReturnCacheDataElseLoad
                                         timeoutInterval:30];
    
    NSMutableArray<AbstractCard *> *newCards = [NSMutableArray arrayWithArray:cards];
    NSInteger existingCount = cards.count;
    
    __weak __typeof(self) weakSelf = self;
    [[[self onlineAndMapillarySession] dataTaskWithRequest:request
                                         completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        __strong __typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf)
            return;
        if (error && error.code == NSURLErrorCancelled)
            return;
        
        NSData *effectiveData = data;
        NSURLResponse *effectiveResponse = response;
        
        NSURLRequest *cacheRequest;
        NSString *key = [URLSessionConfigProvider onlineAndMapillaryPhotosAPIKey];
        if ((!data || !response) && [ErrorHelper isInternetConnectionError:error])
        {
            cacheRequest = [strongSelf filteredCacheRequestFromRequest:request];
            NSCachedURLResponse *cached = [URLSessionManager cachedResponseFor:cacheRequest sessionKey:key];
            if (cached)
            {
                effectiveData = cached.data;
                effectiveResponse = cached.response;
            }
            else
            {
                if (newCards.count > 0)
                {
                    dispatch_async(dispatch_get_main_queue(), ^{
                        strongSelf->_cmPlaceRequestFailed = YES;
                        [strongSelf onOtherCardsReady:newCards rowInfo:nearbyImagesRowInfo];
                    });
                }
                else if (onFailureNoCache)
                {
                    dispatch_async(dispatch_get_main_queue(), onFailureNoCache);
                }
                return;
            }
        }
        else
        {
            if ([response isKindOfClass:[NSHTTPURLResponse class]] &&
                ((NSHTTPURLResponse *)response).statusCode == 200 && data)
            {
                cacheRequest = [strongSelf filteredCacheRequestFromRequest:request];
                [URLSessionManager storeResponse:response data:data for:cacheRequest sessionKey:key];
            }
        }
        
        if (!effectiveData)
        {
            NSLog(@"[ERROR] addOtherCards effectiveData is nil, cannot parse JSON.");
            dispatch_async(dispatch_get_main_queue(), ^{
                [strongSelf onOtherCardsReady:newCards rowInfo:nearbyImagesRowInfo];
            });
            return;
        }
        
        NSError *jsonError = nil;
        NSDictionary *jsonDict = [NSJSONSerialization JSONObjectWithData:effectiveData
                                                                 options:NSJSONReadingAllowFragments
                                                                   error:&jsonError];
        if (!jsonDict || ![jsonDict isKindOfClass:[NSDictionary class]]) {
            NSLog(@"JSON parse error: %@", jsonError ?: @"Unknown error");
            dispatch_async(dispatch_get_main_queue(), ^{
                [strongSelf onOtherCardsReady:newCards rowInfo:nearbyImagesRowInfo];
            });
            return;
        }
        
        NSArray<NSDictionary *> *images = jsonDict[@"features"];
        if (images.count == 0)
        {
            dispatch_async(dispatch_get_main_queue(), ^{
                [strongSelf onOtherCardsReady:newCards rowInfo:nearbyImagesRowInfo];
            });
        }
        else
        {
            __block NSInteger count = images.count;
            for (NSDictionary *dict in images)
            {
                dispatch_async(dispatch_get_main_queue(), ^{
                    [strongSelf getCard:dict onComplete:^(AbstractCard *card) {
                        if (card)
                            [newCards addObject:card];
                        else
                            count--;
                        
                        if (newCards.count == count + existingCount)
                        {
                            [strongSelf onOtherCardsReady:newCards rowInfo:nearbyImagesRowInfo];
                        }
                    }];
                });
            }
        }
    }] resume];
}

- (NSString *)buildCMPlaceURLWithImageParams:(NSDictionary<NSString *, NSString *> *)imageParams
{
    NSMutableString *urlMutable = [NSMutableString stringWithFormat:
        @"https://osmand.net/api/cm_place?lat=%f&lon=%f&app=%@",
        self.location.latitude,
        self.location.longitude,
        [OAIAPHelper isPaidVersion] ? @"paid" : @"free"];
    
    NSString *preferredLang = [[OAAppSettings sharedManager].settingPrefMapLanguage get];
    if (preferredLang.length == 0)
        preferredLang = [OAUtilities currentLang];
    
    if (preferredLang.length > 0)
    {
        NSString *encodedLang =
        [preferredLang stringByAddingPercentEncodingWithAllowedCharacters:
         [NSCharacterSet URLQueryAllowedCharacterSet]];
        
        [urlMutable appendFormat:@"&lang=%@", encodedLang];
    }
    
    CLLocation *myLocation = [OsmAndApp instance].locationServices.lastKnownLocation;
    
    if (myLocation)
    {
        [urlMutable appendFormat:@"&mloc=%f,%f",
         myLocation.coordinate.latitude,
         myLocation.coordinate.longitude];
    }
    
    // NOTE: order is important for NSCachedURLResponse key
    NSArray<NSString *> *sortedKeys =
        [[imageParams allKeys] sortedArrayUsingSelector:@selector(caseInsensitiveCompare:)];
    
    for (NSString *key in sortedKeys)
    {
        NSString *value = imageParams[key];
        if (value.length > 0)
        {
            NSString *encodedValue =
            [value stringByAddingPercentEncodingWithAllowedCharacters:
             [NSCharacterSet URLQueryAllowedCharacterSet]];
            
            [urlMutable appendFormat:@"&%@=%@", key, encodedValue];
        }
    }
    
    return [urlMutable copy];
}

- (void)onOtherCardsReady:(NSMutableArray<AbstractCard *> *)cards
                rowInfo:(OAAmenityInfoRow *)nearbyImagesRowInfo
{
    _otherCardsReady = YES;
    _otherCards = cards;
    dispatch_async(dispatch_get_main_queue(), ^{
        [self updateDisplayingCards:cards];
    });
}

- (NSURLRequest *)filteredCacheRequestFromRequest:(NSURLRequest *)request
{
    NSArray<NSString *> *blockedParams = @[@"mloc", @"app", @"lang"];
    NSString *urlString = request.URL.absoluteString;
    
    BOOL hasBlockedParam = NO;
    for (NSString *param in blockedParams)
    {
        NSString *searchString = [param stringByAppendingString:@"="];
        if ([urlString containsString:searchString])
        {
            hasBlockedParam = YES;
            break;
        }
    }
    
    if (!hasBlockedParam)
        return request;
    
    NSURLComponents *components = [NSURLComponents componentsWithURL:request.URL resolvingAgainstBaseURL:NO];
    components.queryItems = [components.queryItems filteredArrayUsingPredicate:
                             [NSPredicate predicateWithBlock:^BOOL(NSURLQueryItem *item, NSDictionary *bindings) {
        return ![blockedParams containsObject:item.name];
    }]];
    
    return [NSURLRequest requestWithURL:components.URL];
}

- (void)updateDisplayingCards:(NSMutableArray<AbstractCard *> *)cards
{
    if (_otherCardsReady && (_wikiCardsReady || _wikiCardsRequestFailed))
    {
        if (_mapillaryAmenityCard && ![cards containsObject:_mapillaryAmenityCard])
            [cards addObject:_mapillaryAmenityCard];

        CardsFilter *filter = [[CardsFilter alloc] initWithCards:cards];
        
        if (cards.count > 1)
            [self reorderCards:cards];

        // After forming the list of cards, fill the collection
        if (_onlinePhotoCardsRowInfo)
        {
            CollapsableCardsView *collapsableView = (CollapsableCardsView *)_onlinePhotoCardsRowInfo.collapsableView;
            collapsableView.placeholderImage = [self targetImage];
            
            // Keep content and error states exclusive, without hiding available photos.
            NSArray<AbstractCard *> *displayCards = _wikiCardsRequestFailed && !filter.hasOnlyOnlinePhotosContent
                ? @[[self createOnlinePhotosNoInternetCard]] : cards;
            [collapsableView setCards:displayCards];
            collapsableView.isLoading = NO;
        }
        if (_mapillaryCardsRowInfo)
        {
            CollapsableCardsView *collapsableView = (CollapsableCardsView *)_mapillaryCardsRowInfo.collapsableView;
            collapsableView.placeholderImage = [self targetImage];
            NSArray<AbstractCard *> *displayCards = _cmPlaceRequestFailed && !filter.hasOnlyMapillaryPhotosContent
                ? @[[self createOnlinePhotosNoInternetCard]] : cards;
            [collapsableView setCards:displayCards];
            collapsableView.isLoading = NO;
        }
    }
}

- (void)reorderCards:(NSMutableArray<AbstractCard *> *)cards {
    NSMutableArray *openPlaceCards = [NSMutableArray new];
    NSMutableArray *wikimediaCards = [NSMutableArray new];
    NSMutableArray *mapilaryCards = [NSMutableArray new];
    MapillaryContributeCard *mapilaryContributeCard = nil;
    MapillaryAmenityImageCard *mapillaryAmenityCard = nil;

    for (AbstractCard *card in cards) {
        if ([card isKindOfClass:MapillaryAmenityImageCard.class])
            mapillaryAmenityCard = (MapillaryAmenityImageCard *)card;
        else if ([card isKindOfClass:WikiImageCard.class])
            [wikimediaCards addObject:card];
        else if ([card isKindOfClass:MapillaryImageCard.class])
            [mapilaryCards addObject:card];
        else if ([card isKindOfClass:MapillaryContributeCard.class])
            mapilaryContributeCard = (MapillaryContributeCard *)card;
        else if ([card isKindOfClass:UrlImageCard.class])
            [openPlaceCards addObject:card];
    }

    NSMutableArray *orderedCards = [NSMutableArray array];
    if (mapillaryAmenityCard)
        [orderedCards addObject:mapillaryAmenityCard];
    [orderedCards addObjectsFromArray:wikimediaCards];
    [orderedCards addObjectsFromArray:mapilaryCards];
    [orderedCards addObjectsFromArray:openPlaceCards];
    
    if (mapilaryContributeCard)
        [orderedCards addObject:mapilaryContributeCard];

    NSOrderedSet *uniqueOrderedSet = [NSOrderedSet orderedSetWithArray:orderedCards];
    [cards setArray:uniqueOrderedSet.array];
}

- (NSInteger)photosRowOrder
{
    return self.customOnlinePhotosPosition ? kOrderPhotoRow : kOrderLastPhotoRow;
}

- (void)buildPhotosRow:(NSMutableArray<OAAmenityInfoRow *> *)rows
{
    OAAmenityInfoRow *nearbyImagesRowInfo = [[OAAmenityInfoRow alloc] initWithKey:nil icon:[UIImage imageNamed:ACImageNameIcCustomPhoto] textPrefix:nil text:OALocalizedString(@"online_photos") textColor:nil isText:NO needLinks:NO order:[self photosRowOrder] typeName:@"" isPhoneNumber:NO isUrl:NO];
    
    CollapsableCardsView *cardView = [CollapsableCardsView new];
    cardView.contentType = CollapsableCardsTypeOnlinePhoto;
    cardView.delegate = self;
    nearbyImagesRowInfo.collapsed = [OAAppSettings sharedManager].onlinePhotosRowCollapsed.get;
    __weak __typeof(self) weakSelf = self;
    nearbyImagesRowInfo.collapsedChangedCallback = ^(BOOL collapsed) {
        if (!collapsed)
            [weakSelf startLoadingImages];
    };
    nearbyImagesRowInfo.collapsableView = cardView;
    nearbyImagesRowInfo.collapsableView.frame = CGRectMake([OAUtilities getLeftMargin], 0, self.view.frame.size.width, 170);
    [rows addObject:nearbyImagesRowInfo];

    [self clearContentForRowInfo:_onlinePhotoCardsRowInfo];
    _onlinePhotoCardsRowInfo = nearbyImagesRowInfo;
}

- (void)addMapillaryCardsRowInfoIfNeeded:(NSMutableArray<OAAmenityInfoRow *> *)rows
{
    OAMapillaryPlugin *plugin = (OAMapillaryPlugin *) [OAPluginsHelper getPlugin:OAMapillaryPlugin.class];
    if ([plugin isEnabled])
    {
        OAAmenityInfoRow *mapillaryCardsRowInfo = [[OAAmenityInfoRow alloc] initWithKey:nil
                                                                     icon:[UIImage imageNamed:ACImageNameIcCustomPhotoStreet]
                                                               textPrefix:nil
                                                                     text:OALocalizedString(@"street_level_imagery")
                                                                textColor:nil
                                                                   isText:NO
                                                                needLinks:NO
                                                                    order:[self photosRowOrder] + 1
                                                                 typeName:@""
                                                            isPhoneNumber:NO isUrl:NO];

        CollapsableCardsView *cardView = [CollapsableCardsView new];
        cardView.contentType = CollapsableCardsTypeMapillary;
        cardView.delegate = self;
        mapillaryCardsRowInfo.collapsed = [OAAppSettings sharedManager].mapillaryPhotosRowCollapsed.get;
        __weak __typeof(self) weakSelf = self;
        mapillaryCardsRowInfo.collapsedChangedCallback = ^(BOOL collapsed) {
            if (!collapsed)
                [weakSelf startLoadingImages];
        };
        mapillaryCardsRowInfo.collapsableView = cardView;
        mapillaryCardsRowInfo.collapsableView.frame = CGRectMake([OAUtilities getLeftMargin], 0, self.view.frame.size.width, 170);
        [rows addObject:mapillaryCardsRowInfo];

        [self clearContentForRowInfo:_mapillaryCardsRowInfo];
        _mapillaryCardsRowInfo = mapillaryCardsRowInfo;
    }
}

- (void) addOsmRowInfoIfNeeded:(NSMutableArray<OAAmenityInfoRow *> *)rows
{
    if ([OAPluginsHelper isEnabled:OAOsmEditingPlugin.class])
    {
        id targetObj = self.getTargetObj;
        if ([targetObj isKindOfClass:OAMapObject.class])
        {
            NSString *osmUrl = [ObfConstants getOsmUrlForId:targetObj];
            if (!NSStringIsEmpty(osmUrl))
            {
                [rows addObject:[[OAAmenityInfoRow alloc] initWithKey:nil icon:[UIImage imageNamed:ACImageNameIcCustomOsmEdits] textPrefix:nil text:osmUrl textColor:[UIColor colorNamed:ACColorNameTextColorActive] isText:YES needLinks:YES order:kOrderOsmRow typeName:nil isPhoneNumber:NO isUrl:YES]];
            }
        }
    }
}

- (void)clearContentForRowInfo:(OAAmenityInfoRow *)rowInfo
{
    CollapsableCardsView *cardsView = (CollapsableCardsView *)[rowInfo collapsableView];
    if (cardsView)
    {
        [cardsView clearContent];
        [cardsView removeFromSuperview];
    }
}

- (void)showPOITagsDetails:(OAAmenityInfoRow *)info
{
    POITagsDetailsViewController *tagsDetailsController = [[POITagsDetailsViewController alloc] initWithTags:info.detailsArray];
    tagsDetailsController.tagTitle = info.textPrefix;

    UINavigationController *navigationController = [[UINavigationController alloc] initWithRootViewController:tagsDetailsController];
    [self.navController presentViewController:navigationController animated:YES completion:nil];
}

- (void)didTapWiki:(OAAmenityInfoRow *)info
{
    NSString *url = info.hiddenUrl;
    OAIAPHelper *helper = [OAIAPHelper sharedInstance];
    BOOL isWikiPurchased = helper.wiki.isPurchased;
    
    if (NSStringIsEmpty(url))
    {
        if (![self isKindOfClass:OAPOIViewController.class])
            return;
        
        OAPOI *poi = [self getTargetPoiIfExisted];
        if (!poi)
            return;
        
        if (!isWikiPurchased)
        {
            [OAPluginPopupViewController askForPlugin:kInAppId_Addon_Wiki];
            return;
        }
        
        OAWikiWebViewController *wikiController =
        [[OAWikiWebViewController alloc] initWithPoi:poi];
        
        [OARootViewController.instance.mapPanel.navigationController
         pushViewController:wikiController
         animated:YES];
        return;
    }
    
    if (info.isUrl)
    {
        NSURL *onlineUrl = [NSURL URLWithString:url];
        SFSafariViewController *safariViewController = [[SFSafariViewController alloc] initWithURL:onlineUrl];
        [OARootViewController.instance.mapPanel.navigationController presentViewController:safariViewController
                                                                                  animated:YES completion:nil];
        return;
    }
    
    if ([url containsString:kWikiLink])
    {
        if (!isWikiPurchased)
        {
            [OAPluginPopupViewController askForPlugin:kInAppId_Addon_Wiki];
            return;
        }
        
        CLLocation *location =
        [[CLLocation alloc] initWithLatitude:self.location.latitude
                                   longitude:self.location.longitude];
        
        NSInteger index = [_rows indexOfObject:info];
        
        if (index != NSNotFound)
        {
            MBProgressHUD *progressHUD = [self createWikiArticleSearchHUD];
            
            NSIndexPath *indexPath = [NSIndexPath indexPathForRow:index inSection:0];
            [OAWikiArticleHelper showWikiArticle:@[location]
                                             url:url onStart:^{
                if ([OAResourcesUIHelper isIndexItemDownloadedAt:location.coordinate type:OsmAndResourceType::WikiMapRegion])
                    [progressHUD show:YES];
            } sourceView:[_tableView cellForRowAtIndexPath:indexPath] onComplete:^{
                [progressHUD hide:YES];
            }];
        }
    }
    else
    {
        [OAUtilities callUrl:url];
    }
}

- (MBProgressHUD *)createWikiArticleSearchHUD
{
    UIView *hostView = OARootViewController.instance.view;
    MBProgressHUD *progressHUD = [[MBProgressHUD alloc] initWithView:hostView];
    progressHUD.removeFromSuperViewOnHide = YES;
    progressHUD.labelText = OALocalizedString(@"wiki_article_search_text");
    [hostView addSubview:progressHUD];
    [hostView bringSubviewToFront:progressHUD];
    return progressHUD;
}

#pragma mark - UITableViewDataSource

- (NSInteger) tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section
{
    return _rows.count;
}

- (UITableViewCell *) tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    OAAmenityInfoRow *info = _rows[indexPath.row];
    
    if ([info.typeName isEqualToString:kCollapseDetailsRowType])
    {
        OASimpleTableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:[OASimpleTableViewCell getCellIdentifier]];
        if (cell == nil)
        {
            NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OASimpleTableViewCell getCellIdentifier] owner:self options:nil];
            cell = (OASimpleTableViewCell *) nib[0];
            cell.separatorInset = UIEdgeInsetsMake(0, 0, 0, 0);
            cell.backgroundColor = [UIColor colorNamed:ACColorNameViewBg];
            [cell leftIconVisibility:NO];
            [cell descriptionVisibility:NO];
            cell.titleLabel.textColor = [UIColor colorNamed:ACColorNameTextColorActive];
            cell.titleLabel.font = [UIFont scaledSystemFontOfSize:13 weight:UIFontWeightSemibold];
            [cell textIndentsStyle:EOATableViewCellTextIncreasedTopCenterIndentStyle];
            [cell anchorContent:EOATableViewCellContentTopStyle];
        }
        if (self.delegate.isInFullMode)
            cell.titleLabel.text = OALocalizedString(@"shared_string_collapse").upperCase;
        else
            cell.titleLabel.text = OALocalizedString(@"shared_string_details").upperCase;
        return cell;
    }
    else if ([info.typeName isEqualToString:kDescriptionRowType] || [info.typeName isEqualToString:kShortDescriptionRowType])
    {
        OATextMultilineTableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:[OATextMultilineTableViewCell getCellIdentifier]];
        if (cell == nil)
        {
            NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OATextMultilineTableViewCell getCellIdentifier] owner:self options:nil];
            cell = (OATextMultilineTableViewCell *) nib[0];
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            [cell leftIconVisibility:NO];
            [cell clearButtonVisibility:NO];
        }
        BOOL isShortDescription = [info.typeName isEqualToString:kShortDescriptionRowType];
        cell.textView.textContainer.maximumNumberOfLines = isShortDescription ? 10 : 0;
        cell.textView.textContainer.lineBreakMode = isShortDescription ? NSLineBreakByTruncatingTail : NSLineBreakByWordWrapping;
        [cell setCustomLeftSeparatorInset:YES];
        NSString *label = info.text;
        // Same as Android MenuBuilder: plain-text preview of an HTML description, info.text keeps the HTML for the full view
        if (label.length > 0 && [label rangeOfString:@"<(\"[^\"]*\"|'[^']*'|[^'\">])*>" options:NSRegularExpressionSearch].location != NSNotFound)
            label = [OAWikiArticleHelper getPartialContent:label];
        if (label.length == 0)
        {
            cell.textView.font = [UIFont preferredFontForTextStyle:UIFontTextStyleCallout];
            cell.textView.text = info.textPrefix;
            cell.textView.textColor = [UIColor colorNamed:ACColorNameTextColorSecondary];
        }
        else
        {
            cell.textView.font = [UIFont scaledSystemFontOfSize:14.0];
            cell.textView.textColor = [UIColor colorNamed:ACColorNameTextColorPrimary];
            cell.textView.text = label;
            if (isShortDescription)
                return cell;

            CGSize s = [OAUtilities calculateTextBounds:label width:self.tableView.bounds.size.width - 38.0 font:[UIFont scaledSystemFontOfSize:14.0]];
            CGFloat h = MIN(188.0, s.height + 10.0);
            h = MAX(48.0, h);
            info.height = h;
        }
        return cell;
    }
    else if ([info.typeName isEqualToString:kShortDescriptionTravelRowType])
    {
        OATextMultilineTableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:[OATextMultilineTableViewCell getCellIdentifier]];
        if (cell == nil)
        {
            NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OATextMultilineTableViewCell getCellIdentifier] owner:self options:nil];
            cell = (OATextMultilineTableViewCell *) nib[0];
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            [cell leftIconVisibility:NO];
            [cell clearButtonVisibility:NO];
            
            NSString *label = info.text;
            
            label = [NSString stringWithFormat:@"%@\n\n%@", label, info.textPrefix];
            
            cell.textView.font = [UIFont scaledSystemFontOfSize:14.0];
            cell.textView.textColor = [UIColor colorNamed:ACColorNameTextColorPrimary];
            cell.textView.text = label;
            
            CGSize s = [OAUtilities calculateTextBounds:info.text width:self.tableView.bounds.size.width - 38.0 font:[UIFont scaledSystemFontOfSize:14.0]];
            CGFloat h = MIN(188.0, s.height + 10.0);
            h = MAX(48.0, h);
            info.height = h;
        }
        cell.textView.textContainer.maximumNumberOfLines = 0;
        cell.textView.textContainer.lineBreakMode = NSLineBreakByWordWrapping;
        [cell setCustomLeftSeparatorInset:NO];
        return cell;
    } else if ([info.typeName isEqualToString:kShortDescriptionWikiRowType])
    {
        WikipediaContextMenuCell *cell = [tableView dequeueReusableCellWithIdentifier:[WikipediaContextMenuCell reuseIdentifier]];
 
        NSString *label = info.text;
        NSString *buttonText = info.textPrefix;
        
        __weak __typeof(self) weakSelf = self;
        __weak __typeof(info) weakInfo = info;
        
        [cell configureWithText:label buttonText:buttonText icon:info.icon onButtonAction:^{
            __strong __typeof(weakSelf) strongSelf = weakSelf;
            __strong __typeof(weakInfo) strongInfo = weakInfo;
            
            if (!strongSelf || !strongInfo) return;
            
            [strongSelf didTapWiki:strongInfo];
        }];

        cell.onExpandStateChange = ^(BOOL isExpand, WikipediaContextMenuCell * _Nonnull cell) {
            __strong __typeof(weakSelf) strongSelf = weakSelf;
            __strong __typeof(weakInfo) strongInfo = weakInfo;
            
            if (!strongSelf || !strongInfo) return;
            
            strongInfo.height = [cell calculateHeightIn:strongSelf.tableView.bounds.size.width - [OAUtilities getLeftMargin]];
            strongInfo.collapsed = isExpand;
            
            [strongSelf.tableView beginUpdates];
            [strongSelf.tableView endUpdates];
            
            [strongSelf calculateContentHeight];
            if (strongSelf.delegate)
                [strongSelf.delegate contentHeightChanged:0];
        };
        
        info.height = [cell calculateHeightIn:tableView.frame.size.width];
        
        cell.backgroundColor = _contentColor;

        return cell;
    }
    
    if (!info.isHtml)
    {
        if ([info.collapsableView isKindOfClass:OACollapsableCoordinatesView.class])
        {
            OATargetInfoCollapsableCoordinatesViewCell *cell;
            cell = (OATargetInfoCollapsableCoordinatesViewCell *)[tableView dequeueReusableCellWithIdentifier:[OATargetInfoCollapsableCoordinatesViewCell getCellIdentifier]];
            
            if (cell == nil)
            {
                NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OATargetInfoCollapsableCoordinatesViewCell getCellIdentifier] owner:self options:nil];
                cell = (OATargetInfoCollapsableCoordinatesViewCell *)[nib objectAtIndex:0];
            }
            
            OACollapsableCoordinatesView *coordinateView = (OACollapsableCoordinatesView *) info.collapsableView;
            [cell setupCellWithLat:coordinateView.lat lon:coordinateView.lon];
            
            cell.collapsableView = coordinateView;
            [cell setCollapsed:info.collapsed rawHeight:[info getRawHeight]];

            return cell;
        }
        if ([info.collapsableView isKindOfClass:OACollapsableWaypointsView.class])
        {
            OATargetInfoCollapsableViewCell* cell;
            cell = (OATargetInfoCollapsableViewCell *)[self.tableView dequeueReusableCellWithIdentifier:[OATargetInfoCollapsableViewCell getCellIdentifier]];
            if (cell == nil)
            {
                NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OATargetInfoCollapsableViewCell getCellIdentifier] owner:self options:nil];
                cell = (OATargetInfoCollapsableViewCell *)[nib objectAtIndex:0];
            }
            cell.textView.text = info.text;
            cell.descrLabel.hidden = NO;
            cell.descrLabel.text = info.textPrefix;
            [cell setDescription:info.textPrefix];

            cell.iconView.contentMode = UIViewContentModeCenter;
            [cell setImage:info.icon];
            cell.iconView.tintColor = info.textColor;
            
            OACollapsableWaypointsView *groupView = (OACollapsableWaypointsView *) info.collapsableView;
            cell.collapsableView = groupView;
            [cell setCollapsed:info.collapsed rawHeight:64.];
            if ([cell needsUpdateConstraints])
                [cell updateConstraints];
            
            return cell;
        }
        else if (info.collapsable)
        {
            OATargetInfoCollapsableViewCell* cell;
            cell = (OATargetInfoCollapsableViewCell *)[tableView dequeueReusableCellWithIdentifier:[OATargetInfoCollapsableViewCell getCellIdentifier]];
            if (cell == nil)
            {
                NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OATargetInfoCollapsableViewCell getCellIdentifier] owner:self options:nil];
                cell = (OATargetInfoCollapsableViewCell *)[nib objectAtIndex:0];
            }
            if (info.icon.size.width < cell.iconView.frame.size.width && info.icon.size.height < cell.iconView.frame.size.height)
                cell.iconView.contentMode = UIViewContentModeCenter;
            else
                cell.iconView.contentMode = UIViewContentModeScaleAspectFit;
            
            cell.backgroundColor = _contentColor;
            [cell setImage:info.icon];
            cell.textView.text = info.textPrefix.length == 0 ? info.text : [NSString stringWithFormat:@"%@: %@", info.textPrefix, info.text];
            cell.textView.textColor = info.textColor;
            cell.textView.numberOfLines = info.height > 50.0 ? 20 : 1;
            [cell setDescription:nil];
            
            [cell.textView sizeToFit];
            info.height = cell.textView.frame.size.height + 33.0;
            
            cell.collapsableView = info.collapsableView;
            [cell setCollapsed:info.collapsed rawHeight:[info getRawHeight]];

            if ([cell needsUpdateConstraints])
                [cell updateConstraints];

            return cell;
        }
        else
        {
            OATargetInfoViewCell* cell;
            cell = (OATargetInfoViewCell *)[tableView dequeueReusableCellWithIdentifier:[OATargetInfoViewCell getCellIdentifier]];
            if (cell == nil)
            {
                NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OATargetInfoViewCell getCellIdentifier] owner:self options:nil];
                cell = (OATargetInfoViewCell *)[nib objectAtIndex:0];
            }
            if (info.icon.size.width < cell.iconView.frame.size.width && info.icon.size.height < cell.iconView.frame.size.height)
                cell.iconView.contentMode = UIViewContentModeCenter;
            else
                cell.iconView.contentMode = UIViewContentModeScaleAspectFit;
            
            cell.backgroundColor = _contentColor;
            cell.iconView.image = info.icon;
            
            cell.textView.text = info.textPrefix.length == 0 ? info.text : [NSString stringWithFormat:@"%@: %@", info.textPrefix, info.text];
            
            if (info.isPhoneNumber || info.isUrl)
                cell.textView.textColor = [UIColor colorNamed:ACColorNameTextColorActive];
            else
                cell.textView.textColor = info.textColor;
            
            cell.textView.font = [info getFont];
            cell.textView.numberOfLines = info.height > 50.0 ? 20 : 1;
            cell.accessoryType = info.detailsArray.count > 0 ? UITableViewCellAccessoryDisclosureIndicator : UITableViewCellAccessoryNone;

            return cell;
        }
    }
    else
    {
        OAWebViewCell* cell;
        cell = (OAWebViewCell *)[tableView dequeueReusableCellWithIdentifier:[OAWebViewCell getCellIdentifier]];
        if (cell == nil)
        {
            NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OAWebViewCell getCellIdentifier] owner:self options:nil];
            cell = (OAWebViewCell *)[nib objectAtIndex:0];
        }
        if (info.icon.size.width < cell.iconView.frame.size.width && info.icon.size.height < cell.iconView.frame.size.height)
        {
            cell.iconView.contentMode = UIViewContentModeCenter;
        }
        else
        {
            cell.iconView.contentMode = UIViewContentModeScaleAspectFit;
        }
        cell.backgroundColor = _contentColor;
        cell.webView.backgroundColor = _contentColor;
        cell.iconView.image = info.icon;
        [cell.webView loadHTMLString:[kViewPortHtml stringByAppendingString:info.text ?: @""]  baseURL:nil];
        
        return cell;
    }
}

#pragma mark - UITableViewDelegate

- (void)tableView:(UITableView *)tableView willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)indexPath
{
    OAAmenityInfoRow *info = _rows[indexPath.row];
    BOOL isShortDescription = [info.typeName isEqualToString:kShortDescriptionRowType];
    if (!isShortDescription && ![info.typeName isEqualToString:kDescriptionRowType])
        return;
    
    CGFloat textLeading = ([cell isDirectionRTL] ? CGRectGetWidth(cell.bounds) - CGRectGetMaxX(cell.contentView.frame) : CGRectGetMinX(cell.contentView.frame)) + cell.contentView.directionalLayoutMargins.leading;
    cell.separatorInset = UIEdgeInsetsMake(0., MIN(tableView.separatorInset.left, textLeading), 0., 0.);
    if (!isShortDescription)
        return;
    
    CGFloat height = ceil(cell.bounds.size.height);
    if (info.height == height)
        return;
    
    info.height = height;
    __weak __typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        [weakSelf.delegate contentHeightChanged];
    });
}

- (CGFloat) tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section
{
    return 0.01;
}

- (CGFloat) tableView:(UITableView *)tableView heightForFooterInSection:(NSInteger)section
{
    return 0.01;
}

- (CGFloat) tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath
{
    OAAmenityInfoRow *info = _rows[indexPath.row];
    if ([info.typeName isEqualToString:kShortDescriptionRowType])
        return UITableViewAutomaticDimension;

    [info.collapsableView adjustHeightForWidth:tableView.frame.size.width];
    return [self heightForInfoRow:info];
}

- (CGFloat) tableView:(UITableView *)tableView estimatedHeightForRowAtIndexPath:(NSIndexPath *)indexPath
{
    OAAmenityInfoRow *info = _rows[indexPath.row];
    if (info.collapsable)
        [info.collapsableView adjustHeightForWidth:tableView.frame.size.width];

    return info.height;
}

- (void) tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath
{
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    
    OAAmenityInfoRow *info = _rows[indexPath.row];
    if (info.delegate)
    {
        [info.delegate onRowClick:self rowInfo:info];
    }
    else if (info.collapsable)
    {
        info.collapsed = !info.collapsed;
        [UIView transitionWithView:tableView
                          duration:0.3
                           options:UIViewAnimationOptionTransitionCrossDissolve
                        animations:^{
            [tableView reloadData];
        } completion:nil];
        [self calculateContentHeight];
        if (self.delegate)
            [self.delegate contentHeightChanged:0];
    }
    else if (info.isPhoneNumber)
    {
        if ([info.key isEqual:@"phone"] || [info.key isEqual:@"mobile"])
            [OAUtilities callPhone:info.text];
        else
        {
            NSString *url;
            if ([info.key isEqual:@"whatsapp"])
            {
                NSString *phoneNumber = [[info.text componentsSeparatedByCharactersInSet:[[NSCharacterSet decimalDigitCharacterSet] invertedSet]] componentsJoinedByString:@""];
                url = [NSString stringWithFormat:kWhatsAppLink, phoneNumber];
            }
            else if ([info.key isEqual:@"viber"])
            {
                url = [NSString stringWithFormat:kViberLink, info.text];
            }
            [OAUtilities callUrl:url];
        }
    }
    else if (info.isUrl)
    {
        if ([info.text containsString:kWikiLink])
        {
            OAIAPHelper *helper = [OAIAPHelper sharedInstance];
            if ([helper.wiki isPurchased])
            {
                MBProgressHUD *progressHUD = [self createWikiArticleSearchHUD];
                
                CLLocation *location = [[CLLocation alloc] initWithLatitude:self.location.latitude
                                                                  longitude:self.location.longitude];
                
                [OAWikiArticleHelper showWikiArticle:@[location]
                                                 url:info.text onStart:^{
                    if ([OAResourcesUIHelper isIndexItemDownloadedAt:location.coordinate type:OsmAndResourceType::WikiMapRegion])
                        [progressHUD show:YES];
                } sourceView:[tableView cellForRowAtIndexPath:indexPath] onComplete:^{
                    [progressHUD hide:YES];
                }];
            }
            else
            {
                [OAPluginPopupViewController askForPlugin:kInAppId_Addon_Wiki];
            }
        }
        else if ([info.key isEqual:@"skype"])
        {
            [OAUtilities callUrl:[NSString stringWithFormat:kSkypeLink, info.text]];
        }
        else if ([info.text isValidEmail])
        {
            [OAUtilities callUrl:[NSString stringWithFormat:kMailLink, info.text]];
        }
        else if ([info.key isEqual:@"facebook"] && ![info.text hasPrefix:@"http"])
        {
            [OAUtilities callUrl:[NSString stringWithFormat:kFacebookLink, info.text]];
        }
        else if ([info.key isEqual:@"instagram"] && ![info.text hasPrefix:@"http"])
        {
            [OAUtilities callUrl:[NSString stringWithFormat:kInstagramLink, info.text]];
        }
        else
        {
            NSString *inputString = NSStringIsEmpty(info.hiddenUrl) ? info.text : info.hiddenUrl;
            NSArray<NSString *> *urls = [inputString extractValidURLs];
     
            if (urls.count == 1)
                [OAUtilities callUrl:urls.firstObject];
            else if (urls.count > 1)
            {
                MultipleValuesViewController *controller = [[MultipleValuesViewController alloc] initWithTitle:localizedString(@"shared_string_url")
                                                                                                          urls:urls
                                                                                                      onSelect:^(NSString * _Nonnull selectedURL) {
                    [OAUtilities callUrl:selectedURL];
                }];
                UINavigationController *navigationController = [[UINavigationController alloc] initWithRootViewController:controller];
                [self.navController presentViewController:navigationController animated:YES completion:nil];
            }
        }
    }
    else if (info.isText && info.moreText)
    {
        if (info.detailsArray.count > 0)
        {
            [self showPOITagsDetails:info];
        }
        else
        {
            OAEditDescriptionViewController *_editDescController = [[OAEditDescriptionViewController alloc] initWithDescription:info.text isNew:NO isEditing:NO readOnly:YES];
            [self.navController pushViewController:_editDescController animated:YES];
        }
    }
    else if ([info.typeName isEqualToString:kCollapseDetailsRowType])
    {
        if (self.delegate.isInFullMode)
            [self.delegate requestHeaderOnlyMode];
        else
            [self.delegate requestFullMode];
        NSIndexPath *collapseDetailsCellIndex = [NSIndexPath indexPathForRow:0 inSection:0];
        [self.tableView reloadRowsAtIndexPaths:@[collapseDetailsCellIndex] withRowAnimation:UITableViewRowAnimationAutomatic];
    }
    else if ([info.typeName isEqualToString:kDescriptionRowType] || [info.typeName isEqualToString:kShortDescriptionRowType] || [info.typeName isEqualToString:kCommentRowType])
    {
        OAEditDescriptionViewController *editDescController = [[OAEditDescriptionViewController alloc] initWithDescription:info.text isNew:NO isEditing:NO isComment:[info.typeName isEqualToString:kCommentRowType] readOnly:YES];
        editDescController.delegate = self;
        [self.navController pushViewController:editDescController animated:YES];
    }
    else if ([info.typeName isEqualToString:kShortDescriptionTravelRowType])
    {
        NSString *routeId = info.hiddenUrl;
        OAPOI *poi = [self getTargetPoiIfExisted];
        if (!NSStringIsEmpty(routeId) && poi)
        {
            NSDictionary<NSString *, CLLocation *> *routeIdMap = @{routeId : [poi getLocation]};
            
            SearchTravelArticlesTask *task = [[SearchTravelArticlesTask alloc] initWithRouteIds:routeIdMap callback:^(NSDictionary<NSString *,NSDictionary<NSString *,OATravelArticle *> *> * _Nonnull result) {
                
                //TODO: add fetching correct article if it needed
                if (result.allValues.count > 0 && result.allValues[0].allValues.count >0)
                {
                    NSDictionary<NSString *,OATravelArticle *> *map = result.allValues[0];
                    OATravelArticle *article = map.allValues[0];
                    
                    OATravelArticleDialogViewController *vc = [[OATravelArticleDialogViewController alloc] initWithArticleId:article.generateIdentifier lang:article.lang];
                    [OARootViewController.instance.navigationController pushViewController:vc animated:YES];
                }
            }];
            [task execute];
        }
    }
    else if (info.detailsArray.count > 0)
    {
        [self showPOITagsDetails:info];
    }
}

- (BOOL)tableView:(UITableView *)tableView shouldShowMenuForRowAtIndexPath:(NSIndexPath *)indexPath
{
    return YES;
}

- (BOOL)tableView:(UITableView *)tableView canPerformAction:(SEL)action forRowAtIndexPath:(NSIndexPath *)indexPath withSender:(id)sender
{
    return (action == @selector(copy:));
}

- (void)tableView:(UITableView *)tableView performAction:(SEL)action forRowAtIndexPath:(NSIndexPath *)indexPath withSender:(id)sender
{
    if (action == @selector(copy:))
    {
        OAAmenityInfoRow *info = _rows[indexPath.row];
        NSString *textToCopy;
        if ([info.collapsableView isKindOfClass:OACollapsableCoordinatesView.class])
            textToCopy = [CoordinateFormatBridge formatPrimaryWithLat:self.location.latitude lon:self.location.longitude];
        else
            textToCopy = info.textPrefix.length == 0 ? info.text : [NSString stringWithFormat:@"%@: %@", info.textPrefix, info.text];

        [[UIPasteboard generalPasteboard] setString:textToCopy];
    }
}

#pragma mark - OACollapsableCardViewDelegate

- (void)onRecalculateHeight {
    [self.tableView reloadData];
    [self calculateContentHeight];
    if (self.delegate)
        [self.delegate contentHeightChanged:0];
}

- (void)startLoadingImages
{
    if (_wikiCardsReady || _otherCardsReady) {
        return;
    }
 
    _wikiCardsReady = NO;
    _wikiCardsRequestFailed = NO;
    _cmPlaceRequestFailed = NO;
    _imagesLoadGeneration++;
    _mapillaryAmenityCard = nil;
    _otherCards = nil;
    CollapsableCardsView *onlinePhotoCardsView = (CollapsableCardsView *)_onlinePhotoCardsRowInfo.collapsableView;
    CollapsableCardsView *mapillaryCardsView = nil;
    if (_mapillaryCardsRowInfo)
    {
        mapillaryCardsView = (CollapsableCardsView *)_mapillaryCardsRowInfo.collapsableView;
    }
    
    onlinePhotoCardsView.isLoading = YES;
    OAPOI *poi = [self getTargetPoiIfExisted];
    if (poi)
    {
        onlinePhotoCardsView.title = poi.nameLocalized ?: poi.name;
    }
    
    __weak __typeof(self) weakSelf = self;
    void (^onFailureNoCache)(void) = ^{
        __strong __typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf)
            return;

        strongSelf->_cmPlaceRequestFailed = YES;
        if (strongSelf->_mapillaryAmenityCard)
        {
            [strongSelf onOtherCardsReady:[NSMutableArray array] rowInfo:strongSelf->_onlinePhotoCardsRowInfo];
            return;
        }

        NoInternetCard *noInternetCard = [strongSelf createOnlinePhotosNoInternetCard];
        [onlinePhotoCardsView setCards:@[noInternetCard]];
        onlinePhotoCardsView.isLoading = NO;
        if (mapillaryCardsView)
        {
            [mapillaryCardsView setCards:@[noInternetCard]];
            mapillaryCardsView.isLoading = NO;
        }
    };
    
    mapillaryCardsView.isLoading = YES;
    [self loadMapillaryAmenityCard];
    [[OAWikiImageHelper sharedInstance] sendNearbyWikiImagesRequest:_onlinePhotoCardsRowInfo targetObj:self.getTargetObj session:[self onlineAndMapillarySession] addOtherImagesOnComplete:^(NSMutableArray <AbstractCard *> *cards, BOOL requestFailed) {
        __strong __typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf)
            return;

        strongSelf.wikiCardsReady = !requestFailed;
        strongSelf->_wikiCardsRequestFailed = requestFailed;
        [strongSelf sendNearbyOtherImagesRequest:cards onFailureNoCache:onFailureNoCache];
    }];
}

- (NoInternetCard *)createOnlinePhotosNoInternetCard
{
    NoInternetCard *noInternetCard = [NoInternetCard new];
    __weak __typeof(self) weakSelf = self;
    noInternetCard.onTryAgainAction = ^{
        __strong __typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf)
            return;

        if (AFNetworkReachabilityManager.sharedManager.isReachable)
        {
            strongSelf.wikiCardsReady = NO;
            strongSelf->_otherCardsReady = NO;
            strongSelf->_wikiCardsRequestFailed = NO;
            strongSelf->_cmPlaceRequestFailed = NO;
            [strongSelf startLoadingImages];
        }
    };
    return noInternetCard;
}

- (NSURLSession *)onlineAndMapillarySession
{
    @synchronized (self)
    {
        if (!_onlineAndMapillarySession)
        {
            _onlineAndMapillarySession = [URLSessionManager sessionFor:[URLSessionConfigProvider onlineAndMapillaryPhotosAPIKey]];
        }
    }
    return _onlineAndMapillarySession;
}

#pragma mark - OAEditDescriptionViewControllerDelegate

- (void) descriptionChanged:(NSString *)descr
{
    [self.tableView reloadData];
}

@end
