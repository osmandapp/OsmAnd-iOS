//
//  OAMapViewController.mm
//  OsmAnd
//
//  Created by Alexey Pelykh on 7/18/13.
//  Copyright (c) 2013 OsmAnd. All rights reserved.
//

#import "OAMapViewController.h"
#import "OsmAndApp.h"
#import "OAAppSettings.h"
#import <UIViewController+JASidePanel.h>
#import <MBProgressHUD.h>
#import "OAAppData.h"
#import "OAMapRendererView.h"
#import "OAIndexConstants.h"
#import "OAAutoObserverProxy.h"
#import "OANavigationController.h"
#import "OARootViewController.h"
#import "OAMapPanelViewController.h"
#import "OAMapHudViewController.h"
#import "OAFloatingButtonsHudViewController.h"
#import "OAResourcesBaseViewController.h"
#import "OAMapStyleSettings.h"
#import "OAPOIHelper.h"
#import "OAPOIFiltersHelper.h"
#import "OASavingTrackHelper.h"
#import "OAGPXDatabase.h"
#import "OAGPXDocumentPrimitives.h"
#import "OAUtilities.h"
#import "OAGpxWptItem.h"
#import "OADestination.h"
#import "OAPluginPopupViewController.h"
#import "OAIAPHelper.h"
#import "OAProducts.h"
#import "OAMapCreatorHelper.h"
#import "OAPOI.h"
#import "OAPOILocationType.h"
#import "OAPOIMyLocationType.h"
#import "OAPOIUIFilter.h"
#import "OAQuickSearchHelper.h"
#import "OAMapLayers.h"
#import "OADestinationsHelper.h"
#import "OASelectedGPXHelper.h"
#import "OAMapViewTrackingUtilities.h"
#import "OACurrentPositionHelper.h"
#import "OAColors.h"
#import "OASubscriptionCancelViewController.h"
#import "OARouteStatistics.h"
#import "OAMapRendererEnvironment.h"
#import "OAMapPresentationEnvironment.h"
#import "OAWeatherHelper.h"
#import "OAOsmandDevelopmentPlugin.h"
#import "OASRTMPlugin.h"
#import "OAPlugin.h"
#import "OAGPXAppearanceCollection.h"
#import "OAFavoritesHelper.h"
#import "OAFavoriteItem.h"
#import "OAZoom.h"
#import "OAMapSource.h"
#import "OARoutingHelper.h"
#import "OATransportRoutingHelper.h"
#import "OAPointDescription.h"
#import "OARouteCalculationResult.h"
#import "OATargetPointsHelper.h"
#import "OAAvoidSpecificRoads.h"
#import "OAPluginsHelper.h"
#import "QuadRect.h"
#import "OASubscriptionCancelViewController.h"
#import "OAApplicationMode.h"
#import "OAAppVersion.h"
#import "OALocationServices.h"
#import "OsmAnd_Maps-Swift.h"
#import <AFNetworking/AFNetworkReachabilityManager.h>
#import "OANativeUtilities.h"
#import "OALog.h"
#import "OAObservable.h"
#import "Localization.h"
#import "OsmAndSharedWrapper.h"

//#include "OAMapMarkersCollection.h"
#include "OASQLiteTileSourceMapLayerProvider.h"
#include "OAWebClient.h"
#include <OsmAndCore/IWebClient.h>
#include <OpenGLES/ES2/gl.h>
#include <atomic>
#include <QtMath>
#include <QStandardPaths>
#include <OsmAndCore.h>
#include <OsmAndCore/Utilities.h>
#include <OsmAndCore/Map/IMapStylesCollection.h>
#include <OsmAndCore/Map/OnlineTileSources.h>
#include <OsmAndCore/Map/OnlineRasterMapLayerProvider.h>
#include <OsmAndCore/Map/ObfMapObjectsProvider.h>
#include <OsmAndCore/Map/MapPrimitivesProvider.h>
#include <OsmAndCore/Map/MapRasterLayerProvider_Software.h>
#include <OsmAndCore/Map/MapObjectsSymbolsProvider.h>
#include <OsmAndCore/Map/MapPresentationEnvironment.h>
#include <OsmAndCore/Map/MapPrimitiviser.h>
#include <OsmAndCore/Map/MapMarker.h>
#include <OsmAndCore/Map/MapMarkerBuilder.h>
#include <OsmAndCore/Map/MapMarkersCollection.h>
#include <OsmAndCore/Map/BillboardVectorMapSymbol.h>
#include <OsmAndCore/Map/RasterMapSymbol.h>
#include <OsmAndCore/Map/OnPathRasterMapSymbol.h>
#include <OsmAndCore/Map/IOnSurfaceMapSymbol.h>
#include <OsmAndCore/Map/MapSymbolsGroup.h>
#include <OsmAndCore/Map/AmenitySymbolsProvider.h>
#include <OsmAndCore/IFavoriteLocation.h>
#include <OsmAndCore/GeoTiffCollection.h>
#include <OsmAndCore/Map/Map3DObjectsProvider.h>
#include <OsmAndCore/Map/SqliteHeightmapTileProvider.h>
#include <OsmAndCore/Map/WeatherTileResourcesManager.h>
#include <OsmAndCore/Map/MapRendererTypes.h>
#include <OsmAndCore/IObfsCollection.h>
#include <OsmAndCore/ObfDataInterface.h>
#include <OsmAndCore/Data/Amenity.h>
#include <OsmAndCore/Data/ObfMapObject.h>
#include <OsmAndCore/Data/ObfPoiSectionInfo.h>
#include <OsmAndCore/QKeyValueIterator.h>
#include <OsmAndCore/Map/MapPrimitivesMetricsLayerProvider.h>

#define _(name) OAMapRendererViewController__##name
#define commonInit _(commonInit)
#define deinit _(deinit)

static const float kGestureZoomCoef = 10.0f;

static const float ZONE_0_ANGLE_THRESHOLD = 5.0f;
static const float ZONE_1_ANGLE_THRESHOLD = 20.0f;
static const float ZONE_2_ANGLE_THRESHOLD = 30.0f;
static const float ZONE_3_ANGLE_THRESHOLD = 60.0f;
static const float ZONE_0_ZOOM_THRESHOLD = 0.15f;
static const float ZONE_1_ZOOM_THRESHOLD = 0.6f;
static const float ZONE_2_ZOOM_THRESHOLD = 1.5f;

static const CGFloat kDistanceBetweenFingers = 50.0;
static const NSInteger kDetailedMapZoom = 9;
static const NSTimeInterval kRenderSyncSlowBlockThreshold = 0.05;
static const NSTimeInterval kSunPositionUpdateInterval = 60.0;
static char kMapSourceUpdateQueueKey;

@interface OATouchLocation : NSObject

@property (nonatomic) Point31 touchLocation31;
@property (nonatomic) float touchLocationHeight;

@end

@implementation OATouchLocation
@end

@interface OAMapViewController () <OAMapRendererDelegate, OARouteInformationListener>

@property (atomic) BOOL mapViewLoaded;
@property (atomic) BOOL renderedNightMode;

- (void)runAsyncWithRenderSync:(void (^)(void))runnable;
- (void)updateMapLocaleLanguageForEnvironment:(const std::shared_ptr<OsmAnd::MapPresentationEnvironment>&)mapPresentationEnvironment
                                          zoom:(OsmAnd::ZoomLevel)zoom;

@end

@implementation OAMapViewController
{
    // -------------------------------------------------------------------------------------------

    OAAutoObserverProxy* _updateGpxTracksObserver;
    OAAutoObserverProxy* _updateRecTrackObserver;

    OAAutoObserverProxy* _trackRecordingObserver;
    
    NSString *_gpxFilePathTemp;
    
    NSMutableArray *_gpxFilesTemp;
    NSMutableArray *_gpxFilesRec;
    
    OASelectedGPXHelper *_selectedGpxHelper;
    
    BOOL _tempTrackShowing;
    BOOL _recTrackShowing;

    // -------------------------------------------------------------------------------------------
    
    OsmAndAppInstance _app;
    
    dispatch_queue_t _mapSourceUpdateQueue;
    BOOL _mapSourceInvalidated;
    std::atomic_bool _gpxTracksRefreshScheduled;
    NSInteger _lastMapLocaleLanguageZoom;
    CGFloat _contentScaleFactor;
    
    // Current provider of raster map
    std::shared_ptr<OsmAnd::IMapLayerProvider> _obfMapRasterLayerProvider;
    std::shared_ptr<OsmAnd::IWebClient> _webClient;

    // Offline-specific providers & resources
    std::shared_ptr<OsmAnd::ObfMapObjectsProvider> _obfMapObjectsProvider;
    std::shared_ptr<OsmAnd::MapPresentationEnvironment> _mapPresentationEnvironment;
    std::shared_ptr<OsmAnd::MapPrimitiviser> _mapPrimitiviser;
    std::shared_ptr<OsmAnd::MapPrimitivesProvider> _mapPrimitivesProvider;
    std::shared_ptr<OsmAnd::MapObjectsSymbolsProvider> _obfMapSymbolsProvider;
    std::shared_ptr<OsmAnd::IGeoTiffCollection> _geoTiffCollection;

    std::shared_ptr<OsmAnd::ObfDataInterface> _obfsDataInterface;

    OACurrentPositionHelper *_currentPositionHelper;

    OAAutoObserverProxy* _dayNightModeObserver;
    OAAutoObserverProxy* _carPlayDayNightModeObserver;
    OAAutoObserverProxy* _mapSettingsChangeObserver;
    OAAutoObserverProxy* _mapLayerChangeObserver;
    OAAutoObserverProxy* _lastMapSourceChangeObserver;
    OAAutoObserverProxy* _applicationModeChangedObserver;
    OAAutoObserverProxy* _mapZoomObserver;
    OAAutoObserverProxy* _stateObserver;
    OAAutoObserverProxy* _settingsObserver;
    OAAutoObserverProxy* _framePreparedObserver;
    OAAutoObserverProxy* _displayLinkFrameRateObserver;

    OAAutoObserverProxy* _layersConfigurationObserver;
    
    UIPinchGestureRecognizer* _grZoom;
    CGFloat _initialZoomLevelDuringGesture;
    CGFloat _initialZoomTapPointY;

    UIPanGestureRecognizer* _grMove;
    UIPanGestureRecognizer* _grZoomDoubleTap;
    
    UIRotationGestureRecognizer* _grRotate;

    UITapGestureRecognizer* _grZoomIn;
    UITapGestureRecognizer* _grZoomOut;
    UIPanGestureRecognizer* _grElevation;
    UITapGestureRecognizer* _grSymbolContextMenu;
    UILongPressGestureRecognizer* _grPointContextMenu;
    UIPanGestureRecognizer* _grMouseWheelScroll;

    BOOL _startRotating;
    BOOL _startZooming;
    float _startAzimuth;
    float _startZoom;

    BOOL _targetChanged;
    int _targetChangedFrameId;
    OsmAnd::PointI _targetPixel;
    BOOL _pendingTargetRestore;
    OsmAnd::PointI _carPlayScreenPoint;
    NSMutableArray<OATouchLocation *> *_moveTouchLocations;
    NSMutableArray<OATouchLocation *> *_zoomTouchLocations;
    NSMutableArray<OATouchLocation *> *_rotateTouchLocations;
    OATouchLocation *_carPlayMapTouchLocation;

    CLLocationCoordinate2D _centerLocationForMapArrows;
    OsmAnd::PointI _cachedTarget31;
    OsmAnd::PointI _cachedFixedPixel;
    CLLocation *_cachedMapLocation;
    NSMutableDictionary<NSString *, NSNumber *> *_highlight3dObjects;

    MBProgressHUD *_progressHUD;
    BOOL _rotationAnd3DViewDisabled;
    // Stores the tilt angle of the map that the user made with a UIPanGestureRecognizer gesture (moving 2 fingers)
    float _map3DModeElevationAngle;
}

- (instancetype) initWithNibName:(NSString *)nibNameOrNil bundle:(NSBundle *)nibBundleOrNil
{
    self = [super initWithNibName:nibNameOrNil bundle:nibBundleOrNil];
    if (self)
    {
        [self commonInit];
    }
    return self;
}

- (void) dealloc
{
    [self deinit];
}

- (void) commonInit
{
    self.mapViewLoaded = NO;
    
    _app = [OsmAndApp instance];
    _selectedGpxHelper = [OASelectedGPXHelper instance];
    _currentPositionHelper = [OACurrentPositionHelper instance];
    
    _webClient = std::make_shared<OAWebClient>();
    _mapSourceUpdateQueue = dispatch_queue_create("net.osmand.maps.map-source-update", DISPATCH_QUEUE_SERIAL);
    dispatch_queue_set_specific(_mapSourceUpdateQueue, &kMapSourceUpdateQueueKey, &kMapSourceUpdateQueueKey, NULL);
    _gpxTracksRefreshScheduled = false;
    _lastMapLocaleLanguageZoom = NSNotFound;

    _moveTouchLocations = [NSMutableArray array];
    _zoomTouchLocations = [NSMutableArray array];
    _rotateTouchLocations = [NSMutableArray array];
    _highlight3dObjects = [NSMutableDictionary dictionary];
    
    _gpxFilesRec = [NSMutableArray array];
    _gpxFilesTemp = [NSMutableArray array];

    _mapLayerChangeObserver = [[OAAutoObserverProxy alloc] initWith:self
                                                             withHandler:@selector(onMapLayerChanged)
                                                              andObserve:_app.data.mapLayerChangeObservable];

    _lastMapSourceChangeObserver = [[OAAutoObserverProxy alloc] initWith:self
                                                             withHandler:@selector(onLastMapSourceChanged)
                                                              andObserve:_app.data.lastMapSourceChangeObservable];
    
    /*
        _app.resourcesManager->localResourcesChangeObservable.attach(reinterpret_cast<OsmAnd::IObservable::Tag>((__bridge const void*)self),
                                                                     [self]
                                                                     (const OsmAnd::ResourcesManager* const resourcesManager,
                                                                      const QList< QString >& added,
                                                                      const QList< QString >& removed,
                                                                      const QList< QString >& updated)
                                                                     {
                                                                         QList< QString > merged;
                                                                         merged << added << removed << updated;
                                                                         [self onLocalResourcesChanged:merged];
                                                                     });
    */
    
    _dayNightModeObserver = [[OAAutoObserverProxy alloc] initWith:self
                                                 withHandler:@selector(onDayNightModeChanged)
                                                  andObserve:_app.dayNightModeObservable];
    
    _carPlayDayNightModeObserver = [[OAAutoObserverProxy alloc] initWith:self
                                                             withHandler:@selector(onCarPlayDayNightModeChanged)
                                                              andObserve:_app.carPlayDayNightModeObservable];

    _mapSettingsChangeObserver = [[OAAutoObserverProxy alloc] initWith:self
                                                      withHandler:@selector(onMapSettingsChanged)
                                                       andObserve:_app.mapSettingsChangeObservable];
    
    _updateGpxTracksObserver = [[OAAutoObserverProxy alloc] initWith:self
                                                           withHandler:@selector(onUpdateGpxTracks)
                                                            andObserve:_app.updateGpxTracksOnMapObservable];

    _updateRecTrackObserver = [[OAAutoObserverProxy alloc] initWith:self
                                                         withHandler:@selector(onUpdateRecTrack:withKey:)
                                                          andObserve:_app.updateRecTrackOnMapObservable];

    _trackRecordingObserver = [[OAAutoObserverProxy alloc] initWith:self
                                                        withHandler:@selector(onTrackRecordingChanged:withKey:)
                                                         andObserve:_app.trackRecordingObservable];

    _stateObservable = [[OAObservable alloc] init];
    _settingsObservable = [[OAObservable alloc] init];
    _azimuthObservable = [[OAObservable alloc] init];
    _zoomObservable = [[OAObservable alloc] init];
    _elevationAngleObservable = [[OAObservable alloc] init];
    _mapObservable = [[OAObservable alloc] init];
    _framePreparedObservable = [[OAObservable alloc] init];
    _mapSourceUpdatedObservable = [[OAObservable alloc] init];
    _gpxTracksRefreshedObservable = [[OAObservable alloc] init];

    _stateObserver = [[OAAutoObserverProxy alloc] initWith:self
                                               withHandler:@selector(onMapRendererStateChanged:withKey:)];
    _settingsObserver = [[OAAutoObserverProxy alloc] initWith:self
                                                  withHandler:@selector(onMapRendererSettingsChanged:withKey:)];
    _layersConfigurationObserver = [[OAAutoObserverProxy alloc] initWith:self
                                                             withHandler:@selector(onLayersConfigurationChanged:withKey:andValue:)
                                                              andObserve:_app.data.mapLayersConfigurationChangeObservable];
    
    
    _framePreparedObserver = [[OAAutoObserverProxy alloc] initWith:self
                                                       withHandler:@selector(onMapRendererFramePrepared)];
    _displayLinkFrameRateObserver = [[OAAutoObserverProxy alloc] initWith:self
                                                              withHandler:@selector(onDisplayLinkFrameRateChanged)];
    
    _applicationModeChangedObserver = [[OAAutoObserverProxy alloc] initWith:self
                                                           withHandler:@selector(onAppModeChanged)
                                                            andObserve:[OsmAndApp instance].applicationModeChangedObservable];

    _mapZoomObserver = [[OAAutoObserverProxy alloc] initWith:self
                                                 withHandler:@selector(onMapZoomChanged:withKey:andValue:)
                                                  andObserve:_zoomObservable];

    // Subscribe to application notifications to correctly suspend and resume rendering
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(applicationDidEnterBackground:)
                                                 name:UIApplicationDidEnterBackgroundNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(applicationWillEnterForeground:)
                                                 name:UIApplicationWillEnterForegroundNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(applicationDidBecomeActive:)
                                                 name:UIApplicationDidBecomeActiveNotification
                                               object:nil];
    
    // Subscribe to settings change notifications
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(onLanguageSettingsChange)
                                                 name:kNotificationSettingsLanguageChange
                                               object:nil];

    // Create gesture recognizers:
    
    // - Zoom gesture
    _grZoom = [[UIPinchGestureRecognizer alloc] initWithTarget:self
                                                        action:@selector(zoomAndRotateGestureDetected:)];
    _grZoom.delegate = self;

    // - Move gesture
    _grMove = [[UIPanGestureRecognizer alloc] initWithTarget:self
                                                      action:@selector(moveGestureDetected:)];
    _grMove.delegate = self;
    _grMove.minimumNumberOfTouches = 1;
    _grMove.maximumNumberOfTouches = 2;

    // - Zoom double tap gesture
    _grZoomDoubleTap = [[UIPanGestureRecognizer alloc] initWithTarget:self
                                                      action:@selector(zoomAndRotateGestureDetected:)];
    _grZoomDoubleTap.delegate = self;
    _grZoomDoubleTap.minimumNumberOfTouches = 1;
    _grZoomDoubleTap.maximumNumberOfTouches = 1;
    
    // - Rotation gesture
    _grRotate = [[UIRotationGestureRecognizer alloc] initWithTarget:self
                                                             action:@selector(zoomAndRotateGestureDetected:)];
    _grRotate.delegate = self;

    // - Zoom-in gesture
    _grZoomIn = [[UITapGestureRecognizer alloc] initWithTarget:self
                                                        action:@selector(zoomInGestureDetected:)];
    _grZoomIn.delegate = self;
    _grZoomIn.numberOfTapsRequired = 2;
    _grZoomIn.numberOfTouchesRequired = 1;
    
    // - Zoom-out gesture
    _grZoomOut = [[UITapGestureRecognizer alloc] initWithTarget:self
                                                         action:@selector(zoomOutGestureDetected:)];
    _grZoomOut.delegate = self;
    _grZoomOut.numberOfTapsRequired = 1;
    _grZoomOut.numberOfTouchesRequired = 2;
    [_grZoomOut requireGestureRecognizerToFail:_grZoom];

    // - MouseWheelScroll gesture (run under MacOS)
    if ([OAUtilities isiOSAppOnMac]) {
        _grMouseWheelScroll = [[UIPanGestureRecognizer alloc] initWithTarget:self
                                                                      action:@selector(mouseWheelScrollGuestureDetected:)];
        _grMouseWheelScroll.delegate = self;
        _grMouseWheelScroll.allowedScrollTypesMask = UIScrollTypeMaskAll;
        _grMouseWheelScroll.minimumNumberOfTouches = 0;
        _grMouseWheelScroll.maximumNumberOfTouches = 0;
        _grMouseWheelScroll.cancelsTouchesInView = NO;
    }

    // - Elevation gesture
    _grElevation = [[UIPanGestureRecognizer alloc] initWithTarget:self
                                                           action:@selector(elevationGestureDetected:)];
    _grElevation.delegate = self;
    _grElevation.minimumNumberOfTouches = 2;
    _grElevation.maximumNumberOfTouches = 2;

    // - Single-press context menu of a point gesture
    _grSymbolContextMenu = [[UITapGestureRecognizer alloc] initWithTarget:self
                                                        action:@selector(pointContextMenuGestureDetected:)];
    _grSymbolContextMenu.delegate = self;
    _grSymbolContextMenu.numberOfTapsRequired = 1;
    _grSymbolContextMenu.numberOfTouchesRequired = 1;

    // - Long-press context menu of a point gesture
    _grPointContextMenu = [[UILongPressGestureRecognizer alloc] initWithTarget:self
                                                                        action:@selector(pointContextMenuGestureDetected:)];
    _grPointContextMenu.delegate = self;

    // prevents single tap to fire together with double tap
    [_grSymbolContextMenu requireGestureRecognizerToFail:_grZoomIn];
    [_grSymbolContextMenu requireGestureRecognizerToFail:_grZoomDoubleTap];

    [self createGeoTiffCollection];

    _mapLayers = [[OAMapLayers alloc] initWithMapViewController:self];
    
    OARoutingHelper *helper = [OARoutingHelper sharedInstance];
    [helper addListener:self];
}

- (void) deinit
{
    _app.resourcesManager->localResourcesChangeObservable.detach(reinterpret_cast<OsmAnd::IObservable::Tag>((__bridge const void*)self));

    [_mapLayers destroyLayers];
    
    // Unsubscribe from application notifications
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void) loadView
{
    OALog(@"Creating Map Renderer view...");

    // Inflate map renderer view
    _mapView = [[OAMapRendererView alloc] init];
    self.view = _mapView;
    _mapView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _contentScaleFactor = [[UIScreen mainScreen] scale];
    _mapView.contentScaleFactor = _contentScaleFactor;

    // Tell view to create context
    _mapView.displayDensityFactor = self.displayDensityFactor;
    [_mapView createContext];

    // Apply screen-dependent limits here so OAAppData initialization does not wait for the main queue.
    int minValidZoom = [OAZoom getMinValidZoom];
    if (_app.data.mapLastViewedState.zoom < minValidZoom)
        _app.data.mapLastViewedState.zoom = minValidZoom;

    // Adjust map-view target, zoom, azimuth and elevation angle to match last viewed
    if (_app.initialURLMapState)
    {
        _mapView.target31 = OsmAnd::PointI(_app.initialURLMapState.target31.x,
                                           _app.initialURLMapState.target31.y);
        float zoom = _app.initialURLMapState.zoom;
        _mapView.zoom = qBound(_mapView.minZoom, isnan(zoom) ? 5 : zoom, _mapView.maxZoom);
        float azimuth = _app.initialURLMapState.azimuth;
        _mapView.azimuth = isnan(azimuth) ? 0 : azimuth;
    }
    else
    {
        _mapView.target31 = OsmAnd::PointI(_app.data.mapLastViewedState.target31.x,
                                           _app.data.mapLastViewedState.target31.y);

        float zoom = _app.data.mapLastViewedState.zoom;
        _mapView.zoom = qBound(_mapView.minZoom, isnan(zoom) ? 5 : zoom, _mapView.maxZoom);
        float azimuth = _app.data.mapLastViewedState.azimuth;
        _mapView.azimuth = isnan(azimuth) ? 0 : azimuth;
        float elevationAngle = _app.data.mapLastViewedState.elevationAngle;
        _mapView.elevationAngle = isnan(elevationAngle) ? kDefaultElevationAngle : elevationAngle;
        _map3DModeElevationAngle = kDefaultElevationAngle;
    }

    [_stateObserver observe:_mapView.stateObservable];
    [_settingsObserver observe:_mapView.settingsObservable];
    [_framePreparedObserver observe:_mapView.framePreparedObservable];
    [_displayLinkFrameRateObserver observe:_mapView.displayLinkFrameRateObservable];
    _mapView.rendererDelegate = self;

    self.mapViewLoaded = YES;

    // Create map layers
    [_mapLayers createLayers];
}

- (void) didReceiveMemoryWarning
{
    [super didReceiveMemoryWarning];
    if (_mapLayers)
        [_mapLayers didReceiveMemoryWarning];
}

- (BOOL) isMapHidden
{
    return self.view.window == nil && !UIApplication.sharedApplication.isCarPlayConnected;
}

#pragma mark - OAMapRendererDelegate

- (void) renderingStateChanged
{
    [self updateSunPosition];
}

- (void) frameAnimatorsUpdated
{
    if (_mapLayers)
        [_mapLayers onMapFrameAnimatorsUpdated];

    [[OARootViewController instance].mapPanel.hudViewController.mapInfoController onFrameAnimatorsUpdated];
}

- (void) frameUpdated
{
}

- (void) frameRendered
{
    if (_mapLayers)
        [_mapLayers onMapFrameRendered];
    
    if (_pendingTargetRestore)
        [self restorePreviousTarget];
}

- (void) viewDidLoad
{
    [super viewDidLoad];
    
    // Mark that map source is no longer valid
    _mapSourceInvalidated = YES;
    
    [[OAMapViewTrackingUtilities instance] setMapViewController:self];
    [[OAMapViewTrackingUtilities instance] updateSettings];
}

- (void) viewWillAppear:(BOOL)animated
{
    [super viewWillAppear:animated];

    // Update map source (if needed)
    if (_mapSourceInvalidated)
    {
        [self updateCurrentMapSource];

        _mapSourceInvalidated = NO;
    }
    
    // IOS-208
    if (_app.resourcesManager->isRepositoryAvailable())
    {
        int showMapIterator = (int)[[NSUserDefaults standardUserDefaults] integerForKey:kShowMapIterator];
        [[NSUserDefaults standardUserDefaults] setInteger:++showMapIterator forKey:kShowMapIterator];
        [[NSUserDefaults standardUserDefaults] synchronize];
    }
    
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onProfileSettingSet:) name:kNotificationSetProfileSetting object:nil];
    
    [self showWhatsNewDialogIfNeeded];
}

- (void) showWhatsNewDialogIfNeeded
{
    if (AppEnvironment.isUITesting)
        return;

    if ([OAAppSettings sharedManager].shouldShowWhatsNewScreen && !UIApplication.sharedApplication.isAnyCarPlaySceneActive)
    {
        if (![ReleaseNotes hasUnseenReleaseNotes])
            [OAAppSettings sharedManager].shouldShowWhatsNewScreen = NO;
        else if (!self.presentedViewController)
            [self showMediumToLargeSheetViewController:[[WhatsNewViewController alloc] init]];
    }
}

- (void) viewDidDisappear:(BOOL)animated
{
    [super viewDidDisappear:animated];

    if (self.mapViewLoaded && !UIApplication.sharedApplication.isCarPlayConnected)
    {
        // Suspend rendering
        [_mapView suspendRendering];
    }
}

- (void) viewDidAppear:(BOOL)animated
{
    [super viewDidAppear:animated];
    
    if ([OASubscriptionCancelViewController shouldShowDialog])
        [OASubscriptionCancelViewController showInstance:self.navigationController];
    
    [[OutdatedMapsWarning new] showAfterUpgrade];
    if (_app.initialURLMapState)
    {
        OsmAnd::PointI centerPoint(_app.initialURLMapState.target31.x,
                                   _app.initialURLMapState.target31.y);
        OARootViewController *rootViewController = [OARootViewController instance];
        OsmAnd::LatLon latLon = OsmAnd::Utilities::convert31ToLatLon(centerPoint);
        OATargetPoint *targetPoint = [self.mapLayers.contextMenuLayer unknownTargetPoint:latLon.latitude longitude:latLon.longitude];
        targetPoint.centerMap = YES;
        [rootViewController.mapPanel showContextMenu:targetPoint];
    }
    
    _mapView.userInteractionEnabled = YES;
    _mapView.multipleTouchEnabled = YES;
    
    // Attach gesture recognizers:
    [_mapView addGestureRecognizer:_grZoom];
    [_mapView addGestureRecognizer:_grMove];
    [_mapView addGestureRecognizer:_grRotate];
    [_mapView addGestureRecognizer:_grZoomIn];
    [_mapView addGestureRecognizer:_grZoomOut];
    [_mapView addGestureRecognizer:_grZoomDoubleTap];
    [_mapView addGestureRecognizer:_grElevation];
    [_mapView addGestureRecognizer:_grSymbolContextMenu];
    [_mapView addGestureRecognizer:_grPointContextMenu];

    if ([OAUtilities isiOSAppOnMac])
        [_mapView addGestureRecognizer:_grMouseWheelScroll];
}

- (void) applicationWillResignActive:(UIApplication*)application
{
    if (self.mapViewLoaded && !UIApplication.sharedApplication.isCarPlayConnected)
    {
        // Suspend rendering
        [_mapView suspendRendering];
    }
}

- (void) applicationDidEnterBackground:(UIApplication*)application
{
    [[NSUserDefaults standardUserDefaults] setObject:[NSDate date] forKey:kLastMapUsedTime];
    [[NSUserDefaults standardUserDefaults] synchronize];

    if (self.mapViewLoaded && !UIApplication.sharedApplication.isCarPlayConnected)
    {
        // Suspend rendering
        [_mapView suspendRendering];
    }
}

- (void) applicationWillEnterForeground:(UIApplication*)application
{
    if (self.mapViewLoaded && !UIApplication.sharedApplication.isCarPlayConnected)
    {
        // Resume rendering
        [_mapView resumeRendering];
    }
}

- (void) applicationDidBecomeActive:(UIApplication*)application
{
    NSDate *lastMapUsedDate = [[NSUserDefaults standardUserDefaults] objectForKey:kLastMapUsedTime];
    if (lastMapUsedDate)
        if ([[NSDate date] timeIntervalSinceDate:lastMapUsedDate] > kInactiveHoursResetLocation * 60.0 * 60.0) {
            if (_app.mapMode == OAMapModeFree)
                _app.mapMode = OAMapModePositionTrack;
        }
    
    [[NSUserDefaults standardUserDefaults] setObject:[NSDate date] forKey:kLastMapUsedTime];
}

- (void) onApplicationDestroyed
{
    if (self.mapViewLoaded)
    {
        self.mapViewLoaded = NO;
        [_mapLayers destroyLayers];
        [_mapView suspendSymbolsUpdate];
        [_mapView releaseContext:YES];
        [_mapView removeFromSuperview];
        _mapView = nil;
    }
}

- (void) showProgressHUD
{
    if (UIApplication.sharedApplication.isCarPlayConnected)
        return;
    
    dispatch_async(dispatch_get_main_queue(), ^{
        BOOL wasVisible = NO;
        if (_progressHUD)
        {
            wasVisible = YES;
            [_progressHUD hide:NO];
        }
        UIView *topView = [UIApplication sharedApplication].mainWindow;
        _progressHUD = [[MBProgressHUD alloc] initWithView:topView];
        _progressHUD.minShowTime = .5f;
        _progressHUD.removeFromSuperViewOnHide = YES;
        [topView addSubview:_progressHUD];
        
        [_progressHUD show:!wasVisible];
    });
}

- (void) showProgressHUDWithMessage:(NSString *)message
{
    dispatch_async(dispatch_get_main_queue(), ^{
        BOOL wasVisible = NO;
        if (_progressHUD)
        {
            wasVisible = YES;
            [_progressHUD hide:NO];
        }
        UIView *topView = [UIApplication sharedApplication].mainWindow;
        _progressHUD = [[MBProgressHUD alloc] initWithView:topView];
        _progressHUD.minShowTime = 1.0f;
        _progressHUD.labelText = message;
        _progressHUD.removeFromSuperViewOnHide = YES;
        [topView addSubview:_progressHUD];
        
        [_progressHUD show:!wasVisible];
    });
}

- (void) hideProgressHUD
{
    dispatch_async(dispatch_get_main_queue(), ^{
        if (_progressHUD)
        {
            [_progressHUD hide:YES];
            _progressHUD = nil;
        }
    });
}

- (CLLocation *) getMapLocation
{
    OsmAnd::PointI target31 = _mapView.target31;
    OsmAnd::PointI fixedPixel = _mapView.fixedPixel;

	if (target31 == _cachedTarget31 && fixedPixel == _cachedFixedPixel && _cachedMapLocation)
    {
        return _cachedMapLocation;
    }
    else
    {
        _cachedTarget31 = target31;
        _cachedFixedPixel = fixedPixel;

        auto centerPixel = _mapView.getCenterPixel;
        OsmAnd::PointI elevated31 = [OANativeUtilities get31FromElevatedPixel:centerPixel];
        OsmAnd::LatLon latLon = OsmAnd::Utilities::convert31ToLatLon(elevated31);
        CLLocation *mapLocation = [[CLLocation alloc] initWithLatitude:latLon.latitude longitude:latLon.longitude];
        _cachedMapLocation = mapLocation;
        return mapLocation;
    }
}

- (CLLocation *) getLatLonFromElevatedPixel:(CGFloat)x y:(CGFloat)y
{
    return [self getLatLonFromElevatedPixel: OsmAnd::PointI(x, y)];
}

- (CLLocation *) getLatLonFromElevatedPixel:(OsmAnd::PointI)pixel
{
    OsmAnd::PointI elevated31 = [OANativeUtilities get31FromElevatedPixel:pixel];
    OsmAnd::LatLon latLon = OsmAnd::Utilities::convert31ToLatLon(elevated31);
    return [[CLLocation alloc] initWithLatitude:latLon.latitude longitude:latLon.longitude];
}

- (float) getMapZoom
{
    return _mapView.zoom;
}

- (float)getMap3DModeElevationAngle
{
    return _map3DModeElevationAngle;
}

- (void)setViewportScaleX:(double)x y:(double)y
{
    [self setViewportScaleX:x];
    [self setViewportScaleY:y];
}

- (double)viewportXScale
{
    return _mapView.viewportXScale;
}

- (void)setViewportXScale:(double)viewportXScale
{
    [self setViewportScaleX:viewportXScale];
}

- (double)viewportYScale
{
    return _mapView.viewportYScale;
}

- (void)setViewportYScale:(double)viewportYScale
{
    [self setViewportScaleY:viewportYScale];
}

- (void)setViewportScaleX:(double)x
{
    if (_mapView.viewportXScale != x && !UIApplication.sharedApplication.isAnyCarPlaySceneActive)
        _mapView.viewportXScale = x;
}

- (void)setViewportScaleY:(double)y
{
    if (_mapView.viewportYScale != y && !UIApplication.sharedApplication.isAnyCarPlaySceneActive)
        _mapView.viewportYScale = y;
}

- (void)setViewportForCarPlayScaleX:(double)x y:(double)y
{
    [self setViewportForCarPlayScaleX:x];
    [self setViewportForCarPlayScaleY:y];
}

- (void)setViewportForCarPlayScaleX:(double)x
{
    if (_mapView.viewportXScale != x && UIApplication.sharedApplication.isAnyCarPlaySceneActive)
        _mapView.viewportXScale = x;
}

- (void)setViewportForCarPlayScaleY:(double)y
{
    if (_mapView.viewportYScale != y && UIApplication.sharedApplication.isAnyCarPlaySceneActive)
        _mapView.viewportYScale = y;
}

- (void) setMapPosition:(int)mapPosition
{
    _mapPosition = mapPosition;
    [self setViewportScaleY:mapPosition == BOTTOM_CONSTANT ? kViewportBottomScale : kViewportScale];
}

- (float)azimuth
{
    return _mapView.azimuth;
}

- (void)hidePreviewMarker
{
    [_mapLayers.myPositionLayer hidePreviewMarker];
}

- (void)updatePreviewMarker:(CLLocation *)newLocation locationFactor:(float)locationFactor courseFactor:(float)courseFactor showBearing:(BOOL)showBearing
{
    [_mapLayers.myPositionLayer updatePreviewMarker:newLocation locationFactor:locationFactor courseFactor:courseFactor showBearing:showBearing];
}

- (void) setupMapArrowsLocation
{
    [self setupMapArrowsLocation:_centerLocationForMapArrows];
}

- (void) setupMapArrowsLocation:(CLLocationCoordinate2D)centerLocation
{
    OAAppSettings * settings = [OAAppSettings sharedManager];
    if (settings.settingMapArrows != MAP_ARROWS_MAP_CENTER)
    {
        settings.mapCenter = centerLocation;
        [settings setSettingMapArrows:MAP_ARROWS_MAP_CENTER];
        [_mapObservable notifyEventWithKey:nil];
    }
}

- (void) restoreMapArrowsLocation
{
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(setupMapArrowsLocation) object:nil];
    
    [[OAAppSettings sharedManager] setSettingMapArrows:MAP_ARROWS_LOCATION];
    [_mapObservable notifyEventWithKey:nil];
}

- (BOOL) gestureRecognizerShouldBegin:(UIGestureRecognizer *)gestureRecognizer
{
    if (!self.mapViewLoaded)
        return NO;
    
    if (gestureRecognizer == _grElevation)
    {
        // Elevation gesture recognizer requires 2 touch points
        if (gestureRecognizer.numberOfTouches != 2)
            return NO;

        // Calculate vertical distance between touches
        const auto touch1 = [gestureRecognizer locationOfTouch:0 inView:self.view];
        const auto touch2 = [gestureRecognizer locationOfTouch:1 inView:self.view];
        const auto verticalDistance = std::abs(touch1.y - touch2.y);

        // Ignore this touch if vertical distance is too large
        if (verticalDistance >= kElevationGestureMaxThreshold)
        {
            OALog(@"Elevation gesture ignored due to vertical distance %f", verticalDistance);
            return NO;
        }
    }
    // If user gesture should begin, stop all animations
    _mapView.mapAnimator->pause();
    _mapView.mapAnimator->cancelAllAnimations();

    if (gestureRecognizer != _grPointContextMenu)
    {
        [self postMapGestureAction];
    }
    
    return YES;
}

- (BOOL) gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldReceiveTouch:(UITouch *)touch
{
    if (gestureRecognizer == _grZoomOut && [[OAAppSettings sharedManager].showDistanceRuler get])
        return NO;
    if (gestureRecognizer == _grZoomDoubleTap)
        return touch.tapCount == 2;
    return YES;
}

- (BOOL) gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)otherGestureRecognizer
{
    // Elevation gesture recognizer should not be mixed with others
    if (gestureRecognizer == _grElevation &&
        (otherGestureRecognizer == _grMove || otherGestureRecognizer == _grRotate || otherGestureRecognizer == _grZoom || otherGestureRecognizer == _grZoomDoubleTap))
        return NO;
    if (gestureRecognizer == _grMove && otherGestureRecognizer == _grElevation)
        return NO;
    if (gestureRecognizer == _grRotate && otherGestureRecognizer == _grElevation)
        return NO;
    if (gestureRecognizer == _grZoom && otherGestureRecognizer == _grElevation)
        return NO;
    if (gestureRecognizer == _grZoomDoubleTap && otherGestureRecognizer == _grElevation)
        return NO;
    if (gestureRecognizer == _grZoom && otherGestureRecognizer == _grZoomDoubleTap)
        return NO;
    if (gestureRecognizer == _grZoomDoubleTap && otherGestureRecognizer == _grZoom)
        return NO;
    
    if (gestureRecognizer == _grPointContextMenu && otherGestureRecognizer == _grSymbolContextMenu)
        return NO;
    if (gestureRecognizer == _grSymbolContextMenu && otherGestureRecognizer == _grPointContextMenu)
        return NO;
    if (gestureRecognizer == _grSymbolContextMenu && otherGestureRecognizer == _grZoomIn)
        return NO;
    if (gestureRecognizer == _grZoomIn && otherGestureRecognizer == _grSymbolContextMenu)
        return NO;
    
    if (gestureRecognizer == _grPointContextMenu && otherGestureRecognizer == _grZoomDoubleTap)
        return NO;
    if (gestureRecognizer == _grSymbolContextMenu && otherGestureRecognizer == _grZoomDoubleTap)
        return NO;
    if (gestureRecognizer == _grMove && otherGestureRecognizer == _grZoomDoubleTap)
        return NO;
    if (gestureRecognizer == _grZoomDoubleTap && otherGestureRecognizer == _grMove)
        return NO;
    
    return YES;
}

- (OATouchLocation *) acquireMapTouchLocation:(CGPoint)touchPoint
{
    OATouchLocation *loc = [[OATouchLocation alloc] init];
    OsmAnd::PointI touchLocation31 = _mapView.getTarget;
    float height = [_mapView getHeightAndLocationFromElevatedPoint:OsmAnd::PointI((int)touchPoint.x, (int)touchPoint.y) location31:&touchLocation31];
    loc.touchLocation31 = [OANativeUtilities convertFromPointI:touchLocation31];
    loc.touchLocationHeight = height > kMinAltitudeValue ? height : 0.0f;
    return loc;
}

- (CGPoint)getTouchPoint:(UIGestureRecognizer *)recognizer touchIndex:(NSUInteger)touchIndex
{
    if ([OAUtilities isiOSAppOnMac])
    {
        if ([recognizer isKindOfClass:[UIPinchGestureRecognizer class]])
        {
            UIPinchGestureRecognizer *pinchRecognizer = (UIPinchGestureRecognizer *)recognizer;
            CGPoint cursorCenter = [pinchRecognizer locationInView:pinchRecognizer.view];
            CGFloat adjustedDistance = kDistanceBetweenFingers * pinchRecognizer.scale;
            
            if (touchIndex == 0)
            {
                return [self pointWithMapContentScaleFactor:CGPointMake(cursorCenter.x + adjustedDistance, cursorCenter.y)];
            }
            else if (touchIndex == 1)
            {
                return [self pointWithMapContentScaleFactor:CGPointMake(cursorCenter.x - adjustedDistance, cursorCenter.y)];
            }
        }
        else if ([recognizer isKindOfClass:[UIRotationGestureRecognizer class]])
        {
            UIRotationGestureRecognizer *rotationRecognizer = (UIRotationGestureRecognizer *)recognizer;
            CGPoint cursorCenter = [rotationRecognizer locationInView:rotationRecognizer.view];
            CGFloat rotation = [rotationRecognizer rotation];
            
            if (touchIndex == 0)
            {
                CGFloat simulateFingerPointX = cursorCenter.x + kDistanceBetweenFingers * cos(rotation);
                CGFloat simulateFingerPointY = cursorCenter.y + kDistanceBetweenFingers * sin(rotation);
                
                return [self pointWithMapContentScaleFactor:CGPointMake(simulateFingerPointX, simulateFingerPointY)];
            }
            else if (touchIndex == 1)
            {
                CGFloat simulateFingerPointX = cursorCenter.x + kDistanceBetweenFingers * (-1 * cos(rotation));
                CGFloat simulateFingerPointY = cursorCenter.y + kDistanceBetweenFingers * (-1 * sin(rotation));
                
                return [self pointWithMapContentScaleFactor:CGPointMake(simulateFingerPointX, simulateFingerPointY)];
            }
        }
        else
        {
            if (touchIndex >= 0 && touchIndex < recognizer.numberOfTouches)
            {
                return [self pointWithMapContentScaleFactor:[recognizer locationOfTouch:touchIndex inView:self.view]];
            }
        }
    }
    else
    {
        if (touchIndex >= 0 && touchIndex < recognizer.numberOfTouches)
        {
            return [self pointWithMapContentScaleFactor:[recognizer locationOfTouch:touchIndex inView:self.view]];
        }
    }
    return CGPointZero;
}

- (CGPoint)pointWithMapContentScaleFactor:(CGPoint)point
{
    point.x *= _mapView.contentScaleFactor;
    point.y *= _mapView.contentScaleFactor;
    return point;
}

- (BOOL) isTargetChanged
{
    return _targetChanged;
}

- (BOOL) isLastMultiGesture
{
    NSInteger activeGestures = (_movingByGesture ? 1 : 0)
        + (_zoomingByGesture ? 1 : 0)
        + (_rotatingByGesture ? 1 : 0)
        + (_zoomingByTapGesture ? 1 : 0);
    return activeGestures == 1;
}

- (BOOL)isGestureRecognizerActive:(UIGestureRecognizer *)recognizer
{
    return recognizer.state == UIGestureRecognizerStateBegan
        || recognizer.state == UIGestureRecognizerStateChanged
        || recognizer.state == UIGestureRecognizerStateEnded;
}

- (BOOL)isMapGestureInProgress
{
    return _movingByGesture
        || _zoomingByGesture
        || _rotatingByGesture
        || _zoomingByTapGesture
        || [self isGestureRecognizerActive:_grMove]
        || [self isGestureRecognizerActive:_grZoom]
        || [self isGestureRecognizerActive:_grRotate]
        || [self isGestureRecognizerActive:_grZoomDoubleTap]
        || [self isGestureRecognizerActive:_grElevation];
}

- (void) storeTargetPosition:(UIGestureRecognizer *)recognizer scheduleRestore:(BOOL)scheduleRestore
{
    if (![self isTargetChanged])
    {
        _targetChanged = YES;
        _targetChangedFrameId = _mapView.getFrameId;
        _pendingTargetRestore = scheduleRestore;

        // Remember last target position before it is changed with map gesture
        _targetPixel = _mapView.getTargetScreenPosition;
    }
    if (recognizer)
    	[self reacquireMapTouchLocations:recognizer];
}

- (void) restorePreviousTarget
{
    if ([self isTargetChanged] && ([self isLastMultiGesture] || (_pendingTargetRestore && _mapView.getFrameId - _targetChangedFrameId > 5)))
    {
        _targetChanged = NO;
        _targetChangedFrameId = 0;
        _pendingTargetRestore = NO;

        // Restore previous target screen position after map gesture
        [_mapView resetMapTargetPixelCoordinates:_targetPixel];
    }
}

- (void) reacquireMapTouchLocations:(UIGestureRecognizer *)recognizer
{
    if (recognizer == _grMove)
        [_moveTouchLocations removeAllObjects];
    else if (recognizer == _grZoom)
        [_zoomTouchLocations removeAllObjects];
    else if (recognizer == _grRotate)
        [_rotateTouchLocations removeAllObjects];

    CGPoint firstPoint = [self getTouchPoint:recognizer touchIndex:0];
    if (!CGPointEqualToPoint(firstPoint, CGPointZero))
    {
        OATouchLocation *firstTouch = [self acquireMapTouchLocation:firstPoint];
        if (recognizer == _grMove)
        	[_moveTouchLocations addObject:firstTouch];
        else if (recognizer == _grZoom)
            [_zoomTouchLocations addObject:firstTouch];
        else if (recognizer == _grRotate)
            [_rotateTouchLocations addObject:firstTouch];
    }
    CGPoint secondPoint = [self getTouchPoint:recognizer touchIndex:1];
    if (!CGPointEqualToPoint(secondPoint, CGPointZero))
    {
        OATouchLocation *secondTouch = [self acquireMapTouchLocation:secondPoint];
        if (recognizer == _grMove)
            [_moveTouchLocations addObject:secondTouch];
        else if (recognizer == _grZoom)
            [_zoomTouchLocations addObject:secondTouch];
        else if (recognizer == _grRotate)
            [_rotateTouchLocations addObject:secondTouch];
    }
}

- (void) moveGestureDetected:(UIPanGestureRecognizer *)recognizer
{
    // Ignore gesture if we have no view
    if (!self.mapViewLoaded)
        return;
    
    self.sidePanelController.recognizesPanGesture = NO;

    if (recognizer.state == UIGestureRecognizerStateBegan && recognizer.numberOfTouches > 0)
    {
        [self storeTargetPosition:recognizer scheduleRestore:NO];

        if (_moveTouchLocations.count > 0)
        {
            OATouchLocation *firstTouch = _moveTouchLocations[0];
            double lon = OsmAnd::Utilities::get31LongitudeX(firstTouch.touchLocation31.x);
            double lat = OsmAnd::Utilities::get31LatitudeY(firstTouch.touchLocation31.y);
            _centerLocationForMapArrows = CLLocationCoordinate2DMake(lat, lon);
            [self performSelector:@selector(setupMapArrowsLocation) withObject:nil afterDelay:1.0];
        }

        // Suspend symbols update
        while (![_mapView suspendSymbolsUpdate]);

        return;
    }

    if (recognizer.state == UIGestureRecognizerStateChanged)
    {
        if (_moveTouchLocations.count != recognizer.numberOfTouches)
            [self reacquireMapTouchLocations:recognizer];

        CGPoint firstPoint = [self getTouchPoint:recognizer touchIndex:0];
        if (!CGPointEqualToPoint(firstPoint, CGPointZero) && _moveTouchLocations.count > 0 && !_rotatingByGesture && !_zoomingByGesture)
        {
            _app.mapMode = OAMapModeFree;
            [[OAMapViewTrackingUtilities instance] checkMapLinkedToLocation];
            OATouchLocation *firstTouch = _moveTouchLocations[0];
            OsmAnd::PointI touchLocation31 = [OANativeUtilities convertFromPoint31:firstTouch.touchLocation31];
            [_mapView setMapTarget:OsmAnd::PointI((int)firstPoint.x, (int)firstPoint.y) location31:touchLocation31];
        }
    }

    if (recognizer.state == UIGestureRecognizerStateEnded ||
        recognizer.state == UIGestureRecognizerStateCancelled)
    {
        [self restorePreviousTarget];
        [self restoreMapArrowsLocation];

        [_moveTouchLocations removeAllObjects];
        _movingByGesture = NO;

        // Resume symbols update
        if (!_rotatingByGesture && !_zoomingByGesture && !_zoomingByTapGesture && !_movingByGesture)
            while (![_mapView resumeSymbolsUpdate]);
    }
    else
    {
        _movingByGesture = YES;
    }

    if (recognizer.state == UIGestureRecognizerStateEnded)
    {
        // Obtain velocity from recognizer
        CGPoint screenVelocity = [recognizer velocityInView:self.view];

        if (screenVelocity.x > 0)
            screenVelocity.x = MIN(screenVelocity.x, kTargetMoveVelocityLimit);
        else
            screenVelocity.x = MAX(screenVelocity.x, -kTargetMoveVelocityLimit);
        
        if (screenVelocity.y > 0)
            screenVelocity.y = MIN(screenVelocity.y, kTargetMoveVelocityLimit);
        else
            screenVelocity.y = MAX(screenVelocity.y, -kTargetMoveVelocityLimit);
        
        screenVelocity.x *= _mapView.contentScaleFactor;
        screenVelocity.y *= _mapView.contentScaleFactor;

        // Take into account current azimuth and reproject to map space (points)
        const float angle = qDegreesToRadians(_mapView.azimuth);
        const float cosAngle = cosf(angle);
        const float sinAngle = sinf(angle);

        // Taking into account current zoom, get how many 31-coordinates there are in 1 point
        const uint32_t tileSize31 = (1u << (31 - _mapView.zoomLevel));
        const double scale31 = static_cast<double>(tileSize31) / _mapView.tileSizeOnScreenInPixels;

        CGPoint velocityInMapSpace;
        velocityInMapSpace.x = screenVelocity.x * cosAngle - screenVelocity.y * sinAngle;
        velocityInMapSpace.y = screenVelocity.x * sinAngle + screenVelocity.y * cosAngle;
        
        // Rescale speed to 31 coordinates
        OsmAnd::PointD velocity;
        velocity.x = -velocityInMapSpace.x * scale31;
        velocity.y = -velocityInMapSpace.y * scale31;

        _mapView.mapAnimator->animateFlatTargetWith(velocity, OsmAnd::PointD(kTargetMoveDeceleration * scale31, kTargetMoveDeceleration * scale31), kUserInteractionAnimationKey);
        _mapView.mapAnimator->resume();
    }
}

- (void) carPlayMoveGestureDetected:(UIGestureRecognizerState)state
                    numberOfTouches:(NSInteger)numberOfTouches
                        translation:(CGPoint)translation
                           velocity:(CGPoint)screenVelocity
{
    // Ignore gesture if we have no view
    if (!self.mapViewLoaded)
        return;

    if (state == UIGestureRecognizerStateBegan && numberOfTouches > 0)
    {
        [self storeTargetPosition:nil scheduleRestore:NO];

        CGPoint touchPoint = CGPointMake(_targetPixel.x, _targetPixel.y);
        _carPlayScreenPoint = _targetPixel;
        _carPlayMapTouchLocation = [self acquireMapTouchLocation:touchPoint];

        // Suspend symbols update
        while (![_mapView suspendSymbolsUpdate]);

        return;
    }

    if (state == UIGestureRecognizerStateChanged && _carPlayMapTouchLocation)
    {
        _app.mapMode = OAMapModeFree;
        [[OAMapViewTrackingUtilities instance] checkMapLinkedToLocation];
        _carPlayScreenPoint = OsmAnd::PointI(_carPlayScreenPoint.x + translation.x * _mapView.contentScaleFactor, _carPlayScreenPoint.y + translation.y * _mapView.contentScaleFactor);
        auto touchLocation31 = [OANativeUtilities convertFromPoint31:_carPlayMapTouchLocation.touchLocation31];
        [_mapView setMapTarget:_carPlayScreenPoint location31:touchLocation31];
    }

    if (state == UIGestureRecognizerStateEnded ||
        state == UIGestureRecognizerStateCancelled)
    {
        [self restorePreviousTarget];
        [self restoreMapArrowsLocation];
        _carPlayMapTouchLocation = nil;

        // Resume symbols update
        while (![_mapView resumeSymbolsUpdate]);
        _movingByGesture = NO;
    }
    else
    {
        _movingByGesture = YES;
    }

    if (state == UIGestureRecognizerStateEnded)
    {
        if (screenVelocity.x > 0)
            screenVelocity.x = MIN(screenVelocity.x, kTargetMoveVelocityLimit);
        else
            screenVelocity.x = MAX(screenVelocity.x, -kTargetMoveVelocityLimit);
        
        if (screenVelocity.y > 0)
            screenVelocity.y = MIN(screenVelocity.y, kTargetMoveVelocityLimit);
        else
            screenVelocity.y = MAX(screenVelocity.y, -kTargetMoveVelocityLimit);
        
        screenVelocity.x *= _mapView.contentScaleFactor;
        screenVelocity.y *= _mapView.contentScaleFactor;

        // Take into account current azimuth and reproject to map space (points)
        const float angle = qDegreesToRadians(_mapView.azimuth);
        const float cosAngle = cosf(angle);
        const float sinAngle = sinf(angle);
        // Taking into account current zoom, get how many 31-coordinates there are in 1 point
        const uint32_t tileSize31 = (1u << (31 - _mapView.zoomLevel));
        const double scale31 = static_cast<double>(tileSize31) / _mapView.tileSizeOnScreenInPixels;

        // Take into account current azimuth and reproject to map space (points)
        CGPoint velocityInMapSpace;
        velocityInMapSpace.x = screenVelocity.x * cosAngle - screenVelocity.y * sinAngle;
        velocityInMapSpace.y = screenVelocity.x * sinAngle + screenVelocity.y * cosAngle;
        
        // Rescale speed to 31 coordinates
        OsmAnd::PointD velocity;
        velocity.x = -velocityInMapSpace.x * scale31;
        velocity.y = -velocityInMapSpace.y * scale31;
        
        _mapView.mapAnimator->animateFlatTargetWith(velocity, OsmAnd::PointD(kTargetMoveDeceleration * scale31, kTargetMoveDeceleration * scale31), kUserInteractionAnimationKey);
        _mapView.mapAnimator->resume();
    }
}

- (void) zoomAndRotateGestureDetected:(UIGestureRecognizer *)recognizer
{
    // Ignore gesture if we have no view
    if (!self.mapViewLoaded)
        return;

    UIPinchGestureRecognizer *pinchRecognizer = [recognizer isKindOfClass:UIPinchGestureRecognizer.class] ? (UIPinchGestureRecognizer *) recognizer : nil;
    UIRotationGestureRecognizer *rotationRecognizer = [recognizer isKindOfClass:UIRotationGestureRecognizer.class] ? (UIRotationGestureRecognizer *) recognizer : nil;
    UIPanGestureRecognizer *panRecognizer = [recognizer isKindOfClass:UIPanGestureRecognizer.class] ? (UIPanGestureRecognizer *) recognizer : nil;

    if (_rotationAnd3DViewDisabled && rotationRecognizer)
        return;

    if (rotationRecognizer && [[OAAppSettings sharedManager].rotateMap get] == ROTATE_MAP_NONE)
        return;

    // If gesture has just began, just capture current zoom
    if (recognizer.state == UIGestureRecognizerStateBegan)
    {
        [self storeTargetPosition:recognizer scheduleRestore:NO];

        // Suspend symbols update
        while (![_mapView suspendSymbolsUpdate]);

        _startZoom = _mapView.zoom;
        _startAzimuth = _mapView.azimuth;

        if (panRecognizer)
        {
            _initialZoomLevelDuringGesture = _mapView.zoom;
            _initialZoomTapPointY = [panRecognizer locationInView:recognizer.view].y;

            CGPoint touchPoint = [self getTouchPoint:recognizer touchIndex:0];
            OATouchLocation *touchLocation = [self acquireMapTouchLocation:touchPoint];
            OsmAnd::PointI touchLocation31 = [OANativeUtilities convertFromPoint31:touchLocation.touchLocation31];
            [_mapView setMapTarget:OsmAnd::PointI((int)touchPoint.x, (int)touchPoint.y) location31:touchLocation31];
        }

        return;
    }

    // If gesture has been cancelled or failed, restore previous zoom
    if (recognizer.state == UIGestureRecognizerStateFailed || recognizer.state == UIGestureRecognizerStateCancelled)
    {
        [self restorePreviousTarget];
        [self restoreMapArrowsLocation];

        if (rotationRecognizer)
        {
            [_rotateTouchLocations removeAllObjects];
            _rotatingByGesture = NO;
        }
        else if (pinchRecognizer)
        {
            [_zoomTouchLocations removeAllObjects];
            _zoomingByGesture = NO;
        }
        else if (panRecognizer)
        {
            _zoomingByTapGesture = NO;
        }

        _startZooming = NO;
        _startRotating = NO;

        // Resume symbols update
        if (!_rotatingByGesture && !_zoomingByGesture && !_zoomingByTapGesture && !_movingByGesture)
            while (![_mapView resumeSymbolsUpdate]);

        return;
    }

    if (recognizer.state == UIGestureRecognizerStateChanged)
    {
        if (pinchRecognizer || rotationRecognizer)
        {
            NSArray<OATouchLocation *> *touchLocations = [NSArray arrayWithArray:pinchRecognizer ? _zoomTouchLocations : _rotateTouchLocations];
            if (touchLocations.count != recognizer.numberOfTouches && ![OAUtilities isiOSAppOnMac])
            {
                [self reacquireMapTouchLocations:recognizer];
                touchLocations = [NSArray arrayWithArray:pinchRecognizer ? _zoomTouchLocations : _rotateTouchLocations];
            }
            CGPoint firstTouchPoint = [self getTouchPoint:recognizer touchIndex:0];
            CGPoint secondTouchPoint = [self getTouchPoint:recognizer touchIndex:1];
            if (!CGPointEqualToPoint(firstTouchPoint, CGPointZero) && CGPointEqualToPoint(secondTouchPoint, CGPointZero) && touchLocations.count > 0)
            {
                OsmAnd::PointI firstTouchLocation31 = [OANativeUtilities convertFromPoint31:touchLocations[0].touchLocation31];
                [_mapView setMapTarget:OsmAnd::PointI((int)firstTouchPoint.x, (int)firstTouchPoint.y) location31:firstTouchLocation31];
            }
            if (!CGPointEqualToPoint(firstTouchPoint, CGPointZero) && !CGPointEqualToPoint(secondTouchPoint, CGPointZero) && touchLocations.count >= 2)
            {
                OsmAnd::PointI firstTouchLocation31 = [OANativeUtilities convertFromPoint31:touchLocations[0].touchLocation31];
                float firstTouchLocationHeight = touchLocations[0].touchLocationHeight;
                OsmAnd::PointI secondTouchLocation31 = [OANativeUtilities convertFromPoint31:touchLocations[1].touchLocation31];
                float secondTouchLocationHeight = touchLocations[1].touchLocationHeight;

                [_mapView setMapTarget:OsmAnd::PointI((int)firstTouchPoint.x, (int)firstTouchPoint.y) location31:firstTouchLocation31];

                OsmAnd::PointI firstPosition((int)firstTouchPoint.x, (int)firstTouchPoint.y);
                OsmAnd::PointI secondPosition((int)secondTouchPoint.x, (int)secondTouchPoint.y);
                OsmAnd::PointD zoomAndRotation;
                if ([_mapView getZoomAndRotationAfterPinch:firstTouchLocation31 firstHeight:firstTouchLocationHeight firstPoint:firstPosition secondLocation31:secondTouchLocation31 secondHeight:secondTouchLocationHeight secondPoint:secondPosition zoomAndRotate:&zoomAndRotation])
                {
                    auto zoom = zoomAndRotation.x;
                    auto angle = zoomAndRotation.y;
                    if (!isnan(zoom) && !isnan(angle))
                    {
                        _app.mapMode = OAMapModeFree;
                        [[OAMapViewTrackingUtilities instance] checkMapLinkedToLocation];

                        OAZoom *zoomObject = [[OAZoom alloc] initWitZoom:_mapView.zoom minZoom:_mapView.minZoom maxZoom:_mapView.maxZoom];
                        float nextZoomStep = [zoomObject getValidZoomStep:zoom];
                        zoom = nextZoomStep;
                        
                        float newZoom = _mapView.zoom + (float)zoom;
                        float newAzimuth = _mapView.azimuth + (float)angle;
                        if (pinchRecognizer)
                        {
                            if (ABS(_startZoom - newZoom) <= ZONE_0_ZOOM_THRESHOLD && !_startZooming)
                                zoom = 0; // keep only rotating
                            else
                                _startZooming = YES;

                            if (_startZooming && zoom != 0)
                                _mapView.flatZoom = qBound(_mapView.minZoom, _mapView.flatZoom + (float)zoom, _mapView.maxZoom);
                            
                            [OAMapViewTrackingUtilities.instance setZoomTime:[[NSDate now] timeIntervalSince1970]];
                        }
                        else
                        {
                            if ([self isAngleOverThreshold:ABS(_startAzimuth - newAzimuth) deltaZoom:ABS(_startZoom - newZoom)])
                                _startRotating = YES;
                            else
                                angle = 0;

                            if (_startRotating && angle != 0)
                            {
                                _mapView.azimuth += angle;
                                if ([[OAAppSettings sharedManager].rotateMap get] == ROTATE_MAP_MANUAL)
                                    [[OAAppSettings sharedManager].mapManuallyRotatingAngle set:_mapView.azimuth];
                            }
                        }
                    }
                }
            }
        }
        else if (panRecognizer)
        {
            _app.mapMode = OAMapModeFree;
            [[OAMapViewTrackingUtilities instance] checkMapLinkedToLocation];
            // Change zoom
            CGFloat gestureScale = ([panRecognizer locationInView:recognizer.view].y * _mapView.contentScaleFactor) / (_initialZoomTapPointY * _mapView.contentScaleFactor);
            CGFloat scale = 1 - gestureScale;
            if (gestureScale < 1 || scale < 0)
                scale = -scale * (kGestureZoomCoef / _mapView.contentScaleFactor);

            _mapView.zoom = qBound(_mapView.minZoom, (float)(_initialZoomLevelDuringGesture - scale), _mapView.maxZoom);
        }
    }

    if (recognizer.state == UIGestureRecognizerStateEnded ||
        recognizer.state == UIGestureRecognizerStateCancelled)
    {
        [self restorePreviousTarget];
        [self restoreMapArrowsLocation];

        if (rotationRecognizer)
        {
            [_rotateTouchLocations removeAllObjects];
            _rotatingByGesture = NO;
        }
        else if (pinchRecognizer)
        {
            [_zoomTouchLocations removeAllObjects];
            _zoomingByGesture = NO;
        }
        else if (panRecognizer)
        {
            _zoomingByTapGesture = NO;
        }

        _startZooming = NO;
        _startRotating = NO;

        // Resume symbols update
        if (!_rotatingByGesture && !_zoomingByGesture && !_zoomingByTapGesture && !_movingByGesture)
            while (![_mapView resumeSymbolsUpdate]);
    }
    else
    {
        if (rotationRecognizer)
            _rotatingByGesture = YES;
        else if (pinchRecognizer)
            _zoomingByGesture = YES;
        else if (panRecognizer)
            _zoomingByTapGesture = YES;
    }
    // If this is the end of gesture, get velocity for animation
    if (recognizer.state == UIGestureRecognizerStateEnded)
    {
//        CGFloat recognizerVelocity = pinchRecognizer ? pinchRecognizer.velocity : 0;
//        float velocity = qBound(-kZoomVelocityAbsLimit, (float)recognizerVelocity, kZoomVelocityAbsLimit);
//        if (velocity != 0)
//            _mapView.mapAnimator->animateZoomWith(velocity,
//                                                  kZoomDeceleration,
//                                                  kUserInteractionAnimationKey);
        _mapView.mapAnimator->resume();
        if (rotationRecognizer)
            [OAMapViewTrackingUtilities.instance setRotationNoneToManual];
    }

    if (rotationRecognizer)
    	_lastRotatingByGestureTime = [NSDate now];
}

- (BOOL) isAngleOverThreshold:(double)angle deltaZoom:(double)deltaZoom
{
    if (_startRotating)
        return YES;
    else if (!_startZooming)
        return ABS(angle) >= ZONE_0_ANGLE_THRESHOLD;
    else if (deltaZoom >= ZONE_2_ZOOM_THRESHOLD)
        return ABS(angle) >= ZONE_3_ANGLE_THRESHOLD;
    else if (deltaZoom >= ZONE_1_ZOOM_THRESHOLD)
        return ABS(angle) >= ZONE_2_ANGLE_THRESHOLD;
    else
        return ABS(angle) >= ZONE_1_ANGLE_THRESHOLD;
}

- (void) mouseWheelScrollGuestureDetected:(UIPanGestureRecognizer *)recognizer
{
    CGPoint delta = [recognizer translationInView:self.view];
    if (delta.y > 0)
        [self zoomInGestureDetected:(UITapGestureRecognizer*)recognizer];
    else if (delta.y < 0)
        [self zoomOutGestureDetected:(UITapGestureRecognizer*)recognizer];
}

- (void) zoomInGestureDetected:(UITapGestureRecognizer *)recognizer
{
    // Ignore gesture if we have no view
    if (!self.mapViewLoaded)
        return;
    
    // Handle gesture only when it is ended
    if (recognizer.state != UIGestureRecognizerStateEnded)
        return;

    if (_mapView.zoomLevel >= _mapView.maxZoom)
        return;

    // Get base zoom delta
    float zoomDelta = [self currentZoomInDelta];
       
    // Increate zoom by 1
    zoomDelta += 1.0f;
    
    _app.mapMode = OAMapModeFree;
    [[OAMapViewTrackingUtilities instance] checkMapLinkedToLocation];
    
    CGPoint centerPoint;
    if (recognizer.numberOfTouches > 0)
        centerPoint = [self getTouchPoint:recognizer touchIndex:0];
    else
        centerPoint = [recognizer locationInView:self.view]; // MouseWheelScroll

    OsmAnd::PointI centerLocation;
    [_mapView convert:centerPoint toLocation:&centerLocation];
    OsmAnd::PointI destLocation(_mapView.target31.x / 2.0 + centerLocation.x / 2.0, _mapView.target31.y / 2.0 + centerLocation.y / 2.0);

    // Zoom and move to target animation
    _mapView.mapAnimator->animateZoomToAndPan(_mapView.zoomLevel + zoomDelta,
                                              destLocation,
                                              kQuickAnimationTime,
                                              OsmAnd::MapAnimator::TimingFunction::Linear);
    
    // Launch animation
    _mapView.mapAnimator->resume();
}

- (void) zoomOutGestureDetected:(UITapGestureRecognizer *)recognizer
{
    // Ignore gesture if we have no view
    if (!self.mapViewLoaded)
        return;
    
    // Handle gesture only when it is ended
    if (recognizer.state != UIGestureRecognizerStateEnded)
        return;

    if (_mapView.zoomLevel <= _mapView.minZoom)
        return;

    // Get base zoom delta
    float zoomDelta = [self currentZoomOutDelta];

    // Put tap location to center of screen
    CGPoint centerPoint;
    if (recognizer.numberOfTouches > 0)
        centerPoint = [recognizer locationOfTouch:0 inView:self.view];
    else
        centerPoint = [recognizer locationInView:self.view]; // MouseWheelScroll

    if (recognizer.numberOfTouches > 0)
    {
        for (NSInteger touchIdx = 1; touchIdx < recognizer.numberOfTouches; touchIdx++)
        {
            CGPoint touchPoint = [recognizer locationOfTouch:touchIdx inView:self.view];

            centerPoint.x += touchPoint.x;
            centerPoint.y += touchPoint.y;
        }
        centerPoint.x /= recognizer.numberOfTouches;
        centerPoint.y /= recognizer.numberOfTouches;
    }

    centerPoint.x *= _mapView.contentScaleFactor;
    centerPoint.y *= _mapView.contentScaleFactor;

    OsmAnd::PointI centerLocation;
    [_mapView convert:centerPoint toLocation:&centerLocation];
    
    OsmAnd::PointI destLocation(centerLocation.x - 2 * (centerLocation.x - _mapView.target31.x), centerLocation.y - 2 * (centerLocation.y - _mapView.target31.y));
    
    _mapView.mapAnimator->animateTargetTo(destLocation,
                                      kQuickAnimationTime,
                                      OsmAnd::MapAnimator::TimingFunction::Victor_ReverseExponentialZoomOut,
                                      kUserInteractionAnimationKey);
    
    // Decrease zoom by 1
    zoomDelta -= 1.0f;
    _mapView.mapAnimator->animateZoomBy(zoomDelta,
                                    kQuickAnimationTime,
                                    OsmAnd::MapAnimator::TimingFunction::Linear,
                                    kUserInteractionAnimationKey);
    
    // Launch animation
    _mapView.mapAnimator->resume();
}

- (void) elevationGestureDetected:(UIPanGestureRecognizer *)recognizer
{
    // Ignore gesture if we have no view or if 3D view is disabled
    if (!self.mapViewLoaded || _rotationAnd3DViewDisabled)
        return;

    if (recognizer.state == UIGestureRecognizerStateBegan)
    {
        // Suspend symbols update
        while (![_mapView suspendSymbolsUpdate]);
    }
    
    CGPoint translation = [recognizer translationInView:self.view];
    CGFloat angleDelta = -translation.y / static_cast<CGFloat>(kElevationGesturePointsPerDegree);
    CGFloat angle = _mapView.elevationAngle;
    angle -= angleDelta;
    if (angle < kMinAllowedElevationAngle)
        angle = kMinAllowedElevationAngle;
    _mapView.elevationAngle = angle;
    _map3DModeElevationAngle = angle;
    [recognizer setTranslation:CGPointZero inView:self.view];

    if (recognizer.state == UIGestureRecognizerStateEnded ||
        recognizer.state == UIGestureRecognizerStateCancelled)
    {
        [self restoreMapArrowsLocation];
        // Resume symbols update
        while (![_mapView resumeSymbolsUpdate]);
    }
}

- (BOOL) simulateContextMenuPress:(UIGestureRecognizer *)recognizer
{
    return [self pointContextMenuGestureDetected:recognizer];
}

- (BOOL) pointContextMenuGestureDetected:(UIGestureRecognizer*)recognizer
{
    // Ignore gesture if we have no view
    if (!self.mapViewLoaded)
        return NO;

    BOOL longPress = [recognizer isKindOfClass:[UILongPressGestureRecognizer class]];

    // Get location of the gesture
    CGPoint touchPoint;
    if (!longPress && !CGPointEqualToPoint(_mapView.lastImmediateTouchPoint, CGPointZero))
    {
        touchPoint = _mapView.lastImmediateTouchPoint;
    }
    else
    {
        touchPoint = [recognizer locationOfTouch:0 inView:self.view];
    }
    
    touchPoint.x *= _mapView.contentScaleFactor;
    touchPoint.y *= _mapView.contentScaleFactor;
    OsmAnd::PointI touchLocation;
    [_mapView convert:touchPoint toLocation:&touchLocation];
    
    // Format location
    double lon = OsmAnd::Utilities::get31LongitudeX(touchLocation.x);
    double lat = OsmAnd::Utilities::get31LatitudeY(touchLocation.y);
    
    if (recognizer.state == UIGestureRecognizerStateBegan)
    {
        [self setupMapArrowsLocation:CLLocationCoordinate2DMake(lat, lon)];
    }

    if (recognizer.state == UIGestureRecognizerStateEnded ||
        recognizer.state == UIGestureRecognizerStateCancelled)
    {
        [self restoreMapArrowsLocation];
        // Resume symbols update
        while (![_mapView resumeSymbolsUpdate]);
    }
    
    BOOL accepted = longPress && recognizer.state == UIGestureRecognizerStateBegan;
    accepted |= !longPress && recognizer.state == UIGestureRecognizerStateEnded;
    if (accepted && ![self isMapGestureInProgress])
    {
        OAMapPanelViewController *mapPanel = [OARootViewController instance].mapPanel;
        OAFloatingButtonsHudViewController *quickAction = mapPanel.hudViewController.floatingButtonsController;
        [quickAction hideActionsSheetAnimated:nil];
        [mapPanel disablePlanRouteSearchContextMenuForMapGesture];
        if ([_mapLayers.contextMenuLayer showContextMenu:touchPoint showUnknownLocation:longPress forceHide:[recognizer isKindOfClass:UITapGestureRecognizer.class] && recognizer.numberOfTouches == 1])
            [mapPanel dismissSearch];
        
        // Handle route planning touch events
        [_mapLayers.routePlanningLayer onMapPointSelected:CLLocationCoordinate2DMake(lat, lon) longPress:longPress];
        return YES;
    }
    return NO;
}

- (id<OAMapRendererViewProtocol>) mapRendererView
{
    if (!self.mapViewLoaded)
        return nil;
    else
        return (OAMapRendererView*)self.view;
}

- (void) postMapGestureAction
{
    [[NSNotificationCenter defaultCenter] postNotificationName:kNotificationMapGestureAction
                                                        object:self
                                                      userInfo:nil];
}

@synthesize stateObservable = _stateObservable;
@synthesize settingsObservable = _settingsObservable;

@synthesize azimuthObservable = _azimuthObservable;
@synthesize mapSourceUpdatedObservable = _mapSourceUpdatedObservable;

@synthesize gpxTracksRefreshedObservable = _gpxTracksRefreshedObservable;

- (void) onMapRendererStateChanged:(id)observer withKey:(id)key
{
    if (!self.mapViewLoaded)
            return;

    switch ([key unsignedIntegerValue])
    {
        case OAMapRendererViewStateEntryAzimuth:
            [_azimuthObservable notifyEventWithKey:nil andValue:[NSNumber numberWithFloat:_mapView.azimuth]];
            _app.data.mapLastViewedState.azimuth = _mapView.azimuth;
            break;
        case OAMapRendererViewStateEntryZoom:
        {
            [_zoomObservable notifyEventWithKey:nil andValue:[NSNumber numberWithFloat:_mapView.zoom]];
            _app.data.mapLastViewedState.zoom = _mapView.zoom;
            break;
        }
        case OAMapRendererViewStateEntryElevationAngle:
        {
            _app.data.mapLastViewedState.elevationAngle = _mapView.elevationAngle;
            [_elevationAngleObservable notifyEventWithKey:nil andValue:[NSNumber numberWithFloat:_mapView.elevationAngle]];
            break;
        }
        case OAMapRendererViewStateEntryTarget:
        {
            OsmAnd::PointI newTarget31 = _mapView.target31;
            Point31 newTarget31_converted;
            newTarget31_converted.x = newTarget31.x;
            newTarget31_converted.y = newTarget31.y;
            _app.data.mapLastViewedState.target31 = newTarget31_converted;
            [_mapObservable notifyEventWithKey:nil ];
            break;
        }
        case OAMapRendererViewStateEntryMapLayers_Configuration:
        {
            [self updateSymbolsLayerProviderAlpha];
            [self updateRasterLayerProviderAlpha];
            break;
        }
    }

    [_stateObservable notifyEventWithKey:key];
}

- (void) onMapRendererSettingsChanged:(id)observer withKey:(id)key
{
    [_stateObservable notifyEventWithKey:key];
}

- (void) onMapRendererFramePrepared
{
    [_framePreparedObservable notifyEvent];
}

- (void) onDisplayLinkFrameRateChanged
{
    [self applyFrameRefreshRateLimit];
}

@synthesize zoomObservable = _zoomObservable;

@synthesize mapObservable = _mapObservable;

@synthesize elevationAngleObservable = _elevationAngleObservable;

- (float) currentZoomInDelta
{
    if (!self.mapViewLoaded)
        return 0.0f;

    const auto currentZoomAnimation = _mapView.mapAnimator->getCurrentAnimation(kUserInteractionAnimationKey,
                                                                            OsmAnd::MapAnimator::AnimatedValue::Zoom);
    if (currentZoomAnimation)
    {
        currentZoomAnimation->pause();

        bool ok = true;

        float deltaValue;
        ok = ok && currentZoomAnimation->obtainDeltaValueAsFloat(deltaValue);

        float initialValue;
        ok = ok && currentZoomAnimation->obtainInitialValueAsFloat(initialValue);

        float currentValue;
        ok = ok && currentZoomAnimation->obtainCurrentValueAsFloat(currentValue);

        currentZoomAnimation->resume();

        if (ok && deltaValue > 0.0f)
            return (initialValue + deltaValue) - currentValue;
    }

    return 0.0f;
}

- (BOOL) canZoomIn
{
    if (!self.mapViewLoaded)
        return NO;
    
    return (_mapView.zoom < _mapView.maxZoom);
}

- (void) zoomIn
{
    if (!self.mapViewLoaded)
        return;

    if (_mapView.zoomLevel >= _mapView.maxZoom)
        return;

    // Get base zoom delta
    float zoomDelta = [self currentZoomInDelta];
    
    while ([_mapView getSymbolsUpdateSuspended] < 0)
        [_mapView suspendSymbolsUpdate];
    
    [[OAMapViewTrackingUtilities instance] backToLocationWithConditions];

    // Animate zoom-in by +1
    zoomDelta += 1.0f;
    _mapView.mapAnimator->pause();
    
    [_mapView resetMapTarget];
    
    for (const auto &animation : _mapView.mapAnimator->getAllAnimations())
        if (animation->getAnimatedValue() == OsmAnd::Animator::AnimatedValue::Zoom)
            _mapView.mapAnimator->cancelAnimation(animation);
    
    _mapView.mapAnimator->cancelCurrentAnimation(kUserInteractionAnimationKey, OsmAnd::MapAnimator::AnimatedValue::Target);
    
    _mapView.mapAnimator->animateZoomBy(zoomDelta,
                                    kQuickAnimationTime,
                                    OsmAnd::MapAnimator::TimingFunction::Linear,
                                    kUserInteractionAnimationKey);

    _mapView.mapAnimator->resume();
}

- (BOOL) canZoomOut
{
    if (!self.mapViewLoaded)
        return NO;
    
    return (_mapView.zoom > _mapView.minZoom);
}

- (void) zoomOut
{
    if (!self.mapViewLoaded)
        return;

    if (_mapView.zoomLevel <= _mapView.minZoom)
        return;
    
    // Get base zoom delta
    float zoomDelta = [self currentZoomOutDelta];
    
    while ([_mapView getSymbolsUpdateSuspended] < 0)
        [_mapView suspendSymbolsUpdate];
    
    [[OAMapViewTrackingUtilities instance] backToLocationWithConditions];

    // Animate zoom-in by -1
    zoomDelta -= 1.0f;
    _mapView.mapAnimator->pause();
    
    [_mapView resetMapTarget];

    for (const auto &animation : _mapView.mapAnimator->getAllAnimations())
        if (animation->getAnimatedValue() == OsmAnd::Animator::AnimatedValue::Zoom)
            _mapView.mapAnimator->cancelAnimation(animation);
    
    _mapView.mapAnimator->cancelCurrentAnimation(kUserInteractionAnimationKey, OsmAnd::MapAnimator::AnimatedValue::Target);

    _mapView.mapAnimator->animateZoomBy(zoomDelta,
                                    kQuickAnimationTime,
                                    OsmAnd::MapAnimator::TimingFunction::Linear,
                                    kUserInteractionAnimationKey);
    _mapView.mapAnimator->resume();
    
}

- (void) zoomInAndAdjustTiltAngle
{
    [self changeZoomManually:1 adjustTiltAngle:[[OAMapViewTrackingUtilities instance] is3DMode]];
}

- (void) zoomOutAndAdjustTiltAngle
{
    [self changeZoomManually:-1 adjustTiltAngle:[[OAMapViewTrackingUtilities instance] is3DMode]];
}

- (void) changeZoomManually:(int)zoomStep
{
    [self changeZoomManually:NO];
}

- (void) changeZoomManually:(int)zoomStep adjustTiltAngle:(BOOL)adjustTiltAngle
{
    if (!self.mapViewLoaded)
        return;

    OAZoom *zoom = [[OAZoom alloc] initWitZoom:_mapView.zoom minZoom:_mapView.minZoom maxZoom:_mapView.maxZoom];
    int previousZoom = [zoom getBaseZoom];

    // Get base zoom delta
    float zoomDelta = [self currentZoomInDelta] + [self currentZoomOutDelta];
    float newZoomStep = zoomStep + zoomDelta;
    if (newZoomStep > 0 && ![zoom isZoomInAllowed])
    {
        [OAUtilities showToast:nil details:OALocalizedString(@"edit_tilesource_maxzoom") duration:4 inView:self.view];
        return;
    }
    else if (newZoomStep < 0 && ![zoom isZoomOutAllowed])
    {
        [OAUtilities showToast:nil details:OALocalizedString(@"edit_tilesource_minzoom") duration:4 inView:self.view];
        return;
    }
    [[OAMapViewTrackingUtilities instance] backToLocationWithConditions];

    float nextZoomStep = [zoom getValidZoomStep:newZoomStep];
    [zoom changeZoom:nextZoomStep];

    _mapView.mapAnimator->pause();
    
    [_mapView resetMapTarget];

    for (const auto &animation : _mapView.mapAnimator->getAllAnimations())
        if (animation->getAnimatedValue() == OsmAnd::Animator::AnimatedValue::Zoom)
            _mapView.mapAnimator->cancelAnimation(animation);
    
    _mapView.mapAnimator->cancelCurrentAnimation(kUserInteractionAnimationKey, OsmAnd::MapAnimator::AnimatedValue::Target);

    _mapView.mapAnimator->animateZoomBy(nextZoomStep,
                                        kQuickAnimationTime,
                                        OsmAnd::MapAnimator::TimingFunction::Linear,
                                        kUserInteractionAnimationKey);
    
    _mapView.mapAnimator->resume();
    
    if (adjustTiltAngle)
    {
        [self adjustTiltAngle:zoom previousZoom:previousZoom];
    }
}

- (void) adjustTiltAngle:(OAZoom *)zoom previousZoom:(int)previousZoom
{
    int baseZoom = [zoom getBaseZoom];
    if (baseZoom >= kMinZoomLevelToAjustCameraTilt && baseZoom <= kMaxZoomLimit)
    {
        float previousAngle = _mapView.elevationAngle;
        int angle = [self getAdjustedTiltAngle:baseZoom];
        if (baseZoom >= previousZoom || angle >= previousAngle)
        {
            [[OAMapViewTrackingUtilities instance] startTilting:angle timePeriod:kQuickAnimationTime];
        }
    }
}

- (int) getAdjustedTiltAngle:(int)baseZoom
{
    int angle = 90 - (baseZoom - 2) * 5;
    return MAX(kMinAllowedElevationAngle, MIN(angle, kDefaultElevationAngle));
}

- (void) animatedPanUp
{
    [self animatedMapPan:EOAMapPanDirectionUp];
}

- (void) animatedPanDown
{
    [self animatedMapPan:EOAMapPanDirectionDown];
}

- (void) animatedPanLeft
{
    [self animatedMapPan:EOAMapPanDirectionLeft];
}

- (void) animatedPanRight
{
    [self animatedMapPan:EOAMapPanDirectionRight];
}

- (void) animatedMapPan:(EOAMapPanDirection)panDirection
{
    // Get movement delta in points (not pixels, that is for retina and non-retina devices value is the same)
    CGPoint translation;
    CGFloat moveStep = 0.5;
    switch (panDirection) {
        case EOAMapPanDirectionUp:
        {
            translation = CGPointMake(0., self.view.center.y * moveStep);
            break;
        }
        case EOAMapPanDirectionDown:
        {
            translation = CGPointMake(0., -self.view.center.y * moveStep);
            break;
        }
        case EOAMapPanDirectionLeft:
        {
            translation = CGPointMake(self.view.center.x * moveStep, 0.);
            break;
        }
        case EOAMapPanDirectionRight:
        {
            translation = CGPointMake(-self.view.center.x * moveStep, 0.);
            break;
        }
        default:
        {
            return;
        }
    }
    
    translation.x *= self.mapView.contentScaleFactor;
    translation.y *= self.mapView.contentScaleFactor;
    
    const float angle = qDegreesToRadians(self.mapView.azimuth);
    const float cosAngle = cosf(angle);
    const float sinAngle = sinf(angle);
    CGPoint translationInMapSpace;
    translationInMapSpace.x = translation.x * cosAngle - translation.y * sinAngle;
    translationInMapSpace.y = translation.x * sinAngle + translation.y * cosAngle;
    
    // Taking into account current zoom, get how many 31-coordinates there are in 1 point
    const uint32_t tileSize31 = (1u << (31 - self.mapView.zoomLevel));
    const double scale31 = static_cast<double>(tileSize31) / self.mapView.tileSizeOnScreenInPixels;
    
    // Rescale movement to 31 coordinates
    OsmAnd::PointI target31 = self.mapView.target31;
    target31.x -= static_cast<int32_t>(round(translationInMapSpace.x * scale31));
    target31.y -= static_cast<int32_t>(round(translationInMapSpace.y * scale31));
    
    [self goToPosition:[OANativeUtilities convertFromPointI:target31] animated:YES];
}

- (void)cancelAllAnimations
{
    [_mapView cancelAllAnimations];
}

- (void)cancelAutoZoomAnimation
{
    if (self.mapViewLoaded)
        _mapView.mapAnimator->cancelCurrentAnimation(kLocationServicesAnimationKey, OsmAnd::MapAnimator::AnimatedValue::Zoom);
}

- (float) calculateMapRuler
{
    if (!self.mapViewLoaded)
        return 0.0f;

    if (self.currentZoomOutDelta != 0 || self.currentZoomInDelta != 0)
        return 0;

    return _mapView.currentPixelsToMetersScaleFactor ;
}

- (void) showContextPinMarker:(double)latitude longitude:(double)longitude animated:(BOOL)animated
{
    [_mapLayers.contextMenuLayer showContextPinMarker:latitude longitude:longitude animated:animated];
}

- (void) hideContextPinMarker
{
    [_mapLayers.contextMenuLayer hideContextPinMarker];
    [self hidePolygonHighlight];
}

- (void)add3DObjectColorAtLatitude:(double)latitude longitude:(double)longitude color:(int)color
{
    [self add3DObjectColor:OsmAnd::LatLon(latitude, longitude) color:color];
}

- (void)remove3DObjectColorAtLatitude:(double)latitude longitude:(double)longitude
{
    [self remove3DObjectColor:OsmAnd::LatLon(latitude, longitude)];
}

- (void)contextMenuDidShow:(id)targetObj
{
    for (OAMapLayer *layer in self.mapLayers.getLayers)
    {
        if ([layer conformsToProtocol:@protocol(OAContextMenuProvider)] &&
            [layer respondsToSelector:@selector(contextMenuDidShow:)])
        {
            id<OAContextMenuProvider> provider = (id<OAContextMenuProvider>)layer;
            [provider contextMenuDidShow:targetObj];
        }
    }
}

- (void)contextMenuDidHide
{
    for (OAMapLayer *layer in self.mapLayers.getLayers)
    {
        if ([layer conformsToProtocol:@protocol(OAContextMenuProvider)] &&
            [layer respondsToSelector:@selector(contextMenuDidHide)])
        {
            id<OAContextMenuProvider> provider = (id<OAContextMenuProvider>)layer;
            [provider contextMenuDidHide];
        }
    }
}

- (void) highlightRegion:(OAWorldRegion *)region
{
    [_mapLayers.downloadedRegionsLayer highlightRegion:region];
}
- (void) hidePolygonHighlight
{
    [_mapLayers.downloadedRegionsLayer hideRegionHighlight];
    [_mapLayers.contextMenuLayer hideRegionHighlight];
}

- (float) currentZoomOutDelta
{
    if (!self.mapViewLoaded || !_mapView || !_mapView.mapAnimator)
        return 0.0f;

    const auto currentZoomAnimation = _mapView.mapAnimator->getCurrentAnimation(kUserInteractionAnimationKey,
                                                                            OsmAnd::MapAnimator::AnimatedValue::Zoom);
    if (currentZoomAnimation)
    {
        currentZoomAnimation->pause();

        bool ok = true;

        float deltaValue;
        ok = ok && currentZoomAnimation->obtainDeltaValueAsFloat(deltaValue);

        float initialValue;
        ok = ok && currentZoomAnimation->obtainInitialValueAsFloat(initialValue);

        float currentValue;
        ok = ok && currentZoomAnimation->obtainCurrentValueAsFloat(currentValue);

        currentZoomAnimation->resume();

        if (ok && deltaValue < 0.0f)
            return (initialValue + deltaValue) - currentValue;
    }
    
    return 0.0f;
}

- (void)reloadMapSourceForDayNightModeChange
{
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self.mapViewLoaded || [self isMapHidden])
        {
            _mapSourceInvalidated = YES;
            return;
        }

        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
            [self updateCurrentMapSource];
        });
    });
}

- (void)reloadMapSourceIfNightModeChanged
{
    dispatch_async(_mapSourceUpdateQueue, ^{
        if (self.renderedNightMode != [OAAppSettings sharedManager].isCurrentMapNightMode)
            [self reloadMapSourceForDayNightModeChange];
    });
}

- (void)onDayNightModeChanged
{
    if (!UIApplication.sharedApplication.isAnyCarPlaySceneActive)
        [self reloadMapSourceForDayNightModeChange];
}

- (void)onCarPlayDayNightModeChanged
{
    [self reloadMapSourceForDayNightModeChange];
}

- (void) onAppModeChanged
{
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.mapRendererView)
            self.mapRendererView.elevationAngle = _app.data.mapLastViewedState.elevationAngle;
    });
}

- (void) onMapSettingsChanged
{
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self.mapViewLoaded || [self isMapHidden])
        {
            _mapSourceInvalidated = YES;
            return;
        }
        
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
            [self updateCurrentMapSource];
        });
    });
}

- (void) onUpdateGpxTracks
{
    // Every finished track load fires this, so a burst of N tracks used to queue N full rebuilds
    if (_gpxTracksRefreshScheduled.exchange(true))
        return;

    dispatch_async(dispatch_get_main_queue(), ^{
        // Cleared before the rebuild, so an update arriving during it still schedules the next one
        _gpxTracksRefreshScheduled.store(false);
        if (!self.mapViewLoaded)
        {
            _mapSourceInvalidated = YES;
            return;
        }
        
        [self refreshGpxTracks];
    });
}

- (void)onUpdateRecTrack:(id)observable withKey:(NSNumber *)fullRefresh
{
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self.mapViewLoaded)
        {
            _mapSourceInvalidated = YES;
            return;
        }

        BOOL showRecordingTrack = [OAAppSettings sharedManager].mapSettingShowRecordingTrack.get;
        if (fullRefresh && !fullRefresh.boolValue)
        {
            if (showRecordingTrack && _recTrackShowing && !_tempTrackShowing)
                [_mapLayers.gpxRecMapLayer refreshGpxTracks];
        }
        else if (showRecordingTrack)
        {
            [self showRecGpxTrack:YES];
        }
        else
        {
            [self hideRecGpxTrack];
        }
    });
}

- (void) onTrackRecordingChanged:(id)observable withKey:(id)key
{
    if (![OAAppSettings sharedManager].mapSettingShowRecordingTrack.get)
        return;
    
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self.mapViewLoaded)
        {
            _mapSourceInvalidated = YES;
            return;
        }
        
        if (!self.minimap)
        {
            [self showRecGpxTrack:key != nil];
        }
    });
}

- (void) onMapLayerChanged
{
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self.mapViewLoaded || _app.isInBackground || [self isMapHidden])
        {
            _mapSourceInvalidated = YES;
            return;
        }
        
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
            [self updateCurrentMapSource];
        });
    });
}

- (void) onLastMapSourceChanged
{
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self.mapViewLoaded || [self isMapHidden])
        {
            _mapSourceInvalidated = YES;
            return;
        }
        [_mapLayers.myPositionLayer updateMyLocationCourseProvider];
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
            [self updateCurrentMapSource];
        });
        [[OAMapViewTrackingUtilities instance] updateSettings];
    });
}

- (void) onLanguageSettingsChange
{
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self.mapViewLoaded || [self isMapHidden])
        {
            _mapSourceInvalidated = YES;
            return;
        }
        
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
            [self updateCurrentMapSource];
        });
    });
}

- (void) onLocalResourcesChanged:(const QList< QString >&)ids
{
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self.mapViewLoaded || [self isMapHidden])
        {
            _mapSourceInvalidated = YES;
            return;
        }
        
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
            [self updateCurrentMapSource];
        });
    });
}

- (void) onProfileSettingSet:(NSNotification *)notification
{
    NSSet<NSString *> *preferenceKeys = notification.userInfo[kPreferenceKeysUserInfoKey];
    if (preferenceKeys && [preferenceKeys containsObject:[OAAppSettings sharedManager].keepMapLabelsVisible.key])
        dispatch_async(dispatch_get_main_queue(), ^{
            [self updateSymbolsLayerProviderAlpha];
            [self updateRasterLayerProviderAlpha];
        });
}

- (void) refreshMap
{
    if (_app.locationServices.status == OALocationServicesStatusActive)
        [[OAMapViewTrackingUtilities instance] refreshLocation];
}

- (void)setSingleTapContextMenuGestureEnabled:(BOOL)enabled
{
    _grSymbolContextMenu.enabled = enabled;
}

- (void) disableRotationAnd3DView:(BOOL)disabled
{
    _rotationAnd3DViewDisabled = disabled;
}

- (void) resetViewAngle
{
    _mapView.elevationAngle = 90.;
    _map3DModeElevationAngle = _mapView.elevationAngle;
}

- (void)onMapZoomChanged:(id)observable withKey:(id)key andValue:(id)value
{
    id zoomValue = [value respondsToSelector:@selector(doubleValue)] ? value : nil;
    void (^updateLocaleIfNeeded)(void) = ^{
        if (!self.mapViewLoaded)
            return;

        NSInteger integerZoom = zoomValue ? (NSInteger)[zoomValue doubleValue] : (NSInteger)_mapView.zoom;
        if (_lastMapLocaleLanguageZoom == integerZoom)
            return;

        _lastMapLocaleLanguageZoom = integerZoom;
        [self runWithRenderSync:^{
            [self updateMapLocaleLanguage];
        }];
    };

    if ([NSThread isMainThread])
        updateLocaleIfNeeded();
    else
        dispatch_async(dispatch_get_main_queue(), updateLocaleIfNeeded);
}

- (BOOL)isBasemapZoom:(int)zoom
{
    return zoom < kDetailedMapZoom;
}

- (void)updateMapLocaleLanguage
{
    [self updateMapLocaleLanguageForEnvironment:_mapPresentationEnvironment zoom:static_cast<OsmAnd::ZoomLevel>((int)_mapView.zoom)];
}

- (void)updateMapLocaleLanguageForEnvironment:(const std::shared_ptr<OsmAnd::MapPresentationEnvironment>&)mapPresentationEnvironment
                                          zoom:(OsmAnd::ZoomLevel)zoom
{
    if (mapPresentationEnvironment != nullptr)
    {
        NSString *langId = [self isBasemapZoom:zoom] ? [OAUtilities currentLang] : [[OAAppSettings sharedManager].settingPrefMapLanguage get];
        if (![langId isEqualToString:mapPresentationEnvironment->getLocaleLanguageId().toNSString()])
        {
            mapPresentationEnvironment->setLocaleLanguageId(QString::fromNSString(langId));
        }

        OAAppSettings *settings = [OAAppSettings sharedManager];
        OsmAnd::MapPresentationEnvironment::LanguagePreference langPreferences = [self getLanguagePreference:settings.settingMapLanguage.get zoom:zoom];
        mapPresentationEnvironment->setLanguagePreference(langPreferences);
    }
}

- (OsmAnd::MapPresentationEnvironment::LanguagePreference)getLanguagePreference:(int)settingMapLanguage zoom:(int)zoom
{
    OsmAnd::MapPresentationEnvironment::LanguagePreference langPreferences = OsmAnd::MapPresentationEnvironment::LanguagePreference::NativeOnly;


    if ([self isBasemapZoom:zoom])
    {
        return OsmAnd::MapPresentationEnvironment::LanguagePreference::LocalizedOrNative;
    }

    switch (settingMapLanguage) {
        case 0:
            langPreferences = OsmAnd::MapPresentationEnvironment::LanguagePreference::NativeOnly;
            break;
        case 1:
            langPreferences = OsmAnd::MapPresentationEnvironment::LanguagePreference::LocalizedOrNative;
            break;
        case 2:
            langPreferences = OsmAnd::MapPresentationEnvironment::LanguagePreference::NativeAndLocalized;
            break;
        case 6:
            langPreferences = OsmAnd::MapPresentationEnvironment::LanguagePreference::LocalizedOrTransliterated;
            break;
        case 4:
            langPreferences = OsmAnd::MapPresentationEnvironment::LanguagePreference::LocalizedAndNative;
            break;
        case 5:
            langPreferences = OsmAnd::MapPresentationEnvironment::LanguagePreference::LocalizedOrTransliteratedAndNative;
            break;
        default:
            langPreferences = OsmAnd::MapPresentationEnvironment::LanguagePreference::NativeOnly;
            break;
    }
    
    return langPreferences;
}

static void applyRenderingClasses(NSDictionary<NSString *, NSArray<OAMapStyleRenderingClass *> *> *children,
                                  NSString *parent, BOOL parentEnabled, OAApplicationMode *mode,
                                  QHash<QString, QString>& values)
{
    for (OAMapStyleRenderingClass *item in children[parent])
    {
        const BOOL enabled = parentEnabled && [item isEnabledForMode:mode];
        values.insert(QString::fromNSString(item.name), enabled ? QStringLiteral("true") : QStringLiteral("false"));
        applyRenderingClasses(children, item.name, enabled, mode, values);
    }
}

- (void) updateCurrentMapSource
{
    if (!self.mapViewLoaded)
        return;

    if (dispatch_get_specific(&kMapSourceUpdateQueueKey) != &kMapSourceUpdateQueueKey)
    {
        dispatch_async(_mapSourceUpdateQueue, ^{
            [self updateCurrentMapSource];
        });
        return;
    }

    __block CGFloat displayDensityFactor = [UIScreen mainScreen].scale;
    __block OsmAnd::ZoomLevel zoomLevel = OsmAnd::InvalidZoomLevel;
    __block BOOL hasTempGpxTrack = NO;
    __block int elevationDataTileSize = 0;
    __block NSDictionary<NSString *, NSNumber *> *highlight3dObjects = nil;
    [self runWithRenderSync:^{
        displayDensityFactor = self.displayDensityFactor;
        zoomLevel = static_cast<OsmAnd::ZoomLevel>((int)_mapView.zoom);
        hasTempGpxTrack = _gpxFilePathTemp != nil;
        elevationDataTileSize = _mapView.elevationDataTileSize;
        highlight3dObjects = [_highlight3dObjects copy];
    }];

    if (!self.mapViewLoaded)
        return;

    OAAppSettings *settings = [OAAppSettings sharedManager];
    BOOL nightMode = settings.isCurrentMapNightMode;
    const auto screenTileSize = 256 * displayDensityFactor;
    double mapDensity = [settings.mapDensity get];
    double mapDensityAligned;
    if (mapDensity > 2)
        mapDensityAligned = 2.0;
    else if (mapDensity > 1)
        mapDensityAligned = 1.0;
    else
        mapDensityAligned = mapDensity;

    const auto rasterTileSize = (int)(256 * displayDensityFactor * mapDensityAligned);
    const unsigned int rasterTileSizeOrig = (unsigned int)(256 * displayDensityFactor * mapDensity);
    OALog(@"Screen tile size %fpx, raster tile size %dpx", screenTileSize, rasterTileSize);

    typedef OsmAnd::ResourcesManager::ResourceType OsmAndResourceType;
    OAMapSource* lastMapSource = _app.data.lastMapSource;
    const auto resourceId = QString::fromNSString(lastMapSource.resourceId);
    const auto mapSourceResource = _app.resourcesManager->getResource(resourceId);
    OsmAnd::ResourcesManager::ResourceType resourceType = OsmAnd::ResourcesManager::ResourceType::Unknown;
    NSString *mapCreatorFilePath = [OAMapCreatorHelper sharedInstance].files[lastMapSource.resourceId];
    if (mapSourceResource)
        resourceType = mapSourceResource->type;

    std::shared_ptr<OsmAnd::IMapLayerProvider> obfMapRasterLayerProvider;
    std::shared_ptr<OsmAnd::ObfMapObjectsProvider> obfMapObjectsProvider;
    std::shared_ptr<OsmAnd::MapPresentationEnvironment> mapPresentationEnvironment;
    std::shared_ptr<OsmAnd::MapPrimitiviser> mapPrimitiviser;
    std::shared_ptr<OsmAnd::MapPrimitivesProvider> mapPrimitivesProvider;
    std::shared_ptr<OsmAnd::MapObjectsSymbolsProvider> obfMapSymbolsProvider;
    BOOL shouldSetVisualZoomShift = NO;
    BOOL shouldSetSkyFog = NO;
    BOOL shouldApplyWeatherBandSettings = NO;

    OAIAPHelper *iapHelper = [OAIAPHelper sharedInstance];
    OAMapStyleSettings *styleSettings = [OAMapStyleSettings sharedInstance];
    NSDictionary<NSString *, NSString *> *buildings3DRenderSettings = [styleSettings get3DBuildingsRendererSettings];
    if (resourceType == OsmAndResourceType::MapStyle)
    {
        const auto mapStyleMetadata = std::dynamic_pointer_cast<const OsmAnd::ResourcesManager::MapStyleMetadata>(mapSourceResource->metadata);
        std::shared_ptr<const OsmAnd::UnresolvedMapStyle> unresolvedMapStyle;
        std::shared_ptr<const OsmAnd::ResolvedMapStyle> resolvedMapStyle;
        if (mapStyleMetadata && mapStyleMetadata->mapStyle)
        {
            unresolvedMapStyle = mapStyleMetadata->mapStyle;
            resolvedMapStyle = _app.resourcesManager->mapStylesCollection->getResolvedStyleByName(unresolvedMapStyle->name);
        }
        if (!resolvedMapStyle)
        {
            OALog(@"Failed to resolve '%@' style from '%@' resource",
                  unresolvedMapStyle ? unresolvedMapStyle->name.toNSString() : @"(null)",
                  mapSourceResource->id.toNSString());
            OAMapSource *defaultSource = [OAAppData defaultMapSource];
            if (!lastMapSource.resourceId || [lastMapSource.resourceId caseInsensitiveCompare:defaultSource.resourceId] != NSOrderedSame)
                _app.data.lastMapSource = defaultSource;
            return;
        }
        OALog(@"Using '%@' style from '%@' resource", unresolvedMapStyle->name.toNSString(), mapSourceResource->id.toNSString());

        obfMapObjectsProvider.reset(new OsmAnd::ObfMapObjectsProvider(_app.resourcesManager->obfsCollection, OsmAnd::ObfMapObjectsProvider::Mode::BinaryMapObjectsAndRoads, 2));

        NSLog(@"%@", [OAUtilities currentLang]);

        OsmAnd::MapPresentationEnvironment::LanguagePreference langPreferences = [self getLanguagePreference:settings.settingMapLanguage.get zoom:zoomLevel];
        shouldSetVisualZoomShift = YES;

        QSet<QString> disabledPoiTypes = QSet<QString>();
        for (NSString *disabledPoiType in [settings getDisabledTypes])
        {
            disabledPoiTypes.insert(QString::fromNSString(disabledPoiType));
        }
        OAApplicationMode *am = settings.applicationMode.get;
        mapPresentationEnvironment.reset(new OsmAnd::MapPresentationEnvironment(resolvedMapStyle,
                                                                                 displayDensityFactor,
                                                                                 mapDensity,
                                                                                 [settings.textSize get:am],
                                                                                 nullptr,
                                                                                 disabledPoiTypes));
        [self updateMapLocaleLanguageForEnvironment:mapPresentationEnvironment zoom:zoomLevel];
        mapPresentationEnvironment->setLanguagePreference(langPreferences);

        mapPrimitiviser.reset(new OsmAnd::MapPrimitiviser(mapPresentationEnvironment));
        mapPrimitivesProvider.reset(new OsmAnd::MapPrimitivesProvider(obfMapObjectsProvider,
                                                                      mapPrimitiviser,
                                                                      rasterTileSize));

        NSMutableDictionary<NSString *, NSString *> *newSettings = [NSMutableDictionary dictionary];
        if (lastMapSource.variant != nil)
        {
            OALog(@"Using '%@' variant of style '%@'", lastMapSource.variant, unresolvedMapStyle->name.toNSString());
            NSString *appMode = am.stringKey;
            newSettings[@"appMode"] = appMode;
            NSString *baseMode = am.parent && am.parent.stringKey.length > 0 ? am.parent.stringKey : am.stringKey;
            newSettings[@"baseAppMode"] = baseMode;

            if (nightMode)
                newSettings[@"nightMode"] = @"true";
            shouldSetSkyFog = YES;

            NSArray *params = styleSettings.getAllParameters;
            BOOL useContours = [iapHelper.srtm isActive];
            BOOL useDepthContours = [iapHelper.nautical isActive] && ([OAIAPHelper isPaidVersion] || [OAIAPHelper isDepthContoursPurchased]);
            for (OAMapStyleParameter *param in params)
            {
                if ([param.name isEqualToString:ELEVATION_UNITS_ATTR])
                {
                    BOOL useFeet = [OAAltitudeMetricsConstant shouldUseFeet:[[OAAppSettings sharedManager].altitudeMetric get]];
                    newSettings[ELEVATION_UNITS_ATTR] = useFeet ? ELEVATION_UNITS_FEET_VALUE : ELEVATION_UNITS_METERS_VALUE;
                    continue;
                }
                if ([param.name isEqualToString:CONTOUR_LINES] && !useContours)
                {
                    newSettings[param.name] = @"disabled";
                    continue;
                }
                if ([param.name isEqualToString:NAUTICAL_DEPTH_CONTOURS] && !useDepthContours)
                {
                    newSettings[param.name] = @"false";
                    continue;
                }
                if ([param.name isEqualToString:NO_POLYGONS])
                {
                    newSettings[param.name] = [settings shouldHidePolygons] ? @"true" : @"false";
                    continue;
                }
                if (param.value.length > 0 && ![param.value isEqualToString:@"false"])
                    newSettings[param.name] = param.value;
            }
        }

        [newSettings addEntriesFromDictionary:buildings3DRenderSettings];
        auto values = [OANativeUtilities dictionaryToQHash:newSettings];
        if (lastMapSource.variant != nil)
            applyRenderingClasses(styleSettings.renderingClassChildren, @"", YES, am, values);
        if (!values.isEmpty())
            mapPresentationEnvironment->setSettings(values);

        if ([settings.showPrimitivesDebugInfo get])
            obfMapRasterLayerProvider.reset(new OsmAnd::MapPrimitivesMetricsLayerProvider(mapPrimitivesProvider));
        else
            obfMapRasterLayerProvider.reset(new OsmAnd::MapRasterLayerProvider_Software(mapPrimitivesProvider, true, false, true));

        obfMapSymbolsProvider.reset(new OsmAnd::MapObjectsSymbolsProvider(mapPrimitivesProvider,
                                                                          rasterTileSize,
                                                                          nullptr,
                                                                          false,
                                                                          false));

        shouldApplyWeatherBandSettings = YES;
    }
    else if (resourceType == OsmAndResourceType::OnlineTileSources || mapCreatorFilePath)
    {
        if (resourceType == OsmAndResourceType::OnlineTileSources)
        {
            const auto& onlineTileSources = std::static_pointer_cast<const OsmAnd::ResourcesManager::OnlineTileSourcesMetadata>(mapSourceResource->metadata)->sources;
            OALog(@"Using '%@' online source from '%@' resource", lastMapSource.variant, mapSourceResource->id.toNSString());

            const auto onlineMapTileProvider = onlineTileSources->createProviderFor(QString::fromNSString(lastMapSource.variant), _webClient);
            if (!onlineMapTileProvider)
            {
                _app.data.lastMapSource = [OAAppData defaultMapSource];
                return;
            }
            onlineMapTileProvider->setLocalCachePath(QString::fromNSString(_app.cachePath));
            obfMapRasterLayerProvider = onlineMapTileProvider;
        }
        else
        {
            OALog(@"Using '%@' source", lastMapSource.resourceId);

            const auto sqliteTileSourceMapProvider = std::make_shared<OASQLiteTileSourceMapLayerProvider>(QString::fromNSString(mapCreatorFilePath));
            if (!sqliteTileSourceMapProvider)
            {
                _app.data.lastMapSource = [OAAppData defaultMapSource];
                return;
            }

            obfMapRasterLayerProvider = sqliteTileSourceMapProvider;
        }

        lastMapSource = [OAAppData defaultMapSource];
        const auto defaultResourceId = QString::fromNSString(lastMapSource.resourceId);
        const auto resolvedMapStyle = _app.resourcesManager->mapStylesCollection->getResolvedStyleByName(defaultResourceId);
        if (!resolvedMapStyle)
        {
            OALog(@"Failed to resolve default '%@' style for '%@' raster source",
                  lastMapSource.resourceId,
                  mapSourceResource ? mapSourceResource->id.toNSString() : mapCreatorFilePath);
            return;
        }
        OALog(@"Using default style from '%@' resource", lastMapSource.resourceId);

        obfMapObjectsProvider.reset(new OsmAnd::ObfMapObjectsProvider(_app.resourcesManager->obfsCollection));

        NSLog(@"%@", [OAUtilities currentLang]);

        OsmAnd::MapPresentationEnvironment::LanguagePreference langPreferences = [self getLanguagePreference:settings.settingMapLanguage.get zoom:zoomLevel];

        QSet<QString> disabledPoiTypes = QSet<QString>();
        for (NSString *disabledPoiType in [settings getDisabledTypes])
        {
            disabledPoiTypes.insert(QString::fromNSString(disabledPoiType));
        }
        mapPresentationEnvironment.reset(new OsmAnd::MapPresentationEnvironment(resolvedMapStyle,
                                                                                 displayDensityFactor,
                                                                                 1.0,
                                                                                 1.0,
                                                                                 nullptr,
                                                                                 disabledPoiTypes));
        [self updateMapLocaleLanguageForEnvironment:mapPresentationEnvironment zoom:zoomLevel];
        mapPresentationEnvironment->setLanguagePreference(langPreferences);
        if (buildings3DRenderSettings.count > 0)
            mapPresentationEnvironment->setSettings([OANativeUtilities dictionaryToQHash:buildings3DRenderSettings]);
        mapPrimitiviser.reset(new OsmAnd::MapPrimitiviser(mapPresentationEnvironment));
        mapPrimitivesProvider.reset(new OsmAnd::MapPrimitivesProvider(obfMapObjectsProvider,
                                                                      mapPrimitiviser,
                                                                      rasterTileSize));
    }
    else
    {
        _app.data.lastMapSource = [OAAppData defaultMapSource];
        return;
    }

    BOOL shouldShowRecTrack = !hasTempGpxTrack && [OAAppSettings sharedManager].mapSettingShowRecordingTrack.get;
    OASRTMPlugin *srtmPlugin = (OASRTMPlugin *) [OAPluginsHelper getPlugin:OASRTMPlugin.class];
    OASRTMPlugin *enabledSrtmPlugin = (OASRTMPlugin *) [OAPluginsHelper getEnabledPlugin:OASRTMPlugin.class];
    BOOL hasSrtmPlugin = srtmPlugin != nil;
    float buildings3DAlpha = hasSrtmPlugin ? (float) [srtmPlugin.buildings3dAlphaPref get] : 0.0f;
    int buildings3DDetalization = hasSrtmPlugin ? (int) [srtmPlugin.buildings3dViewDistancePref get] : 0;
    BOOL heightmapSupported = enabledSrtmPlugin && [enabledSrtmPlugin is3DMapsEnabled];
    std::shared_ptr<OsmAnd::IMapElevationDataProvider> heightmapProvider;
    if (heightmapSupported)
        heightmapProvider = std::make_shared<OsmAnd::SqliteHeightmapTileProvider>(_geoTiffCollection, elevationDataTileSize);

    OsmAnd::ElevationConfiguration elevationConfiguration;
    elevationConfiguration.setZScaleFactor(_app.data.verticalExaggerationScale);
    if (enabledSrtmPlugin && [enabledSrtmPlugin isTerrainShadowsEnabled])
    {
        elevationConfiguration.setVisualizationAlpha([enabledSrtmPlugin terrainShadowsIntensity] / 100.0);
    }
    else
    {
        elevationConfiguration.setVisualizationStyle(OsmAnd::ElevationConfiguration::VisualizationStyle::None);
    }

    std::shared_ptr<OsmAnd::IMapTiledDataProvider> map3DObjectsProvider;
    if (srtmPlugin && [srtmPlugin is3dMapObjectsEnabled] && mapPrimitivesProvider)
    {
        NSInteger buildings3DColorStyle = [srtmPlugin get3DBuildingsColorStyle];
        int buildings3DCustomColor = [srtmPlugin getBuildings3dColor];
        map3DObjectsProvider = std::make_shared<OsmAnd::Map3DObjectsTiledProvider>(mapPrimitivesProvider, mapPresentationEnvironment, buildings3DColorStyle == Buildings3DColorTypeCustom, [UIColorFromARGB(buildings3DCustomColor) toFColorRGB]);
    }

    [self runWithRenderSync:^{
        [self applyFrameRefreshRateLimit];

        _mapView.referenceTileSizeOnScreenInPixels = screenTileSize;
        self.referenceTileSizeRasterOrigInPixels = rasterTileSizeOrig;

        [_mapLayers resetLayers];

        if (_obfMapSymbolsProvider)
            [_mapView removeTiledSymbolsProvider:_obfMapSymbolsProvider];

        _obfMapRasterLayerProvider.reset();
        _obfMapObjectsProvider.reset();
        _mapPrimitivesProvider.reset();
        _mapPresentationEnvironment.reset();
        _mapPrimitiviser.reset();
        _obfMapSymbolsProvider.reset();

        if (!_gpxFilePathTemp)
            [_gpxFilesTemp removeAllObjects];
        [_gpxFilesRec removeAllObjects];

        _obfMapRasterLayerProvider = obfMapRasterLayerProvider;
        _obfMapObjectsProvider = obfMapObjectsProvider;
        _mapPresentationEnvironment = mapPresentationEnvironment;
        [[OAGPXAppearanceCollection sharedInstance] onUpdateMapSource:self];
        _mapPrimitiviser = mapPrimitiviser;
        _mapPrimitivesProvider = mapPrimitivesProvider;
        _obfMapSymbolsProvider = obfMapSymbolsProvider;

        _mapView.heightmapSupported = heightmapSupported;
        if (heightmapProvider)
            [_mapView setElevationDataProvider:heightmapProvider];
        else
            [_mapView resetElevationDataProvider:YES];
        [_mapView setElevationConfiguration:elevationConfiguration forcedUpdate:YES];
        [self updateShadows];
        [self updateSunPosition];

        if (shouldSetVisualZoomShift)
            [_mapView setVisualZoomShift:mapDensity];
        if (shouldSetSkyFog)
        {
            if (nightMode)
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

        if (_obfMapRasterLayerProvider)
            [_mapView setProvider:_obfMapRasterLayerProvider forLayer:kObfRasterLayer];
        if (_obfMapSymbolsProvider)
            [_mapView addTiledSymbolsProvider:kObfSymbolSection provider:_obfMapSymbolsProvider];

        if (hasSrtmPlugin)
        {
            [_mapView set3DBuildingsAlpha:buildings3DAlpha];
            [_mapView set3DBuildingsDetalization:buildings3DDetalization];
        }

        if (map3DObjectsProvider)
        {
            [_mapView setMap3DObjectsProvider:map3DObjectsProvider];
            for (NSString *key in highlight3dObjects)
            {
                NSArray<NSString *> *components = [key componentsSeparatedByString:@":"];
                if (components.count != 2)
                    continue;

                OsmAnd::PointI pointI;
                pointI.x = components[0].intValue;
                pointI.y = components[1].intValue;
                NSNumber *color = highlight3dObjects[key];
                if (!color)
                    continue;

                [self add3DObjectColor:_mapView latLon:[OANativeUtilities getLanlonFromPoint31:pointI] color:color.intValue];
            }
        }
        else
        {
            [_mapView resetMap3DObjectsProvider:YES];
        }
        [_mapLayers updateLayers];
        [_mapView setFlatEarth:![settings.sphericalMap get]];
    }];
    self.renderedNightMode = nightMode;

    [OAWeatherHelper.sharedInstance updateMapPresentationEnvironment:[[OAMapPresentationEnvironment alloc] initWithEnvironment:mapPresentationEnvironment]];
    if (shouldApplyWeatherBandSettings)
        _app.resourcesManager->getWeatherResourcesManager()->setBandSettings(OAWeatherHelper.sharedInstance.getBandSettings);

    if (shouldShowRecTrack)
        [self showRecGpxTrack:YES];

    BOOL gpxListLoading = [_selectedGpxHelper buildGpxList];
    BOOL shouldInitGpxTracks = !gpxListLoading && (_selectedGpxHelper.activeGpx.allKeys.count != 0 || hasTempGpxTrack);
    if (shouldInitGpxTracks)
        [self initRendererWithGpxTracks];

    [_mapSourceUpdatedObservable notifyEvent];
}

- (void) createGeoTiffCollection
{
    const auto manualTilesCollection = new OsmAnd::GeoTiffCollection();
    NSString *cacheDir = [_app.cachePath stringByAppendingPathComponent:GEOTIFF_SQLITE_CACHE_DIR];
    if (![NSFileManager.defaultManager fileExistsAtPath:cacheDir])
        [NSFileManager.defaultManager createDirectoryAtPath:cacheDir withIntermediateDirectories:YES attributes:nil error:nil];
    manualTilesCollection->setLocalCache(QString::fromNSString(cacheDir));
    manualTilesCollection->addDirectory(_app.documentsDir.absoluteFilePath(QString::fromNSString(RESOURCES_DIR)));
    _geoTiffCollection.reset(manualTilesCollection);
}

- (void) recreateHeightmapProvider
{
    OASRTMPlugin *plugin = (OASRTMPlugin *) [OAPluginsHelper getEnabledPlugin:OASRTMPlugin.class];
    if (!plugin || ![plugin is3DMapsEnabled])
    {
        _mapView.heightmapSupported = NO;
        [_mapView resetElevationDataProvider:YES];
        return;
    }
    _mapView.heightmapSupported = YES;
    [_mapView setElevationDataProvider:
        std::make_shared<OsmAnd::SqliteHeightmapTileProvider>(_geoTiffCollection, _mapView.elevationDataTileSize)];
}

- (void)recreate3dObjectsProvider
{
    OASRTMPlugin *plugin = (OASRTMPlugin *) [OAPluginsHelper getPlugin:OASRTMPlugin.class];
    if (!plugin || ![plugin is3dMapObjectsEnabled] || !_mapPrimitivesProvider || !_mapPresentationEnvironment)
    {
        [_mapView resetMap3DObjectsProvider:YES];
        return;
    }
    
    NSInteger buildings3DColorStyle = [plugin get3DBuildingsColorStyle];
    int buildings3DCustomColor = [plugin getBuildings3dColor];
    [_mapView setMap3DObjectsProvider:std::make_shared<OsmAnd::Map3DObjectsTiledProvider>(_mapPrimitivesProvider, _mapPresentationEnvironment, buildings3DColorStyle == Buildings3DColorTypeCustom, [UIColorFromARGB(buildings3DCustomColor) toFColorRGB])];
    for (NSString *key in _highlight3dObjects)
    {
        NSArray<NSString *> *components = [key componentsSeparatedByString:@":"];
        if (components.count != 2)
            continue;
        
        OsmAnd::PointI pointI;
        pointI.x = components[0].intValue;
        pointI.y = components[1].intValue;
        NSNumber *color = _highlight3dObjects[key];
        if (!color)
            continue;
        
        [self add3DObjectColor:_mapView latLon:[OANativeUtilities getLanlonFromPoint31:pointI] color:color.intValue];
    }
}

- (BOOL)add3DObjectColor:(OAMapRendererView *)mapRenderer latLon:(OsmAnd::LatLon)latLon color:(int)color
{
    OsmAnd::PointI pointI = [OANativeUtilities getPoint31FromLatLon:latLon.latitude lon:latLon.longitude];
    return [mapRenderer add3DObjectColor:pointI color:[UIColorFromARGB(color) toFColorRGB]];
}

- (void)add3DObjectColor:(OsmAnd::LatLon)latLon color:(int)color
{
    if (_mapView && [self add3DObjectColor:_mapView latLon:latLon color:color])
    {
        OsmAnd::PointI pointI = [OANativeUtilities getPoint31FromLatLon:latLon.latitude lon:latLon.longitude];
        NSString *key = [NSString stringWithFormat:@"%d:%d", pointI.x, pointI.y];
        _highlight3dObjects[key] = @(color);
    }
}

- (void)remove3DObjectColor:(OsmAnd::LatLon)latLon
{
    if (_mapView)
    {
        OsmAnd::PointI pointI = [OANativeUtilities getPoint31FromLatLon:latLon.latitude lon:latLon.longitude];
        if ([_mapView remove3DObjectColor:pointI])
        {
            NSString *key = [NSString stringWithFormat:@"%d:%d", pointI.x, pointI.y];
            [_highlight3dObjects removeObjectForKey:key];
        }
    }
}

- (void) updateElevationConfiguration
{
    OASRTMPlugin *plugin = (OASRTMPlugin *) [OAPluginsHelper getEnabledPlugin:OASRTMPlugin.class];
    OsmAnd::ElevationConfiguration elevationConfiguration;
    elevationConfiguration.setZScaleFactor(_app.data.verticalExaggerationScale);
    if (plugin && [plugin isTerrainShadowsEnabled])
    {
        elevationConfiguration.setVisualizationAlpha([plugin terrainShadowsIntensity] / 100.0);
    }
    else
    {
        elevationConfiguration.setVisualizationStyle(OsmAnd::ElevationConfiguration::VisualizationStyle::None);
    }
    [_mapView setElevationConfiguration:elevationConfiguration forcedUpdate:YES];
}

- (void)updateShadows
{
    OASRTMPlugin *plugin = (OASRTMPlugin *) [OAPluginsHelper getPlugin:OASRTMPlugin.class];
    [_mapView castShadows:[plugin.castShadowsPref get] && ![plugin isReliefShadedByHillshade]];
}

- (void)updateSunPosition
{
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(updateSunPosition) object:nil];
    if (!self.mapViewLoaded || _mapView.isRenderingSuspended)
        return;

    OASRTMPlugin *plugin = (OASRTMPlugin *) [OAPluginsHelper getPlugin:OASRTMPlugin.class];
    NSString *mode = [plugin.sunLightModePref get];
    BOOL isLive = [mode isEqualToString:sunLightModeLive];
    if (isLive || [mode isEqualToString:sunLightModeDate])
    {
        [_mapView setSunTime:[plugin sunTime]];
        if (isLive)
            [self performSelector:@selector(updateSunPosition) withObject:nil afterDelay:kSunPositionUpdateInterval];
    }
    else
    {
        [_mapView setSunTime:-1];
        _mapView.sunAngle = [plugin.hillshadeSunAnglePref get];
        _mapView.sunAzimuth = [plugin.hillshadeSunAzimuthPref get];
    }
}

- (void) updateRasterLayerProviderAlpha
{
    BOOL isUnderlayLayerDisplayed = _app.data.underlayMapSource;
    float alpha = isUnderlayLayerDisplayed ? _app.data.underlayAlpha : 0.0f;
    OsmAnd::MapLayerConfiguration mapLayerConfiguration;
    mapLayerConfiguration.setOpacityFactor(1.0f - alpha);
    [_mapView setMapLayerConfiguration:kObfRasterLayer configuration:mapLayerConfiguration forcedUpdate:NO];
}

- (void) updateSymbolsLayerProviderAlpha
{
    float symbolsAlpha = 1.0;
    if (![[OAAppSettings sharedManager].keepMapLabelsVisible get])
    {
        float overlayAlpha = _app.data.overlayMapSource ? _app.data.overlayAlpha : 0.0;
        float underlayAlpha = _app.data.underlayMapSource ? _app.data.underlayAlpha : 0.0;
        symbolsAlpha = 1.0 - overlayAlpha - underlayAlpha;
        if (symbolsAlpha < 0)
            symbolsAlpha = 0;
    }
    
    OsmAnd::SymbolSubsectionConfiguration symbolSubsectionConfiguration;
    symbolSubsectionConfiguration.setOpacityFactor(symbolsAlpha);
    [_mapView setSymbolSubsectionConfiguration:kObfSymbolSection configuration:symbolSubsectionConfiguration];
}

- (void) updatePoiLayer
{
    [_mapLayers.poiLayer updateLayer];
}

- (OAPOILayer *) getMapPoiLayer
{
    return _mapLayers.poiLayer;
}

- (OATargetPoint *)osmEditsTargetPoint:(id)obj touchLocation:(CLLocation *)touchLocation
{
    return [_mapLayers.osmEditsLayer getTargetPoint:obj touchLocation:touchLocation];
}

- (void) onLayersConfigurationChanged:(id)observable withKey:(id)key andValue:(id)value
{
    dispatch_async(dispatch_get_main_queue(), ^{
        [self updateLayer:value];
    });
}

- (void) runWithRenderSync:(void (^)(void))runnable
{
    if (!runnable)
        return;

    void (^commit)(void) = ^{
        if (!self.mapViewLoaded)
            return;
#if DEBUG
        NSTimeInterval startTime = [NSDate timeIntervalSinceReferenceDate];
#endif
        runnable();
#if DEBUG
        NSTimeInterval elapsed = [NSDate timeIntervalSinceReferenceDate] - startTime;
        if (elapsed > kRenderSyncSlowBlockThreshold)
            OALog(@"runWithRenderSync block took %.1f ms; keep renderer commits short and avoid I/O, synchronous queues, DB work, and notifications.", elapsed * 1000.0);
#endif
    };

    if ([NSThread isMainThread])
        commit();
    else
        dispatch_sync(dispatch_get_main_queue(), commit);
}

- (void) setAttachedToCarPlayWindow:(BOOL)attachedToCarPlayWindow
{
    _attachedToCarPlayWindow = attachedToCarPlayWindow;
    [self applyFrameRefreshRateLimit];
}

- (void) applyFrameRefreshRateLimit
{
    if (!self.mapViewLoaded)
        return;

    BOOL batterySavingMode = [[OAAppSettings sharedManager].batterySavingMode get];
    _mapView.renderer->setSymbolsFade(batterySavingMode ? 0 : 300, -1);

    if (batterySavingMode || _attachedToCarPlayWindow)
        [_mapView limitFrameRefreshRate];
    else
        [_mapView restoreFrameRefreshRate];
}

- (void)runAsyncWithRenderSync:(void (^)(void))runnable
{
    if (!runnable)
        return;

    if ([NSThread isMainThread])
        [self runWithRenderSync:runnable];
    else
        dispatch_async(dispatch_get_main_queue(), ^{
            [self runWithRenderSync:runnable];
        });
}

- (void) updateLayer:(NSString *)layerId
{
    if (!self.mapViewLoaded)
        return;

    [self runWithRenderSync:^{
        if ([_app.data.mapLayersConfiguration isLayerVisible:layerId])
            [_mapLayers showLayer:layerId];
        else
            [_mapLayers hideLayer:layerId];
    }];
}

- (CGFloat) displayDensityFactor
{

    if (!self.mapViewLoaded || _contentScaleFactor == 0.0)
        return [UIScreen mainScreen].scale;
    
    return _contentScaleFactor;
}

- (CGFloat) screensToFly:(Point31)position31
{
    const auto lon1 = OsmAnd::Utilities::get31LongitudeX(position31.x);
    const auto lat1 = OsmAnd::Utilities::get31LatitudeY(position31.y);
    const auto lon2 = OsmAnd::Utilities::get31LongitudeX(_mapView.target31.x);
    const auto lat2 = OsmAnd::Utilities::get31LatitudeY(_mapView.target31.y);
    
    const auto distance = OsmAnd::Utilities::distance(lon1, lat1, lon2, lat2);
    CGFloat distanceInPixels = distance / _mapView.currentPixelsToMetersScaleFactor;
    return distanceInPixels / ((DeviceScreenWidth + DeviceScreenHeight) / 2.0);
}

- (void) goToPosition:(Point31)position31
            animated:(BOOL)animated
{
    if (!self.mapViewLoaded || (position31.x == 0 && position31.y == 0))
        return;

    [self runWithRenderSync:^{
        CGFloat screensToFly = [self screensToFly:position31];
        
        _app.mapMode = OAMapModeFree;
        _mapView.mapAnimator->pause();
        _mapView.mapAnimator->cancelAllAnimations();
        
        if (animated && screensToFly <= kScreensToFlyWithAnimation)
        {
            _mapView.mapAnimator->animateTargetTo([OANativeUtilities convertFromPoint31:position31],
                                              kFastAnimationTime,
                                              OsmAnd::MapAnimator::TimingFunction::EaseOutQuadratic,
                                              kUserInteractionAnimationKey);
            _mapView.mapAnimator->resume();
        }
        else
        {
            [_mapView setTarget31:[OANativeUtilities convertFromPoint31:position31]];
        }
    }];
}

- (void) goToPosition:(Point31)position31
             andZoom:(CGFloat)zoom
            animated:(BOOL)animated
{
    if (!self.mapViewLoaded || (position31.x == 0 && position31.y == 0))
        return;
    
    [self runWithRenderSync:^{
        CGFloat z = [self normalizeZoom:zoom defaultZoom:_mapView.zoom];
        
        CGFloat screensToFly = [self screensToFly:position31];
        
        _app.mapMode = OAMapModeFree;
        _mapView.mapAnimator->pause();
        _mapView.mapAnimator->cancelAllAnimations();
        
        if (animated && screensToFly <= kScreensToFlyWithAnimation)
        {
            _mapView.mapAnimator->animateTargetTo([OANativeUtilities convertFromPoint31:position31],
                                              kFastAnimationTime,
                                              OsmAnd::MapAnimator::TimingFunction::EaseOutQuadratic,
                                              kUserInteractionAnimationKey);
            _mapView.mapAnimator->animateZoomTo(z,
                                            kFastAnimationTime,
                                            OsmAnd::MapAnimator::TimingFunction::EaseOutQuadratic,
                                            kUserInteractionAnimationKey);
            _mapView.mapAnimator->resume();
        }
        else
        {
            [_mapView setTarget31:[OANativeUtilities convertFromPoint31:position31]];
            [_mapView setZoom:z];
        }
    }];
}

- (void) correctPosition:(Point31)targetPosition31
       originalCenter31:(Point31)originalCenter31
              leftInset:(CGFloat)leftInset
            bottomInset:(CGFloat)bottomInset
             centerBBox:(BOOL)centerBBox
               animated:(BOOL)animated
{    
    CGFloat leftTargetInset;
    CGFloat bottomTargetInset;
    if (centerBBox)
    {
        leftTargetInset = kCorrectionMinLeftSpaceBBox;
        bottomTargetInset = kCorrectionMinBottomSpaceBBox;
    }
    else
    {
        leftTargetInset = kCorrectionMinLeftSpace;
        bottomTargetInset = kCorrectionMinBottomSpace;
    }

    CGPoint center;
    OsmAnd::PointI centerI = _mapView.target31;
    [_mapView convert:&centerI toScreen:&center checkOffScreen:YES];

    CGPoint originalCenter;
    OsmAnd::PointI originalCenterI = [OANativeUtilities convertFromPoint31:originalCenter31];
    [_mapView convert:&originalCenterI toScreen:&originalCenter checkOffScreen:YES];

    CGPoint targetPoint;
    OsmAnd::PointI targetPositionI = [OANativeUtilities convertFromPoint31:targetPosition31];
    [_mapView convert:&targetPositionI toScreen:&targetPoint checkOffScreen:YES];
    
    CGPoint newPosition = center;

    CGFloat targetX = leftInset + leftTargetInset;
    CGFloat minPointX = targetX;
    CGFloat targetY = DeviceScreenHeight - bottomInset - bottomTargetInset;
    CGFloat minPointY = targetY;

    newPosition.y = center.y - (minPointY - targetPoint.y);
    if (newPosition.y < originalCenter.y)
        newPosition.y = originalCenter.y;
        
    newPosition.x = center.x + (-minPointX + targetPoint.x);
    if (newPosition.x > originalCenter.x)
        newPosition.x = originalCenter.x;
    
    newPosition.x *= _mapView.contentScaleFactor;
    newPosition.y *= _mapView.contentScaleFactor;
    OsmAnd::PointI newPositionI;
    [_mapView convert:newPosition toLocation:&newPositionI];
    Point31 newPosition31 = [OANativeUtilities convertFromPointI:newPositionI];
    [self goToPosition:newPosition31 animated:animated];
}

- (CGFloat) normalizeZoom:(CGFloat)zoom defaultZoom:(CGFloat)defaultZoom
{
    OAMapRendererView* renderer = (OAMapRendererView*)self.view;

    if (!isnan(zoom))
    {
        if (zoom < renderer.minZoom)
            return renderer.minZoom;
        if (zoom > renderer.maxZoom)
            return renderer.maxZoom;
        return zoom;
    }
    else if (isnan(zoom) && !isnan(defaultZoom))
    {
        return defaultZoom;
    }
    else
    {
        return 3.0;
    }
}

- (void) showTempGpxTrack:(NSString *)filePath
{
    [self showTempGpxTrack:filePath update:YES];
}

- (void) showTempGpxTrack:(NSString *)filePath update:(BOOL)update
{
    __block BOOL recTrackShowing = NO;
    [self runWithRenderSync:^{
        recTrackShowing = _recTrackShowing;
    }];
    if (recTrackShowing)
        [self hideRecGpxTrack];

    OAAppSettings *settings = [OAAppSettings sharedManager];
    if ([settings isGpxVisible:filePath])
    {
        [self runWithRenderSync:^{
            [_gpxFilesTemp removeAllObjects];
            _gpxFilePathTemp = nil;
        }];
        return;
    }

    __block BOOL shouldLoadGpx = YES;
    [self runWithRenderSync:^{
        shouldLoadGpx = ![_gpxFilePathTemp isEqualToString:filePath] || _gpxFilesTemp.count == 0;
    }];

    OASGpxFile *gpxFile = nil;
    if (shouldLoadGpx)
    {
        OASGpxDataItem *gpx = [[OAGPXDatabase sharedDb] getGPXItem:filePath];
        NSString *path = gpx.file.absolutePath;
        OASKFile *file = [[OASKFile alloc] initWithFilePath:path];
        gpxFile = [OASGpxUtilities.shared loadGpxFileFile:file];
    }

    [self runWithRenderSync:^{
        _tempTrackShowing = YES;

        if (shouldLoadGpx)
        {
            [_gpxFilesTemp removeAllObjects];
            _gpxFilePathTemp = [filePath copy];
            if (gpxFile)
                [_gpxFilesTemp addObject:gpxFile];
        }
    }];

    if (update)
        [[_app updateGpxTracksOnMapObservable] notifyEvent];
}

- (void) showTempGpxTrackFromGpxFile:(OASGpxFile *)doc
{
    __block BOOL recTrackShowing = NO;
    [self runWithRenderSync:^{
        recTrackShowing = _recTrackShowing;
    }];
    if (recTrackShowing)
        [self hideRecGpxTrack];
    NSString *filePath = doc.path;

    OAAppSettings *settings = [OAAppSettings sharedManager];
    if ([settings isGpxVisible:filePath])
    {
        [self runWithRenderSync:^{
            [_gpxFilesTemp removeAllObjects];
            _gpxFilePathTemp = nil;
        }];
        return;
    }

    __block BOOL shouldLoadGpx = YES;
    [self runWithRenderSync:^{
        shouldLoadGpx = ![_gpxFilePathTemp isEqualToString:filePath] || _gpxFilesTemp.count == 0;
    }];

    OASGpxFile *gpxFile = nil;
    if (shouldLoadGpx)
    {
        OASKFile *file = [[OASKFile alloc] initWithFilePath:filePath];
        gpxFile = [OASGpxUtilities.shared loadGpxFileFile:file];
    }

    [self runWithRenderSync:^{
        _tempTrackShowing = YES;

        if (shouldLoadGpx)
        {
            [_gpxFilesTemp removeAllObjects];
            _gpxFilePathTemp = [filePath copy];
            if (gpxFile)
                [_gpxFilesTemp addObject:gpxFile];
        }
    }];

    [[_app updateGpxTracksOnMapObservable] notifyEvent];
}

- (void) hideTempGpxTrack:(BOOL)update
{
    __block BOOL wasTempTrackShowing = NO;
    __block NSString *folderPath = nil;
    [self runWithRenderSync:^{
        wasTempTrackShowing = _tempTrackShowing;
        _tempTrackShowing = NO;
        
        [_gpxFilesTemp removeAllObjects];
        folderPath = [_gpxFilePathTemp stringByDeletingLastPathComponent];
        _gpxFilePathTemp = nil;
    }];

    if ([folderPath.lastPathComponent isEqualToString:@"Temp"])
        [NSFileManager.defaultManager removeItemAtPath:folderPath error:nil];

    if (wasTempTrackShowing && update)
        [[_app updateGpxTracksOnMapObservable] notifyEvent];
}

- (void) hideTempGpxTrack
{
    [self hideTempGpxTrack:YES];
}

- (void) showRecGpxTrack:(BOOL)refreshData
{
    __block BOOL tempTrackShowing = NO;
    [self runWithRenderSync:^{
        tempTrackShowing = _tempTrackShowing;
    }];
    if (tempTrackShowing)
        [self hideTempGpxTrack];

    OASavingTrackHelper *helper = [OASavingTrackHelper sharedInstance];
    __block OASGpxFile *gpxFile = nil;
    [helper runSyncBlock:^{
        if (helper.currentTrack && [helper hasData])
            gpxFile = helper.currentTrack;
    }];

    NSMutableDictionary<NSString *, OASGpxFile *> *gpxFilesDic = [NSMutableDictionary dictionary];
    if (gpxFile)
        gpxFilesDic[kCurrentTrack] = gpxFile;

    [self runWithRenderSync:^{
        if (refreshData)
            [_mapLayers.gpxRecMapLayer resetLayer];

        if (gpxFile)
        {
            _recTrackShowing = YES;
            [_gpxFilesRec removeAllObjects];
            [_gpxFilesRec addObject:gpxFile];
            [_mapLayers.gpxRecMapLayer refreshGpxTracks:[gpxFilesDic copy] reset:NO];
        }
        else if (refreshData)
        {
            _recTrackShowing = NO;
        }
    }];
}

- (void) hideRecGpxTrack
{
    [self runWithRenderSync:^{
        _recTrackShowing = NO;
        [_mapLayers.gpxRecMapLayer resetLayer];
        [_gpxFilesRec removeAllObjects];
    }];
}


- (void) keepTempGpxTrackVisible
{
    __block NSString *tempGpxFilePath = nil;
    __block OASGpxFile *tempGpxFile = nil;
    [self runWithRenderSync:^{
        tempGpxFilePath = [_gpxFilePathTemp copy];
        tempGpxFile = _gpxFilesTemp.firstObject;
    }];

    if (!tempGpxFilePath || !tempGpxFile)
        return;

    OASGpxDataItem *gpx = [[OAGPXDatabase sharedDb] getGPXItem:tempGpxFilePath];
    NSString *path = gpx.file.absolutePath;
    if (![[OAAppSettings sharedManager] isGpxVisible:tempGpxFilePath])
    {
        [_selectedGpxHelper addGpxFile:tempGpxFile for:path];

        [self runWithRenderSync:^{
            _tempTrackShowing = NO;
            [_gpxFilesTemp removeAllObjects];
            _gpxFilePathTemp = nil;
        }];

        [[OAAppSettings sharedManager] showGpx:@[tempGpxFilePath] update:NO];
    }
}

- (void)setWptData:(OASearchWptAPI *)wptApi
{
    [self readSearchableGpxFiles:^(NSArray<OASGpxFile *> *files, NSArray<NSString *> *paths) {
        [wptApi setWptData:files paths:paths];
    }];
}

- (void)readSearchableGpxFiles:(void (^)(NSArray<OASGpxFile *> *, NSArray<NSString *> *))reader
{
    NSAssert(NSThread.isMainThread, @"Read the visible GPX selection on the main thread");
    NSMutableArray<NSString *> *paths = [NSMutableArray array];
    NSMutableArray<OASGpxFile *> *files = [NSMutableArray array];
    NSDictionary<NSString *, OASGpxFile *> *selected = _selectedGpxHelper.activeGpx;
    for (NSString *path in selected)
    {
        [paths addObject:path];
        [files addObject:selected[path]];
    }
    if (_gpxFilesRec.count > 0)
        [files addObjectsFromArray:_gpxFilesRec];
    reader([files copy], [paths copy]);
}

- (BOOL)hasWptAt:(CLLocationCoordinate2D)location
{
    OASavingTrackHelper *helper = [OASavingTrackHelper sharedInstance];
    
    BOOL found = NO;
    
    for (OASWptPt *wptItem in helper.currentTrack.getPointsList)
    {
        if ([OAUtilities isCoordEqual:wptItem.position.latitude srcLon:wptItem.position.longitude destLat:location.latitude destLon:location.longitude])
        {
            found = YES;
        }
    }
    
    if (found)
        return YES;
    
    int i = 0;
    NSDictionary<NSString *, OASGpxFile *> *activeGpx = _selectedGpxHelper.activeGpx;
    for (id key in activeGpx.allKeys)
    {
        OASGpxFile *value = activeGpx[key];
        
        if (value == nil)
        {
            continue;
        }
        for (OASWptPt *pt in value.getPointsList) {
            {
                if ([OAUtilities isCoordEqual:pt.position.latitude srcLon:pt.position.longitude destLat:location.latitude destLon:location.longitude])
                {
                    found = YES;
                }
            }
            
            if (found)
                return YES;
            
            i++;
        }
    }
    
    if (_gpxFilesTemp.count != 0)
    {
        OASGpxFile *gpxFile = _gpxFilesTemp.firstObject;
        
        for (OASWptPt *loc in gpxFile.getPointsList)
        {
            if ([OAUtilities isCoordEqual:loc.position.latitude srcLon:loc.position.longitude destLat:location.latitude destLon:location.longitude])
            {
                found = YES;
            }
        }
        
        if (found)
            return YES;
    }
    
    return NO;
}

- (BOOL) findWpt:(CLLocationCoordinate2D)location
{
    return [self findWpt:location currentTrackOnly:NO];
}

- (BOOL)findWpt:(CLLocationCoordinate2D)location currentTrackOnly:(BOOL)currentTrackOnly
{
    BOOL found = NO;

    OASGpxFile *currentTrack = OASavingTrackHelper.sharedInstance.currentTrack;
    NSMutableSet *groupSet = [NSMutableSet set];
    NSMutableSet<NSString *> *groups = [NSMutableSet set];
    for (OASWptPt *wptItem in currentTrack.getPointsList)
    {
        OASGpxUtilitiesPointsGroup *group = currentTrack.pointsGroups[wptItem.category];
        if (group.isHidden)
            continue;

        if (wptItem.category.length > 0)
            [groupSet addObject:wptItem.category];

        if ([OAUtilities isCoordEqual:wptItem.position.latitude srcLon:wptItem.position.longitude destLat:location.latitude destLon:location.longitude])
        {
            self.foundWpt = wptItem;
            self.foundWptDocPath = nil;
            
            found = YES;
        }
    }

    if (found)
    {
        self.foundWptGroups = [groupSet allObjects];
        return YES;
    }
    else
    {
        [groupSet removeAllObjects];
    }
    
    if (currentTrackOnly)
        return NO;
    
    NSDictionary<NSString *, OASGpxFile *> *activeGpx = _selectedGpxHelper.activeGpx;
    for (NSString *key in activeGpx.allKeys) {
        OASGpxFile * doc = activeGpx[key];
        
        if (!doc || [doc getPointsList].count == 0) {
            continue;
        }

        for (OASWptPt *loc in [doc getPointsList]) {
            OASGpxUtilitiesPointsGroup *group = loc.category ? doc.pointsGroups[loc.category] : nil;
            if (group && group.hidden)
                continue;

            if (loc.category)
                [groups addObject:loc.category];

            if ([OAUtilities isCoordEqual:loc.position.latitude srcLon:loc.position.longitude destLat:location.latitude destLon:location.longitude])
            {
                self.foundWpt = loc ? [[OASWptPt alloc] initWithWptPt:loc] : [[OASWptPt alloc] init];
                self.foundWptDocPath = key;
                
                found = YES;
            }
        }
        
        if (found)
        {
            NSMutableArray *groupList = [NSMutableArray array];
            for (NSString *s in groups)
            {
                [groupList addObject:s];
            }

            self.foundWptGroups = groupList;
            return YES;
        }
        else
        {
            [groups removeAllObjects];
        }
    }
    
    if (_gpxFilesTemp.count != 0)
    {
        OASGpxFile *gpxFile = _gpxFilesTemp.firstObject;
        for (OASWptPt *loc in [gpxFile getPointsList]) {
            NSString *locType = loc.category;
            OASGpxUtilitiesPointsGroup *group = locType ? gpxFile.pointsGroups[locType] : nil;
            if (group && group.hidden)
                continue;

            if (locType)
                [groups addObject:loc.category];

            if ([OAUtilities isCoordEqual:loc.position.latitude srcLon:loc.position.longitude destLat:location.latitude destLon:location.longitude])
            {
                self.foundWpt = loc ? [[OASWptPt alloc] initWithWptPt:loc] : [[OASWptPt alloc] init];
                self.foundWptDocPath = _gpxFilePathTemp;
                
                found = YES;
            }
        }
        
        if (found)
        {
            NSMutableArray *groupList = [NSMutableArray array];
            for (NSString *s in groups)
            {
                [groupList addObject:s];
            }

            self.foundWptGroups = groupList;
            return YES;
        }
        else
        {
            [groups removeAllObjects];
        }
    }
    
    return NO;
}

- (void)selectWpt:(OAGpxWptItem *)item
{
    OASGpxFile *gpxFile = item.gpxFile;
    NSString *docPath = item.docPath;
    if (!gpxFile && docPath.length > 0)
    {
        gpxFile = [_selectedGpxHelper getGpxFileFor:docPath];
        if (!gpxFile && [[OAUtilities absoluteGpxPathForPath:_gpxFilePathTemp] isEqualToString:[OAUtilities absoluteGpxPathForPath:docPath]])
            gpxFile = _gpxFilesTemp.firstObject;
    }
    else if (!gpxFile && [_selectedGpxHelper findGpxFile:&gpxFile path:&docPath containingWaypoint:item.point])
    {
        item.docPath = docPath;
    }

    if (gpxFile)
    {
        if ([gpxFile.getPointsList indexOfObjectIdenticalTo:item.originalPoint] != NSNotFound)
            item.gpxFile = gpxFile;
        if (item.docPath.length == 0 && !gpxFile.isShowCurrentTrack && gpxFile.path.length > 0)
            item.docPath = gpxFile.path;
        NSMutableSet<NSString *> *groups = [NSMutableSet set];
        for (OASWptPt *point in gpxFile.getPointsList)
        {
            if (point.category.length > 0 && !gpxFile.pointsGroups[point.category].isHidden)
                [groups addObject:point.category];
        }
        item.groups = groups.allObjects;
    }

    // Copy the selected waypoint so edits do not change its stored group before updateWpts:.
    if (item.docPath.length > 0)
        [item prepareForEditing];

    self.foundWpt = item.point;
    self.foundWptGroups = item.groups;
    self.foundWptDocPath = item.docPath;
}

- (BOOL)deleteFoundWpt
{
    if (!self.foundWpt)
        return NO;
    
    if (!self.foundWptDocPath)
    {
        OASavingTrackHelper *helper = [OASavingTrackHelper sharedInstance];
        if (![helper deleteWpt:self.foundWpt])
            return NO;
        
        // update map
        dispatch_async(dispatch_get_main_queue(), ^{
            [_mapLayers.gpxRecMapLayer refreshGpxWaypoints];
        });

        [self hideContextPinMarker];
        
        return YES;
    }
    else
    {
        NSDictionary<NSString *, OASGpxFile *> *activeGpx = _selectedGpxHelper.activeGpx;
        for (NSString *key in activeGpx) {
            OASGpxFile *value = activeGpx[key];
            if (value == nil)
                continue;

            NSString *path = key;
            if ([path isEqualToString:self.foundWptDocPath])
            {
                OASGpxFile *gpxFile = value;
                BOOL removed = [gpxFile deleteWptPtPoint:_foundWpt];
                if (!removed)
                {
                      for (NSInteger i = 0; i < gpxFile.getPointsList.count; i++)
                      {
                          OASWptPt *w = gpxFile.getPointsList[i];
                          if ([OAUtilities doublesEqualUpToDigits:5
                                                          source:w.position.latitude
                                                      destination:w.position.latitude] &&
                              [OAUtilities doublesEqualUpToDigits:5
                                                          source:w.position.longitude
                                                      destination:w.position.longitude])
                          {
                              [gpxFile deleteWptPtPoint:w];
                              break;
                          }
                      }
                  }
                
                OASKFile *file = [[OASKFile alloc] initWithFilePath:self.foundWptDocPath];
                gpxFile.author = [OAAppVersion getFullVersionWithAppName];
                [OASGpxUtilities.shared writeGpxFileFile:file gpxFile:gpxFile];
                
                // update map
                dispatch_async(dispatch_get_main_queue(), ^{
                    [_mapLayers.gpxMapLayer refreshGpxWaypoints];
                });
                
                [self hideContextPinMarker];

                return YES;
            }
        }
    }
    return NO;
}

- (BOOL)saveFoundWpt
{
    if (!self.foundWpt)
        return NO;
    
    if (!self.foundWptDocPath)
    {
        OASavingTrackHelper *helper = [OASavingTrackHelper sharedInstance];
        if (![helper saveWpt:self.foundWpt])
            return NO;

        // update map
        dispatch_async(dispatch_get_main_queue(), ^{
            [_mapLayers.gpxRecMapLayer refreshGpxWaypoints];
        });

        return YES;
    }
    else
    {
        NSDictionary<NSString *, OASGpxFile *> *activeGpx = _selectedGpxHelper.activeGpx;
        for (NSString *key in activeGpx) {
            OASGpxFile *value = activeGpx[key];

            if (value == nil)
            {
                continue;
            }

            NSString *path = key;
            if ([path isEqualToString:self.foundWptDocPath])
            {
                OASGpxFile *gpxFile = value;
                for (NSInteger i = 0; i < gpxFile.getPointsList.count; i++) {
                    OASWptPt *w = gpxFile.getPointsList[i];
                    if ([OAUtilities doublesEqualUpToDigits:5 source:w.position.latitude destination:self.foundWpt.lat] &&
                        [OAUtilities doublesEqualUpToDigits:5 source:w.position.longitude destination:self.foundWpt.lon])
                    {
                        OASWptPt *w = self.foundWpt ? [[OASWptPt alloc] initWithWptPt:self.foundWpt] : [[OASWptPt alloc] init];
                        [gpxFile addPointPoint:w];
                        OAGPXAppearanceCollection *appearanceCollection = [OAGPXAppearanceCollection sharedInstance];
                        [appearanceCollection selectColor:[appearanceCollection getColorItemWithValue:[self.foundWpt getColor]]];
                        break;
                    }
                }
                
                OASKFile *file = [[OASKFile alloc] initWithFilePath:self.foundWptDocPath];
                gpxFile.author = [OAAppVersion getFullVersionWithAppName];
                [OASGpxUtilities.shared writeGpxFileFile:file gpxFile:gpxFile];

                // update map
                dispatch_async(dispatch_get_main_queue(), ^{
                    [_mapLayers.gpxMapLayer refreshGpxWaypoints];
                });
                return YES;
            }
        }
    }
    return NO;
}

- (BOOL)addNewWpt:(OASWptPt *)wpt gpxFileName:(NSString *)gpxFileName
{
    if (!wpt)
        return NO;
    if (gpxFileName.length == 0)
    {
        OASavingTrackHelper *helper = [OASavingTrackHelper sharedInstance];
        [helper addWpt:wpt];
        self.foundWpt = wpt;
        self.foundWptDocPath = nil;
        
        NSMutableSet *groups = [NSMutableSet set];
        for (OASWptPt *wptItem in helper.currentTrack.getPointsList)
        {
            if (wptItem.category.length > 0)
                [groups addObject:wptItem.category];
        }
        
        self.foundWptGroups = [groups allObjects];

        // update map
        dispatch_async(dispatch_get_main_queue(), ^{
            [_mapLayers.gpxRecMapLayer refreshGpxWaypoints];
        });

        return YES;
    }

    OAGpxWptItem *item = [OAGpxWptItem withGpxWpt:[[OASWptPt alloc] initWithWptPt:wpt]];
    NSString *path = [OAUtilities absoluteGpxPathForPath:gpxFileName];
    if (![self applyWaypointChanges:@[] deletingItems:@[] addingItems:@[item] docPath:path updateMap:YES])
        return NO;

    self.foundWpt = item.point;
    self.foundWptDocPath = path;
    NSMutableSet<NSString *> *groups = [NSMutableSet set];
    for (OASWptPt *point in item.gpxFile.getPointsList)
    {
        if (point.category != nil)
            [groups addObject:point.category];
    }
    self.foundWptGroups = groups.allObjects;
    return YES;
}

- (NSArray<OASWptPt *> *)getPointsOf:(NSString *)gpxFileName groupName:(NSString *)groupName
{
    OASGpxFile *gpxDocument;
    OASavingTrackHelper *helper = [OASavingTrackHelper sharedInstance];
    if (!gpxFileName)
    {
        gpxDocument = helper.currentTrack;
    }
    else if ([_gpxFilePathTemp isEqualToString:[gpxFileName lastPathComponent]])
    {
        gpxDocument = _gpxFilesTemp.firstObject;
    }
    else
    {
        NSDictionary<NSString *, OASGpxFile *> *activeGpx = _selectedGpxHelper.activeGpx;
        for (NSString *key in activeGpx) {
            OASGpxFile *value = activeGpx[key];

            if (value == nil)
            {
                continue;
            }


            NSString *path = key;
            
            if ([path isEqualToString:gpxFileName])
            {
                gpxDocument = value;
                break;
            }
        }
    }
    if (gpxDocument)
        return [gpxDocument.pointsGroups.allKeys containsObject:groupName] ? gpxDocument.pointsGroups[groupName].points : gpxDocument.getPointsList;
    else
        return @[];
}

- (OASGpxFile *)waypointGpxFileForPath:(NSString *)path
{
    OASKFile *file = [[OASKFile alloc] initWithFilePath:path];
    if (![file exists] || [file isDirectory])
        return nil;
    // Persist into the current document; the editor's copy may predate other changes.
    OASGpxFile *gpxFile = [_selectedGpxHelper getGpxFileFor:path];
    if (!gpxFile && [[OAUtilities absoluteGpxPathForPath:_gpxFilePathTemp] isEqualToString:path])
        gpxFile = _gpxFilesTemp.firstObject;
    if (!gpxFile)
        gpxFile = [OASGpxUtilities.shared loadGpxFileFile:file];
    return gpxFile.error ? nil : gpxFile;
}

- (void)syncWaypointGpxFile:(OASGpxFile *)gpxFile atPath:(NSString *)path updateMap:(BOOL)updateMap
{
    BOOL isVisible = [_selectedGpxHelper containsGpxFileWith:path]
        || [[OAAppSettings sharedManager] isGpxVisible:[OAUtilities getGpxShortPath:path]];
    if (isVisible)
        [_selectedGpxHelper addGpxFile:gpxFile for:path];

    __block BOOL isTemporary = NO;
    [self runWithRenderSync:^{
        isTemporary = _gpxFilesTemp.count > 0
            && [[OAUtilities absoluteGpxPathForPath:_gpxFilePathTemp] isEqualToString:path];
        if (isTemporary)
            _gpxFilesTemp[0] = gpxFile;
    }];

    if (updateMap && (isVisible || isTemporary))
    {
        dispatch_async(dispatch_get_main_queue(), ^{
            // Preserve track geometry unless the layer still holds different documents.
            if ([_mapLayers.gpxMapLayer isDisplayingGpxFiles:[self gpxFilesForMap]])
                [_mapLayers.gpxMapLayer refreshGpxWaypoints];
            else
                [self initRendererWithGpxTracks];
        });
    }
}

- (BOOL)writeWaypointGpxFile:(OASGpxFile *)gpxFile atPath:(NSString *)path
{
    NSFileManager *manager = NSFileManager.defaultManager;
    if (![manager isWritableFileAtPath:path])
        return NO;
    NSURL *url = [NSURL fileURLWithPath:path];
    NSURL *directory = [manager URLForDirectory:NSItemReplacementDirectory inDomain:NSUserDomainMask
                              appropriateForURL:url create:YES error:nil];
    if (!directory)
        return NO;
    NSURL *replacement = [directory URLByAppendingPathComponent:url.lastPathComponent];
    gpxFile.path = path;
    // A failed serialization must not truncate the saved track.
    BOOL saved = ![OASGpxUtilities.shared writeGpxFileFile:[[OASKFile alloc] initWithFilePath:replacement.path] gpxFile:gpxFile]
        && [manager replaceItemAtURL:url withItemAtURL:replacement backupItemName:nil options:0 resultingItemURL:nil error:nil];
    [manager removeItemAtURL:directory error:nil];
    return saved;
}

- (void)updateStoredWaypoint:(OASWptPt *)point withPoint:(OASWptPt *)newPoint inGpxFile:(OASGpxFile *)gpxFile sourceFile:(OASGpxFile *)sourceFile
{
    int64_t previousTime = point.time;
    NSString *previousGroup = point.category ?: @"";
    [point updatePointPt:newPoint];
    point.time = previousTime;

    // Group edits can change category before saving. Resolve memberships by identity,
    // since the shared updateWptPt removes the first equal point from a group.
    NSString *groupName = point.category ?: @"";
    for (NSString *key in gpxFile.pointsGroups.allKeys)
    {
        if (![key isEqualToString:groupName])
            [gpxFile.pointsGroups[key].points removeObjectIdenticalTo:point];
    }
    OASGpxUtilitiesPointsGroup *group = gpxFile.pointsGroups[groupName];
    if (!group)
    {
        OASGpxUtilitiesPointsGroup *sourceGroup = sourceFile.pointsGroups[groupName];
        group = sourceGroup
            ? [[OASGpxUtilitiesPointsGroup alloc] initWithName:groupName iconName:sourceGroup.iconName
                                             backgroundType:sourceGroup.backgroundType color:sourceGroup.color
                                                     hidden:sourceGroup.hidden pinned:sourceGroup.pinned]
            : [[OASGpxUtilitiesPointsGroup alloc] initWithPoint:point];
        gpxFile.pointsGroups[groupName] = group;
    }
    if ([group.points indexOfObjectIdenticalTo:point] == NSNotFound)
        [group.points addObject:point];
    if (sourceFile && ![previousGroup isEqualToString:groupName] && !sourceFile.pointsGroups[previousGroup]
        && gpxFile.pointsGroups[previousGroup].points.count == 0)
        [gpxFile.pointsGroups removeObjectForKey:previousGroup];

    gpxFile.modifiedTime = (long)(NSDate.date.timeIntervalSince1970 * 1000.0);
    gpxFile.pointsModifiedTime = gpxFile.modifiedTime;
}

- (BOOL)updateWpts:(NSArray<OAGpxWptItem *> *)items docPath:(NSString *)docPath updateMap:(BOOL)updateMap
{
    return [self applyWaypointChanges:items deletingItems:@[] addingItems:@[] docPath:docPath updateMap:updateMap];
}

- (BOOL)updateWpts:(NSArray<OAGpxWptItem *> *)items appearance:(WaypointsGroupAppearance *)appearance docPath:(NSString *)docPath
{
    return [self applyWaypointChanges:items deletingItems:@[] addingItems:@[] appearance:appearance docPath:docPath updateMap:YES];
}

- (BOOL)deleteWpts:(NSArray<OAGpxWptItem *> *)items docPath:(NSString *)docPath
{
    return [self applyWaypointChanges:@[] deletingItems:items addingItems:@[] docPath:docPath updateMap:YES];
}

- (BOOL)replaceWpt:(OAGpxWptItem *)existingItem withItem:(OAGpxWptItem *)item newPoint:(BOOL)newPoint
{
    if (!existingItem.originalPoint || !item.point || (!newPoint && !item.originalPoint))
        return NO;
    BOOL removingPoint = !newPoint && existingItem.originalPoint != item.originalPoint;
    OAGpxWptItem *replacement = [OAGpxWptItem withGpxWpt:existingItem.originalPoint];
    replacement.gpxFile = existingItem.gpxFile;
    replacement.docPath = item.docPath;
    [replacement prepareForEditing];
    replacement.point.position = item.point.position;

    if (item.docPath.length == 0)
    {
        if (![OASavingTrackHelper.sharedInstance updatePointCoordinates:replacement.originalPoint
                                                           newLocation:item.point.position
                                                         removingPoint:removingPoint ? item.originalPoint : nil])
            return NO;
        dispatch_async(dispatch_get_main_queue(), ^{
            [_mapLayers.gpxRecMapLayer refreshGpxWaypoints];
        });
    }
    else if (![self applyWaypointChanges:@[replacement] deletingItems:removingPoint ? @[item] : @[] addingItems:@[]
                                docPath:item.docPath updateMap:YES])
    {
        return NO;
    }

    item.point = item.docPath.length > 0 ? replacement.point : replacement.originalPoint;
    item.originalPoint = replacement.originalPoint;
    item.gpxFile = replacement.gpxFile;
    item.groups = item.gpxFile.pointsGroups.allKeys;
    return YES;
}

- (BOOL)applyWaypointChanges:(NSArray<OAGpxWptItem *> *)items deletingItems:(NSArray<OAGpxWptItem *> *)deletedItems addingItems:(NSArray<OAGpxWptItem *> *)addedItems docPath:(NSString *)docPath updateMap:(BOOL)updateMap
{
    return [self applyWaypointChanges:items deletingItems:deletedItems addingItems:addedItems appearance:nil docPath:docPath updateMap:updateMap];
}

- (BOOL)applyWaypointChanges:(NSArray<OAGpxWptItem *> *)items deletingItems:(NSArray<OAGpxWptItem *> *)deletedItems addingItems:(NSArray<OAGpxWptItem *> *)addedItems appearance:(nullable WaypointsGroupAppearance *)appearance docPath:(NSString *)docPath updateMap:(BOOL)updateMap
{
    if (items.count == 0 && deletedItems.count == 0 && addedItems.count == 0)
        return NO;

    OAGPXAppearanceCollection *appearanceCollection = [OAGPXAppearanceCollection sharedInstance];
    if (docPath.length == 0)
    {
        if (addedItems.count > 0)
            return NO;
        OASavingTrackHelper *helper = [OASavingTrackHelper sharedInstance];
        if (deletedItems.count > 0)
        {
            NSMutableArray<OASWptPt *> *points = [NSMutableArray arrayWithCapacity:deletedItems.count];
            for (OAGpxWptItem *item in deletedItems)
            {
                if (!item.originalPoint)
                    return NO;
                [points addObject:item.originalPoint];
            }
            if (![helper deleteWpts:points])
                return NO;
        }
        for (OAGpxWptItem *item in items)
        {
            if (![helper saveWpt:item.point])
                return NO;
            [appearanceCollection selectColor:[appearanceCollection getColorItemWithValue:item.point.getColor]];
        }
        if (updateMap)
        {
            dispatch_async(dispatch_get_main_queue(), ^{
                [_mapLayers.gpxRecMapLayer refreshGpxWaypoints];
            });
        }
        return YES;
    }

    NSString *path = [OAUtilities absoluteGpxPathForPath:docPath];
    OASGpxFile *gpxFile = [self waypointGpxFileForPath:path];
    NSArray<OAGpxWptItem *> *allItems = [items arrayByAddingObjectsFromArray:deletedItems];
    NSArray<OASWptPt *> *storedPoints = [OAGpxWptItem storedPointsForItems:allItems inGpxFile:gpxFile];
    if (!storedPoints)
        return NO;
    NSArray<OASWptPt *> *removedPoints = [storedPoints subarrayWithRange:NSMakeRange(items.count, deletedItems.count)];

    NSArray<OASWptPt *> *previousPoints = [gpxFile.getPointsList copy];
    NSDictionary<NSString *, OASGpxUtilitiesPointsGroup *> *previousGroups = [gpxFile.pointsGroups copy];
    NSArray<NSString *> *previousGroupNames = gpxFile.pointsGroups.allKeys;
    NSString *previousAuthor = gpxFile.author;
    NSString *previousPath = gpxFile.path;
    int64_t previousModifiedTime = gpxFile.modifiedTime;
    int64_t previousPointsModifiedTime = gpxFile.pointsModifiedTime;

    // Serialize waypoint copies; the writer can also change extensionsWriters on unedited points.
    NSMapTable<OASWptPt *, OASWptPt *> *copies = [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsStrongMemory | NSPointerFunctionsObjectPointerPersonality
                                                                  valueOptions:NSPointerFunctionsStrongMemory];
    NSMutableArray<OASWptPt *> *editedPoints = [NSMutableArray arrayWithCapacity:previousPoints.count];
    for (OASWptPt *original in previousPoints)
    {
        OASWptPt *copy = [[OASWptPt alloc] initWithWptPt:original];
        copy.extensionsWriters = original.extensionsWriters
            ? [OASMutableDictionary dictionaryWithDictionary:original.extensionsWriters] : nil;
        [copies setObject:copy forKey:original];
        [editedPoints addObject:copy];
    }
    [gpxFile setPointsListPoints:editedPoints];
    for (NSString *key in previousGroupNames)
    {
        OASGpxUtilitiesPointsGroup *group = previousGroups[key];
        OASGpxUtilitiesPointsGroup *copy = [[OASGpxUtilitiesPointsGroup alloc] initWithName:group.name iconName:group.iconName
                                                                         backgroundType:group.backgroundType color:group.color
                                                                                 hidden:group.hidden pinned:group.pinned];
        for (OASWptPt *point in group.points)
            [copy.points addObject:[copies objectForKey:point] ?: point];
        gpxFile.pointsGroups[key] = copy;
    }
    [items enumerateObjectsUsingBlock:^(OAGpxWptItem *item, NSUInteger index, BOOL *stop) {
        [self updateStoredWaypoint:[copies objectForKey:storedPoints[index]] withPoint:item.point inGpxFile:gpxFile sourceFile:item.gpxFile];
    }];
    [appearance applyToGroupsOfPoints:[items valueForKey:@"point"] inGpxFile:gpxFile];
    if (removedPoints.count > 0)
    {
        NSMutableArray<OASWptPt *> *removedCopies = [NSMutableArray arrayWithCapacity:removedPoints.count];
        for (OASWptPt *point in removedPoints)
            [removedCopies addObject:[copies objectForKey:point]];
        [self removeStoredWaypoints:removedCopies inGpxFile:gpxFile];
    }
    for (OAGpxWptItem *item in addedItems)
    {
        OASWptPt *copy = [[OASWptPt alloc] initWithWptPt:item.point];
        copy.extensionsWriters = item.point.extensionsWriters
            ? [OASMutableDictionary dictionaryWithDictionary:item.point.extensionsWriters] : nil;
        [gpxFile addPointPoint:copy];
    }
    gpxFile.author = [OAAppVersion getFullVersionWithAppName];
    BOOL saved = [self writeWaypointGpxFile:gpxFile atPath:path];

    [gpxFile setPointsListPoints:previousPoints];
    [gpxFile.pointsGroups removeAllObjects];
    for (NSString *key in previousGroupNames)
        gpxFile.pointsGroups[key] = previousGroups[key];
    gpxFile.author = previousAuthor;
    gpxFile.path = previousPath;
    gpxFile.modifiedTime = previousModifiedTime;
    gpxFile.pointsModifiedTime = previousPointsModifiedTime;
    if (!saved)
        return NO;

    // Commit to the existing objects so the editor and renderer retain valid references.
    [items enumerateObjectsUsingBlock:^(OAGpxWptItem *item, NSUInteger index, BOOL *stop) {
        [self updateStoredWaypoint:storedPoints[index] withPoint:item.point inGpxFile:gpxFile sourceFile:item.gpxFile];
    }];
    [appearance applyToGroupsOfPoints:[items valueForKey:@"point"] inGpxFile:gpxFile];
    if (removedPoints.count > 0)
        [self removeStoredWaypoints:removedPoints inGpxFile:gpxFile];
    gpxFile.author = [OAAppVersion getFullVersionWithAppName];
    gpxFile.path = path;

    [allItems enumerateObjectsUsingBlock:^(OAGpxWptItem *item, NSUInteger index, BOOL *stop) {
        BOOL deleting = index >= items.count;
        OASWptPt *originalPoint = storedPoints[index];
        if (item.gpxFile && item.gpxFile != gpxFile)
        {
            originalPoint = item.originalPoint;
            if (deleting)
                [self removeStoredWaypoints:@[originalPoint] inGpxFile:item.gpxFile];
            else
                [self updateStoredWaypoint:originalPoint withPoint:storedPoints[index] inGpxFile:item.gpxFile sourceFile:nil];
        }
        item.originalPoint = deleting ? nil : originalPoint;
        if (!deleting)
        {
            item.gpxFile = item.gpxFile ?: gpxFile;
            [appearanceCollection selectColor:[appearanceCollection getColorItemWithValue:item.point.getColor]];
        }
    }];

    for (OAGpxWptItem *item in addedItems)
    {
        [gpxFile addPointPoint:item.point];
        item.gpxFile = gpxFile;
        [appearanceCollection selectColor:[appearanceCollection getColorItemWithValue:item.point.getColor]];
    }

    [self syncWaypointGpxFile:gpxFile atPath:path updateMap:updateMap];
    return YES;
}

- (BOOL)updateMetadata:(OASMetadata *)metadata oldPath:(NSString *)oldPath docPath:(NSString *)docPath
{
    if (!metadata)
        return NO;
    
    NSDictionary<NSString *, OASGpxFile *> *activeGpx = _selectedGpxHelper.activeGpx;
    for (NSString *key in activeGpx) {
        OASGpxFile *gpxFile = activeGpx[key];

        if (gpxFile == nil)
            continue;

        NSString *path = key;
        if ([path isEqualToString:oldPath])
        {
            gpxFile.metadata = [[OASMetadata alloc] initWithSource:metadata];
            if (gpxFile.isOsmAndOrigin && metadata.name)
                [gpxFile updateTrackNameNewName:metadata.name];

            [_selectedGpxHelper removeGpxFileWith:oldPath];
            [_selectedGpxHelper addGpxFile:gpxFile for:docPath];

            OASKFile *file = [[OASKFile alloc] initWithFilePath:docPath];
            gpxFile.author = [OAAppVersion getFullVersionWithAppName];
            OASKException *exception = [OASGpxUtilities.shared writeGpxFileFile:file gpxFile:gpxFile];
            if (!exception) {
                NSLog(@"writeGpxFileFile is true");
            } else {
                NSLog(@"writeGpxFileFile is false");
            }

            return YES;
        }
    }
    
    if (_gpxFilesTemp.count != 0)
    {
        OASGpxFile *gpxFile = _gpxFilesTemp.firstObject;
        gpxFile.metadata = [[OASMetadata alloc] initWithSource:metadata];
        if (gpxFile.isOsmAndOrigin && metadata.name)
            [gpxFile updateTrackNameNewName:metadata.name];

        OASKFile *file = [[OASKFile alloc] initWithFilePath:docPath];
        gpxFile.author = [OAAppVersion getFullVersionWithAppName];
        [OASGpxUtilities.shared writeGpxFileFile:file gpxFile:gpxFile];

        return YES;
    }
    
    return NO;
}

- (void)removeStoredWaypoints:(NSArray<OASWptPt *> *)points inGpxFile:(OASGpxFile *)gpxFile
{
    // Shared deleteWptPt uses equality, which can remove another collocated waypoint.
    NSMutableArray<OASWptPt *> *remainingPoints = [gpxFile.getPointsList mutableCopy];
    for (OASWptPt *point in points)
        [remainingPoints removeObjectIdenticalTo:point];
    [gpxFile setPointsListPoints:remainingPoints];
    for (OASGpxUtilitiesPointsGroup *group in gpxFile.pointsGroups.allValues)
    {
        for (OASWptPt *point in points)
            [group.points removeObjectIdenticalTo:point];
    }
    gpxFile.modifiedTime = (long)(NSDate.date.timeIntervalSince1970 * 1000.0);
    gpxFile.pointsModifiedTime = gpxFile.modifiedTime;
}

- (NSDictionary<NSString *, OASGpxFile *> *)gpxFilesForMap
{
    NSMutableDictionary<NSString *, OASGpxFile *> *gpxFilesDic = [NSMutableDictionary dictionary];
    NSDictionary<NSString *, OASGpxFile *> *activeGpx = [_selectedGpxHelper.activeGpx copy];
    __block NSString *tempGpxFilePath = nil;
    __block OASGpxFile *tempGpxFile = nil;
    [self runWithRenderSync:^{
        tempGpxFilePath = [_gpxFilePathTemp copy];
        tempGpxFile = _gpxFilesTemp.firstObject;
    }];

    if (activeGpx.allKeys.count > 0 || tempGpxFile)
    {
        for (NSString *key in activeGpx.allKeys) {
            OASGpxFile *gpxFile = activeGpx[key];
            if (gpxFile)
            {
                gpxFilesDic[key] = gpxFile;
            }
        }
        if (tempGpxFilePath && tempGpxFile)
        {
            gpxFilesDic[tempGpxFilePath] = tempGpxFile;
        }
    }
    return gpxFilesDic;
}

- (void)initRendererWithGpxTracks
{
    NSDictionary<NSString *, OASGpxFile *> *gpxFilesDic = [self gpxFilesForMap];
    [self runWithRenderSync:^{
        [_mapLayers.gpxMapLayer refreshGpxTracks:gpxFilesDic reset:YES];
    }];
    
    [_gpxTracksRefreshedObservable notifyEvent];
}

- (void)refreshGpxTracks
{
    [self runWithRenderSync:^{
        [_mapLayers.gpxMapLayer resetLayer];
    }];
    if (![_selectedGpxHelper buildGpxList])
        [self initRendererWithGpxTracks];
}

- (UIColor *) getTransportRouteColor:(BOOL)nightMode renderAttrName:(NSString *)renderAttrName
{
    __block UIColor *color = nil;
    [self runWithRenderSync:^{
        if (_mapPresentationEnvironment)
            color = UIColorFromARGB(_mapPresentationEnvironment->getTransportRouteColor(nightMode, QString::fromNSString(renderAttrName)).argb);
    }];
    return color;
}

- (NSDictionary<NSString *, NSNumber *> *) getGpxColors
{
    __block NSDictionary<NSString *, NSNumber *> *colors = @{};
    [self runWithRenderSync:^{
        if (!_mapPresentationEnvironment)
            return;

        const auto &gpxColorsMap = _mapPresentationEnvironment->getGpxColors();
        NSMutableDictionary<NSString *, NSNumber *> *result = [NSMutableDictionary dictionary];
        QHashIterator<QString, int> it(gpxColorsMap);
        while (it.hasNext()) {
            it.next();
            NSString *key = (0 == it.key().length()) ? (@"") : (it.key().toNSString());
            NSNumber *value = @(it.value());
            [result setObject:value forKey:key];
        }
        colors = result;
    }];
    return colors;
}

- (NSDictionary<NSString *, NSArray<NSNumber *> *> *) getGpxWidth
{
    __block NSDictionary<NSString *, NSArray<NSNumber *> *> *width = @{};
    [self runWithRenderSync:^{
        auto gpxWidthMap = _mapPresentationEnvironment ? _mapPresentationEnvironment->getGpxWidth() : QHash<QString, QList<int>>();
        if (gpxWidthMap.isEmpty())
        {
            const auto defaultRenderer = _app.defaultRenderer;
            if (defaultRenderer)
                gpxWidthMap = defaultRenderer->getGpxWidth();
        }
        NSMutableDictionary<NSString *, NSArray<NSNumber *> *> *result = [NSMutableDictionary dictionary];
        QHashIterator<QString, QList<int>> it(gpxWidthMap);
        while (it.hasNext()) {
            it.next();
            NSString *key = (0 == it.key().length()) ? (@"") : (it.key().toNSString());
            NSMutableArray<NSNumber *> *values = [NSMutableArray array];
            QList<int> itValues = it.value();
            for (int itValue : itValues)
            {
                [values addObject:@(itValue)];
            }
            result[key] = values;
        }
        width = result;
    }];
    return width;
}

- (NSDictionary<NSString *, NSNumber *> *) getLineRenderingAttributes:(NSString *)renderAttrName
{
    __block NSDictionary<NSString *, NSNumber *> *attributes = nil;
    [self runWithRenderSync:^{
        if (_mapPresentationEnvironment)
        {
            NSMutableDictionary<NSString *, NSNumber *> *result = [NSMutableDictionary new];
            QHash<QString, int> renderingAttrs = _mapPresentationEnvironment->getLineRenderingAttributes(QString::fromNSString(renderAttrName));
            QHashIterator<QString, int> it(renderingAttrs);
            while (it.hasNext()) {
                it.next();
                NSString *key = 0 == it.key().length() ? @"" : it.key().toNSString();
                NSNumber *value = @(it.value());
                
                [result setObject:value forKey:key];
            }
            attributes = [[NSDictionary<NSString *, NSNumber *> alloc] initWithDictionary:result];
        }
    }];
    return attributes;
}

- (NSDictionary<NSString *, NSNumber *> *) getRoadRenderingAttributes:(NSString *)renderAttrName additionalSettings:(NSDictionary<NSString *, NSString*> *) additionalSettings
{
    __block NSDictionary<NSString *, NSNumber *> *attributes = @{kUndefinedAttr : @(0xFFFFFFFF)};
    [self runWithRenderSync:^{
        if (_mapPresentationEnvironment && additionalSettings)
        {
            const auto& pair = _mapPresentationEnvironment->getRoadRenderingAttributes(QString::fromNSString(renderAttrName), [OANativeUtilities dictionaryToQHash:additionalSettings]);
            attributes = @{pair.first.toNSString() : @(pair.second)};
        }
    }];
    return attributes;
}

@synthesize framePreparedObservable = _framePreparedObservable;

- (BOOL) isMyLocationVisible
{
    CLLocation *myLocation = _app.locationServices.lastKnownLocation;
    return myLocation ? [self isLocationVisible:myLocation.coordinate.latitude longitude:myLocation.coordinate.longitude] : YES;
}

- (BOOL) isLocationVisible:(double)latitude longitude:(double)longitude
{
    OAMapRendererView* renderView = (OAMapRendererView*)self.view;
    OsmAnd::PointI location31(OsmAnd::Utilities::get31TileNumberX(longitude), OsmAnd::Utilities::get31TileNumberY(latitude));
    OsmAnd::AreaI visibleArea = [renderView getVisibleBBox31];
    return (visibleArea.topLeft.x < location31.x && visibleArea.topLeft.y < location31.y && visibleArea.bottomRight.x > location31.x && visibleArea.bottomRight.y > location31.y);
}

- (QuadRect *)visibleLatLonBBox
{
    OAMapRendererView *renderView = (OAMapRendererView *)self.view;
    OsmAnd::AreaI visibleArea = [renderView getVisibleBBox31];
    return [[QuadRect alloc] initWithLeft:OsmAnd::Utilities::get31LongitudeX(visibleArea.left())
                                      top:OsmAnd::Utilities::get31LatitudeY(visibleArea.top())
                                    right:OsmAnd::Utilities::get31LongitudeX(visibleArea.right())
                                   bottom:OsmAnd::Utilities::get31LatitudeY(visibleArea.bottom())];
}

- (void) updateLocation:(CLLocation *)newLocation heading:(CLLocationDirection)newHeading
{
    [_mapLayers.myPositionLayer updateLocation:newLocation heading:newHeading];
    if (!OARoutingHelper.sharedInstance.isPublicTransportMode)
        [_mapLayers.routeMapLayer refreshRoute:NO];
}

#pragma mark - OARouteInformationListener

- (void) newRouteIsCalculated:(BOOL)newRoute
{
    OARoutingHelper *helper = [OARoutingHelper sharedInstance];
    OATransportRoutingHelper *transportHelper = OATransportRoutingHelper.sharedInstance;
    NSString *error = helper.isPublicTransportMode ? [transportHelper getLastRouteCalcError] : [helper getLastRouteCalcError];
    OABBox routeBBox;
    routeBBox.top = DBL_MAX;
    routeBBox.bottom = DBL_MAX;
    routeBBox.left = DBL_MAX;
    routeBBox.right = DBL_MAX;
    if ([helper isRouteCalculated] && !error && !helper.isPublicTransportMode)
    {
        routeBBox = [helper getBBox];
    }
    else if (helper.isPublicTransportMode && transportHelper.getRoutes.size() > 0)
    {
        routeBBox = [transportHelper getBBox];
    }
    else
    {
        if (!helper.isPublicTransportMode)
        {
            dispatch_async(dispatch_get_main_queue(), ^{
                [AlertPresenter showRouteCalculationErrorAlert:error from:self];
            });
        }
    }
    
    dispatch_async(dispatch_get_main_queue(), ^{
        [OARootViewController.instance.mapPanel refreshMap];
        if (OARoutingHelper.sharedInstance.isPublicTransportMode)
            [_mapLayers.routeMapLayer refreshRoute];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (newRoute && [helper isRoutePlanningMode] && routeBBox.left != DBL_MAX)
                [OARootViewController.instance.mapPanel displayCalculatedRouteOnMap:CLLocationCoordinate2DMake(routeBBox.top, routeBBox.left)
                                                                        bottomRight:CLLocationCoordinate2DMake(routeBBox.bottom, routeBBox.right)
                                                               changeElevationAngle:NO
                                                                           animated:NO];
        });
    });
}

- (void) routeWasUpdated
{
}

- (void) routeWasCancelled
{
    [self runWithRenderSync:^{
        [_mapLayers.routeMapLayer resetLayer];
    }];
}

- (void) routeWasFinished
{
    [self runWithRenderSync:^{
        [_mapLayers.routeMapLayer resetLayer];
    }];
}

- (OAMapRendererEnvironment *)mapRendererEnv
{
    return [[OAMapRendererEnvironment alloc] initWithObjects:_obfMapObjectsProvider
                                  mapPresentationEnvironment:_mapPresentationEnvironment
                                             mapPrimitiviser:_mapPrimitiviser
                                       mapPrimitivesProvider:_mapPrimitivesProvider
                                   mapObjectsSymbolsProvider:_obfMapSymbolsProvider
                                           obfsDataInterface:_obfsDataInterface
                                           geoTiffCollection:_geoTiffCollection];
}

- (OAMapPresentationEnvironment *)mapPresentationEnv
{
    return [[OAMapPresentationEnvironment alloc] initWithEnvironment:_mapPresentationEnvironment];
}

- (void) updateTapRulerLayer
{
    [self.mapLayers.rulerByTapControlLayer updateLayer];
}

- (void)getAltitudeForMapCenter:(void (^ _Nonnull)(float height))callback
{
    auto centerPixel = _mapView.getCenterPixel;
    OsmAnd::PointI elevatedPoint = OsmAnd::PointI();
    if ([_mapView getLocationFromElevatedPoint:centerPixel location31:&elevatedPoint])
        [self getAltitudeForPoint:elevatedPoint callback:callback];
    else
        callback(kMinAltitudeValue);
}

- (void)getAltitudeForLatLon:(CLLocationCoordinate2D)latLon callback:(void (^ _Nonnull)(float height))callback
{
    OsmAnd::PointI point = OsmAnd::Utilities::convertLatLonTo31(OsmAnd::LatLon(latLon.latitude, latLon.longitude));
    return [self getAltitudeForPoint:point callback:callback];
}

- (void)getAltitudeForPoint:(OsmAnd::PointI)point callback:(void (^ _Nonnull)(float height))callback
{
    double altitude = [_mapView getLocationHeightInMeters:point];
    if (altitude > kMinAltitudeValue)
    {
        callback(altitude);
    }
    else
    {
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
            QList<float> heights = [self getHeightsForPoints:QList<OsmAnd::PointI>({point})];
            callback(heights.count() > 0 ? heights[0] : kMinAltitudeValue);
        });
    }
}

- (QList<float>)getHeightsForPoints:(QList<OsmAnd::PointI>)points
{
    QList<float> heights;
    _geoTiffCollection->calculateHeights(OsmAnd::ZoomLevel14, _mapView.elevationDataTileSize, points, heights);
    return heights;
}

- (void)fetchAltitudesForCoordinates:(NSArray<NSValue *> *)coordinates callback:(void (^ _Nonnull)(NSArray<NSNumber *> *heights))callback
{
    NSUInteger count = coordinates.count;
    NSMutableArray<NSNumber *> *results = [NSMutableArray arrayWithCapacity:count];
    for (NSUInteger i = 0; i < count; i++)
        [results addObject:@(kMinAltitudeValue)];

    NSMutableArray<NSNumber *> *missingIndices = [NSMutableArray array];
    QList<OsmAnd::PointI> missingPoints;

    for (NSUInteger i = 0; i < count; i++)
    {
        CLLocationCoordinate2D coord;
        [coordinates[i] getValue:&coord];
        OsmAnd::PointI point = OsmAnd::Utilities::convertLatLonTo31(OsmAnd::LatLon(coord.latitude, coord.longitude));
        double altitude = [_mapView getLocationHeightInMeters:point];
        if (altitude > kMinAltitudeValue)
        {
            results[i] = @(altitude);
        }
        else
        {
            [missingIndices addObject:@(i)];
            missingPoints.push_back(point);
        }
    }

    if (missingIndices.count == 0)
    {
        callback([results copy]);
        return;
    }

    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        QList<float> heights = [self getHeightsForPoints:missingPoints];
        for (NSUInteger j = 0; j < (NSUInteger)missingIndices.count; j++)
        {
            NSUInteger idx = missingIndices[j].unsignedIntegerValue;
            results[idx] = (j < (NSUInteger)heights.count()) ? @(heights[(qsizetype)j]) : @(kMinAltitudeValue);
        }
        callback([results copy]);
    });
}

- (void)fitTrackOnMap:(LineChartView *)lineChartView
             startPos:(double)startPos
               endPos:(double)endPos
             location:(CLLocationCoordinate2D)location
             forceFit:(BOOL)forceFit
             analysis:(OASGpxTrackAnalysis *)analysis
              segment:(OASTrkSegment *)segment
     trackChartHelper:(TrackChartHelper *)trackChartHelper
{
    OASKQuadRect *rect = [trackChartHelper getRect:lineChartView
                                          startPos:startPos
                                            endPos:endPos
                                          analysis:analysis
                                           segment:segment];
    [self fitTrackOnMapWithRect:rect
                       location:location
                       forceFit:forceFit
               trackChartHelper:trackChartHelper];
}

- (void)fitTrackOnMapWithRect:(OASKQuadRect *)rect
                     location:(CLLocationCoordinate2D)location
                     forceFit:(BOOL)forceFit
             trackChartHelper:(TrackChartHelper *)trackChartHelper
{
    if (rect.left == 0 || rect.right == 0)
        return;

    auto point = OsmAnd::Utilities::convertLatLonTo31(OsmAnd::LatLon(location.latitude, location.longitude));
    CGPoint mapPoint;
    [self.mapView convert:&point toScreen:&mapPoint checkOffScreen:YES];

    if (forceFit && [trackChartHelper.delegate respondsToSelector:@selector(centerMapOnBBox:)])
    {
        [trackChartHelper.delegate centerMapOnBBox:rect];
    }
    else if (CLLocationCoordinate2DIsValid(location)
             && !CGRectContainsPoint(trackChartHelper.screenBBox, mapPoint))
    {
        if (!trackChartHelper.isLandscape && [trackChartHelper.delegate respondsToSelector:@selector(adjustViewPort:)])
            [trackChartHelper.delegate adjustViewPort:trackChartHelper.isLandscape];
        [self goToPosition:[OANativeUtilities convertFromPointI:point]
                  animated:YES];
    }
}

@end
