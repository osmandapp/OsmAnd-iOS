//
//  OAFavoritesLayer.m
//  OsmAnd
//
//  Created by Alexey Kulish on 08/06/2017.
//  Copyright © 2017 OsmAnd. All rights reserved.
//

#import "OAFavoritesLayer.h"
#import "OADefaultFavorite.h"
#import "OAFavoritesHelper.h"
#import "OAFavoriteItem.h"
#import "OANativeUtilities.h"
#import "OAMapViewController.h"
#import "OAMapRendererView.h"
#import "OATargetPoint.h"
#import "OAUtilities.h"
#import "OAFavoritesMapLayerProvider.h"
#import "OAFavoritesHelper.h"
#import "OATargetInfoViewController.h"
#import "OAParkingPositionPlugin.h"
#import "OAPluginsHelper.h"
#import "OAAppSettings.h"
#import "OAAppData.h"
#import "OARootViewController.h"
#import "OAMapPanelViewController.h"
#import "OAMapViewController.h"
#import "OAMapRendererView.h"
#import "OASymbolMapLayer+cpp.h"
#import "OsmAnd_Maps-Swift.h"

#include <OsmAndCore.h>
#include <OsmAndCore/Utilities.h>
#include <OsmAndCore/Map/MapMarker.h>
#include <OsmAndCore/Map/MapMarkerBuilder.h>
#include <OsmAndCore/Map/FavoriteLocationsPresenter.h>

static const int START_ZOOM = 6;

@implementation OAFavoritesLayer
{
    std::shared_ptr<OsmAnd::MapMarkersCollection> _favoritesMarkersCollection;
    std::shared_ptr<OAFavoritesMapLayerProvider> _favoritesMapProvider;
    BOOL _showCaptionsCache;
    OsmAnd::PointI _hiddenPointPos31;
    double _textScaleFactor;
    dispatch_queue_t _favoritesUpdateQueue;
}

- (NSString *) layerId
{
    return kFavoritesLayerId;
}

- (void)initLayer
{
    [super initLayer];
 
    _hiddenPointPos31 = OsmAnd::PointI();
    _showCaptionsCache = self.showCaptions;
    _textScaleFactor = [[OAAppSettings sharedManager].textSize get];
    _favoritesUpdateQueue = dispatch_queue_create("com.osmand.favorites.update", DISPATCH_QUEUE_SERIAL);
    [NSNotificationCenter.defaultCenter addObserver:self
                                          selector:@selector(onPluginStateChanged:)
                                              name:OAPluginsHelperPluginStateChangedNotification
                                            object:nil];
    
    [OAFavoritesHelper getFavoritesCollection]->collectionChangeObservable.attach(reinterpret_cast<OsmAnd::IObservable::Tag>((__bridge const void*)self),
                                                                [self]
                                                                (const OsmAnd::IFavoriteLocationsCollection* const collection)
                                                                {
                                                                    [self onFavoritesCollectionChanged];
                                                                });
    
    [OAFavoritesHelper getFavoritesCollection]->favoriteLocationChangeObservable.attach(reinterpret_cast<OsmAnd::IObservable::Tag>((__bridge const void*)self),
                                                                      [self]
                                                                      (const OsmAnd::IFavoriteLocationsCollection* const collection,
                                                                       const std::shared_ptr<const OsmAnd::IFavoriteLocation> favoriteLocation)
                                                                      {
                                                                          [self onFavoriteLocationChanged:favoriteLocation];
                                                                      });
    
    [self.app.data.mapLayersConfiguration setLayer:self.layerId
                                    Visibility:self.isVisible];
}

- (BOOL) updateLayer
{
    if (![super updateLayer])
        return NO;

    [self.app.data.mapLayersConfiguration setLayer:self.layerId
                                        Visibility:self.isVisible];

    CGFloat textScaleFactor = [[OAAppSettings sharedManager].textSize get];
    if (self.showCaptions != _showCaptionsCache || _textScaleFactor != textScaleFactor)
    {
        _showCaptionsCache = self.showCaptions;
        _textScaleFactor = textScaleFactor;
        if (self.isVisible)
            [self reloadFavorites];
    }
    
    return YES;
}


- (BOOL) isVisible
{
    return [OAAppSettings.sharedManager.mapSettingShowFavorites get];
}

- (void)deinitLayer
{
    [super deinitLayer];
    [NSNotificationCenter.defaultCenter removeObserver:self name:OAPluginsHelperPluginStateChangedNotification object:nil];
    
    [OAFavoritesHelper getFavoritesCollection]->collectionChangeObservable.detach(reinterpret_cast<OsmAnd::IObservable::Tag>((__bridge const void*)self));
    [OAFavoritesHelper getFavoritesCollection]->favoriteLocationChangeObservable.detach(reinterpret_cast<OsmAnd::IObservable::Tag>((__bridge const void*)self));
}

- (void)onPluginStateChanged:(NSNotification *)notification
{
    if ([notification.object isKindOfClass:OAParkingPositionPlugin.class])
        [self reloadFavorites];
}

- (OAFavoriteItem *)hiddenParkingPoint
{
    if (![OAPluginsHelper isEnabled:OAParkingPositionPlugin.class])
        return nil;

    OASpecialPointType *parkingType = OASpecialPointType.PARKING;
    OAFavoriteGroup *group = [OAFavoritesHelper groupByName:parkingType.getCategory];
    for (OAFavoriteItem *point in group.points)
    {
        if (point.specialPointType == parkingType)
            return point.isVisible ? nil : point;
    }
    return nil;
}

- (void)show
{
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(updateFavoritesProvider) object:nil];
        [self performSelector:@selector(updateFavoritesProvider) withObject:nil afterDelay:0.2];
    });
}

- (void)updateFavoritesProvider
{
    if (!self.isVisible)
        return;

    const auto rasterTileSize = self.mapViewController.referenceTileSizeRasterOrigInPixels;
    const auto pointsOrder = self.pointsOrder;
    const auto showCaptions = self.showCaptions;
    const auto captionStyle = self.captionStyle;
    const auto captionTopSpace = self.captionTopSpace;
    const float textScale = _textScaleFactor;
    const auto hiddenPoint = _hiddenPointPos31;
    OAFavoriteItem *parking = self.hiddenParkingPoint;
    const auto hiddenParking = parking ? parking.favorite : nullptr;

    dispatch_async(_favoritesUpdateQueue, ^{
        auto favorites = [OAFavoritesHelper getFavoritesCollection]->getVisibleFavoriteLocations();
        if (hiddenParking && !favorites.contains(hiddenParking))
            favorites.append(hiddenParking);
        
        QList<OsmAnd::PointI> hiddenPoints;
        if (hiddenPoint != OsmAnd::PointI())
            hiddenPoints.append(hiddenPoint);

        auto newProvider = std::make_shared<OAFavoritesMapLayerProvider>(
            favorites, pointsOrder, hiddenPoints, showCaptions,
            captionStyle, captionTopSpace, rasterTileSize, textScale);

        dispatch_async(dispatch_get_main_queue(), ^{
            if (!self.isVisible)
                return;

            [self.mapViewController runWithRenderSync:^{
                if (_favoritesMapProvider)
                    [self.mapView removeTiledSymbolsProvider:_favoritesMapProvider];
                
                _favoritesMapProvider = newProvider;
                
                if (_favoritesMapProvider)
                    [self.mapView addTiledSymbolsProvider:kFavoritesSymbolSection provider:_favoritesMapProvider];
            }];
        });
    });
}

- (void) hide
{
    [self.mapViewController runWithRenderSync:^{
        [self.mapView removeTiledSymbolsProvider:_favoritesMapProvider];
        _favoritesMapProvider = nullptr;
    }];
}

- (void) onFavoritesCollectionChanged
{
    [self reloadFavorites];
}

- (void) onFavoriteLocationChanged:(const std::shared_ptr<const OsmAnd::IFavoriteLocation>)favoriteLocation
{
    [self reloadFavorites];
}

- (void) reloadFavorites
{
    dispatch_async(dispatch_get_main_queue(), ^{
        [self show];
    });
}

- (UIImage *) getFavoriteImage:(const OsmAnd::IFavoriteLocation *)fav
{
    UIColor *color = [UIColor colorWithRed:fav->getColor().r/255.0 green:fav->getColor().g/255.0 blue:fav->getColor().b/255.0 alpha:fav->getColor().a/255.0];
    return [self.class getImageWithColor:color
                        background:fav->getBackground().toNSString()
                              icon:[@"mx_" stringByAppendingString:fav->getIcon().toNSString()]];
}

+ (UIImage *) getImageWithColor:(UIColor *)color background:(NSString *)background icon:(NSString *)icon
{
    CGFloat scale = [[UIScreen mainScreen] scale];
    CGFloat outerImageSide = 36 * scale;
    CGFloat innerImageSide = 27. / 2 * scale;
    CGRect outerImageRect = CGRectMake(0, 0, outerImageSide, outerImageSide);
    CGRect innerImageCenterRect = CGRectMake(((outerImageSide / 2) - (innerImageSide / 2)), ((outerImageSide / 2) - (innerImageSide / 2)), innerImageSide, innerImageSide);

    UIImage *shadowImage = [OATargetInfoViewController getIcon:[NSString stringWithFormat:@"ic_bg_point_%@_bottom", background]];
    if (!shadowImage)
        shadowImage = [OAUtilities tintImageWithColor:[UIImage imageNamed:DEFAULT_ICON_SHAPE_KEY] color:color];
    
    UIImage *colorFilledImage = [OAUtilities tintImageWithColor:[UIImage imageNamed:[NSString stringWithFormat:@"ic_bg_point_%@_center", background]] color:color];
    if (!colorFilledImage)
        colorFilledImage = [OAUtilities tintImageWithColor:[UIImage imageNamed:DEFAULT_ICON_SHAPE_KEY] color:color];
    
    UIImage *innerImage = [OAUtilities tintImageWithColor:[OATargetInfoViewController getIcon:icon size:innerImageCenterRect.size] color:UIColor.whiteColor];
    if (!innerImage)
        innerImage = [OAUtilities tintImageWithColor:[OATargetInfoViewController getIcon:@"mx_special_star" size:innerImageCenterRect.size] color:UIColor.whiteColor];

    UIImage *topImage = [OATargetInfoViewController getIcon:[NSString stringWithFormat:@"ic_bg_point_%@_top", background]];
    if (!topImage)
        topImage = [OATargetInfoViewController getIcon:@"mx_special_star" size:outerImageRect.size];

    UIGraphicsBeginImageContext(outerImageRect.size);
    [shadowImage drawInRect:outerImageRect];
    [colorFilledImage drawInRect:outerImageRect];
    [innerImage drawInRect:innerImageCenterRect blendMode:kCGBlendModeNormal alpha:1.0];
    [topImage drawInRect:outerImageRect];
    UIImage *finalImage = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();

    return finalImage;
}

#pragma mark - OAContextMenuProvider

- (OATargetPoint *)getTargetPoint:(id)obj touchLocation:(CLLocation *)touchLocation
{
    if ([obj isKindOfClass:OAFavoriteItem.class])
    {
        OAFavoriteItem *favorite = (OAFavoriteItem *) obj;
        OATargetPoint *targetPoint = [[OATargetPoint alloc] init];
        targetPoint.type = favorite.specialPointType == [OASpecialPointType PARKING] ? OATargetParking : OATargetFavorite;
        targetPoint.location = CLLocationCoordinate2DMake([favorite getLatitude], [favorite getLongitude]);
        targetPoint.title = [favorite getDisplayName];
        targetPoint.titleAddress = [favorite getAddress];
        
        targetPoint.symbolGroupId = [favorite getCategory];
        targetPoint.icon = [favorite getCompositeIcon];
        targetPoint.targetObj = favorite;
        
        return targetPoint;
    }
    else
    {
        return nil;
    }
}

- (OATargetPoint *)getTargetPointCpp:(const void *)obj
{
    if (const auto favLoc = reinterpret_cast<const OsmAnd::IFavoriteLocation *>(obj))
    {
        OATargetPoint *targetPoint = [[OATargetPoint alloc] init];
        targetPoint.type = OATargetFavorite;
        double favLat = OsmAnd::Utilities::get31LatitudeY(favLoc->getPosition31().y);
        double favLon = OsmAnd::Utilities::get31LongitudeX(favLoc->getPosition31().x);
        targetPoint.location = CLLocationCoordinate2DMake(favLat, favLon);

        OAFavoriteItem *storedItem = nil;
        for (OAFavoriteItem *point in [OAFavoritesHelper getFavoriteItems])
        {
            if (favLoc == point.favorite.get() || favLoc->isEqual(point.favorite.get()))
            {
                storedItem = point;
                break;
            }
        }
        targetPoint.targetObj = storedItem;
        targetPoint.title = storedItem ? [storedItem getDisplayName] : favLoc->getTitle().toNSString();
        targetPoint.titleAddress = storedItem ? [storedItem getAddress] : favLoc->getAddress().toNSString();
        if (storedItem.specialPointType == OASpecialPointType.PARKING)
            targetPoint.type = OATargetParking;
        targetPoint.symbolGroupId = favLoc->getGroup().toNSString();
        targetPoint.icon = [self getFavoriteImage:favLoc];

        targetPoint.sortIndex = (NSInteger)targetPoint.type;
        return targetPoint;
    }
    else
    {
        return nil;
    }
}

- (void)collectObjectsFromPoint:(MapSelectionResult *)result unknownLocation:(BOOL)unknownLocation excludeUntouchableObjects:(BOOL)excludeUntouchableObjects
{
    if (![self isVisible] || [self.mapViewController getMapZoom] < START_ZOOM)
        return;
    
    NSArray<OAFavoriteItem *> *favouritePoints = [OAFavoritesHelper getFavoriteItems];
    if (NSArrayIsEmpty(favouritePoints))
        return;
    
    CGPoint point = result.point;
    int radius = [self getScaledTouchRadius:[self getDefaultRadiusPoi]] * TOUCH_RADIUS_MULTIPLIER;
    QList<OsmAnd::PointI> touchPolygon31 = [OANativeUtilities getPolygon31FromPixelAndRadius:point radius:radius];
    if (touchPolygon31.isEmpty())
        return;
    
    OAFavoriteItem *hiddenParking = self.hiddenParkingPoint;
    for (OAFavoriteItem *favouritePoint in favouritePoints)
    {
        if (!favouritePoint.isVisible && favouritePoint != hiddenParking)
            continue;
        
        double lat = [favouritePoint getLatitude];
        double lon = [favouritePoint getLongitude];

        BOOL shouldAdd = [OANativeUtilities isPointInsidePolygonLat:lat lon:lon polygon31:touchPolygon31];
        
        if (shouldAdd)
            [result collect:favouritePoint provider:self];
    }
}

- (BOOL)isSecondaryProvider
{
    return NO;
}

- (CLLocation *) getObjectLocation:(id)obj
{
    if ([obj isKindOfClass:OAFavoriteItem.class])
    {
        OAFavoriteItem *favorite = (OAFavoriteItem *)obj;
        return [[CLLocation alloc] initWithLatitude:[favorite getLatitude] longitude:favorite.getLongitude];
    }
    return nil;
}

- (OAPointDescription *) getObjectName:(id)obj
{
    if ([obj isKindOfClass:OAFavoriteItem.class])
    {
        OAFavoriteItem *favorite = (OAFavoriteItem *)obj;
        return [favorite getPointDescription];
    }
    return nil;
}

- (BOOL) showMenuAction:(id)object
{
    return NO;
}

- (BOOL) runExclusiveAction:(id)obj unknownLocation:(BOOL)unknownLocation
{
    return NO;
}

- (int64_t) getSelectionPointOrder:(id)selectedObject
{
    return 0;
}

#pragma mark - OAMoveObjectProvider

- (BOOL) isObjectMovable:(id)object
{
    return [object isKindOfClass:OAFavoriteItem.class];
}

- (BOOL)applyNewObjectPosition:(id)object position:(CLLocationCoordinate2D)position
{
    if (object && [object isKindOfClass:OAFavoriteItem.class] && [self isObjectMovable:object])
    {
        _hiddenPointPos31 = OsmAnd::PointI();
        OAFavoriteItem *item = (OAFavoriteItem *) object;
        [OAFavoritesHelper editFavorite:item lat:position.latitude lon:position.longitude];
        [OAFavoritesHelper lookupAddress:item];
        return YES;
    }
    return NO;
}

- (UIImage *) getDefaultFavoriteImage
{
    OAFavoriteColor* color = OADefaultFavorite.builtinColors.firstObject;
    return [self.class getImageWithColor:color.color
                        background:@"circle"
                              icon:[@"mx_" stringByAppendingString:@"special_star"]];
}

- (UIImage *) getPointIcon:(id)object
{
    if (object && [self isObjectMovable:object])
    {
        OAFavoriteItem *item = (OAFavoriteItem *)object;
        const auto favLoc = item.favorite;
        UIImage *img = [self getFavoriteImage:favLoc.get()];
        return [OAUtilities resizeImage:img newSize:CGSizeMake(60., 60.)];
    }
    return [self getDefaultFavoriteImage];
}

- (void) setPointVisibility:(id)object hidden:(BOOL)hidden
{
    if (object && [self isObjectMovable:object])
    {
        OAFavoriteItem *item = (OAFavoriteItem *)object;
        _hiddenPointPos31 = hidden ? item.favorite->getPosition31() : OsmAnd::PointI();
        [self reloadFavorites];
    }
}

- (EOAPinVerticalAlignment) getPointIconVerticalAlignment
{
    return EOAPinAlignmentCenterVertical;
}


- (EOAPinHorizontalAlignment) getPointIconHorizontalAlignment
{
    return EOAPinAlignmentCenterHorizontal;
}

@end
