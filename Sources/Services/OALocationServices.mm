//
//  OALocationServices.m
//  OsmAnd
//
//  Created by Alexey Pelykh on 2/25/14.
//  Copyright (c) 2014 OsmAnd. All rights reserved.
//

#import "OALocationServices.h"
#import <UIKit/UIKit.h>
#import "OAAppData.h"
#import "OsmAndApp.h"
#import "OAAutoObserverProxy.h"
#import "OAObservable.h"
#import "OAUtilities.h"
#import "OALog.h"
#import "Localization.h"
#import "OAAppSettings.h"
#import "OASimulationProvider.h"
#import "OARoutingHelper.h"
#import "OARoutingHelper+cpp.h"
#import "OAVoiceRouter.h"
#import "OALocationSimulation.h"
#import "OAWaypointHelper.h"
#import "OASavingTrackHelper.h"
#import "OsmAnd_Maps-Swift.h"
#import "OAAverageSpeedComputer.h"
#import "OAPluginsHelper.h"

#define _(name) OALocationServices__##name
#define commonInit _(commonInit)
#define deinit _(deinit)

#define LOST_LOCATION_CHECK_DELAY 18.0
#define START_LOCATION_SIMULATION_DELAY 2.0
#define ACCURACY_FOR_GPX_AND_ROUTING 50.0

typedef NS_ENUM(NSUInteger, OALocationSource)
{
    OALocationSourceNone,
    OALocationSourceSystem,
    OALocationSourceTunnel,
    OALocationSourceExternal,
    OALocationSourceRouteSimulation
};

@interface OALocationServices () <CLLocationManagerDelegate>
@end

@implementation OALocationServices
{
    OsmAndAppInstance _app;
    OARoutingHelper *_routingHelper;
    OAAppSettings *_settings;

    NSObject* _lock;

    CLLocationManager* _manager;
    BOOL _locationActive;
    BOOL _compassActive;
    BOOL _externalProviderActive;
    NSObject *_externalProviderSession;

    OAAutoObserverProxy* _mapModeObserver;
    OAAutoObserverProxy* _followTheRouteObserver;
    OAAutoObserverProxy* _simulateRoutingObserver;
    OAAutoObserverProxy *_trackRecordingObserver;

    BOOL _waitingForAuthorization;

    CLLocation* _lastLocation;
    NSDate *_systemLocationAuthorizedSince;
    OALocationSource _lastLocationSource;
    NSObject *_lastLocationSession;
    CLLocationDirection _lastHeading;
    CLLocationDirection _lastMagneticHeading;
    
    BOOL _gpsSignalLost;
    OASimulationProvider *_simulatePosition;
    CLLocation *_locationStartSim;
    OALocationSource _scheduledTunnelOrigin;
    NSObject *_scheduledTunnelSession;
    OALocationSource _tunnelOrigin;
    NSObject *_tunnelSession;

    BOOL _isSuspended;
    
    NSDate *_locationLostTime;
}

- (instancetype) initWith:(OsmAndAppInstance)app
{
    self = [super init];
    if (self) {
        [self commonInit:app];
    }
    return self;
}

- (void)dealloc
{
    [self deinit];
}

- (void) commonInit:(OsmAndAppInstance)app
{
    _app = app;
    _settings = [OAAppSettings sharedManager];
    _routingHelper = [OARoutingHelper sharedInstance];

    _lock = [[NSObject alloc] init];

    _locationActive = NO;
    _compassActive = NO;
    _externalProviderActive = NO;
    _statusObservable = [[OAObservable alloc] init];

    _stateObservable = [[OAObservable alloc] init];

    _mapModeObserver = [[OAAutoObserverProxy alloc] initWith:self
                                                 withHandler:@selector(onMapModeChanged)
                                                  andObserve:_app.mapModeObservable];

    _followTheRouteObserver = [[OAAutoObserverProxy alloc] initWith:self
                                                         withHandler:@selector(onFollowTheRouteChanged)
                                                          andObserve:_app.followTheRouteObservable];

    _simulateRoutingObserver = [[OAAutoObserverProxy alloc] initWith:self
                                                         withHandler:@selector(onSimulateRoutingChanged)
                                                          andObserve:_app.simulateRoutingObservable];

    _trackRecordingObserver = [[OAAutoObserverProxy alloc] initWith:self
                                                     withHandler:@selector(onTrackRecordingChanged)
                                                      andObserve:_app.trackStartStopRecObservable];

    _waitingForAuthorization = NO;

    _lastLocation = nil;
    _lastHeading = NAN;
    _lastMagneticHeading = NAN;
    _updateLocationObserver = [[OAObservable alloc] init];
    _updateHeadingObserver = [[OAObservable alloc] init];
    _updateFirstTimeObserver = [[OAObservable alloc] init];

    _locationSimulation = [[OALocationSimulation alloc] init];
    
    _isSuspended = NO;

    NSNotificationCenter* notificationCenter = [NSNotificationCenter defaultCenter];
    [notificationCenter addObserver:self
                           selector:@selector(onDeviceOrientationDidChange)
                               name:OAScreenOrientationHelper.screenOrientationChangedKey
                             object:nil];
    [notificationCenter addObserver:self
                           selector:@selector(onDeviceBatteryStateDidChange)
                               name:UIDeviceBatteryLevelDidChangeNotification
                             object:nil];
    [notificationCenter addObserver:self
                           selector:@selector(onApplicationWillEnterForeground)
                               name:UIApplicationWillEnterForegroundNotification
                             object:nil];
    [notificationCenter addObserver:self
                           selector:@selector(onApplicationDidEnterBackground)
                               name:UIApplicationDidEnterBackgroundNotification
                             object:nil];
}

- (void) deinit
{
    NSNotificationCenter* notificationCenter = [NSNotificationCenter defaultCenter];
    [notificationCenter removeObserver:self
                                  name:OAScreenOrientationHelper.screenOrientationChangedKey
                                object:nil];
    [notificationCenter removeObserver:self
                                  name:UIDeviceBatteryLevelDidChangeNotification
                                object:nil];
    [notificationCenter removeObserver:self
                                  name:UIApplicationWillEnterForegroundNotification
                                object:nil];
    [notificationCenter removeObserver:self
                                  name:UIApplicationDidEnterBackgroundNotification
                                object:nil];
}

- (CLLocationManager*) getLocationManager
{
    if (_manager)
        return _manager;

    if ([NSThread isMainThread])
    {
        _manager = [[CLLocationManager alloc] init];
        _manager.delegate = self;
        _manager.distanceFilter = kCLDistanceFilterNone;
        _manager.pausesLocationUpdatesAutomatically = NO;
        if ([_manager respondsToSelector:@selector(allowsBackgroundLocationUpdates)])
            _manager.allowsBackgroundLocationUpdates = YES;

        return _manager;
    }
    return nil;
}

- (BOOL) available
{
    return [CLLocationManager locationServicesEnabled];
}

- (BOOL) compassPresent
{
    return [CLLocationManager headingAvailable];
}

- (BOOL) allowed
{
    CLLocationManager *manager = self.getLocationManager;
    CLAuthorizationStatus authorizationStatus = manager ? manager.authorizationStatus : kCLAuthorizationStatusNotDetermined;
    return authorizationStatus == kCLAuthorizationStatusAuthorizedAlways || authorizationStatus == kCLAuthorizationStatusAuthorizedWhenInUse;
}

- (BOOL) denied
{
    CLLocationManager *manager = self.getLocationManager;
    return manager ? manager.authorizationStatus == kCLAuthorizationStatusDenied : YES;
}

@synthesize stateObservable = _stateObservable;

- (OALocationServicesStatus)status
{
    @synchronized(_lock)
    {
        if (_waitingForAuthorization)
            return OALocationServicesStatusAuthorizing;
        if (_isSuspended)
            return OALocationServicesStatusSuspended;
        return (_locationActive || _compassActive || _externalProviderActive) ? OALocationServicesStatusActive : OALocationServicesStatusInactive;
    }
}

@synthesize statusObservable = _statusObservable;

- (BOOL) externalProviderActive
{
    @synchronized(_lock)
    {
        return _externalProviderActive;
    }
}

- (BOOL) doStart
{
    CLLocationManager *manager = self.getLocationManager;

    // Do nothing if manager is not initialized or waiting for authorization
    if (!manager || self.status == OALocationServicesStatusAuthorizing)
        return NO;
    if (_externalProviderActive)
        return NO;
    
    BOOL didChange = NO;
    
    [self updateDeviceOrientation];
    
    // Set desired accuracy depending on app mode, and query for updates
    if (!_locationActive)
    {
        _waitingForAuthorization = !self.allowed;
        
        if (!self.allowed &&
            [manager respondsToSelector:@selector(requestAlwaysAuthorization)])
        {
            [manager requestAlwaysAuthorization];
        }
        
        manager.desiredAccuracy = [self desiredAccuracy];
        [manager startUpdatingLocation];
        _locationActive = YES;
        didChange = YES;
        
        OALog(@"Setting desired location accuracy to %f", manager.desiredAccuracy);
    }
    
    // Also, if compass is available, query it for updates
    if (!_compassActive && [CLLocationManager headingAvailable])
    {
        [manager startUpdatingHeading];
        _compassActive = YES;
        didChange = YES;
    }

    return didChange;
}

- (void) start
{
    @synchronized(_lock)
    {
        if ([self doStart])
        {
            OALog(@"Started location services");
            
            [_statusObservable notifyEvent];
        }
    }
}

- (BOOL) doStop
{
    BOOL didChange = [self doStopSystemLocation];

    if (_externalProviderActive)
    {
        _externalProviderActive = NO;
        _externalProviderSession = nil;
        didChange = YES;
    }

    return didChange;
}

- (BOOL) doStopSystemLocation
{
    CLLocationManager *manager = self.getLocationManager;
    BOOL didChange = NO;

    if (_waitingForAuthorization)
    {
        _waitingForAuthorization = NO;
        didChange = YES;
    }

    if (manager && _locationActive)
    {
        [manager stopUpdatingLocation];
        _locationActive = NO;
        didChange = YES;
    }
    
    if (manager && _compassActive)
    {
        [manager stopUpdatingHeading];
        _compassActive = NO;
        didChange = YES;
    }
    
    return didChange;
}

- (void) stop
{
    @synchronized(_lock)
    {
        if ([self doStop])
        {
            OALog(@"Stopped location services");
            
            [_statusObservable notifyEvent];
        }
    }
}

- (void)resume
{
    @synchronized(_lock)
    {
        BOOL wasSuspended = _isSuspended;
        _isSuspended = NO;
        BOOL didStart = [self doStart];
        if (didStart || wasSuspended)
        {
            OALog(@"Resumed location services");
            [_statusObservable notifyEvent];
        }
    }
}

- (void)suspend
{
    @synchronized(_lock)
    {
        if ([self doStop])
        {
            OALog(@"Suspended location services");

            _isSuspended = YES;

            [_statusObservable notifyEvent];
        }
    }
}

- (CLLocation*) lastKnownLocation
{
    //return [[CLLocation alloc] initWithLatitude:44.953197568579 longitude:34.097549412400];

    @synchronized(_lock)
    {
        return _lastLocation;
    }
}

- (nullable CLLocation *)currentLocation
{
    @synchronized(_lock)
    {
        OALocationSource source = _lastLocationSource;
        if (source == OALocationSourceTunnel)
        {
            if (!_simulatePosition)
                return nil;
            source = _tunnelOrigin;
        }

        switch (source)
        {
            case OALocationSourceSystem:
                return _lastLocationSession && _lastLocationSession == _systemLocationAuthorizedSince
                    && self.allowed && self.status == OALocationServicesStatusActive ? _lastLocation : nil;
            case OALocationSourceExternal:
                return _lastLocationSession && _lastLocationSession == _externalProviderSession ? _lastLocation : nil;
            case OALocationSourceRouteSimulation:
                return self.isRouteAnimating ? _lastLocation : nil;
            case OALocationSourceNone:
            case OALocationSourceTunnel:
                return nil;
        }
    }
}

- (CLLocationDirection) lastKnownHeading
{
    @synchronized(_lock)
    {
        if (!isnan(_lastHeading))
            return _lastHeading;
        else
            return -1.0;
    }
}

- (CLLocationDirection) lastKnownMagneticHeading
{
    @synchronized(_lock)
    {
        if (!isnan(_lastMagneticHeading))
            return _lastMagneticHeading;
        else
            return 0;
    }
}

- (CLLocationDegrees) lastKnownDeclination
{
    @synchronized(_lock)
    {
        if (!isnan(_lastHeading) && !isnan(_lastMagneticHeading))
        {
            CLLocationDegrees res = _lastHeading - _lastMagneticHeading;
            EOAAngularConstant unit = [_settings.angularUnits get];
            if (unit == DEGREES && [_settings.showRelativeBearing get])
                return res > 180 ? res - 360 : res;
            else
                return res;
        }
        else
        {
            return 0;
        }
    }
}

@synthesize updateLocationObserver = _updateLocationObserver;
@synthesize updateHeadingObserver = _updateHeadingObserver;
@synthesize updateFirstTimeObserver = _updateFirstTimeObserver;

- (void) updateDeviceOrientation
{
    CLLocationManager *manager = self.getLocationManager;
    if (!manager)
        return;

    const UIInterfaceOrientation interfaceOrientation = [[OAScreenOrientationHelper sharedInstance] getCurrentInterfaceOrientation];
    CLDeviceOrientation clDeviceOrientation;
    switch (interfaceOrientation)
    {
        case UIInterfaceOrientationPortrait:
            clDeviceOrientation = CLDeviceOrientationPortrait;
            break;
        case UIInterfaceOrientationPortraitUpsideDown:
            clDeviceOrientation = CLDeviceOrientationPortraitUpsideDown;
            break;
        case UIInterfaceOrientationLandscapeLeft:
            clDeviceOrientation = CLDeviceOrientationLandscapeLeft;
            break;
        case UIInterfaceOrientationLandscapeRight:
            clDeviceOrientation = CLDeviceOrientationLandscapeRight;
            break;
        default:
            clDeviceOrientation = CLDeviceOrientationUnknown;
            break;
    }
    manager.headingOrientation = clDeviceOrientation;
}

- (CLLocationAccuracy) desiredAccuracy
{
    UIDeviceBatteryState batteryState = [UIDevice currentDevice].batteryState;

    // In case device is plugged-in, there's no reason to save battery
    if (batteryState == UIDeviceBatteryStateFull || batteryState == UIDeviceBatteryStateCharging)
        return kCLLocationAccuracyBestForNavigation;

    // In case app is in navigation mode, also best possible is needed
    if ([_routingHelper isFollowingMode])
        return kCLLocationAccuracyBestForNavigation;

    // In case app is in browsing mode and user is following map, a bit less than best accuracy is needed
    if (_settings.mapSettingTrackRecording)
        return kCLLocationAccuracyBest;

    // If just tracking position while browsing, it's safe to use medium accuracy
    if (_app.mapMode == OAMapModePositionTrack)
        return kCLLocationAccuracyNearestTenMeters;

    // If user is just browsing map, 100 meter accuracy should be ok
    if (_app.mapMode == OAMapModeFree)
        return kCLLocationAccuracyHundredMeters;

    // By default set minimal accuracy
    return kCLLocationAccuracyThreeKilometers;
}

- (void)updateRequestedAccuracy
{
    CLLocationManager *manager = self.getLocationManager;
    if (!manager)
        return;
    if (_externalProviderActive)
        return;

    CLLocationAccuracy newDesiredAccuracy = [self desiredAccuracy];
    OALocationServicesStatus status = self.status;
    if (manager.desiredAccuracy == newDesiredAccuracy
        || (status != OALocationServicesStatusActive && status != OALocationServicesStatusAuthorizing))
        return;

    @synchronized(_lock)
    {
        manager.desiredAccuracy = newDesiredAccuracy;
    }
}

- (BOOL) shouldBeRunningInBackground
{
    if (_settings.mapSettingTrackRecording || [_routingHelper isFollowingMode] || UIApplication.sharedApplication.isCarPlayConnected)
        return YES;

    return NO;
}

- (BOOL)shouldRestartSystemLocationAfterExternalProviderReset
{
    return !_isSuspended
        && (_app.mapMode == OAMapModePositionTrack
            || _settings.mapSettingTrackRecording
            || [_routingHelper isFollowingMode]
            || UIApplication.sharedApplication.isCarPlayConnected);
}

- (void) onMapModeChanged
{
    dispatch_async(dispatch_get_main_queue(), ^{
        // If services are running, simply update accuracy
        OALocationServicesStatus status = self.status;
        if (status == OALocationServicesStatusActive || status == OALocationServicesStatusAuthorizing)
        {
            [self updateRequestedAccuracy];
        }
        // If map mode is OAMapModePositionTrack and services are not running,
        // launch them (except if waiting for user authorization).
        else if (_app.mapMode == OAMapModePositionTrack)
        {
            [self start];
        }
    });
}

- (void) onFollowTheRouteChanged
{
    dispatch_async(dispatch_get_main_queue(), ^{
        // If services are running, simply update accuracy
        OALocationServicesStatus status = self.status;
        if (status == OALocationServicesStatusActive || status == OALocationServicesStatusAuthorizing)
            [self updateRequestedAccuracy];
        else
            [self start];
    });
}

- (void)onTrackRecordingChanged
{
    dispatch_async(dispatch_get_main_queue(), ^{
        OALocationServicesStatus status = self.status;
        if (status == OALocationServicesStatusActive || status == OALocationServicesStatusAuthorizing)
            [self updateRequestedAccuracy];
        else if (_settings.mapSettingTrackRecording)
        {
            if (status == OALocationServicesStatusSuspended)
                [self resume];
            else
                [self start];
        }
    });
}

- (void) onSimulateRoutingChanged
{
    if (!_settings.simulateNavigation && [_locationSimulation isRouteAnimating])
        [_locationSimulation startStopRouteAnimation];
}

- (void) onDeviceOrientationDidChange
{
    [self updateDeviceOrientation];
}

- (void) onDeviceBatteryStateDidChange
{
    [self updateRequestedAccuracy];
}

- (void)resumeForCarPlayIfSuspended
{
    if (self.status == OALocationServicesStatusSuspended)
        [self resume];
}

- (void)suspendAfterCarPlayDisconnectIfIdle
{
    UIScene *phoneScene = UIApplication.sharedApplication.mainScene;
    if (phoneScene && (phoneScene.activationState == UISceneActivationStateForegroundActive
                       || phoneScene.activationState == UISceneActivationStateForegroundInactive))
        return;

    if (![self shouldBeRunningInBackground])
        [self suspend];
}

- (void) onApplicationDidEnterBackground
{
    OALocationServicesStatus status = self.status;
    BOOL isRunning = (status == OALocationServicesStatusActive || status == OALocationServicesStatusAuthorizing);
    if (isRunning && ![self shouldBeRunningInBackground])
    {
        OALog(@"Stopping location services when application went to background");

        [self suspend];
    }
    else
    {
        [self setupDistanceFilter:YES];
    }
}


- (void) onApplicationWillEnterForeground
{
    OALocationServicesStatus status = self.status;
    BOOL isRunning = (status == OALocationServicesStatusActive || status == OALocationServicesStatusAuthorizing);
    if (!isRunning && _isSuspended)
    {
        OALog(@"Starting location services when application going to foreground");

        [self resume];
    }
    else
    {
        [self setupDistanceFilter:NO];
    }
}

- (void) setupDistanceFilter:(BOOL)enable
{
    CLLocationManager *manager = self.getLocationManager;
    if (!manager)
        return;

    if (enable)
        manager.distanceFilter = [_settings.applicationMode.get getBackgroundDistanceFilter];
    else
        manager.distanceFilter = kCLDistanceFilterNone;
}

+ (BOOL) isPointAccurateForRouting:(CLLocation *)loc
{
    return loc && loc.horizontalAccuracy >= 0 && loc.horizontalAccuracy < ACCURACY_FOR_GPX_AND_ROUTING * 3 / 2;
}

- (void) onLocationLost
{
    if (_externalProviderActive)
        return;

    _gpsSignalLost = YES;
    if ([_routingHelper isFollowingMode] && [_routingHelper getLeftDistance] > 0)
        [[_routingHelper getVoiceRouter] gpsLocationLost];
    
    [self setLocation:nil source:OALocationSourceNone];
}

- (void) startLocationSimulation:(CLLocation *)location
{
    NSArray<OASRouteSegmentResult *> *tunnel = [_routingHelper getUpcomingTunnel:250];
    if (tunnel.count > 0)
    {
        OASimulationProvider *provider = [[OASimulationProvider alloc] init];
        [provider startSimulation:tunnel currentLocation:location];
        @synchronized(_lock)
        {
            _tunnelOrigin = _scheduledTunnelOrigin;
            _tunnelSession = _scheduledTunnelSession;
            _simulatePosition = provider;
        }
        [self simulatePositionImpl];
    }
}

- (void) simulatePosition
{
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(simulatePositionImpl) object:nil];
    [self performSelector:@selector(simulatePositionImpl) withObject:nil afterDelay:0.6];
}

- (void) simulatePositionImpl
{
    OASimulationProvider *provider = _simulatePosition;
    if (provider)
    {
        OALocation *loc = [provider getSimulatedLocationForTunnel];
        if (loc)
        {
            [self setLocation:loc source:OALocationSourceTunnel];
            [self simulatePosition];
        }
        else
        {
            @synchronized(_lock)
            {
                if (_simulatePosition == provider)
                {
                    _simulatePosition = nil;
                    _tunnelOrigin = OALocationSourceNone;
                    _tunnelSession = nil;
                    [_updateLocationObserver notifyEvent];
                }
            }
        }
    }
}

- (void)scheduleLocationLostCheck:(CLLocation *)location source:(OALocationSource)source session:(NSObject *)session
{
    if (location)
    {
        if ([_routingHelper isFollowingMode] && [_routingHelper getLeftDistance] > 0 && !_simulatePosition)
        {
            dispatch_async(dispatch_get_main_queue(), ^{
                [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(startLocationSimulation:) object:_locationStartSim];
                _locationStartSim = [location copy];
                _scheduledTunnelOrigin = source;
                _scheduledTunnelSession = session;
                [self performSelector:@selector(startLocationSimulation:) withObject:_locationStartSim afterDelay:START_LOCATION_SIMULATION_DELAY];
            });
        }
    }
}

- (void) setLocationFromSimulation:(CLLocation *)location
{
    _lastHeading = location.course;
    _lastMagneticHeading = location.course;
    [self setLocation:location source:OALocationSourceRouteSimulation];
}

- (void)setLocationFromExternalProvider:(CLLocation *)location
{
    if (!location)
        return;

    BOOL wasLocationUnknown = (_lastLocation == nil);
    BOOL didChangeStatus = NO;
    @synchronized(_lock)
    {
        if (_isSuspended)
            return;

        if (!_externalProviderActive)
        {
            _externalProviderActive = YES;
            _externalProviderSession = [[NSObject alloc] init];
            didChangeStatus = YES;
        }
    }
    didChangeStatus = [self doStopSystemLocation] || didChangeStatus;
    _lastHeading = location.course;
    _lastMagneticHeading = location.course;
    [self setLocation:location source:OALocationSourceExternal];
    if (didChangeStatus)
        [_statusObservable notifyEvent];
    if (wasLocationUnknown)
        [_updateFirstTimeObserver notifyEvent];
}

- (void)resetLocationFromExternalProvider
{
    BOOL didChangeStatus = NO;
    BOOL shouldRestartSystemLocation = NO;
    @synchronized(_lock)
    {
        if (_externalProviderActive)
        {
            _externalProviderActive = NO;
            _externalProviderSession = nil;
            didChangeStatus = YES;
            shouldRestartSystemLocation = [self shouldRestartSystemLocationAfterExternalProviderReset];
        }
    }

    if (!didChangeStatus)
        return;

    _lastHeading = NAN;
    _lastMagneticHeading = NAN;
    [self setLocation:nil source:OALocationSourceNone];
    if (shouldRestartSystemLocation)
        [self start];
    else
        [_statusObservable notifyEvent];
}

- (BOOL) isInLocationSimulation
{
    return _simulatePosition != nil;
}

- (BOOL)isRouteAnimating
{
    return [_locationSimulation isRouteAnimating];
}

- (void)setLocation:(CLLocation *)location source:(OALocationSource)source
{
    NSObject *session = nil;
    if (location)
    {
        @synchronized(_lock)
        {
            if (source == OALocationSourceTunnel)
            {
                if (!_simulatePosition)
                    return;
                session = _tunnelSession;
            }
            else
            {
                if (source == OALocationSourceSystem && _systemLocationAuthorizedSince
                    && [location.timestamp compare:_systemLocationAuthorizedSince] != NSOrderedAscending)
                    session = _systemLocationAuthorizedSince;
                else if (source == OALocationSourceExternal)
                    session = _externalProviderSession;

                if (_simulatePosition && _tunnelOrigin == source && location.speed <= 0
                    && (!session || session == _tunnelSession))
                    return;
                _simulatePosition = nil;
                _tunnelOrigin = OALocationSourceNone;
                _tunnelSession = nil;
            }
        }
        
        if (_gpsSignalLost)
        {
            _gpsSignalLost = NO;
            if ([_routingHelper isFollowingMode] && [_routingHelper getLeftDistance] > 0)
                [[_routingHelper getVoiceRouter] gpsLocationRecover];
        }
    }
    //[self enhanceLocation:location];
    if (source != OALocationSourceTunnel)
        [self scheduleLocationLostCheck:location source:source session:session];
    // 1. Logging services
    if (location)
    {
        [OASavingTrackHelper.sharedInstance updateLocation:location heading:_lastHeading];
        [AverageSpeedComputerService.shared updateLocation:location];
        [[OAAverageGlideComputer shared] updateLocation:location];
        [OAPluginsHelper updateLocationPlugins:location];
    }
    
    // 2. routing
    [_routingHelper updateLocation:location];
    CLLocation *updatedLocation = location;
    if ([_routingHelper isFollowingMode])
    {
        if (!location || [self.class isPointAccurateForRouting:location])
        {
            // Update routing position and get location for sticking mode
            updatedLocation = [_routingHelper setCurrentLocation:location returnUpdatedLocation:[_settings.snapToRoad get]];
        }
    }
    else if ([_routingHelper isRoutePlanningMode] && !_app.data.pointToStart)
    {
        [_routingHelper setCurrentLocation:location returnUpdatedLocation:NO];
    }
    else if ([_locationSimulation isRouteAnimating])
    {
        [_routingHelper setCurrentLocation:location returnUpdatedLocation:NO];
    }

    [[OAWaypointHelper sharedInstance] locationChanged:location];
    @synchronized(_lock)
    {
        if (source == OALocationSourceTunnel && !_simulatePosition)
            return;
        _lastLocation = updatedLocation;
        _lastLocationSource = source;
        _lastLocationSession = session;
        [_updateLocationObserver notifyEvent];
    }
}

#pragma mark - CLLocationManagerDelegate

- (void) locationManagerDidChangeAuthorization:(CLLocationManager *)manager
{
    CLAuthorizationStatus status = manager.authorizationStatus;
    BOOL authorized = status == kCLAuthorizationStatusAuthorizedAlways || status == kCLAuthorizationStatusAuthorizedWhenInUse;
    @synchronized(_lock)
    {
        if (!authorized)
            _systemLocationAuthorizedSince = nil;
        else if (!_systemLocationAuthorizedSince)
            _systemLocationAuthorizedSince = [NSDate date];
    }

    // If services were running, but now authorization was revoked, stop them
    if (!authorized && status != kCLAuthorizationStatusNotDetermined && (_locationActive || _compassActive))
    {
        if (_externalProviderActive)
        {
            if ([self doStopSystemLocation])
                [_statusObservable notifyEvent];
        }
        else
        {
            [self stop];
        }
    }
    else if (authorized)
        [self start];

    [_stateObservable notifyEvent];
}

- (void) locationManager:(CLLocationManager *)manager didFailWithError:(NSError *)error
{
    if (error.domain == kCLErrorDomain)
    {
        if (error.code == kCLErrorDenied)
        {
            // User have denied services or revoked authorization, stop the services
            // If services were running, but now authorization was revoked, stop them
            if (_locationActive || _compassActive)
            {
                if (_externalProviderActive)
                {
                    if ([self doStopSystemLocation])
                        [_statusObservable notifyEvent];
                }
                else
                {
                    [self stop];
                }
            }
            return;
        }
        else if (error.code == kCLErrorLocationUnknown)
        {
            _locationLostTime = [NSDate date];
            [self onLocationLost];
        }
    }

    OALog(@"CLLocationManager didFailWithError %@", error);
}

- (void) locationManager:(CLLocationManager *)manager didUpdateLocations:(NSArray *)locations
{
    // If was waiting for authorization, now it's granted
    if (_waitingForAuthorization)
    {
        [_statusObservable notifyEvent];
        _waitingForAuthorization = NO;
    }

    if (_externalProviderActive)
        return;
    
    if (!locations || ![locations lastObject] || [_locationSimulation isRouteAnimating])
        return;

    BOOL wasLocationUnknown = _lastLocation == nil;
    
    [self setLocation:locations.lastObject source:OALocationSourceSystem];

    if (wasLocationUnknown)
        [_updateFirstTimeObserver notifyEvent];
}

- (void) locationManager:(CLLocationManager *)manager didUpdateHeading:(CLHeading *)newHeading
{
    // If was waiting for authorization, now it's granted
    if (_waitingForAuthorization)
    {
        [_statusObservable notifyEvent];
        _waitingForAuthorization = NO;
    }

    if (_externalProviderActive)
        return;

    @synchronized(_lock)
    {
        _lastHeading = newHeading.trueHeading;
        _lastMagneticHeading = newHeading.magneticHeading;
        //if (![_locationSimulation isRouteAnimating])
            [_updateHeadingObserver notifyEvent];
    }
}

#pragma mark -

+ (void) showDeniedAlert
{
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:OALocalizedString(@"loc_access_denied") message:OALocalizedString(@"loc_access_denied_desc") preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:OALocalizedString(@"shared_string_ok") style:UIAlertActionStyleCancel handler:nil]];
    [UIApplication.sharedApplication.mainWindow.rootViewController presentViewController:alert animated:YES completion:nil];
}

// Relative to north
- (CGFloat) radiusFromBearingToLocation:(CLLocation *)destinationLocation
{
    return [self radiusFromBearingToLocation:destinationLocation sourceLocation:self.lastKnownLocation];
}

- (CGFloat) radiusFromBearingToLocation:(CLLocation *)destinationLocation sourceLocation:(CLLocation*)sourceLocation
{
    if (sourceLocation && destinationLocation)
    {
        return [self radiusFromBearingToLatitude:destinationLocation.coordinate.latitude longitude:destinationLocation.coordinate.longitude sourceLocation:sourceLocation];
    }
    else
    {
        return 0;
    }
}

- (CGFloat) radiusFromBearingToLatitude:(double)latitude longitude:(double)longitude
{
    return [self radiusFromBearingToLatitude:latitude longitude:longitude sourceLocation:self.lastKnownLocation];
}

- (CGFloat) radiusFromBearingToLatitude:(double)latitude longitude:(double)longitude sourceLocation:(CLLocation*)sourceLocation
{
    if (sourceLocation)
    {
        CLLocationCoordinate2D coord1 = sourceLocation.coordinate;
        CLLocationCoordinate2D coord2 = CLLocationCoordinate2DMake(latitude, longitude);
        double distance, bearing;
        [self.class computeDistanceAndBearing:coord1.latitude lon1:coord1.longitude lat2:coord2.latitude lon2:coord2.longitude distance:&distance initialBearing:&bearing];
        
        return bearing;
    }
    else
    {
        return 0;
    }
}

+ (void) computeDistanceAndBearing:(double)lat1 lon1:(double)lon1 lat2:(double)lat2 lon2:(double)lon2 distance:(double *)distance initialBearing:(double *)initialBearing /*finalBearing:(double *)finalBearing*/
{
    // Based on https://www.ngs.noaa.gov/PUBS_LIB/inverse.pdf
    // using the "Inverse Formula" (section 4)

    int MAXITERS = 20;
    // Convert lat/long to radians
    lat1 *= M_PI / 180.0;
    lat2 *= M_PI / 180.0;
    lon1 *= M_PI / 180.0;
    lon2 *= M_PI / 180.0;
    
    double a = 6378137.0; // WGS84 major axis
    double b = 6356752.3142; // WGS84 semi-major axis
    double f = (a - b) / a;
    double aSqMinusBSqOverBSq = (a * a - b * b) / (b * b);
    
    double L = lon2 - lon1;
    double A = 0.0;
    double U1 = atan((1.0 - f) * tan(lat1));
    double U2 = atan((1.0 - f) * tan(lat2));
    
    double cosU1 = cos(U1);
    double cosU2 = cos(U2);
    double sinU1 = sin(U1);
    double sinU2 = sin(U2);
    double cosU1cosU2 = cosU1 * cosU2;
    double sinU1sinU2 = sinU1 * sinU2;
    
    double sigma = 0.0;
    double deltaSigma = 0.0;
    double cosSqAlpha = 0.0;
    double cos2SM = 0.0;
    double cosSigma = 0.0;
    double sinSigma = 0.0;
    double cosLambda = 0.0;
    double sinLambda = 0.0;
    
    double lambda = L; // initial guess
    for (int iter = 0; iter < MAXITERS; iter++)
    {
        double lambdaOrig = lambda;
        cosLambda = cos(lambda);
        sinLambda = sin(lambda);
        double t1 = cosU2 * sinLambda;
        double t2 = cosU1 * sinU2 - sinU1 * cosU2 * cosLambda;
        double sinSqSigma = t1 * t1 + t2 * t2; // (14)
        sinSigma = sqrt(sinSqSigma);
        cosSigma = sinU1sinU2 + cosU1cosU2 * cosLambda; // (15)
        sigma = atan2(sinSigma, cosSigma); // (16)
        double sinAlpha = (sinSigma == 0) ? 0.0 :
        cosU1cosU2 * sinLambda / sinSigma; // (17)
        cosSqAlpha = 1.0 - sinAlpha * sinAlpha;
        cos2SM = (cosSqAlpha == 0) ? 0.0 :
        cosSigma - 2.0 * sinU1sinU2 / cosSqAlpha; // (18)
        
        double uSquared = cosSqAlpha * aSqMinusBSqOverBSq; // defn
        A = 1 + (uSquared / 16384.0) * // (3)
        (4096.0 + uSquared *
         (-768 + uSquared * (320.0 - 175.0 * uSquared)));
        double B = (uSquared / 1024.0) * // (4)
        (256.0 + uSquared *
         (-128.0 + uSquared * (74.0 - 47.0 * uSquared)));
        double C = (f / 16.0) *
        cosSqAlpha *
        (4.0 + f * (4.0 - 3.0 * cosSqAlpha)); // (10)
        double cos2SMSq = cos2SM * cos2SM;
        deltaSigma = B * sinSigma * // (6)
        (cos2SM + (B / 4.0) *
         (cosSigma * (-1.0 + 2.0 * cos2SMSq) -
          (B / 6.0) * cos2SM *
          (-3.0 + 4.0 * sinSigma * sinSigma) *
          (-3.0 + 4.0 * cos2SMSq)));
        
        lambda = L +
        (1.0 - C) * f * sinAlpha *
        (sigma + C * sinSigma *
         (cos2SM + C * cosSigma *
          (-1.0 + 2.0 * cos2SM * cos2SM))); // (11)
        
        double delta = (lambda - lambdaOrig) / lambda;

        if (fabs(delta) < 1.0e-12)
            break;
    }
    if (distance)
        *distance = (b * A * (sigma - deltaSigma));
    if (initialBearing)
        *initialBearing = atan2(cosU2 * sinLambda, cosU1 * sinU2 - sinU1 * cosU2 * cosLambda) * (180.0 / M_PI);
    //*finalBearing = atan2(cosU1 * sinLambda, -sinU1 * cosU2 + cosU1 * sinU2 * cosLambda) * (180.0 / M_PI);
}

@end
