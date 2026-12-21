//
//  OAMapRendererView.m
//  OsmAnd
//
//  Created by Alexey Pelykh on 7/18/13.
//  Copyright (c) 2013 OsmAnd. All rights reserved.
//

#import "OAMapRendererView.h"
#import "OAAppSettings.h"
#import "OAMapUtils.h"
#import "OANativeUtilities.h"
#import "OAObservable.h"
#import "OALog.h"
#import "OsmAnd_Maps-Swift.h"

#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>

// Rendering backend. EAGL is deprecated by Apple and, in the Simulator, is served by a pure
// software rasterizer ("Apple Software Renderer"), which is why the map crawls there. ANGLE
// routes the same GLES calls to Metal, which the Simulator does accelerate.
#if !defined(OSMAND_USE_ANGLE)
#   define OSMAND_USE_ANGLE 0
#endif

// ANGLE/Metal discards the render pass if it is ended part-way through a frame, and the GPU
// worker context uploading concurrently does exactly that - without this the map goes blank and
// never recovers. EAGL tolerates the concurrency, so this is not needed there.
#define OSMAND_SERIALIZE_WORKER_WITH_FRAME OSMAND_USE_ANGLE

#if OSMAND_USE_ANGLE
#   import <QuartzCore/CAMetalLayer.h>
#   include <EGL/egl.h>
#   include <EGL/eglext.h>
#   include <GLES3/gl3.h>
#   include <GLES2/gl2ext.h>
#else
#   import <OpenGLES/EAGL.h>
#   import <OpenGLES/ES2/gl.h>
#   import <OpenGLES/ES2/glext.h>
#   import <OpenGLES/ES3/gl.h>
#   import <OpenGLES/ES3/glext.h>
#endif

#include <OsmAndCore/QtExtensions.h>
#include <OsmAndCore.h>
#include <OsmAndCore/Utilities.h>
#include <OsmAndCore/Map/IMapRenderer.h>
#include <OsmAndCore/Map/IAtlasMapRenderer.h>
#include <OsmAndCore/Map/AtlasMapRendererConfiguration.h>
#include <OsmAndCore/Map/AtlasMapRenderer_Metrics.h>

#include <utility>
#include <vector>

#if defined(DEBUG)
#   define validateGL() [self validateOpenGLES]
#else
#   define validateGL()
#endif

static const float kLimitedFrameRate = 20.0f;
static const float kFrameRateTolerance = 0.01f;

static thread_local std::vector<std::weak_ptr<std::atomic_bool>> pendingUploads;

void OAMarkUploadedAfterFrameRequest(std::weak_ptr<std::atomic_bool> ready)
{
    pendingUploads.push_back(std::move(ready));
}

#define _(name) OAMapRendererView__##name
#define commonInit _(commonInit)
#define deinit _(deinit)

@interface OAMapRendererView ()

@property (nonatomic, readwrite) float displayLinkFrameRate;

@end

@implementation OAMapRendererView
{
#if OSMAND_USE_ANGLE
    // The EGL window surface is the default framebuffer, so none of the manually managed
    // framebuffer/renderbuffer objects below are needed on this path; MSAA is requested
    // through EGL_SAMPLES on the config instead of being resolved by hand.
    EGLDisplay _eglDisplay;
    EGLConfig _eglConfig;
    EGLSurface _eglSurface;
    EGLSurface _eglWorkerSurface;
    EGLContext _eglRenderContext;
    EGLContext _eglWorkerContext;
#else
    EAGLSharegroup* _glShareGroup;
    EAGLContext* _glRenderContext;
    EAGLContext* _glWorkerContext;
    EAGLRenderingAPI _glVersion;
    GLuint _depthRenderBuffer;
    GLuint _colorRenderBuffer;
    GLuint _framebuffer;
    GLuint _msaaFramebuffer;
    GLuint _msaaColorRenderBuffer;
    GLuint _msaaDepthRenderBuffer;
#endif
    CADisplayLink* _displayLink;
    BOOL _limitFrameRate;
    BOOL _msaaEnabled;

    OsmAnd::PointI _viewSize;
    CGFloat _topOffset;
    CGFloat _bottomOffset;
    OsmAnd::PointI _centerPixel;

    std::shared_ptr<OsmAnd::IMapRenderer> _renderer;
    std::shared_ptr<OsmAnd::MapAnimator> _mapAnimator;
    std::shared_ptr<OsmAnd::MapMarkersAnimator> _mapMarkersAnimator;

    CGRect prevBounds;
    int _frameId;
    NSTimeInterval _lastUpdateTime;
    CGPoint _lastImmediateTouchPoint;
}

+ (Class) layerClass
{
#if OSMAND_USE_ANGLE
    return [CAMetalLayer class];
#else
    return [CAEAGLLayer class];
#endif
}

- (instancetype)initWithFrame:(CGRect)frame
{
    self = [super initWithFrame:frame];
    if (self)
    {
        [self commonInit];
    }
    return self;
}

- (void)dealloc
{
    [self deinit];
}

- (void) awakeFromNib
{
    [self commonInit];
}

- (void) commonInit
{
    _stateObservable = [[OAObservable alloc] init];
    _settingsObservable = [[OAObservable alloc] init];
    _framePreparedObservable = [[OAObservable alloc] init];
    _targetChangedObservable = [[OAObservable alloc] init];
    _displayLinkFrameRateObservable = [[OAObservable alloc] init];

    // Set default values
#if OSMAND_USE_ANGLE
    _eglDisplay = EGL_NO_DISPLAY;
    _eglConfig = nullptr;
    _eglSurface = EGL_NO_SURFACE;
    _eglWorkerSurface = EGL_NO_SURFACE;
    _eglRenderContext = EGL_NO_CONTEXT;
    _eglWorkerContext = EGL_NO_CONTEXT;
#else
    _glShareGroup = nil;
    _glRenderContext = nil;
    _glWorkerContext = nil;
    _depthRenderBuffer = 0;
    _colorRenderBuffer = 0;
    _framebuffer = 0;
    _msaaFramebuffer = 0;
    _msaaColorRenderBuffer = 0;
    _msaaDepthRenderBuffer = 0;
#endif
    _displayLink = nil;
    _lastImmediateTouchPoint = CGPointZero;
    _msaaEnabled = NO;

    _viewportXScale = kViewportScale;
    _viewportYScale = kViewportScale;

    // Create map renderer instance
    _renderer = OsmAnd::createMapRenderer(OsmAnd::MapRendererClass::AtlasMapRenderer_OpenGLES2plus);
    const auto rendererConfig = std::static_pointer_cast<OsmAnd::AtlasMapRendererConfiguration>(_renderer->getConfiguration());
    rendererConfig->texturesFilteringQuality = OsmAnd::TextureFilteringQuality::Good;
    _renderer->setConfiguration(rendererConfig);

    OAObservable* stateObservable = _stateObservable;
    _renderer->stateChangeObservable.attach(reinterpret_cast<OsmAnd::IObservable::Tag>((__bridge const void*)_stateObservable),
        [stateObservable]
        (const OsmAnd::IMapRenderer* renderer, const OsmAnd::MapRendererStateChange thisChange, const uint32_t allChanges)
        {
            [stateObservable notifyEventWithKey:[NSNumber numberWithUnsignedInteger:(OAMapRendererViewStateEntry)thisChange]];
        });

    OAObservable* framePreparedObservable = _framePreparedObservable;
    _renderer->framePreparedObservable.attach(reinterpret_cast<OsmAnd::IObservable::Tag>((__bridge const void*)_framePreparedObservable),
        [framePreparedObservable]
        (const OsmAnd::IMapRenderer* renderer)
        {
            [framePreparedObservable notifyEvent];
        });

    OAObservable* targetChangedObservalbe = _targetChangedObservable;
    _renderer->targetChangedObservable.attach(reinterpret_cast<OsmAnd::IObservable::Tag>((__bridge const void*)_targetChangedObservable),
        [targetChangedObservalbe]
        (const OsmAnd::IMapRenderer* renderer)
        {
            [targetChangedObservalbe notifyEvent];
        });

    _renderer->setMinZoomLevel(OsmAnd::ZoomLevel2);
    _renderer->setMaxZoomLevel(OsmAnd::ZoomLevel22);

    // Create animator for that map
    _mapAnimator.reset(new OsmAnd::MapAnimator());
    _mapAnimator->setMapRenderer(_renderer);
    _renderer->setSymbolsUpdateInterval(kSymbolsUpdateInterval);
    _renderer->setSymbolsFade([[OAAppSettings sharedManager].batterySavingMode get] ? 0 : 300, -1);

    // Create animator for map markers
    _mapMarkersAnimator.reset(new OsmAnd::MapMarkersAnimator());
    _mapMarkersAnimator->setMapRenderer(_renderer);

    auto debugSettings = [self getMapDebugSettings];
    //debugSettings->disableSymbolsFastCheckByFrustum = true;
    [self setMapDebugSettings:debugSettings];
}

- (void)deinit
{
    // Unregister observer
    _renderer->stateChangeObservable.detach(reinterpret_cast<OsmAnd::IObservable::Tag>((__bridge const void*)_stateObservable));
    _renderer->framePreparedObservable.detach(reinterpret_cast<OsmAnd::IObservable::Tag>((__bridge const void*)_framePreparedObservable));
}

- (void)setTextureFilteringQuality:(OsmAnd::TextureFilteringQuality)quality
{
    const auto rendererConfig = std::static_pointer_cast<OsmAnd::AtlasMapRendererConfiguration>(_renderer->getConfiguration());
    rendererConfig->texturesFilteringQuality = quality;
    _renderer->setConfiguration(rendererConfig);
}

- (std::shared_ptr<OsmAnd::IMapLayerProvider>)providerFor:(unsigned int)layer
{
    return _renderer->getState().mapLayersProviders[layer];
}

- (void)setProvider:(std::shared_ptr<OsmAnd::IMapLayerProvider>)provider forLayer:(unsigned int)layer
{
    _renderer->setMapLayerProvider(layer, provider);
}

- (void)setProviderForced:(std::shared_ptr<OsmAnd::IMapLayerProvider>)provider forLayer:(unsigned int)layer
{
    _renderer->setMapLayerProvider(layer, provider, true);
}

- (void)resetProviderFor:(unsigned int)layer
{
    _renderer->resetMapLayerProvider(layer);
}

- (std::shared_ptr<OsmAnd::IMapElevationDataProvider>)elevationDataProvider
{
    return _renderer->getState().elevationDataProvider;
}

- (std::shared_ptr<OsmAnd::IMapTiledDataProvider>)map3DObjectsProvider
{
    return _renderer->getState().map3DObjectsProvider;
}

- (void)setElevationDataProvider:(std::shared_ptr<OsmAnd::IMapElevationDataProvider>)elevationDataProvider
{
    _renderer->setElevationDataProvider(elevationDataProvider);
}

- (void)setMap3DObjectsProvider:(std::shared_ptr<OsmAnd::IMapTiledDataProvider>)map3DObjectsProvider
{
    _renderer->setMap3DObjectsProvider(map3DObjectsProvider);
}

- (void)resetElevationDataProvider:(BOOL)forcedUpdate
{
    _renderer->resetElevationDataProvider(forcedUpdate);
}

- (void)resetMap3DObjectsProvider:(BOOL)forcedUpdate
{
    _renderer->resetMap3DObjectsProvider(forcedUpdate);
}

- (void)setElevationConfiguration:(const OsmAnd::ElevationConfiguration&)configuration
forcedUpdate:(BOOL)forcedUpdate
{
    _renderer->setElevationConfiguration(configuration, forcedUpdate);
}

- (void)set3DBuildingsAlpha:(float)alpha
{
    _renderer->set3DBuildingsAlpha(alpha);
}

- (float)get3DBuildingsAlpha
{
    return _renderer->get3DBuildingsAlpha();
}

- (void)set3DBuildingsDetalization:(int)detalization
{
    _renderer->set3DBuildingsDetalization(detalization);
}

- (int)get3DBuildingsDetalization
{
    return _renderer->get3DBuildingsDetalization();
}

- (BOOL)add3DObjectColor:(OsmAnd::PointI)location31 color:(OsmAnd::FColorRGB)color
{
    return _renderer->add3DObjectColor(location31, color);
}

- (BOOL)remove3DObjectColor:(OsmAnd::PointI)location31
{
    return _renderer->remove3DObjectColor(location31);
}

- (int) maxMissingDataZoomShift
{
    return _renderer->getMaxMissingDataZoomShift();
}

- (int) maxMissingDataUnderZoomShift
{
    return _renderer->getMaxMissingDataUnderZoomShift();
}

- (int) heixelsPerTileSide
{
    return _renderer->getHeixelsPerTileSide();
}

- (int) elevationDataTileSize
{
    return _renderer->getElevationDataTileSize();
}

- (QList<OsmAnd::IMapRenderer::MapSymbolInformation>)getSymbolsAt:(OsmAnd::PointI)screenPoint
{
    return _renderer->getSymbolsAt(screenPoint);
}

- (QList<OsmAnd::IMapRenderer::MapSymbolInformation>)getSymbolsIn:(OsmAnd::AreaI)screenArea strict:(BOOL)strict
{
    return _renderer->getSymbolsIn(screenArea, strict);
}

- (void)addTiledSymbolsProvider:(std::shared_ptr<OsmAnd::IMapTiledSymbolsProvider>)provider
{
    _renderer->addSymbolsProvider(provider);
}

- (void)addTiledSymbolsProvider:(int)subsectionIndex provider:(std::shared_ptr<OsmAnd::IMapTiledSymbolsProvider>)provider
{
    _renderer->addSymbolsProvider(subsectionIndex, provider);
}

- (void)addKeyedSymbolsProvider:(std::shared_ptr<OsmAnd::IMapKeyedSymbolsProvider>)provider
{
    _renderer->addSymbolsProvider(provider);
}

- (void)addKeyedSymbolsProvider:(int)subsectionIndex provider:(std::shared_ptr<OsmAnd::IMapKeyedSymbolsProvider>)provider
{
    _renderer->addSymbolsProvider(subsectionIndex, provider);
}

- (bool)removeTiledSymbolsProvider:(std::shared_ptr<OsmAnd::IMapTiledSymbolsProvider>)provider
{
    return _renderer->removeSymbolsProvider(provider);
}

- (bool)removeKeyedSymbolsProvider:(std::shared_ptr<OsmAnd::IMapKeyedSymbolsProvider>)provider
{
    return _renderer->removeSymbolsProvider(provider);
}

- (void)removeAllSymbolsProviders
{
    _renderer->removeAllSymbolsProviders();
}

- (BOOL) setMapLayerConfiguration:(int)layerIndex configuration:(OsmAnd::MapLayerConfiguration)configuration forcedUpdate:(BOOL)forcedUpdate
{
    return _renderer->setMapLayerConfiguration(layerIndex, configuration, forcedUpdate);
}

- (std::shared_ptr<OsmAnd::MapRendererDebugSettings>) getMapDebugSettings
{
    return _renderer->getDebugSettings();
}

- (void) setMapDebugSettings:(std::shared_ptr<OsmAnd::MapRendererDebugSettings>) debugSettings
{
    _renderer->setDebugSettings(debugSettings);
}

- (void)setFlatEarth:(BOOL)flatEarth
{
    _renderer->setFlatEarth(flatEarth);
}

- (float)fieldOfView
{
    return _renderer->getState().fieldOfView;
}

- (void)setFieldOfView:(float)fieldOfView
{
    _renderer->setFieldOfView(fieldOfView);
}

- (float)azimuth
{
    return _renderer->getState().azimuth;
}

- (void)setAzimuth:(float)azimuth
{
    _renderer->setAzimuth(azimuth);
}

- (float)elevationAngle
{
    return _renderer->getState().elevationAngle;
}

- (float)currentPixelsToMetersScaleFactor
{
    //return _renderer->getCurrentPixelsToMetersScaleFactor();
    return _renderer->getMapState().metersPerPixel;
}

- (OsmAnd::MapState)getMapState
{
    return _renderer->getMapState();
}

- (double) normalizeElevationAngle:(double)elevationAngle
{
    return elevationAngle > 90 ? 90 : MAX(kMinAllowedElevationAngle, elevationAngle);
}

- (void)setElevationAngle:(float)elevationAngle
{
    _renderer->setElevationAngle([self normalizeElevationAngle:elevationAngle]);
}

- (void)setElevationScaleFactor:(float)scaleFactor
{
    _renderer->setElevationScaleFactor(scaleFactor);
}

- (float)getElevationScaleFactor
{
    return _renderer->getElevationScaleFactor();
}

- (void)setMyLocationCircleColor:(OsmAnd::FColorARGB)color
{
    _renderer->setMyLocationColor(color);
}

- (void)setMyLocationCirclePosition:(OsmAnd::PointI)location31
{
    _renderer->setMyLocation31(location31);
}

- (void)setMyLocationCircleRadius:(float)radiusInMeters
{
    _renderer->setMyLocationRadiusInMeters(radiusInMeters);
}

- (void)setMyLocationSectorDirection:(float)directionAngle
{
    _renderer->setMyDirection(directionAngle);
}

- (void)setMyLocationSectorRadius:(float)radius
{
    _renderer->setMyDirectionRadius(radius);
}

- (OsmAnd::PointI)target31
{
    auto fixedPixel = _renderer->getState().fixedPixel;
    if (fixedPixel.x >= 0 && fixedPixel.y >= 0)
        return _renderer->getState().fixedLocation31;
    else
        return _renderer->getState().target31;
}

- (OsmAnd::PointI)fixedPixel
{
    return _renderer->getState().fixedPixel;
}

- (CGPoint)mapTargetScreenPoint
{
    CGFloat scale = self.contentScaleFactor;
    OsmAnd::PointI targetScreenPoint = _renderer->getState().fixedPixel;
    return CGPointMake(targetScreenPoint.x / scale, targetScreenPoint.y / scale);
}

- (void)setMapTargetScreenPoint:(CGPoint)mapTargetScreenPoint
{
    CGFloat scale = self.contentScaleFactor;
    OsmAnd::PointI screenPoint(static_cast<int32_t>(mapTargetScreenPoint.x * scale),
                               static_cast<int32_t>(mapTargetScreenPoint.y * scale));
    _renderer->setMapTarget(screenPoint, self.target31);
}

- (void)setTarget31:(OsmAnd::PointI)target31
{
    if (_viewSize.x > 0 && _viewSize.y > 0)
    {
        _renderer->setMapTargetLocation(OsmAnd::Utilities::normalizeCoordinates(target31, OsmAnd::ZoomLevel31));
    }
    else
    {
        _renderer->setTarget(target31);
    }
}

- (float)zoom
{
    return _renderer->getState().surfaceZoomLevel + (_renderer->getState().surfaceVisualZoom >= 1.0f ? _renderer->getState().surfaceVisualZoom - 1.0f : (_renderer->getState().surfaceVisualZoom - 1.0f) * 2.0f);
}

- (void)setZoom:(float)zoom
{
    _renderer->setZoom(zoom);
}

- (float)flatZoom
{
    return _renderer->getState().zoomLevel + (_renderer->getState().visualZoom >= 1.0f ? _renderer->getState().visualZoom - 1.0f : (_renderer->getState().visualZoom - 1.0f) * 2.0f);
}

- (void)setFlatZoom:(float)flatZoom
{
    _renderer->setFlatZoom(flatZoom);
}

- (OsmAnd::ZoomLevel)zoomLevel
{
    return _renderer->getState().surfaceZoomLevel;
}

- (float)tileSizeOnScreenInPixels
{
    return _renderer->getTileSizeOnScreenInPixels();
}

- (float)tileSizeOnScreenInMeters
{
    return _renderer->getTileSizeInMeters();
}

- (float)getCameraHeightInMeters
{
    return _renderer->getCameraHeightInMeters();
}

- (float)getTargetDistanceInMeters
{
    return _renderer->getMapTargetDistance(self.target31) * 1000;
}

- (float)minZoom
{
    return _renderer->getMinZoomLevel();
}

- (float)maxZoom
{
    return _renderer->getMaxZoomLevel();
}

@synthesize stateObservable = _stateObservable;

- (unsigned int)symbolsCount
{
    return _renderer->getSymbolsCount();
}

- (BOOL)isSymbolsUpdateSuspended
{
    return _renderer->isSymbolsUpdateSuspended();
}

- (int)getSymbolsUpdateSuspended
{
    int count;
    _renderer->isSymbolsUpdateSuspended(&count);
    return count;
}

- (BOOL)suspendSymbolsUpdate
{
    return _renderer->suspendSymbolsUpdate();
}

- (BOOL)isIdle
{
    return _renderer->isIdle();
}

- (BOOL)resumeSymbolsUpdate
{
    return _renderer->resumeSymbolsUpdate();
}

- (void) setVisualZoomShift:(double)shift
{
    _renderer->setVisualZoomShift(shift - 1.0);
}

- (void) cancelAllAnimations
{
    _mapAnimator->cancelAllAnimations();
}

- (QVector<OsmAnd::TileId>)visibleTiles
{
    return std::dynamic_pointer_cast<OsmAnd::IAtlasMapRenderer>(_renderer)->getVisibleTiles();
}

- (BOOL)convert:(CGPoint)point toLocation:(OsmAnd::PointI*)location
{
    if (!location)
        return NO;
    if (_heightmapSupported)
        return _renderer->getLocationFromElevatedPoint(OsmAnd::PointI(static_cast<int32_t>(point.x), static_cast<int32_t>(point.y)), *location);
    else
        return _renderer->getLocationFromScreenPoint(OsmAnd::PointI(static_cast<int32_t>(point.x), static_cast<int32_t>(point.y)), *location);
}

- (BOOL)convert:(OsmAnd::PointI*)pos toScreen:(CGPoint*)point checkOffScreen:(BOOL)offScreen
{
    if (!pos)
        return NO;

    OsmAnd::PointI _point(0, 0);
    BOOL res;
    if (_heightmapSupported)
        res = _renderer->obtainElevatedPointFromPosition(*pos, _point, offScreen);
    else
        res = _renderer->obtainScreenPointFromPosition(*pos, _point, offScreen);

    if (res) 
    {
        point->x = _point.x / [UIScreen mainScreen].scale;
        point->y = _point.y / [UIScreen mainScreen].scale;
    }
    return res;
}

- (BOOL)convert:(OsmAnd::PointI*)pos toScreen:(CGPoint*)point
{
    return [self convert:pos toScreen:point checkOffScreen:NO];
}

- (BOOL)obtainScreenPointFromPosition:(OsmAnd::PointI*)pos toScreen:(CGPoint*)point checkOffScreen:(BOOL)offScreen
{
    if (!pos)
        return NO;

    OsmAnd::PointI _point(0, 0);
    BOOL res = _renderer->obtainScreenPointFromPosition(*pos, _point, offScreen);

    if (res) 
    {
        point->x = _point.x / [UIScreen mainScreen].scale;
        point->y = _point.y / [UIScreen mainScreen].scale;
    }
    return res;
}

- (OsmAnd::PointI) getTarget
{
    auto fixedPixel = _renderer->getState().fixedPixel;
    if (fixedPixel.x >= 0 && fixedPixel.y >= 0)
        return _renderer->getState().fixedLocation31;
    else
        return _renderer->getState().target31;
}

- (OsmAnd::PointI) getTargetScreenPosition
{
    return _renderer->getState().fixedPixel;
}

- (float) getHeightAndLocationFromElevatedPoint:(OsmAnd::PointI)screenPoint location31:(OsmAnd::PointI*)location31
{
    return _renderer->getHeightAndLocationFromElevatedPoint(screenPoint, *location31);
}

- (BOOL) getZoomAndRotationAfterPinch:(OsmAnd::PointI)firstLocation31 firstHeight:(float)firstHeight firstPoint:(OsmAnd::PointI)firstPoint secondLocation31:(OsmAnd::PointI)secondLocation31 secondHeight:(float)secondHeight secondPoint:(OsmAnd::PointI)secondPoint zoomAndRotate:(OsmAnd::PointD*)zoomAndRotate
{
    return _renderer->getZoomAndRotationAfterPinch(firstLocation31, firstHeight, firstPoint, secondLocation31, secondHeight, secondPoint, *zoomAndRotate);
}

- (BOOL) setMapTarget:(OsmAnd::PointI)screenPoint location31:(OsmAnd::PointI)location31
{
    return _renderer->setMapTarget(screenPoint, location31);
}

- (BOOL) resetMapTarget
{
    return _renderer->resetMapTarget();
}

- (BOOL) resetMapTargetPixelCoordinates:(OsmAnd::PointI)screenPoint
{
    return _renderer->resetMapTargetPixelCoordinates(screenPoint);
}

- (void)reanchorMapTarget:(CGPoint)screenPoint
{
    CGFloat scale = self.contentScaleFactor;
    OsmAnd::PointI targetScreenPoint(static_cast<int32_t>(screenPoint.x * scale),
                                     static_cast<int32_t>(screenPoint.y * scale));
    _renderer->resetMapTargetPixelCoordinates(targetScreenPoint);
}

- (OsmAnd::AreaI) getVisibleBBox31
{
    return _renderer->getVisibleBBox31();
}

- (int) getFrameId
{
    return _frameId;
}

- (BOOL)isPositionVisible:(double)lat lon:(double)lon
{
    return YES;
}

- (BOOL)isPositionVisible:(OsmAnd::PointI)pos
{
    return _renderer->isPositionVisible(pos);
}

- (NSArray<NSValue *> *) getVisibleLineFromLat:(double)fromLat fromLon:(double)fromLon toLat:(double)toLat toLon:(double)toLon;
{
    // first calculate visible line in 31 within VisibleBBox
    const OsmAnd::LatLon fromLatLon(fromLat, fromLon);
    const auto fromI = OsmAnd::Utilities::convertLatLonTo31(fromLatLon);
    const OsmAnd::LatLon toLatLon(toLat, toLon);
    const auto toI = OsmAnd::Utilities::convertLatLonTo31(toLatLon);
    const auto areaI = [self getVisibleBBox31];

    CGRect rect31 = CGRectMake(areaI.left(), areaI.top(), areaI.width(), areaI.height());
    CGPoint start31 = CGPointMake(fromI.x, fromI.y);
    CGPoint end31 = CGPointMake(toI.x, toI.y);
    NSArray<NSValue *> *line31 = [OAMapUtils calculateLineInRect:rect31 start:start31 end:end31];
    if (line31.count == 2)
    {
        // then convert line points to screen coords and trim by screen bounds
        CGPoint a = line31[0].CGPointValue;
        CGPoint b = line31[1].CGPointValue;
        auto pointAI = OsmAnd::PointI(a.x, a.y);
        auto pointBI = OsmAnd::PointI(b.x, b.y);
        CGPoint screenPointA;
        CGPoint screenPointB;
        if ([self convert:&pointAI toScreen:&screenPointA checkOffScreen:YES] &&
            [self convert:&pointBI toScreen:&screenPointB checkOffScreen:YES])
        {
            return [OAMapUtils calculateLineInRect:self.bounds start:screenPointA end:screenPointB];
        }
    }
    return nil;
}

- (void) dumpResourcesInfo
{
    _renderer->dumpResourcesInfo();
}

@synthesize framePreparedObservable = _framePreparedObservable;

- (const std::shared_ptr<OsmAnd::MapAnimator>&) getMapAnimator
{
    return _mapAnimator;
}

- (const std::shared_ptr<OsmAnd::MapMarkersAnimator>&) getMapMarkersAnimator
{
    return _mapMarkersAnimator;
}

#if OSMAND_USE_ANGLE
// ANGLE reports far more through GL_KHR_debug than glGetError can express - shader
// recompiles, resource lifetime problems, cross-context synchronisation complaints.
// Debug state is per-context, so this has to be installed on the worker context too.
static void GL_APIENTRY OAMapRendererView_glDebugCallback(
    GLenum source, GLenum type, GLuint id, GLenum severity,
    GLsizei length, const GLchar* message, const void* userParam)
{
    const char* severityName = "?";
    switch (severity)
    {
        case GL_DEBUG_SEVERITY_HIGH_KHR:         severityName = "HIGH"; break;
        case GL_DEBUG_SEVERITY_MEDIUM_KHR:       severityName = "MEDIUM"; break;
        case GL_DEBUG_SEVERITY_LOW_KHR:          severityName = "LOW"; break;
        case GL_DEBUG_SEVERITY_NOTIFICATION_KHR: severityName = "NOTE"; break;
    }
    OALog(@"[ANGLE %s] id=%u %s", severityName, id, message);
}

static void OAMapRendererView_installGLDebugCallback(const char* which)
{
    PFNGLDEBUGMESSAGECALLBACKKHRPROC setCallback =
        (PFNGLDEBUGMESSAGECALLBACKKHRPROC)eglGetProcAddress("glDebugMessageCallbackKHR");
    PFNGLDEBUGMESSAGECONTROLKHRPROC setControl =
        (PFNGLDEBUGMESSAGECONTROLKHRPROC)eglGetProcAddress("glDebugMessageControlKHR");
    if (setCallback == NULL || setControl == NULL)
    {
        OALog(@"[ANGLE] GL_KHR_debug is not available for %s context", which);
        return;
    }
    glEnable(GL_DEBUG_OUTPUT_KHR);
    // Synchronous so the reported message lands next to the call that caused it
    glEnable(GL_DEBUG_OUTPUT_SYNCHRONOUS_KHR);
    setCallback(OAMapRendererView_glDebugCallback, NULL);
    setControl(GL_DONT_CARE, GL_DONT_CARE, GL_DONT_CARE, 0, NULL, GL_TRUE);
    OALog(@"[ANGLE] debug output enabled for %s context", which);
}
#endif // OSMAND_USE_ANGLE

// Backend-neutral helpers, so the call sites below stay free of #if noise.

- (BOOL)makeRenderContextCurrent
{
#if OSMAND_USE_ANGLE
    return eglMakeCurrent(_eglDisplay, _eglSurface, _eglSurface, _eglRenderContext) == EGL_TRUE;
#else
    return [EAGLContext setCurrentContext:_glRenderContext];
#endif
}

- (BOOL)isDrawableAllocated
{
#if OSMAND_USE_ANGLE
    return _eglSurface != EGL_NO_SURFACE;
#else
    return _framebuffer != 0;
#endif
}

- (void)createContext
{
#if OSMAND_USE_ANGLE
    if (_eglDisplay != EGL_NO_DISPLAY)
        return;

    OALog(@"[OAMapRendererView %p] Creating ANGLE/EGL context", self);

    CAMetalLayer* metalLayer = (CAMetalLayer*)self.layer;
    metalLayer.opaque = YES;

    // Ask ANGLE for its Metal backend explicitly rather than letting it pick a default
    PFNEGLGETPLATFORMDISPLAYEXTPROC getPlatformDisplay =
        (PFNEGLGETPLATFORMDISPLAYEXTPROC)eglGetProcAddress("eglGetPlatformDisplayEXT");
    if (getPlatformDisplay != NULL)
    {
        const EGLint displayAttributes[] = {
            EGL_PLATFORM_ANGLE_TYPE_ANGLE, EGL_PLATFORM_ANGLE_TYPE_METAL_ANGLE,
            EGL_NONE
        };
        // This entry point takes a void*, while EGL_DEFAULT_DISPLAY is (EGLNativeDisplayType)0
        // and EGLNativeDisplayType is an int on Apple platforms - which C++ will not convert.
        // The default display is simply the null native display.
        _eglDisplay = getPlatformDisplay(EGL_PLATFORM_ANGLE_ANGLE, nullptr, displayAttributes);
    }
    else
    {
        _eglDisplay = eglGetDisplay(EGL_DEFAULT_DISPLAY);
    }
    if (_eglDisplay == EGL_NO_DISPLAY)
    {
        [NSException raise:NSGenericException format:@"Failed to get EGL display"];
        return;
    }

    EGLint eglMajor = 0, eglMinor = 0;
    if (!eglInitialize(_eglDisplay, &eglMajor, &eglMinor))
    {
        _eglDisplay = EGL_NO_DISPLAY;
        [NSException raise:NSGenericException format:@"Failed to initialize EGL 0x%08x", eglGetError()];
        return;
    }
    OALog(@"[OAMapRendererView %p] EGL %d.%d, %s", self, eglMajor, eglMinor,
          eglQueryString(_eglDisplay, EGL_VENDOR));

    // MSAA is resolved by EGL here, so it is part of the config rather than a hand-rolled
    // multisampled framebuffer. It is therefore fixed for the life of the context.
    const EGLint samples = _msaaEnabled ? 4 : 0;
    const EGLint configAttributes[] = {
        EGL_RED_SIZE, 8,
        EGL_GREEN_SIZE, 8,
        EGL_BLUE_SIZE, 8,
        EGL_ALPHA_SIZE, 8,
        EGL_DEPTH_SIZE, 24,
        EGL_STENCIL_SIZE, 8,
        EGL_SAMPLES, samples,
        // PBUFFER is needed too: the GPU worker context is made current against a 1x1 pbuffer
        EGL_SURFACE_TYPE, EGL_WINDOW_BIT | EGL_PBUFFER_BIT,
        EGL_RENDERABLE_TYPE, EGL_OPENGL_ES3_BIT,
        EGL_NONE
    };
    EGLint numConfigs = 0;
    if (!eglChooseConfig(_eglDisplay, configAttributes, &_eglConfig, 1, &numConfigs) || numConfigs < 1)
    {
        [NSException raise:NSGenericException format:@"Failed to choose EGL config 0x%08x", eglGetError()];
        return;
    }

    const EGLint contextAttributes[] = { EGL_CONTEXT_CLIENT_VERSION, 3, EGL_NONE };
    _eglRenderContext = eglCreateContext(_eglDisplay, _eglConfig, EGL_NO_CONTEXT, contextAttributes);
    if (_eglRenderContext == EGL_NO_CONTEXT)
    {
        [NSException raise:NSGenericException format:@"Failed to create EGL context 0x%08x", eglGetError()];
        return;
    }

    // Worker context shares objects with the render context, replacing the EAGLSharegroup.
    _eglWorkerContext = eglCreateContext(_eglDisplay, _eglConfig, _eglRenderContext, contextAttributes);
    if (_eglWorkerContext == EGL_NO_CONTEXT)
    {
        [NSException raise:NSGenericException format:@"Failed to create EGL worker context 0x%08x", eglGetError()];
        return;
    }

    // A context can only be made current with a surface, and the worker never draws to the
    // screen, so give it a minimal pbuffer of its own.
    const EGLint pbufferAttributes[] = { EGL_WIDTH, 1, EGL_HEIGHT, 1, EGL_NONE };
    _eglWorkerSurface = eglCreatePbufferSurface(_eglDisplay, _eglConfig, pbufferAttributes);
    if (_eglWorkerSurface == EGL_NO_SURFACE)
    {
        [NSException raise:NSGenericException format:@"Failed to create EGL worker surface 0x%08x", eglGetError()];
        return;
    }

    // The window surface does not exist yet (it follows the view size), so the render context is
    // made current without one just to let the renderer initialize.
    if (!eglMakeCurrent(_eglDisplay, EGL_NO_SURFACE, EGL_NO_SURFACE, _eglRenderContext))
    {
        [NSException raise:NSGenericException
                    format:@"Failed to set current EGL context 0x%08x", eglGetError()];
        return;
    }
    OALog(@"[OAMapRendererView %p] %s", self, glGetString(GL_RENDERER));
    OAMapRendererView_installGLDebugCallback("render");
#else
    if (_glShareGroup != nil)
        return;

    OALog(@"[OAMapRendererView %p] Creating context", self);

    // Set layer to be opaque to reduce perfomance loss, and anyways we use all area for rendering
    CAEAGLLayer* eaglLayer = (CAEAGLLayer*)self.layer;
    eaglLayer.opaque = YES;
#if TARGET_IPHONE_SIMULATOR
    //eaglLayer.contentsScale = 1.0;
    eaglLayer.drawableProperties = @{
        kEAGLDrawablePropertyRetainedBacking: @NO,
        kEAGLDrawablePropertyColorFormat: kEAGLColorFormatRGB565
    };
#else
    eaglLayer.drawableProperties = @{
        kEAGLDrawablePropertyRetainedBacking: @NO,
        kEAGLDrawablePropertyColorFormat: kEAGLColorFormatRGBA8
    };
#endif

    // Initialize OpenGLES
    for (auto glVersion : { kEAGLRenderingAPIOpenGLES3, kEAGLRenderingAPIOpenGLES2 })
    {
        _glRenderContext = [[EAGLContext alloc] initWithAPI:glVersion];
        if (!_glRenderContext)
            continue;

        _glShareGroup = [_glRenderContext sharegroup];
        if (!_glShareGroup)
            continue;

        _glWorkerContext = [[EAGLContext alloc] initWithAPI:glVersion sharegroup:_glShareGroup];
        if (!_glWorkerContext)
            continue;

        _glVersion = glVersion;
        break;
    }
    if (!_glRenderContext || !_glShareGroup || !_glWorkerContext)
    {
        [NSException raise:NSGenericException format:@"Failed to initialize OpenGLES2+"];
        return;
    }

    // Set created context as current active
    if (![EAGLContext setCurrentContext:_glRenderContext])
    {
        [NSException raise:NSGenericException
                    format:@"Failed to set current OpenGLES2+ context 0x%08x", glGetError()];
        return;
    }
#endif // OSMAND_USE_ANGLE

    // Setup renderer
    OsmAnd::MapRendererSetupOptions rendererSetup;
    rendererSetup.maxNumberOfRasterMapLayersInBatch = 4;
    rendererSetup.pathToOpenGLShadersCache = QString::fromNSString(NSTemporaryDirectory());
    // releaseContext: runs only from applicationWillTerminate:, so the loaded resources go with the process
    rendererSetup.leaveResourcesToProcessExit = true;
    // DIAGNOSTIC: set to 0 to upload every GPU resource on the render thread instead of the
    // shared worker context. Uploads are slower, but it removes cross-context sharing from the
    // picture - which is the difference between the EAGLSharegroup this used to rely on and the
    // EGL share context it uses under ANGLE.
#define OSMAND_GPU_WORKER_THREAD 1
    rendererSetup.gpuWorkerThreadEnabled = OSMAND_GPU_WORKER_THREAD ? true : false;
    rendererSetup.displayDensityFactor = _displayDensityFactor;
    __weak OAMapRendererView *weakRendererView = self;
    rendererSetup.frameUpdateRequestCallback = [weakRendererView](const OsmAnd::IMapRenderer *) {
        if (pendingUploads.empty())
            return;

        // Core has finished uploading the batch. Publish readiness before requesting another frame.
        const auto uploads = std::exchange(pendingUploads, {});
        __weak OAMapRendererView *view = weakRendererView;
        dispatch_async(dispatch_get_main_queue(), ^{
            for (const auto &upload : uploads)
                if (const auto ready = upload.lock())
                    ready->store(true);
            [view invalidateFrame];
        });
    };
#if OSMAND_SERIALIZE_WORKER_WITH_FRAME
    // Each frame suspends the worker before encoding, so the worker must be interruptible between
    // resources rather than only between whole queues. Costs an extra pass over the resource
    // collections per slice, which is why only this path asks for it.
    rendererSetup.gpuWorkerUploadSliceSize = 4;
#endif
#if OSMAND_USE_ANGLE
    const auto capturedDisplay = _eglDisplay;
    const auto capturedWorkerSurface = _eglWorkerSurface;
    const auto capturedWorkerContext = _eglWorkerContext;
    rendererSetup.gpuWorkerThreadPrologue =
        [capturedDisplay, capturedWorkerSurface, capturedWorkerContext]
        (const OsmAnd::IMapRenderer* const renderer)
        {
            // Activate worker context
            if (!eglMakeCurrent(capturedDisplay, capturedWorkerSurface, capturedWorkerSurface, capturedWorkerContext))
            {
                [NSException raise:NSGenericException
                            format:@"Failed to set current EGL context in GPU worker thread 0x%08x", eglGetError()];
                return;
            }
            OAMapRendererView_installGLDebugCallback("worker");
        };
    rendererSetup.gpuWorkerThreadEpilogue =
        [capturedDisplay]
        (const OsmAnd::IMapRenderer* const renderer)
        {
            // Detach the context so it is not left current on a thread that is going away
            eglMakeCurrent(capturedDisplay, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
        };
#else
    const auto capturedWorkerContext = _glWorkerContext;
    rendererSetup.gpuWorkerThreadPrologue =
        [capturedWorkerContext]
        (const OsmAnd::IMapRenderer* const renderer)
        {
            // Activate worker context
            if (![EAGLContext setCurrentContext:capturedWorkerContext])
            {
                [NSException raise:NSGenericException
                            format:@"Failed to set current OpenGLES2+ context in GPU worker thread 0x%08x", glGetError()];
                return;
            }
        };
    rendererSetup.gpuWorkerThreadEpilogue =
        []
        (const OsmAnd::IMapRenderer* const renderer)
        {
            // Nothing to do
        };
#endif
    _renderer->setup(rendererSetup);

    // Initialize rendering
    if (!_renderer->initializeRendering(false))
    {
        [NSException raise:NSGenericException
                    format:@"Failed to initialize OpenGLES2+ map renderer 0x%08x", glGetError()];
        return;
    }

    // Rendering needs to be resumed/started manually, since render target is not created yet
}

- (void)releaseContext:(BOOL)gpuContextLost
{
#if OSMAND_USE_ANGLE
    if (_eglDisplay == EGL_NO_DISPLAY)
        return;
#else
    if (_glShareGroup == nil)
        return;
#endif

    OALog(@"[OAMapRendererView %p] Releasing context", self);

    // Stop rendering (if it was running)
    [self suspendRendering];

    // Release map renderer
    if (!_renderer->releaseRendering(gpuContextLost))
    {
        [NSException raise:NSGenericException
                    format:@"Failed to release OpenGLES2+ map renderer 0x%08x", glGetError()];
        return;
    }

    // Release render-buffers and framebuffer
    [self releaseRenderAndFrameBuffers];

    // Tear down contexts
#if OSMAND_USE_ANGLE
    eglMakeCurrent(_eglDisplay, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
    if (_eglWorkerSurface != EGL_NO_SURFACE)
    {
        eglDestroySurface(_eglDisplay, _eglWorkerSurface);
        _eglWorkerSurface = EGL_NO_SURFACE;
    }
    if (_eglWorkerContext != EGL_NO_CONTEXT)
    {
        eglDestroyContext(_eglDisplay, _eglWorkerContext);
        _eglWorkerContext = EGL_NO_CONTEXT;
    }
    if (_eglRenderContext != EGL_NO_CONTEXT)
    {
        eglDestroyContext(_eglDisplay, _eglRenderContext);
        _eglRenderContext = EGL_NO_CONTEXT;
    }
    eglTerminate(_eglDisplay);
    _eglDisplay = EGL_NO_DISPLAY;
    _eglConfig = nullptr;
#else
    if ([EAGLContext currentContext] == _glRenderContext || [EAGLContext currentContext] == _glWorkerContext)
        [EAGLContext setCurrentContext:nil];
    _glWorkerContext = nil;
    _glRenderContext = nil;
    _glShareGroup = nil;
#endif
}

#if defined(DEBUG)
- (GLenum)validateOpenGLES
{
    GLenum result = glGetError();
    if (result == GL_NO_ERROR)
        return result;

    OALog(@"OpenGLES error 0x%08x", result);

    return result;
}
#endif

- (void)layoutSubviews
{
    if (CGRectEqualToRect(prevBounds, self.bounds))
        return;

    if (!CGRectIsEmpty(self.bounds))
        prevBounds = self.bounds;

    // Normalize elevation angle
    [self setElevationAngle:self.elevationAngle];

    OALog(@"[OAMapRendererView %p] Recreating OpenGLES2+ frame and render buffers due to resize", self);

    // Kill buffers, since window was resized
    [self releaseRenderAndFrameBuffers];
}

- (void) setViewportXScale:(float)viewportXScale
{
    if (_viewportXScale == viewportXScale)
        return;

    _viewportXScale = viewportXScale;
}

- (void) setViewportYScale:(float)viewportYScale
{
    if (_viewportYScale == viewportYScale)
        return;

    _viewportYScale = viewportYScale;
}

- (void) setSkyColor:(OsmAnd::FColorRGB)skyColor
{
    _renderer->setSkyColor(skyColor);
}

- (void) setFogColor:(OsmAnd::FColorRGB)fogColor
{
    _renderer->setFogColor(fogColor);
}

- (void) setMSAAEnabled:(BOOL)enableMSAA
{
    if (_msaaEnabled == enableMSAA)
        return;
    
    _msaaEnabled = enableMSAA;
    if ([self isDrawableAllocated])
        [self releaseRenderAndFrameBuffers];
}

- (BOOL) allocateRenderAndFrameBuffers
{
    OALog(@"[OAMapRendererView %p] Allocating render and frame buffers", self);

#if OSMAND_USE_ANGLE
    // On this path there is nothing to allocate by hand: the EGL window surface *is* the
    // default framebuffer, and it carries colour, depth, stencil and MSAA as configured.
    if (_eglSurface != EGL_NO_SURFACE)
        return NO;

    CAMetalLayer* metalLayer = (CAMetalLayer*)self.layer;
    // Unlike CAEAGLLayer, CAMetalLayer does not derive its drawable size from bounds
    const CGFloat scale = self.window.screen.scale > 0.0 ? self.window.screen.scale : UIScreen.mainScreen.scale;
    metalLayer.contentsScale = scale;
    metalLayer.drawableSize = CGSizeMake(self.bounds.size.width * scale, self.bounds.size.height * scale);

    _eglSurface = eglCreateWindowSurface(_eglDisplay, _eglConfig,
                                         (__bridge EGLNativeWindowType)metalLayer, NULL);
    if (_eglSurface == EGL_NO_SURFACE)
    {
        [NSException raise:NSGenericException
                    format:@"Failed to create EGL window surface 0x%08x", eglGetError()];
        return NO;
    }

    if (![self makeRenderContextCurrent])
    {
        [NSException raise:NSGenericException
                    format:@"Failed to set current EGL context 0x%08x", eglGetError()];
        return NO;
    }

    EGLint surfaceWidth = 0, surfaceHeight = 0;
    eglQuerySurface(_eglDisplay, _eglSurface, EGL_WIDTH, &surfaceWidth);
    eglQuerySurface(_eglDisplay, _eglSurface, EGL_HEIGHT, &surfaceHeight);
    _viewSize.x = surfaceWidth;
    _viewSize.y = surfaceHeight;
    OALog(@"[OAMapRendererView %p] View size %dx%d", self, _viewSize.x, _viewSize.y);

    validateGL();
#else
    if (![EAGLContext setCurrentContext:_glRenderContext])
    {
        [NSException raise:NSGenericException format:@"Failed to set current context"];
        return NO;
    }

    glGenFramebuffers(1, &_framebuffer);
    glBindFramebuffer(GL_FRAMEBUFFER, _framebuffer);

    glGenRenderbuffers(1, &_colorRenderBuffer);
    glBindRenderbuffer(GL_RENDERBUFFER, _colorRenderBuffer);

    // Layer provides no drawable while it is offscreen or under memory pressure
    if (![_glRenderContext renderbufferStorage:GL_RENDERBUFFER fromDrawable:(CAEAGLLayer*)self.layer])
    {
        OALog(@"[OAMapRendererView %p] Failed to attach drawable to color renderbuffer 0x%08x", self, glGetError());
        [self releaseRenderAndFrameBuffers];
        return NO;
    }

    _viewSize.x = 0;
    _viewSize.y = 0;
    glGetRenderbufferParameteriv(GL_RENDERBUFFER, GL_RENDERBUFFER_WIDTH, &_viewSize.x);
    glGetRenderbufferParameteriv(GL_RENDERBUFFER, GL_RENDERBUFFER_HEIGHT, &_viewSize.y);
    OALog(@"[OAMapRendererView %p] View size %dx%d", self, _viewSize.x, _viewSize.y);

    if (_viewSize.x <= 0 || _viewSize.y <= 0)
    {
        OALog(@"[OAMapRendererView %p] Drawable has empty size", self);
        [self releaseRenderAndFrameBuffers];
        return NO;
    }

    glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, _colorRenderBuffer);

    GLint maxSamples = 0;
    glGetIntegerv(GL_MAX_SAMPLES, &maxSamples);
    GLint samples = MIN(4, maxSamples);
#if TARGET_IPHONE_SIMULATOR
    BOOL useMSAA = NO;
#else
    BOOL useMSAA = (_msaaEnabled && samples >= 2);
#endif
    if (useMSAA)
    {
        glGenFramebuffers(1, &_msaaFramebuffer);
        glBindFramebuffer(GL_FRAMEBUFFER, _msaaFramebuffer);

        // MSAA Color
        glGenRenderbuffers(1, &_msaaColorRenderBuffer);
        glBindRenderbuffer(GL_RENDERBUFFER, _msaaColorRenderBuffer);
        glRenderbufferStorageMultisample(GL_RENDERBUFFER, samples, GL_RGBA8, _viewSize.x, _viewSize.y);
        glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, _msaaColorRenderBuffer);

        // MSAA Depth
        glGenRenderbuffers(1, &_msaaDepthRenderBuffer);
        glBindRenderbuffer(GL_RENDERBUFFER, _msaaDepthRenderBuffer);
        glRenderbufferStorageMultisample(GL_RENDERBUFFER, samples, GL_DEPTH32F_STENCIL8, _viewSize.x, _viewSize.y);
        glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT, GL_RENDERBUFFER, _msaaDepthRenderBuffer);
        glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_STENCIL_ATTACHMENT, GL_RENDERBUFFER, _msaaDepthRenderBuffer);

        if (glCheckFramebufferStatus(GL_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE)
        {
            OALog(@"[OAMapRendererView] MSAA setup failed, falling back to standard.");
            // Clean up partial MSAA and fallback
            glDeleteFramebuffers(1, &_msaaFramebuffer); _msaaFramebuffer = 0;
            glDeleteRenderbuffers(1, &_msaaColorRenderBuffer); _msaaColorRenderBuffer = 0;
            glDeleteRenderbuffers(1, &_msaaDepthRenderBuffer); _msaaDepthRenderBuffer = 0;
            useMSAA = NO;
        }
        else
        {
            OALog(@"[OAMapRendererView %p] MSAAx4 enabled", self);
        }
    }

    if (!useMSAA)
    {
        // If MSAA is OFF, the presentation FBO needs its own Depth buffer.
        glBindFramebuffer(GL_FRAMEBUFFER, _framebuffer);

        glGenRenderbuffers(1, &_depthRenderBuffer);
        glBindRenderbuffer(GL_RENDERBUFFER, _depthRenderBuffer);
        glRenderbufferStorage(GL_RENDERBUFFER, GL_DEPTH32F_STENCIL8, _viewSize.x, _viewSize.y);
        glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT, GL_RENDERBUFFER, _depthRenderBuffer);
        glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_STENCIL_ATTACHMENT, GL_RENDERBUFFER, _depthRenderBuffer);
    }

    // Final Validation
    GLuint activeFramebuffer = useMSAA ? _msaaFramebuffer : _framebuffer;
    glBindFramebuffer(GL_FRAMEBUFFER, activeFramebuffer);

    const GLenum framebufferStatus = glCheckFramebufferStatus(GL_FRAMEBUFFER);
    if (framebufferStatus != GL_FRAMEBUFFER_COMPLETE)
    {
        OALog(@"[OAMapRendererView %p] Failed to make complete framebuffer (status 0x%08x) 0x%08x",
              self, framebufferStatus, glGetError());
        [self releaseRenderAndFrameBuffers];
        return NO;
    }

    validateGL();
#endif // OSMAND_USE_ANGLE

    return YES;
}

- (void) releaseRenderAndFrameBuffers
{
    OALog(@"[OAMapRendererView %p] Releasing render and frame buffers", self);

#if OSMAND_USE_ANGLE
    if (_eglSurface == EGL_NO_SURFACE)
        return;

    // Detach before destroying: the surface must not be current when it goes away
    eglMakeCurrent(_eglDisplay, EGL_NO_SURFACE, EGL_NO_SURFACE, _eglRenderContext);
    eglDestroySurface(_eglDisplay, _eglSurface);
    _eglSurface = EGL_NO_SURFACE;
#else
    if (![EAGLContext setCurrentContext:_glRenderContext])
    {
        [NSException raise:NSGenericException
                    format:@"Failed to set current OpenGLES2+ context 0x%08x", glGetError()];
        return;
    }

    if (_msaaFramebuffer != 0)
    {
        glDeleteFramebuffers(1, &_msaaFramebuffer);
        _msaaFramebuffer = 0;
        validateGL();
    }
    if (_msaaColorRenderBuffer != 0)
    {
        glDeleteRenderbuffers(1, &_msaaColorRenderBuffer);
        _msaaColorRenderBuffer = 0;
        validateGL();
    }
    if (_msaaDepthRenderBuffer != 0)
    {
        glDeleteRenderbuffers(1, &_msaaDepthRenderBuffer);
        _msaaDepthRenderBuffer = 0;
        validateGL();
    }
    if (_framebuffer != 0)
    {
        glDeleteFramebuffers(1, &_framebuffer);
        _framebuffer = 0;
        validateGL();
    }
    if (_colorRenderBuffer != 0)
    {
        glDeleteRenderbuffers(1, &_colorRenderBuffer);
        _colorRenderBuffer = 0;
        validateGL();
    }
    if (_depthRenderBuffer != 0)
    {
        glDeleteRenderbuffers(1, &_depthRenderBuffer);
        _depthRenderBuffer = 0;
        validateGL();
    }
#endif // OSMAND_USE_ANGLE
}

@synthesize settingsObservable = _settingsObservable;

- (void)setTopOffsetOfViewSize:(CGFloat)topOffset bottomOffset:(CGFloat)bottomOffset
{
    CGFloat newTopOffset = topOffset * _displayDensityFactor;
    CGFloat newBottomOffset = bottomOffset * _displayDensityFactor;
    if (_topOffset != newTopOffset || _bottomOffset != newBottomOffset)
    {
        _topOffset = newTopOffset;
        _bottomOffset = newBottomOffset;
    }
}

- (OsmAnd::PointI) getCenterPixel
{
    float viewportYScale = _viewportYScale - _bottomOffset / _viewSize.y;
    if (_viewportYScale == kViewportScale)
        viewportYScale += _topOffset / _viewSize.y;
    return OsmAnd::PointI(_viewSize.x * _viewportXScale / 2.0, _viewSize.y * viewportYScale / 2.0);
}

- (void)render:(CADisplayLink*)displayLink
{
    [self measureDisplayLinkFrameRate:displayLink];

    if (![self makeRenderContextCurrent])
    {
        [NSException raise:NSGenericException format:@"Failed to set current rendering context"];
        return;
    }

    NSTimeInterval currentTime = CACurrentMediaTime();
    if (_lastUpdateTime == 0) {
        _lastUpdateTime = currentTime;
        return;
    }
    NSTimeInterval timePassed = currentTime - _lastUpdateTime;
    _lastUpdateTime = CACurrentMediaTime();

    // Update animators
    _mapAnimator->update(timePassed);
    _mapMarkersAnimator->update(timePassed);

    // Allocate buffers if they are not yet allocated
    if (![self isDrawableAllocated])
    {
        if (self.bounds.size.width <= 0 || self.bounds.size.height <= 0)
        {
            OALog(@"[OAMapRendererView %p] Can not create render&frame buffers with view size of %dx%d",
                  self,
                  (int)self.bounds.size.width,
                  (int)self.bounds.size.height);
            return;
        }
        // Allocate new buffers, retry on next frame if drawable is not ready yet
        if (![self allocateRenderAndFrameBuffers])
            return;

        // Update size of renderer window and viewport
        _renderer->setWindowSize(_viewSize);
        _renderer->setViewport(OsmAnd::AreaI(OsmAnd::PointI(0, 0), _viewSize));
        _renderer->setMapTarget([self getCenterPixel], self.target31);
    }
    else
    {
        OsmAnd::PointI centerPixel = [self getCenterPixel];
        if (_centerPixel != centerPixel)
        {
            _centerPixel = centerPixel;
            
            // Normalize elevation angle
            [self setElevationAngle:self.elevationAngle];
            _renderer->setMapTarget(centerPixel, self.target31);
        }
    }

    if (self.rendererDelegate)
        [self.rendererDelegate frameAnimatorsUpdated];

    // Process update
    if (!_renderer->update())
    {
        [NSException raise:NSGenericException
                    format:@"Failed to update OpenGLES2+ map renderer 0x%08x", glGetError()];
        return;
    }

    if (self.rendererDelegate)
        [self.rendererDelegate frameUpdated];

    // Perform rendering only if frame is marked as invalidated
    bool shouldRenderFrame = false;
    shouldRenderFrame = shouldRenderFrame || _renderer->isFrameInvalidated();
    if (shouldRenderFrame && _renderer->prepareFrame())
    {
        id<OAMapRendererDelegate> delegate = self.rendererDelegate;
        if ([delegate respondsToSelector:@selector(applyPreparedFrameUpdates)])
            [delegate applyPreparedFrameUpdates];

#if OSMAND_SERIALIZE_WORKER_WITH_FRAME
        const bool workerWasSuspendedForFrame = _renderer->suspendGpuWorker();
#endif
#if OSMAND_USE_ANGLE
        // The EGL window surface is framebuffer 0, and MSAA (if any) is resolved by EGL on swap
        glBindFramebuffer(GL_FRAMEBUFFER, 0);
        validateGL();
#else
        // Activate MSAA framebuffer if available, otherwise use regular framebuffer
        GLuint targetFramebuffer = (_msaaFramebuffer != 0) ? _msaaFramebuffer : _framebuffer;
        glBindFramebuffer(GL_FRAMEBUFFER, targetFramebuffer);
        validateGL();
#endif

        // Clear buffer
        glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT | GL_STENCIL_BUFFER_BIT);
        validateGL();

        const auto debugSettings = _renderer->getDebugSettings();

        // Perform rendering
        const auto metric = debugSettings->debugStageEnabled ? std::make_shared<OsmAnd::AtlasMapRenderer_Metrics::Metric_renderFrame>() : nullptr;

        _renderer->renderFrame(metric.get());

        if (metric)
            OALog(@"Metric_renderFrame = %@", metric->toString().toNSString());

        validateGL();

#if OSMAND_USE_ANGLE
        // Depth and stencil are not needed after the frame. On the default framebuffer the
        // attachments are named GL_DEPTH / GL_STENCIL rather than GL_*_ATTACHMENT.
        const GLenum defaultBuffersToDiscard[] = { GL_DEPTH, GL_STENCIL };
        glInvalidateFramebuffer(GL_FRAMEBUFFER, 2, defaultBuffersToDiscard);
        validateGL();

        // Present results
        if (!eglSwapBuffers(_eglDisplay, _eglSurface))
            OALog(@"[OAMapRendererView %p] eglSwapBuffers failed 0x%08x", self, eglGetError());
#else
        // Resolve MSAA to resolve framebuffer if MSAA is enabled
        if (_msaaFramebuffer != 0)
        {
            // Bind the resolve framebuffer
            glBindFramebuffer(GL_DRAW_FRAMEBUFFER, _framebuffer);
            validateGL();
            // Bind the MSAA framebuffer as read
            glBindFramebuffer(GL_READ_FRAMEBUFFER, _msaaFramebuffer);
            validateGL();
            
            // Resolve MSAA framebuffer to resolve framebuffer
            glBlitFramebuffer(0, 0, _viewSize.x, _viewSize.y, 0, 0, _viewSize.x, _viewSize.y, GL_COLOR_BUFFER_BIT, GL_NEAREST);
            validateGL();
            
            // Discard MSAA buffers after resolve
            const GLenum msaaDiscardAttachments[] = {
                GL_COLOR_ATTACHMENT0,
                GL_DEPTH_ATTACHMENT,
                GL_STENCIL_ATTACHMENT
            };
            glBindFramebuffer(GL_READ_FRAMEBUFFER, _msaaFramebuffer);
            validateGL();
            glDiscardFramebufferEXT(GL_READ_FRAMEBUFFER, 3, msaaDiscardAttachments);
            validateGL();
            
            // Bind resolve framebuffer for discard
            glBindFramebuffer(GL_FRAMEBUFFER, _framebuffer);
            validateGL();
        }

        // Erase depthbuffer, since not needed
        const GLenum buffersToDiscard[] =
        {
            GL_DEPTH_ATTACHMENT,
            GL_STENCIL_ATTACHMENT
        };
        glBindFramebuffer(GL_FRAMEBUFFER, _framebuffer);
        validateGL();
        glDiscardFramebufferEXT(GL_FRAMEBUFFER, 2, buffersToDiscard);
        validateGL();

        // Present results
        glBindRenderbuffer(GL_RENDERBUFFER, _colorRenderBuffer);
        validateGL();
        [_glRenderContext presentRenderbuffer:GL_RENDERBUFFER];
#endif // OSMAND_USE_ANGLE

#if OSMAND_SERIALIZE_WORKER_WITH_FRAME
        if (workerWasSuspendedForFrame)
            _renderer->resumeGpuWorker();
#endif

        _frameId++;        
        if (self.rendererDelegate)
            [self.rendererDelegate frameRendered];
    }
}

- (BOOL)isRenderingSuspended
{
    return (_displayLink == nil);
}

- (void) didMoveToWindow
{
    if (![self isRenderingSuspended] || !self.window)
        return;
    
    if ([[UIApplication sharedApplication] applicationState] != UIApplicationStateBackground || UIApplication.sharedApplication.isCarPlayConnected)
    {
        [self resumeRendering];
    }
}

- (BOOL)resumeRendering
{
    if (_displayLink != nil || self.window == nil)
        return FALSE;

    if (![self makeRenderContextCurrent])
    {
        [NSException raise:NSGenericException format:@"Failed to set current rendering context"];
        return FALSE;
    }
    
    // Setup display link
    _displayLink = [self.window.screen displayLinkWithTarget:self
                                               selector:@selector(render:)];
    [_displayLink addToRunLoop:[NSRunLoop currentRunLoop]
                       forMode:NSRunLoopCommonModes];

    [self updateFrameRefreshRate];

    // Resume GPU worker
    _renderer->resumeGpuWorker();

    OALog(@"[OAMapRendererView %p] Rendering resumed", self);

    return TRUE;
}

- (BOOL)suspendRendering
{
    if (_displayLink == nil)
        return FALSE;

    if (![self makeRenderContextCurrent])
    {
        [NSException raise:NSGenericException format:@"Failed to set current rendering context"];
        return FALSE;
    }

    // Release display link
    [_displayLink invalidate];

    // Suspend GPU worker
    _renderer->suspendGpuWorker();

    glFinish();

    _displayLink = nil;
    self.displayLinkFrameRate = 0;

    OALog(@"[OAMapRendererView %p] Rendering suspended", self);

    return TRUE;
}

- (void)invalidateFrame
{
    _renderer->forcedFrameInvalidate();
}

- (CGFloat)referenceTileSizeOnScreenInPixels
{
    const auto configuration = std::static_pointer_cast<OsmAnd::AtlasMapRendererConfiguration>(_renderer->getConfiguration());
    return configuration->referenceTileSizeOnScreenInPixels;
}

- (void)setReferenceTileSizeOnScreenInPixels:(CGFloat)referenceTileSizeOnScreenInPixels
{
    const auto configuration = std::static_pointer_cast<OsmAnd::AtlasMapRendererConfiguration>(_renderer->getConfiguration());
    configuration->referenceTileSizeOnScreenInPixels = referenceTileSizeOnScreenInPixels;
    _renderer->setConfiguration(configuration);
}

- (BOOL) suspendGpuWorker
{
    return _renderer->suspendGpuWorker();
}

- (BOOL) resumeGpuWorker
{
    return _renderer->resumeGpuWorker();
}

- (void)setSymbolsOpacity:(float)opacityFactor
{
    _renderer->setSymbolsOpacity(opacityFactor);
}

- (void)setDateTime:(int64_t)dateTime
{
    _renderer->setDateTime(dateTime);
}

- (void) changeTimePeriod
{
    _renderer->changeTimePeriod();
}

- (void)setSymbolSubsectionConfiguration:(int)subsectionIndex configuration:(const OsmAnd::SymbolSubsectionConfiguration &)configuration
{
    _renderer->setSymbolSubsectionConfiguration(subsectionIndex, configuration);
}

- (BOOL)getLocationFromElevatedPoint:(OsmAnd::PointI)screenPoint location31:(OsmAnd::PointI*)location31
{
    return _renderer->getLocationFromElevatedPoint(screenPoint, *location31);
}

- (float)getLocationHeightInMeters:(OsmAnd::PointI)location31
{
    return _renderer->getLocationHeightInMeters(location31);
}

- (void)limitFrameRefreshRate
{
    _limitFrameRate = YES;
    [self updateFrameRefreshRate];
}

- (void)restoreFrameRefreshRate
{
    _limitFrameRate = NO;
    [self updateFrameRefreshRate];
}

- (void)updateFrameRefreshRate
{
    if (_limitFrameRate)
    {
        const float frameRate = [self limitedFrameRate];
        _displayLink.preferredFrameRateRange = CAFrameRateRangeMake(frameRate, frameRate, frameRate);
    }
    else
    {
        _displayLink.preferredFrameRateRange = CAFrameRateRangeDefault;
    }
}

// Falls back to the largest divisor of the measured rate within the limit when the display link runs faster than requested.
- (float)limitedFrameRate
{
    const float requestedFrameRate = _displayLink.preferredFrameRateRange.preferred;
    const float frameRate = requestedFrameRate > 0 && requestedFrameRate <= kLimitedFrameRate ? requestedFrameRate : kLimitedFrameRate;
    if (_displayLinkFrameRate <= frameRate * (1.0f + kFrameRateTolerance))
        return frameRate;

    return _displayLinkFrameRate / ceilf(_displayLinkFrameRate / kLimitedFrameRate * (1.0f - kFrameRateTolerance));
}

- (void)measureDisplayLinkFrameRate:(CADisplayLink *)displayLink
{
    const CFTimeInterval frameDuration = displayLink.targetTimestamp - displayLink.timestamp;
    if (frameDuration > 0)
        self.displayLinkFrameRate = (float) (1.0 / frameDuration);
}

- (void)setDisplayLinkFrameRate:(float)displayLinkFrameRate
{
    if (fabsf(displayLinkFrameRate - _displayLinkFrameRate) <= _displayLinkFrameRate * kFrameRateTolerance)
        return;

    _displayLinkFrameRate = displayLinkFrameRate;
    [_displayLinkFrameRateObservable notifyEvent];
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event
{
    UITouch *touch = [touches anyObject];
    _lastImmediateTouchPoint = [touch locationInView:self];
}

- (CGPoint)lastImmediateTouchPoint
{
    return _lastImmediateTouchPoint;
}

@end
