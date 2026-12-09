//
//  OACarPlayClusterMapViewController.mm
//  OsmAnd Maps
//
//  Copyright © 2026 OsmAnd. All rights reserved.
//

#import "OACarPlayClusterMapViewController.h"
#import "OsmAndApp.h"
#import "OALocationServices.h"
#import "OARoutingHelper.h"
#import "OARouteCalculationResult.h"
#import "OARootViewController.h"
#import "OAMapPanelViewController.h"
#import "OAMapViewController.h"
#import "OAMapRendererView.h"
#import "OAMapRendererEnvironment.h"
#import "OAMapLayers.h"
#import "OAMyPositionLayer.h"
#import "OARouteLayer.h"
#import "OAAppSettings.h"
#import "OAApplicationMode.h"
#import "OALocationIcon.h"
#import "OAAutoObserverProxy.h"
#import "OAObservable.h"
#import "OANativeUtilities.h"
#import "OAColors.h"
#import "OAModel3dHelper+cpp.h"
#import "OsmAnd_Maps-Swift.h"

#include <OsmAndCore/Utilities.h>
#include <OsmAndCore/Map/MapPrimitivesProvider.h>
#include <OsmAndCore/Map/MapRasterLayerProvider_Software.h>
#include <OsmAndCore/Map/MapObjectsSymbolsProvider.h>
#include <OsmAndCore/Map/MapMarkersCollection.h>
#include <OsmAndCore/Map/MapMarkerBuilder.h>
#include <OsmAndCore/Map/VectorLinesCollection.h>
#include <OsmAndCore/Map/VectorLineBuilder.h>

namespace {
    const OsmAnd::MapAnimator::Key kClusterAnimationKey = reinterpret_cast<OsmAnd::MapAnimator::Key>(1);
    const OsmAnd::MapMarker::OnSurfaceIconKey kMyLocationIconKey = reinterpret_cast<OsmAnd::MapMarker::OnSurfaceIconKey>(1);

    constexpr double kMaxAnimationSeconds = 2.0;
    constexpr float kZoomAnimationSeconds = 0.8f;
    constexpr float kTiltAnimationSeconds = 0.5f;
    constexpr double kMinHeadingSpeed = 1.0;
    constexpr double kCitySpeed = 50.0 / 3.6;
    constexpr double kRoadSpeed = 90.0 / 3.6;
    constexpr float kCityZoom = 17.0f;
    constexpr float kRoadZoom = 16.0f;
    constexpr float kHighwayZoom = 15.0f;
    constexpr float kMinUserZoomDelta = -5.0f;
    constexpr float kMaxUserZoomDelta = 3.0f;
    constexpr float kCenterRatioY = 0.5f;
    constexpr float kBottomRatioY = 0.85f;
    constexpr float kRouteLineWidthPt = 8.0f;
    constexpr float kModel3DMaxSizePt = 6.0f;
}

@interface OACarPlayClusterMapViewController () <OARouteInformationListener>
@end

@implementation OACarPlayClusterMapViewController
{
    CGFloat _screenScale;
    OAMapRendererView *_mapView;

    std::shared_ptr<OsmAnd::MapPrimitivesProvider> _primitivesProvider;
    std::shared_ptr<OsmAnd::IMapLayerProvider> _rasterProvider;
    std::shared_ptr<OsmAnd::MapObjectsSymbolsProvider> _symbolsProvider;

    std::shared_ptr<OsmAnd::MapMarkersCollection> _markers;
    std::shared_ptr<OsmAnd::MapMarker> _myLocationMarker;
    std::shared_ptr<OsmAnd::VectorLinesCollection> _lines;
    std::shared_ptr<OsmAnd::VectorLine> _routeLine;
    int _routeStartIndex;

    OAAutoObserverProxy *_locationObserver;
    OAAutoObserverProxy *_mapSourceObserver;
    OAAutoObserverProxy *_mainElevationObserver;
    OAAutoObserverProxy *_appModeObserver;

    CLLocation *_lastLocation;
    NSTimeInterval _lastFollowTime;
    float _userZoomDelta;
    BOOL _attached;
    BOOL _myLocationHasModel;
    NSString *_brokenModelName;
}

- (instancetype)initWithScreenScale:(CGFloat)screenScale
{
    self = [super initWithNibName:nil bundle:nil];
    if (self)
    {
        _screenScale = screenScale > 0 ? screenScale : 1.0;
        _routeStartIndex = -1;
    }
    return self;
}

- (void)loadView
{
    _mapView = [[OAMapRendererView alloc] initWithFrame:CGRectZero];
    _mapView.contentScaleFactor = _screenScale;
    _mapView.displayDensityFactor = _screenScale;
    _mapView.referenceTileSizeOnScreenInPixels = 256 * _screenScale;
    [_mapView createContext];
    self.view = _mapView;

    _markers = std::make_shared<OsmAnd::MapMarkersCollection>();
    _lines = std::make_shared<OsmAnd::VectorLinesCollection>();
    [_mapView addKeyedSymbolsProvider:_lines];
    [_mapView addKeyedSymbolsProvider:_markers];
}

- (void)viewDidAppear:(BOOL)animated
{
    [super viewDidAppear:animated];
    [self attach];
}

- (void)viewDidLayoutSubviews
{
    [super viewDidLayoutSubviews];
    [self followLastLocation];
}

- (void)viewSafeAreaInsetsDidChange
{
    [super viewSafeAreaInsetsDidChange];
    NSLog(@"[CarPlay] Cluster safe area %@", NSStringFromUIEdgeInsets(self.view.safeAreaInsets));
    [self followLastLocation];
}

#pragma mark - Lifecycle

- (void)attach
{
    if (_attached)
        return;
    _attached = YES;

    OAMapViewController *mainMap = [self mainMap];
    _locationObserver = [[OAAutoObserverProxy alloc] initWith:self
                                                  withHandler:@selector(onLocationUpdate)
                                                   andObserve:[OsmAndApp instance].locationServices.updateLocationObserver];
    _mapSourceObserver = [[OAAutoObserverProxy alloc] initWith:self
                                                   withHandler:@selector(onMapSourceUpdated)
                                                    andObserve:mainMap.mapSourceUpdatedObservable];
    _mainElevationObserver = [[OAAutoObserverProxy alloc] initWith:self
                                                       withHandler:@selector(onMainElevationChanged)
                                                        andObserve:mainMap.elevationAngleObservable];
    _appModeObserver = [[OAAutoObserverProxy alloc] initWith:self
                                                 withHandler:@selector(onApplicationModeChanged)
                                                  andObserve:[OsmAndApp instance].applicationModeChangedObservable];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(onProfileSettingSet:)
                                                 name:kNotificationSetProfileSetting
                                               object:nil];
    [[OARoutingHelper sharedInstance] addListener:self];

    [self updateMapProviders];
    [self recreateMyLocationMarker];
    [self updateRoute];
    _mapView.elevationAngle = [self clusterElevationAngle];
    [_mapView resumeRendering];
    [self followLastLocation];
}

- (void)detach
{
    if (!_attached)
        return;
    _attached = NO;

    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [[OARoutingHelper sharedInstance] removeListener:self];
    [_locationObserver detach];
    [_mapSourceObserver detach];
    [_mainElevationObserver detach];
    [_appModeObserver detach];
    _locationObserver = nil;
    _mapSourceObserver = nil;
    _mainElevationObserver = nil;
    _appModeObserver = nil;

    [_mapView cancelAllAnimations];
    [_mapView suspendRendering];
    [_mapView removeAllSymbolsProviders];
    [_mapView resetProviderFor:kObfRasterLayer];
    _rasterProvider.reset();
    _symbolsProvider.reset();
    _primitivesProvider.reset();
    [_mapView releaseContext:NO];
}

- (OAMapViewController *)mainMap
{
    return [OARootViewController instance].mapPanel.mapViewController;
}

#pragma mark - Map data

/**
 * Draws the map data the main map has loaded with its style and settings, so a change of either
 * reaches the cluster with the next map source update.
 */
- (void)updateMapProviders
{
    OAMapViewController *mainMap = [self mainMap];
    const auto primitivesProvider = mainMap.mapRendererEnv.mapPrimitivesProvider;
    if (!primitivesProvider || primitivesProvider == _primitivesProvider)
        return;

    if (_symbolsProvider)
        [_mapView removeTiledSymbolsProvider:_symbolsProvider];
    _primitivesProvider = primitivesProvider;
    _rasterProvider = std::make_shared<OsmAnd::MapRasterLayerProvider_Software>(primitivesProvider, true, false, true);
    _symbolsProvider = std::make_shared<OsmAnd::MapObjectsSymbolsProvider>(primitivesProvider, primitivesProvider->tileSize, nullptr, false, false);
    [_mapView setProvider:_rasterProvider forLayer:kObfRasterLayer];
    [_mapView addTiledSymbolsProvider:kObfSymbolSection provider:_symbolsProvider];

    OAAppSettings *settings = [OAAppSettings sharedManager];
    [_mapView setVisualZoomShift:[settings.mapDensity get]];
    [_mapView setFlatEarth:![settings.sphericalMap get]];
    if (settings.isCurrentMapNightMode)
    {
        [_mapView setSkyColor:OsmAnd::ColorRGB(48, 64, 128)];
        [_mapView setFogColor:OsmAnd::ColorRGB(36, 48, 96)];
    }
    else
    {
        [_mapView setSkyColor:OsmAnd::ColorRGB(255, 255, 255)];
        [_mapView setFogColor:OsmAnd::ColorRGB(235, 231, 228)];
    }
}

- (void)onMapSourceUpdated
{
    dispatch_async(dispatch_get_main_queue(), ^{
        if (_attached)
            [self updateMapProviders];
    });
}

#pragma mark - Camera

- (void)onLocationUpdate
{
    dispatch_async(dispatch_get_main_queue(), ^{
        [self followLastLocation];
    });
}

- (void)followLastLocation
{
    CLLocation *location = [OsmAndApp instance].locationServices.lastKnownLocation;
    if (location)
        [self follow:location];
    else
        [self showMainMapPosition];
}

/**
 * Shows the place the main map shows, at the city zoom, while there is no location fix yet,
 * instead of the whole world a new renderer starts with.
 */
- (void)showMainMapPosition
{
    if (!_attached || CGRectIsEmpty(self.view.bounds))
        return;
    [_mapView cancelAllAnimations];
    _mapView.zoom = kCityZoom + _userZoomDelta;
    [_mapView setMapTarget:[self myLocationScreenPoint] location31:[self mainMap].mapView.target31];
}

/**
 * Keeps my location at the bottom middle of the visible area, heading up while moving. The camera glides
 * to each new fix over the time since the previous one, so it arrives as the next fix comes in.
 */
- (void)follow:(CLLocation *)location
{
    if (!_attached || CGRectIsEmpty(self.view.bounds))
        return;

    _lastLocation = location;
    const auto location31 = OsmAnd::Utilities::convertLatLonTo31(OsmAnd::LatLon(location.coordinate.latitude, location.coordinate.longitude));
    const auto screenPoint = [self myLocationScreenPoint];
    const NSTimeInterval now = CACurrentMediaTime();
    const double sinceLastFollow = now - _lastFollowTime;
    _lastFollowTime = now;

    const BOOL moving = [self isMoving:location];
    const float zoom = [self zoomForSpeed:location] + _userZoomDelta;
    const auto &animator = _mapView.mapAnimator;
    animator->cancelCurrentAnimation(kClusterAnimationKey, OsmAnd::MapAnimator::AnimatedValue::Target);
    animator->cancelCurrentAnimation(kClusterAnimationKey, OsmAnd::MapAnimator::AnimatedValue::Azimuth);
    animator->cancelCurrentAnimation(kClusterAnimationKey, OsmAnd::MapAnimator::AnimatedValue::Zoom);

    const auto fixedPixel = [_mapView getTargetScreenPosition];
    const BOOL atScreenPoint = fixedPixel.x == screenPoint.x && fixedPixel.y == screenPoint.y;
    if (!atScreenPoint || sinceLastFollow > kMaxAnimationSeconds)
    {
        if (moving)
            _mapView.azimuth = location.course;
        _mapView.zoom = zoom;
        [_mapView setMapTarget:screenPoint location31:location31];
        [self updateMyLocation:location location31:location31 animationSeconds:0];
        return;
    }

    const float duration = (float)sinceLastFollow;
    animator->animateTargetTo(location31, duration, OsmAnd::MapAnimator::TimingFunction::Linear, kClusterAnimationKey);
    if (moving)
    {
        const float azimuth = _mapView.azimuth;
        const float toAzimuth = azimuth + [self rotationDiffFrom:azimuth to:location.course];
        animator->animateAzimuthTo(toAzimuth, duration, OsmAnd::MapAnimator::TimingFunction::Linear, kClusterAnimationKey);
    }
    if (zoom != _mapView.zoom)
        animator->animateZoomTo(zoom, kZoomAnimationSeconds, OsmAnd::MapAnimator::TimingFunction::EaseOutQuadratic, kClusterAnimationKey);
    animator->resume();
    [self updateMyLocation:location location31:location31 animationSeconds:duration];
}

- (OsmAnd::PointI)myLocationScreenPoint
{
    CGRect area = UIEdgeInsetsInsetRect(self.view.bounds, self.view.safeAreaInsets);
    if (CGRectIsEmpty(area))
        area = self.view.bounds;
    const CGFloat scale = _mapView.contentScaleFactor;
    const CGFloat x = CGRectGetMidX(area);
    const CGFloat y = CGRectGetMinY(area) + CGRectGetHeight(area) * [self myLocationRatioY];
    return OsmAnd::PointI((int)(x * scale), (int)(y * scale));
}

/**
 * The cluster map always turns with the heading, so the automatic placement keeps my location at the bottom.
 */
- (float)myLocationRatioY
{
    OAAppSettings *settings = [OAAppSettings sharedManager];
    OAApplicationMode *appMode = [settings.applicationMode get];
    OACommonInteger *preference = [settings.clusterPositionPlacementOnMap isSetForMode:appMode]
        ? settings.clusterPositionPlacementOnMap
        : settings.positionPlacementOnMap;
    return [preference get:appMode] == EOAPositionPlacementCenter ? kCenterRatioY : kBottomRatioY;
}

- (BOOL)isMoving:(CLLocation *)location
{
    return location.course >= 0 && location.speed >= kMinHeadingSpeed;
}

- (float)zoomForSpeed:(CLLocation *)location
{
    const double speed = MAX(location.speed, 0);
    if (speed < kCitySpeed)
        return kCityZoom;
    if (speed < kRoadSpeed)
        return kRoadZoom;
    return kHighwayZoom;
}

- (float)rotationDiffFrom:(float)rotation to:(float)targetRotation
{
    float diff = targetRotation - rotation;
    while (diff >= 180)
        diff -= 360;
    while (diff < -180)
        diff += 360;
    return diff;
}

- (void)zoomIn
{
    [self zoomBy:1];
}

- (void)zoomOut
{
    [self zoomBy:-1];
}

- (void)zoomBy:(float)delta
{
    _userZoomDelta = MIN(MAX(_userZoomDelta + delta, kMinUserZoomDelta), kMaxUserZoomDelta);
    [self followLastLocation];
}

#pragma mark - Tilt

/**
 * The cluster's own tilt once it is set, the tilt of the main map until then.
 */
- (float)clusterElevationAngle
{
    OAAppSettings *settings = [OAAppSettings sharedManager];
    OAApplicationMode *appMode = [settings.applicationMode get];
    if ([settings.clusterMapElevation isSetForMode:appMode])
        return (float)[settings.clusterMapElevation get:appMode];
    return [self mainMap].mapView.elevationAngle;
}

- (void)onMainElevationChanged
{
    dispatch_async(dispatch_get_main_queue(), ^{
        OAAppSettings *settings = [OAAppSettings sharedManager];
        if (_attached && ![settings.clusterMapElevation isSetForMode:[settings.applicationMode get]])
            _mapView.elevationAngle = [self mainMap].mapView.elevationAngle;
    });
}

- (void)animateElevationAngle
{
    const float elevationAngle = [self clusterElevationAngle];
    if (elevationAngle == _mapView.elevationAngle)
        return;
    const auto &animator = _mapView.mapAnimator;
    animator->cancelCurrentAnimation(kClusterAnimationKey, OsmAnd::MapAnimator::AnimatedValue::ElevationAngle);
    animator->animateElevationAngleTo(elevationAngle, kTiltAnimationSeconds, OsmAnd::MapAnimator::TimingFunction::Linear, kClusterAnimationKey);
    animator->resume();
}

#pragma mark - Settings

- (void)onProfileSettingSet:(NSNotification *)notification
{
    OAAppSettings *settings = [OAAppSettings sharedManager];
    NSSet<NSString *> *keys = notification.userInfo[kPreferenceKeysUserInfoKey];
    if (![keys isKindOfClass:NSSet.class])
        return;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!_attached)
            return;
        if ([keys containsObject:settings.positionPlacementOnMap.key] || [keys containsObject:settings.clusterPositionPlacementOnMap.key])
            [self followLastLocation];
        if ([keys containsObject:settings.clusterMapElevation.key])
            [self animateElevationAngle];
    });
}

- (void)onApplicationModeChanged
{
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!_attached)
            return;
        [self recreateMyLocationMarker];
        [self animateElevationAngle];
        [self followLastLocation];
    });
}

#pragma mark - My location

/**
 * Draws my location like the main map does: as the 3D model of the profile's navigation icon, which keeps
 * its shape on a tilted map, or as a flat icon in the cluster's own scale when the model can't be loaded.
 */
- (void)recreateMyLocationMarker
{
    if (_myLocationMarker)
        _markers->removeMarker(_myLocationMarker);
    _myLocationMarker.reset();

    OAApplicationMode *appMode = [[OAAppSettings sharedManager].applicationMode get];
    UIColor *profileColor = [appMode getProfileColor];
    OALocationIcon *icon = [appMode getNavigationIcon];

    OsmAnd::MapMarkerBuilder builder;
    builder.setBaseOrder([self mainMap].mapLayers.myPositionLayer.pointsOrder);
    builder.setIsHidden(true);
    builder.setPinIconVerticalAlignment(OsmAnd::MapMarker::CenterVertical);
    builder.setPinIconHorisontalAlignment(OsmAnd::MapMarker::CenterHorizontal);

    OAModel3dWrapper *model = [self navigationModelFor:icon];
    _myLocationHasModel = model != nil;
    if (model)
    {
        [model setMainColor:profileColor];
        builder.setModel3D([model model]);
        builder.setModel3DMaxSizeInPixels((int)(kModel3DMaxSizePt * _screenScale));
    }
    else
    {
        if (!icon || [icon shouldDisplayModel])
            icon = [OALocationIcon MOVEMENT_DEFAULT];
        // The icon comes in the phone's scale
        UIImage *image = [icon getMapIcon:profileColor scaleFactor:_screenScale / [UIScreen mainScreen].scale];
        if (!image)
            return;
        builder.addOnMapSurfaceIcon(kMyLocationIconKey, OsmAnd::SingleSkImage([OANativeUtilities skImageFromCGImage:image.CGImage]));
    }
    _myLocationMarker = builder.buildAndAddToCollection(_markers);

    if (_lastLocation)
    {
        const auto location31 = OsmAnd::Utilities::convertLatLonTo31(OsmAnd::LatLon(_lastLocation.coordinate.latitude, _lastLocation.coordinate.longitude));
        [self updateMyLocation:_lastLocation location31:location31 animationSeconds:0];
    }
}

- (nullable OAModel3dWrapper *)navigationModelFor:(OALocationIcon *)icon
{
    if (!icon || ![icon shouldDisplayModel])
        return nil;
    NSString *modelName = [icon modelName];
    if ([modelName isEqualToString:_brokenModelName])
        return nil;
    __weak __typeof(self) weakSelf = self;
    OAModel3dCallback *callback = [[OAModel3dCallback alloc] initWithCallback:^(OAModel3dWrapper * _Nullable model) {
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong __typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf || !strongSelf->_attached)
                return;
            if (!model)
                strongSelf->_brokenModelName = modelName;
            [strongSelf recreateMyLocationMarker];
        });
    }];
    return [Model3dHelper.shared getModelWithModelName:modelName callback:callback];
}

- (void)updateMyLocation:(CLLocation *)location location31:(OsmAnd::PointI)location31 animationSeconds:(float)animationSeconds
{
    if (!_myLocationMarker)
        return;
    const auto &animator = _mapView.mapMarkersAnimator;
    animator->cancelAnimations(_myLocationMarker);
    const BOOL hasCourse = location.course >= 0;
    // The icon and the model point to the right, like on the main map
    const float direction = OsmAnd::Utilities::normalizedAngleDegrees(location.course - 90);
    if (animationSeconds > 0)
    {
        animator->animatePositionTo(_myLocationMarker, location31, animationSeconds, OsmAnd::MapMarkersAnimator::TimingFunction::Linear);
        if (hasCourse && _myLocationHasModel)
            animator->animateModel3DDirectionTo(_myLocationMarker, direction, animationSeconds, OsmAnd::MapMarkersAnimator::TimingFunction::Linear);
        else if (hasCourse)
            animator->animateDirectionTo(_myLocationMarker, kMyLocationIconKey, direction, animationSeconds, OsmAnd::MapMarkersAnimator::TimingFunction::Linear);
        animator->resume();
    }
    else
    {
        _myLocationMarker->setPosition(location31);
        if (hasCourse && _myLocationHasModel)
            _myLocationMarker->setModel3DDirection(direction);
        else if (hasCourse)
            _myLocationMarker->setOnMapSurfaceIconDirection(kMyLocationIconKey, direction);
    }
    _myLocationMarker->setIsHidden(false);
    [self updateRouteStart];
}

#pragma mark - Route

- (void)updateRoute
{
    _routeStartIndex = -1;
    [self updateRouteStart];
}

/**
 * Shows the route from the current position on, so the passed part disappears behind the car.
 */
- (void)updateRouteStart
{
    OARoutingHelper *routingHelper = [OARoutingHelper sharedInstance];
    OARouteCalculationResult *route = [routingHelper getRoute];
    NSArray<CLLocation *> *locations = [route getImmutableAllLocations];
    const int startIndex = route.currentRoute;
    if (![routingHelper isRouteCalculated] || startIndex < 0 || (int)locations.count - startIndex < 2)
    {
        if (_routeLine)
            _routeLine->setIsHidden(true);
        _routeStartIndex = -1;
        return;
    }
    if (startIndex == _routeStartIndex)
        return;
    _routeStartIndex = startIndex;

    QVector<OsmAnd::PointI> points;
    for (NSUInteger i = startIndex; i < locations.count; i++)
    {
        CLLocation *location = locations[i];
        points.push_back(OsmAnd::Utilities::convertLatLonTo31(OsmAnd::LatLon(location.coordinate.latitude, location.coordinate.longitude)));
    }
    if (!_routeLine)
    {
        BOOL nightMode = [OAAppSettings sharedManager].isCurrentMapNightMode;
        OsmAnd::VectorLineBuilder builder;
        builder.setBaseOrder([self mainMap].mapLayers.routeMapLayer.baseOrder)
            .setLineId(1)
            .setLineWidth(kRouteLineWidthPt * _screenScale)
            .setFillColor(OsmAnd::ColorARGB(nightMode ? kDefaultRouteLineNightColor : kDefaultRouteLineDayColor))
            .setPoints(points);
        _routeLine = builder.buildAndAddToCollection(_lines);
    }
    else
    {
        _routeLine->setPoints(points);
    }
    _routeLine->setIsHidden(false);
}

- (void)newRouteIsCalculated:(BOOL)newRoute
{
    dispatch_async(dispatch_get_main_queue(), ^{
        [self updateRoute];
    });
}

- (void)routeWasUpdated
{
    dispatch_async(dispatch_get_main_queue(), ^{
        [self updateRoute];
    });
}

- (void)routeWasCancelled
{
    dispatch_async(dispatch_get_main_queue(), ^{
        [self updateRoute];
    });
}

- (void)routeWasFinished
{
    dispatch_async(dispatch_get_main_queue(), ^{
        [self updateRoute];
    });
}

@end