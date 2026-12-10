//
//  OACarPlayDashboardInterfaceController.m
//  OsmAnd Maps
//
//  Created by Paul on 11.02.2021.
//  Copyright © 2021 OsmAnd. All rights reserved.
//

#import "OACarPlayDashboardInterfaceController.h"
#import "OADirectionsGridController.h"
#import "OARoutingHelper.h"
#import "OARootViewController.h"
#import "OAMapPanelViewController.h"
#import "OAObservable.h"
#import "OAMapViewController.h"
#import "Localization.h"
#import "OALocationServices.h"
#import "OsmAndApp.h"
#import "OARouteCalculationResult.h"
#import "OATargetPointsHelper.h"
#import "OAPointDescription.h"
#import "OsmAndAppImpl.h"
#import "OAAutoObserverProxy.h"
#import "OARouteDirectionInfo.h"
#import "OAMapActions.h"
#import "OALocationSimulation.h"
#import "OACommonTypes.h"
#import "OAOsmAndFormatter.h"
#import "OALanesDrawable.h"
#import "OAMapViewTrackingUtilities.h"
#import "OAPlugin.h"
#import "OASRTMPlugin.h"
#import "OATurnDrawable.h"
#import "OATurnDrawable+TurnType.h"
#import "OAMapButtonsHelper.h"
#import "OACurrentStreetName.h"
#import "OAVoiceRouter.h"
#import "OAAnnounceTimeDistances.h"
#import "OAFavoritesHelper.h"
#import "OACarPlayCategoryResultListController.h"
#import "OsmAnd_Maps-Swift.h"
#import "GeneratedAssetSymbols.h"
#import "OsmAndSharedWrapper.h"

static NSString * const kUnitsKm = OALocalizedString(@"km");
static NSString * const kUnitsM = OALocalizedString(@"m");
static NSString * const kUnitsMi = OALocalizedString(@"mile");
static NSString * const kUnitsYd = OALocalizedString(@"yard");
static NSString * const kUnitsFt = OALocalizedString(@"foot");
static NSString * const kUnitsNm = OALocalizedString(@"nm");

static const CGFloat kTurnArrowSize = 16.0;
static const CGFloat kTurnArrowRenderSize = 32.0;
static const NSInteger kTripSubtitleMaxLength = 30;

typedef NS_ENUM(NSInteger, EOACarPlayButtonType) {
    EOACarPlayButtonTypeDismiss = 0,
    EOACarPlayButtonTypePanMap,
    EOACarPlayButtonTypeSearch,
    EOACarPlayButtonTypeZoomIn,
    EOACarPlayButtonTypeZoomOut,
    EOACarPlayButtonTypeCenterMap,
    EOACarPlayButtonTypeDirections,
    EOACarPlayButtonTypeRouteCalculation,
    EOACarPlayButtonTypeCancelRoute,
    EOACarPlayButtonTypeSwitchTo2D,
    EOACarPlayButtonTypeSwitchTo3D,
    EOACarPlayButtonTypeSettings
};

@interface OACarPlayDashboardInterfaceController() <CPMapTemplateDelegate, OARouteInformationListener, OARouteCalculationProgressCallback>

@property (nonatomic) OAAppSettings *settings;
@property (nonatomic) CPNavigationSession *navigationSession;
@property (nonatomic) OARoutingHelper *routingHelper;
@property (nonatomic) OALanesDrawable *lanesDrawable;
@property (nonatomic) CPManeuverDisplayStyle secondaryStyle;
@property (nonatomic) OAAnnounceTimeDistances *timeDistances;

@end

@implementation OACarPlayDashboardInterfaceController
{
    CPMapTemplate *_mapTemplate;
    CPTrip *_currentTrip;
    
    BOOL _isInRouteCalculation;
    BOOL _isInRoutePreview;
    
    int _calculationProgress;

    CPMapButton *_mapModeButton;
    NSMapTable<CPMapButton *, NSNumber *> *_mapButtonTypes;
    EOACarPlayButtonType _mapModeButtonType;
    BOOL _wasIn3DBeforePreview;

    OAAutoObserverProxy *_locationUpdateObserver;
    OAAutoObserverProxy *_map3DModeObserver;
    OANextDirectionInfo *_currentDirectionInfo;
    
    UIColor *_lightGuidanceBackgroundColor;
    UIColor *_darkGuidanceBackgroundColor;
    
    CarPlaySettingsListController *_settingsController;
}

- (void) commonInit
{
    _settings = [OAAppSettings sharedManager];
    _routingHelper = OARoutingHelper.sharedInstance;
    _lanesDrawable = [[OALanesDrawable alloc] initWithScaleCoefficient:10.];
    _secondaryStyle = CPManeuverDisplayStyleDefault;
    
    UIColor *guidanceBackgroundColor = [UIColor colorNamed:ACColorNameCarPlayTurnPreviewBackground];
    _lightGuidanceBackgroundColor = guidanceBackgroundColor.light;
    _darkGuidanceBackgroundColor = guidanceBackgroundColor.dark;
}

- (void) stopNavigation
{
    [OARootViewController.instance.mapPanel.mapActions stopNavigationWithoutConfirm];
    OsmAndAppInstance app = OsmAndApp.instance;
    if (_settings.simulateNavigation && [app.locationServices.locationSimulation isRouteAnimating])
        [app.locationServices.locationSimulation startStopRouteAnimation];
}

- (void) present
{
    // Dismiss any previous navigation
    
    [[OARootViewController instance].mapPanel closeRouteInfo];
    
    _mapTemplate = [[CPMapTemplate alloc] init];
    // NOTE: traitCollectionDidChange method in OACarPlayMapViewController calls earlier than present method in iOS 26
    if (@available(iOS 26.0, *))
        [self onUpdateMapTemplateStyle];
    _mapTemplate.mapDelegate = self;

    [self enterBrowsingState];
    
    [self safeSetRootTemplate:_mapTemplate animated:YES];
}

- (void) onTripStartTriggered
{
    if (_isInRoutePreview)
    {        
        CPRouteChoice *routeChoice = [[CPRouteChoice alloc] initWithSummaryVariants:@[] additionalInformationVariants:@[] selectionSummaryVariants:@[]];
        [self mapTemplate:_mapTemplate startedTrip:_currentTrip usingRouteChoice:routeChoice];
    }
}

- (void) enterBrowsingState
{
    _isInRouteCalculation = NO;
    _isInRoutePreview = NO;
    
    CPBarButton *panningButton = [self createBarButton:EOACarPlayButtonTypePanMap];
    _mapTemplate.trailingNavigationBarButtons = @[panningButton, [self createBarButton:EOACarPlayButtonTypeSettings]];
    _mapTemplate.leadingNavigationBarButtons = @[[self createBarButton:EOACarPlayButtonTypeDirections]];

    BOOL is3DMode = [OAMapViewTrackingUtilities.instance is3DMode];
    _mapModeButtonType = [self mapModeButtonTypeFor3DMode:is3DMode];
    _mapModeButton = [self createMapButton:_mapModeButtonType];
    _mapTemplate.mapButtons = @[_mapModeButton, [self createMapButton:EOACarPlayButtonTypeCenterMap], [self createMapButton:EOACarPlayButtonTypeZoomIn], [self createMapButton:EOACarPlayButtonTypeZoomOut]];
    [self onMap3dModeUpdated];
}

- (NSString *)normalizedString:(NSString *)string
{
    if (string.length == 0)
        return @"";
    return [[string stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] lowercaseString];
}

- (BOOL)isMeaningfulName:(NSString *)name
{
    if (name.length == 0)
        return NO;

    return ![name isEqualToString:[OAPointDescription getSearchAddressStr]]
        && ![name isEqualToString:[OAPointDescription getAddressNotFoundStr]]
        && ![name isEqualToString:OALocalizedString(@"map_no_address")];
}

- (BOOL)pointHasProperName:(OARTargetPoint *)point
{
    OAPointDescription *pointDescription = point.pointDescription;
    if (!pointDescription)
        return NO;
    return [pointDescription isPoi]
            || [pointDescription isFavorite]
            || [pointDescription isWpt]
            || [pointDescription isGpxPoint]
            || [pointDescription isMapMarker];
}

- (NSString *)poiNameForPoint:(OARTargetPoint *)point
{
    OAPointDescription *pd = point.pointDescription;
    NSString *name = pd.name;
    
    if (!pd || ![self isMeaningfulName:name] || [pd isAddress])
        return nil;
    if ([self pointHasProperName:point])
        return name;
    
    NSString *address = pd.address;
    NSString *normalizedName = [self normalizedString:name];
    NSString *normalizedAddress = [self normalizedString:address];
    NSString *normalizedShortAddress = [self normalizedString:[self shortAddressForPoint:point]];
    
    BOOL isNameEqualAddress = [normalizedName isEqualToString:normalizedAddress] || [normalizedName isEqualToString:normalizedShortAddress];
    
    if ([self isMeaningfulName:address] && isNameEqualAddress)
        return nil;
    return name;
}

- (NSString *)addressForPoint:(OARTargetPoint *)point
{
    OAPointDescription *pd = point.pointDescription;
    if ([self isMeaningfulName:pd.address])
        return pd.address;
    return ([pd isLocation] && [self isMeaningfulName:pd.name]) ? pd.name : nil;
}

- (NSString *)shortAddressForPoint:(OARTargetPoint *)point
{
    NSString *address = point.pointDescription.address;
    if (![self isMeaningfulName:address])
        return nil;
    NSString *shortAddress = [[address componentsSeparatedByString:@","] firstObject];
    shortAddress = [shortAddress stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return [self isMeaningfulName:shortAddress] ? shortAddress : nil;
}

- (NSString *)coordinatesForPoint:(OARTargetPoint *)point
{
    return [OAPointDescription getLocationNamePlain:point.getLatitude lon:point.getLongitude];
}

- (NSString *)intermediateSubtitleForPoints:(NSArray<OARTargetPoint *> *)points
{
    if (points.count == 0)
        return nil;

    if (points.count == 1)
    {
        OARTargetPoint *point = points.firstObject;
        NSString *name = [self poiNameForPoint:point] ?: [self shortAddressForPoint:point];

        if (name.length > 0)
        {
            NSString *subtitle = [NSString stringWithFormat:OALocalizedString(@"carplay_trip_via_point"), name];
            if (subtitle.length <= kTripSubtitleMaxLength)
                return subtitle;
        }

        return [NSString localizedStringWithFormat:NSLocalizedString(@"carplay_trip_via_stops", nil), (long)1];
    }

    return [NSString localizedStringWithFormat:NSLocalizedString(@"carplay_trip_via_stops", nil), (long)points.count];
}

- (NSString *)gpxDisplayName
{
    NSString *gpxPath = _settings.followTheGpxRoute.get;
    if (gpxPath.length == 0)
        return nil;

    NSString *name = [gpxPath.lastPathComponent stringByDeletingPathExtension];
    name = [[name stringByReplacingOccurrencesOfString:@"_" withString:@" "]
            stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return name.length > 0 ? name : nil;
}

- (void) enterRoutePreviewMode:(BOOL)shouldCheckConnectedMainScene
{
    if ([[OAMapViewTrackingUtilities instance] is3DMode])
        _wasIn3DBeforePreview = YES;

    CPRouteChoice *routeChoice = [[CPRouteChoice alloc] initWithSummaryVariants:@[] additionalInformationVariants:@[] selectionSummaryVariants:@[]];
    
    OATargetPointsHelper *targetHelper = OATargetPointsHelper.sharedInstance;
    
    OARTargetPoint* start = targetHelper.getPointToStart;
    OARTargetPoint* finish = targetHelper.getPointToNavigate;
    CLLocation *lastKnownLocation = OsmAndApp.instance.locationServices.lastKnownLocation;
    
    CLLocationCoordinate2D startCoord = CLLocationCoordinate2DMake(start != nil ? start.getLatitude : lastKnownLocation.coordinate.latitude, start != nil ? start.getLongitude : lastKnownLocation.coordinate.longitude);
    
    CLLocationCoordinate2D finishCoord = CLLocationCoordinate2DMake(finish.getLatitude, finish.getLongitude);
    
    BOOL isGpxOnly = NO;
    OAGPXRouteParamsBuilder *gpxRoute = [_routingHelper getCurrentGPXRoute];
    if (gpxRoute != nil && finish != nil)
    {
        NSArray<CLLocation *> *trackPoints = gpxRoute.getPoints;
        CLLocation *trackEnd = trackPoints.lastObject;
        if (trackEnd)
        {
            isGpxOnly = [OAUtilities isCoordEqual:trackEnd.coordinate.latitude
                                           srcLon:trackEnd.coordinate.longitude
                                          destLat:finish.getLatitude
                                          destLon:finish.getLongitude];
        }
    }
    BOOL isGpxWithSeparateDestination = (gpxRoute != nil && !isGpxOnly);

    NSString *destinationTitle = nil;
    NSString *destinationSubtitle = nil;

    if (isGpxOnly)
    {
        NSString *gpxName = [self gpxDisplayName];
        destinationTitle = gpxName.length > 0
            ? gpxName
            : ([self addressForPoint:finish] ?: [self coordinatesForPoint:finish]);
        destinationSubtitle = [self addressForPoint:finish];
    }
    else if (isGpxWithSeparateDestination)
    {
        NSString *poiName = [self poiNameForPoint:finish];
        if (poiName)
            destinationTitle = poiName;
        else
            destinationTitle = [self addressForPoint:finish] ?: [self coordinatesForPoint:finish];

        NSString *gpxName = [self gpxDisplayName];
        if (gpxName.length > 0)
            destinationSubtitle = [NSString stringWithFormat:OALocalizedString(@"carplay_trip_via_point"), gpxName];

        if (destinationSubtitle.length > 0 && [destinationSubtitle isEqualToString:destinationTitle])
            destinationSubtitle = nil;
    }
    else
    {
        NSString *poiName = [self poiNameForPoint:finish];
        if (poiName)
        {
            destinationTitle = poiName;
            NSString *address = [self addressForPoint:finish];
            if (address && ![address isEqualToString:poiName])
                destinationSubtitle = address;
        }
        else
        {
            destinationTitle = [self addressForPoint:finish] ?: [self coordinatesForPoint:finish];
        }

        NSString *intermediateSubtitle = [self intermediateSubtitleForPoints:[targetHelper getIntermediatePointsNavigation]];
        if (intermediateSubtitle)
            destinationSubtitle = intermediateSubtitle;

        if (destinationSubtitle.length > 0 && [destinationSubtitle isEqualToString:destinationTitle])
            destinationSubtitle = nil;
    }
    
#if __IPHONE_OS_VERSION_MAX_ALLOWED >= 260400
    if (@available(iOS 26.4, *)) {
        CPLocationCoordinate3D startPoint = {
            .latitude = startCoord.latitude,
            .longitude = startCoord.longitude,
            .altitude = CLLocationDistanceMax
        };
        CPLocationCoordinate3D destinationPoint = {
            .latitude = finishCoord.latitude,
            .longitude = finishCoord.longitude,
            .altitude = CLLocationDistanceMax
        };
        CPLocationCoordinate3D unusedEntryPoint = destinationPoint;
        
        CPNavigationWaypoint *origin = [[CPNavigationWaypoint alloc]
                                        initWithCenterPoint:startPoint
                                        locationThreshold:nil
                                        name:OALocalizedString(@"shared_string_my_location")
                                        address:nil
                                        entryPoints:&unusedEntryPoint
                                        entryPointsCount:0
                                        timeZone:nil];

        CPNavigationWaypoint *destination = [[CPNavigationWaypoint alloc]
                                             initWithCenterPoint:destinationPoint
                                             locationThreshold:nil
                                             name:destinationTitle
                                             address:destinationSubtitle
                                             entryPoints:&unusedEntryPoint
                                             entryPointsCount:0
                                             timeZone:nil];

        _currentTrip = [[CPTrip alloc] initWithOriginWaypoint:origin
                                          destinationWaypoint:destination
                                                 routeChoices:@[routeChoice]];
    }
    else
#endif
    {
        
        NSMutableDictionary<NSString *, NSString *> *addressDict = [NSMutableDictionary dictionary];
        
        if (destinationSubtitle.length > 0)
            addressDict[@"City"] = destinationSubtitle;
        
        MKPlacemark *finishPlacemark = [[MKPlacemark alloc] initWithCoordinate:finishCoord
                                                             addressDictionary:addressDict];
        
        MKMapItem *startItem = [[MKMapItem alloc] initWithPlacemark:[[MKPlacemark alloc] initWithCoordinate:startCoord]];
        MKMapItem *finishItem = [[MKMapItem alloc] initWithPlacemark:finishPlacemark];
        
        startItem.name = OALocalizedString(@"shared_string_my_location");
        finishItem.name = destinationTitle ?: @"";
        
        _currentTrip = [[CPTrip alloc] initWithOrigin:startItem destination:finishItem routeChoices:@[routeChoice]];
    }
    
    CPTripPreviewTextConfiguration *config = [[CPTripPreviewTextConfiguration alloc] initWithStartButtonTitle:OALocalizedString(@"shared_string_control_start") additionalRoutesButtonTitle:nil overviewButtonTitle:nil];
    
    [_mapTemplate showTripPreviews:@[_currentTrip] textConfiguration:config];
    _mapTemplate.leadingNavigationBarButtons = @[[self createBarButton:EOACarPlayButtonTypeCancelRoute]];
    
    _isInRoutePreview = YES;
    
    // When mainScene exists, main iOS UI is responsible for map centering behavior
    BOOL shouldCenter =
        ![_routingHelper isFollowingMode] &&
    (!shouldCheckConnectedMainScene || UIApplication.sharedApplication.mainScene == nil);

    if (shouldCenter)
        [self centerMapOnRoute];
    
    if (_delegate)
        [_delegate enterNavigationMode];
}

- (void)exitNavigationMode
{
    _currentDirectionInfo = nil;
    _currentTrip = nil;
    [_navigationSession finishTrip];
    _navigationSession = nil;
    [_mapTemplate hideTripPreviews];
    if (_delegate)
        [_delegate exitNavigationMode];
    [self enterBrowsingState];
}

- (void) centerMapOnRoute
{
    if ([_routingHelper isRouteCalculated])
    {
        OABBox routeBBox = [_routingHelper getBBox];
        CLLocationCoordinate2D topLeft = CLLocationCoordinate2DMake(routeBBox.top, routeBBox.left);
        CLLocationCoordinate2D bottomRight = CLLocationCoordinate2DMake(routeBBox.bottom, routeBBox.right);
        if (_delegate)
            [_delegate centerMapOnRoute:topLeft bottomRight:bottomRight];
    }
}

- (void)returnTo3dMode
{
    if (_wasIn3DBeforePreview && ![[OAMapViewTrackingUtilities instance] is3DMode])
    {
        _wasIn3DBeforePreview = NO;
        [[OAMapViewTrackingUtilities instance] switchMap3dMode];
    }
}

- (void)openSearch
{
    OADirectionsGridController *directionsGrid = [[OADirectionsGridController alloc] initWithInterfaceController:self.interfaceController];
    [directionsGrid present];
    [directionsGrid openSearch];
}

- (void)openNavigation
{
    OADirectionsGridController *directionsGrid = [[OADirectionsGridController alloc] initWithInterfaceController:self.interfaceController];
    [directionsGrid present];
}

- (EOACarPlayButtonType)mapModeButtonTypeFor3DMode:(BOOL)is3DMode
{
    return is3DMode ? EOACarPlayButtonTypeSwitchTo2D : EOACarPlayButtonTypeSwitchTo3D;
}

- (void)updateMapButton:(CPMapButton *)mapButton forType:(EOACarPlayButtonType)type
{
    if (@available(iOS 27.0, *))
    {
        if (!_mapButtonTypes)
            _mapButtonTypes = [NSMapTable weakToStrongObjectsMapTable];
        [_mapButtonTypes setObject:@(type) forKey:mapButton];
        mapButton.image = [self originalMapButtonImageForType:type];
        return;
    }

    BOOL templateRendering = NO;
    if (@available(iOS 26.0, *))
        templateRendering = YES;

    NSString *imageName = nil;
    switch (type)
    {
        case EOACarPlayButtonTypeZoomIn:
            imageName = templateRendering ? ACImageNameIcCustomMapZoomIn : ACImageNameBtnMapZoomIn;
            break;
        case EOACarPlayButtonTypeZoomOut:
            imageName = templateRendering ? ACImageNameIcCustomMapZoomOut : ACImageNameBtnMapZoomOut;
            break;
        case EOACarPlayButtonTypeCenterMap:
            imageName = templateRendering ? ACImageNameIcCustomMapLocationPosition : ACImageNameBtnMapCurrentLocation;
            break;
        case EOACarPlayButtonTypeSwitchTo2D:
            imageName = templateRendering ? ACImageNameIcCustom2D : ACImageNameBtnMap2DMode;
            break;
        case EOACarPlayButtonTypeSwitchTo3D:
            imageName = templateRendering ? ACImageNameIcCustom3D : ACImageNameBtnMap3DMode;
            break;
        default:
            break;
    }
    mapButton.image = [UIImage imageNamed:imageName template:templateRendering];
}

- (UIImage *)originalMapButtonImageForType:(EOACarPlayButtonType)type
{
    UITraitCollection *traits = self.interfaceController.carTraitCollection;
    NSString *imageName = nil;
    switch (type)
    {
        case EOACarPlayButtonTypeZoomIn:
            imageName = ACImageNameIcCarplayMapZoomIn;
            break;
        case EOACarPlayButtonTypeZoomOut:
            imageName = ACImageNameIcCarplayMapZoomOut;
            break;
        case EOACarPlayButtonTypeCenterMap:
            imageName = ACImageNameIcCarplayMapLocation;
            break;
        case EOACarPlayButtonTypeSwitchTo2D:
            imageName = ACImageNameIcCarplayMap2D;
            break;
        case EOACarPlayButtonTypeSwitchTo3D:
            imageName = ACImageNameIcCarplayMap3D;
            break;
        default:
            return nil;
    }
    return [UIImage imageNamed:imageName inBundle:nil compatibleWithTraitCollection:traits];
}

- (void)replaceMapModeButton:(CPMapButton *)mapButton
{
    NSUInteger buttonIndex = [_mapTemplate.mapButtons indexOfObjectIdenticalTo:_mapModeButton];
    if (buttonIndex == NSNotFound)
        return;

    NSMutableArray<CPMapButton *> *mapButtons = _mapTemplate.mapButtons.mutableCopy;
    mapButtons[buttonIndex] = mapButton;
    _mapModeButton = mapButton;
    _mapTemplate.mapButtons = mapButtons;
}

- (BOOL)shouldRecreateMapModeButtonForType:(EOACarPlayButtonType)type
{
    if (@available(iOS 26.0, *))
    {
        BOOL isButtonPresented = [_mapTemplate.mapButtons indexOfObjectIdenticalTo:_mapModeButton] != NSNotFound;
        return _mapModeButtonType != type && isButtonPresented;
    }
    return NO;
}

- (void)updateMapModeButtonFor3DMode:(BOOL)is3DMode
{
    Map3DModeVisibility visibility = [[[OAMapButtonsHelper sharedInstance] getMap3DButtonState] getVisibility];
    BOOL hideButton = visibility == Map3DModeVisibilityHidden
        || (visibility == Map3DModeVisibilityVisibleIn3DMode && !is3DMode);
    EOACarPlayButtonType buttonType = [self mapModeButtonTypeFor3DMode:is3DMode];
    BOOL shouldRecreateButton = [self shouldRecreateMapModeButtonForType:buttonType];
    CPMapButton *mapButton = _mapModeButton;
    if (shouldRecreateButton)
        mapButton = [self createMapButton:buttonType];
    else
        [self updateMapButton:mapButton forType:buttonType];

    mapButton.hidden = hideButton;
    mapButton.accessibilityLabel = OALocalizedString(is3DMode ? @"map_3d_mode_action" : @"map_2d_mode_action");
    mapButton.accessibilityValue = [Map3DModeVisibilityWrapper getTitleForType:visibility];

    if (shouldRecreateButton)
        [self replaceMapModeButton:mapButton];
    _mapModeButtonType = buttonType;
}

- (void)onMap3dModeUpdated
{
    if (_mapModeButton)
    {
        dispatch_async(dispatch_get_main_queue(), ^{
            BOOL is3DMode = [OAMapViewTrackingUtilities.instance is3DMode];
            [self updateMapModeButtonFor3DMode:is3DMode];
        });
    }
}

- (void)onProfileSettingSet:(NSNotification *)notification
{
    NSSet<NSString *> *preferenceKeys = notification.userInfo[kPreferenceKeysUserInfoKey];
    if (preferenceKeys && [preferenceKeys containsObject:[[OAMapButtonsHelper sharedInstance] getMap3DButtonState].visibilityPref.key])
        [self onMap3dModeUpdated];
}

- (void)showDestinationReachedMenu
{
    __weak __typeof(self) weakSelf = self;
    
    CPListItem *parkLocation = [[CPListItem alloc] initWithText:OALocalizedString(@"context_menu_item_add_parking_point") detailText:nil image:[UIImage imageNamed:ACImageNameIcCustomParkingLocation]];
    parkLocation.handler = ^(id<CPSelectableListItem> item, dispatch_block_t completion) {
        [weakSelf safePopTemplateAnimated:YES completion:^(BOOL completed, NSError * _Nullable error) {
            if (!completed || error)
            {
                if (completion)
                    completion();
                return;
            }
            [weakSelf saveParkingAtCurrentLocationWithCompletion:completion];
        }];
    };
    
    CPListItem *findParking = [[CPListItem alloc] initWithText:OALocalizedString(@"find_parking") detailText:nil image:[UIImage imageNamed:ACImageNameIcCustomParking]];
    findParking.handler = ^(id<CPSelectableListItem> item, dispatch_block_t completion) {
        [weakSelf safePopTemplateAnimated:YES completion:^(BOOL completed, NSError * _Nullable error) {
            if (!completed || error)
            {
                if (completion)
                    completion();
                return;
            }
            [weakSelf openFindParkingWithCompletion:completion];
        }];
    };
    
    CPListItem *recalcRoute = [[CPListItem alloc] initWithText:OALocalizedString(@"recalculate_route") detailText:nil image:[UIImage imageNamed:ACImageNameIcCustomNavigation]];
    recalcRoute.handler = ^(id<CPSelectableListItem> item, dispatch_block_t completion) {
        [weakSelf safePopTemplateAnimated:YES completion:^(BOOL completed, NSError * _Nullable error) {
            if (!completed || error)
            {
                if (completion)
                    completion();
                return;
            }
            [[OARootViewController instance].mapPanel.mapActions recalculateRoute];
            if (completion)
                completion();
        }];
    };
    
    CPListItem *finishNavigation = [[CPListItem alloc] initWithText:OALocalizedString(@"finish_navigation") detailText:nil image:[UIImage imageNamed:ACImageNameIcCustomFinishFlag]];
    finishNavigation.handler = ^(id<CPSelectableListItem> item, dispatch_block_t completion) {
        [weakSelf safePopTemplateAnimated:YES completion:^(BOOL completed, NSError * _Nullable error) {
            if (!completed || error)
            {
                if (completion)
                    completion();
                return;
            }
            [weakSelf stopNavigation];
            if (completion)
                completion();
        }];
    };
    
    CPListTemplate *listTemplate = [[CPListTemplate alloc] initWithTitle:OALocalizedString(@"arrived_at_destination") sections:@[[[CPListSection alloc] initWithItems:@[parkLocation, findParking, recalcRoute, finishNavigation]]]];
    
    [self safePushTemplate:listTemplate animated:YES];
}

- (void)saveParkingAtCurrentLocationWithCompletion:(dispatch_block_t)completion
{
    CLLocation *location = [OsmAndApp instance].locationServices.lastKnownLocation;
    OAParkingPositionPlugin *plugin = (OAParkingPositionPlugin *)[OAPluginsHelper getEnabledPlugin:[OAParkingPositionPlugin class]];
    if (location && plugin)
    {
        [plugin setParkingPosition:location.coordinate.latitude longitude:location.coordinate.longitude];
        [plugin setParkingType:NO];
        [plugin setParkingStartTime:NSDate.date.timeIntervalSince1970 * 1000];
        [[OARootViewController instance].mapPanel refreshMap];
        [OAFavoritesHelper setParkingPoint:location.coordinate.latitude lon:location.coordinate.longitude address:nil pickupDate:nil addToCalendar:NO];
    }
    
    if (completion)
        completion();
}

- (void)openFindParkingWithCompletion:(dispatch_block_t)completion
{
    OAPOIFiltersHelper *helper = [OAPOIFiltersHelper sharedInstance];
    OAPOIUIFilter *parkingFilter = [helper getFilterById:[NSString stringWithFormat:@"%@parking", STD_PREFIX]];
    if (parkingFilter)
    {
        [self stopNavigation];
        OASearchUICore *searchCore = [[OAQuickSearchHelper instance] getCore];
        [searchCore resetPhrase];
        OASearchPhrase *phrase = [searchCore getPhrase];
        OASearchResult *sr = [[OASearchResult alloc] initWithPhrase:phrase];
        sr.localeName = parkingFilter.name;
        sr.object = parkingFilter;
        sr.priority = SEARCH_AMENITY_TYPE_PRIORITY;
        sr.priorityDistance = 0;
        sr.objectType = EOAObjectTypePoiType;
        OACarPlayCategoryResultListController *resultController = [[OACarPlayCategoryResultListController alloc] initWithInterfaceController:self.interfaceController searchResult:sr];
        [resultController present];
    }
    
    if (completion)
        completion();
}

- (CPMapButton *)createMapButton:(EOACarPlayButtonType)type
{
    CPMapButton *mapButton = [[CPMapButton alloc] initWithHandler:^(CPMapButton * _Nonnull mapButton) {
        switch (type) {
            case EOACarPlayButtonTypeZoomIn: {
                if (_delegate)
                    [_delegate onZoomInPressed];
                break;
            }
            case EOACarPlayButtonTypeZoomOut: {
                if (_delegate)
                    [_delegate onZoomOutPressed];
                break;
            }
            case EOACarPlayButtonTypeCenterMap: {
                if (_delegate)
                    [_delegate onCenterMapPressed];
                break;
            }
            case EOACarPlayButtonTypeSwitchTo2D:
            case EOACarPlayButtonTypeSwitchTo3D: {
                if (_delegate)
                    [_delegate on3DMapPressed];
                break;
            }
            default:
                break;
        }
    }];
    
    [self updateMapButton:mapButton forType:type];
    
    return mapButton;
}

- (CPBarButton *) createBarButton:(EOACarPlayButtonType)type
{
    CPBarButtonHandler handler = ^(CPBarButton * _Nonnull button) {
        switch(type)
        {
            case EOACarPlayButtonTypeDismiss:
            {
                // Dismiss the map panning interface
                [_mapTemplate dismissPanningInterfaceAnimated:YES];
                break;
            }
            case EOACarPlayButtonTypePanMap:
            {
                // Enable the map panning interface and set the dismiss button
                [_mapTemplate showPanningInterfaceAnimated:YES];
                break;
            }
            case EOACarPlayButtonTypeDirections:
            {
                [self openNavigation];
                break;
            }
            case EOACarPlayButtonTypeCancelRoute:
            {
                [self stopNavigation];
                if (_delegate)
                    [_delegate exitNavigationMode];
                [_mapTemplate hideTripPreviews];
                [self enterBrowsingState];
                [self returnTo3dMode];
                break;
            }
            case EOACarPlayButtonTypeSettings:
            {
                _settingsController = [[CarPlaySettingsListController alloc] initWithInterfaceController:self.interfaceController];
                [_settingsController present];
                break;
            }
            default:
            {
                break;
            }
        }
    };

    NSString *title = @"";
    UIImage *icon;

    if (type == EOACarPlayButtonTypePanMap)
        icon = [UIImage imageNamed:ACImageNameIcCustomChangeObjectPosition];
    else if (type == EOACarPlayButtonTypeDismiss)
        title = OALocalizedString(@"shared_string_done");
    else if (type == EOACarPlayButtonTypeDirections)
        title = OALocalizedString(@"shared_string_navigation");
    else if (type == EOACarPlayButtonTypeRouteCalculation)
        title = [NSString stringWithFormat:OALocalizedString(@"route_calc_progress"), 0];
    else if (type == EOACarPlayButtonTypeCancelRoute)
        title = OALocalizedString(@"shared_string_cancel");
    else if (type == EOACarPlayButtonTypeSettings)
        icon = [UIImage imageNamed:ACImageNameIcCustomSettingsOutlined];

    return icon ? [[CPBarButton alloc] initWithImage:icon handler:handler] : [[CPBarButton alloc] initWithTitle:title handler:handler];
}

- (CPBarButtonType) getButtonType:(EOACarPlayButtonType)type
{
    switch (type) {
        case EOACarPlayButtonTypeSearch:
        case EOACarPlayButtonTypePanMap:
            return CPBarButtonTypeImage;
        case EOACarPlayButtonTypeDismiss:
        case EOACarPlayButtonTypeDirections:
        case EOACarPlayButtonTypeCancelRoute:
        case EOACarPlayButtonTypeRouteCalculation:
            return CPBarButtonTypeText;
            
        default:
            return CPBarButtonTypeImage;
    }
}

- (void) enterRouteCalculationMode
{
    _mapTemplate.leadingNavigationBarButtons = @[[self createBarButton:EOACarPlayButtonTypeRouteCalculation], [self createBarButton:EOACarPlayButtonTypeCancelRoute]];
    _isInRouteCalculation = YES;
}

// MARK: - CPMapTemplate delegate method

- (void)mapTemplateDidShowPanningInterface:(CPMapTemplate *)mapTemplate
{
    _mapTemplate.trailingNavigationBarButtons = @[[self createBarButton:EOACarPlayButtonTypeDismiss]];
    _mapTemplate.mapButtons = @[[self createMapButton:EOACarPlayButtonTypeZoomIn], [self createMapButton:EOACarPlayButtonTypeZoomOut]];
    _mapTemplate.leadingNavigationBarButtons = @[];
}

- (void)mapTemplateDidDismissPanningInterface:(CPMapTemplate *)mapTemplate
{
    if (_isInRouteCalculation)
        [self enterRouteCalculationMode];
    else if (_navigationSession || _isInRoutePreview)
        _mapTemplate.leadingNavigationBarButtons = @[[self createBarButton:EOACarPlayButtonTypeCancelRoute]];
    else
        [self enterBrowsingState];
    
    _mapTemplate.trailingNavigationBarButtons = @[[self createBarButton:EOACarPlayButtonTypePanMap], [self createBarButton:EOACarPlayButtonTypeSettings]];
}

- (void)mapTemplate:(CPMapTemplate *)mapTemplate panWithDirection:(CPPanDirection)direction
{
    if (_delegate)
        [_delegate onMapControlPressed:direction];
}

- (void)updateTripEstimates:(CPTrip * _Nonnull)trip
{
    CPTravelEstimates *estimates = [[CPTravelEstimates alloc] initWithDistanceRemaining:[self getFormattedDistance:_routingHelper.getLeftDistance] timeRemaining:(NSTimeInterval)_routingHelper.getLeftTime];
    [_mapTemplate updateTravelEstimates:estimates forTrip:trip];
}

- (void)mapTemplate:(CPMapTemplate *)mapTemplate selectedPreviewForTrip:(CPTrip *)trip usingRouteChoice:(CPRouteChoice *)routeChoice
{
    [self updateTripEstimates:trip];
}

- (void)mapTemplate:(CPMapTemplate *)mapTemplate startedTrip:(CPTrip *)trip usingRouteChoice:(CPRouteChoice *)routeChoice
{
    NSLog(@"[CarPlay] startedTrip");

    [mapTemplate hideTripPreviews];
    _isInRoutePreview = NO;

    if (_navigationSession != nil)
    {
        NSLog(@"[CarPlay] WARNING: Existing navigationSession found — finishing it: %@", _navigationSession);

        [_navigationSession finishTrip];
        _navigationSession = nil;
        
        __weak __typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            __strong __typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf)
                return;
            if (strongSelf->_isInRoutePreview)
            {
                NSLog(@"[CarPlay] WARNING: _isInRoutePreview YES");
                return;
            }
            [strongSelf startNavigationSessionWithTrip:trip];
        });
        return;
    }

    [self startNavigationSessionWithTrip:trip];
}

- (void)startNavigationSessionWithTrip:(CPTrip *)trip
{
    if (_navigationSession != nil)
    {
        NSLog(@"[CarPlay] WARNING: Attempt to start navigation while _navigationSession is already active: %@", _navigationSession);
        return;
    }

    NSLog(@"[CarPlay] Starting new navigation session: %@", _navigationSession);

    _navigationSession = [_mapTemplate startNavigationSessionForTrip:trip];
    [self returnTo3dMode];
    [[OARootViewController instance].mapPanel startNavigation];
}

- (void)mapTemplateDidBeginPanGesture:(CPMapTemplate *)mapTemplate
{
    [self postMapGestureAction];
    [[OARootViewController instance].mapPanel.mapViewController carPlayMoveGestureDetected:UIGestureRecognizerStateBegan numberOfTouches:1 translation:CGPointZero velocity:CGPointZero];
}

- (void)mapTemplate:(CPMapTemplate *)mapTemplate didUpdatePanGestureWithTranslation:(CGPoint)translation velocity:(CGPoint)velocity
{
    [[OARootViewController instance].mapPanel.mapViewController carPlayMoveGestureDetected:UIGestureRecognizerStateChanged numberOfTouches:1 translation:translation velocity:velocity];
}

- (void)mapTemplate:(CPMapTemplate *)mapTemplate didEndPanGestureWithVelocity:(CGPoint)velocity
{
    [[OARootViewController instance].mapPanel.mapViewController carPlayMoveGestureDetected:UIGestureRecognizerStateEnded numberOfTouches:1 translation:CGPointZero velocity:velocity];
}

- (void) postMapGestureAction
{
    [[NSNotificationCenter defaultCenter] postNotificationName:kNotificationMapGestureAction
                                                        object:[OARootViewController instance].mapPanel.mapViewController
                                                      userInfo:nil];
}

- (CPManeuverDisplayStyle)mapTemplate:(CPMapTemplate *)mapTemplate displayStyleForManeuver:(CPManeuver *)maneuver
{
    return _secondaryStyle;
}

// MARK: - OARouteInformationListener

- (void) newRouteIsCalculated:(BOOL)newRoute
{
    if (newRoute)
    {
        dispatch_async(dispatch_get_main_queue(), ^{
            _isInRouteCalculation = NO;
            [self enterRoutePreviewMode:YES];
        });
    }
}

- (void) routeWasUpdated
{
    
}

- (void)routeCalculationFailed
{
    [self finish];
}

- (void) routeWasCancelled
{
    dispatch_async(dispatch_get_main_queue(), ^{
        [self exitNavigationMode];
    });
}

- (void) routeWasFinished
{
    dispatch_async(dispatch_get_main_queue(), ^{
        [self exitNavigationMode];
        [self showDestinationReachedMenu];
    });
}

// MARK: - OARouteCalculationProgressCallback

- (void) startProgress
{
    [self enterRouteCalculationMode];
}

- (void) updateProgress:(int)progress
{
    if (![_routingHelper isNavigationRouteBeingCalculated])
        return;

    if (!_isInRouteCalculation)
    {
        [self enterRouteCalculationMode];
        _calculationProgress = 0;
    }
    
    // Make progress more consistent
    if (_calculationProgress < 49 && progress > 0)
        _calculationProgress = (progress + 1) / 2;
    else
        _calculationProgress = 50 + progress / 2;
    
    CPBarButton *navButton = _mapTemplate.leadingNavigationBarButtons.firstObject;
    navButton.title = [NSString stringWithFormat:OALocalizedString(@"route_calc_progress"), _calculationProgress];
}

- (void) requestPrivateAccessRouting
{
}

- (void) finish
{
    if (!_isInRouteCalculation || [_routingHelper isNavigationRouteBeingCalculated])
        return;

    _isInRouteCalculation = NO;
    _calculationProgress = 0;
    if (!_mapTemplate.isPanningInterfaceVisible)
    {
        EOACarPlayButtonType type = _navigationSession || _isInRoutePreview ? EOACarPlayButtonTypeCancelRoute : EOACarPlayButtonTypeDirections;
        _mapTemplate.leadingNavigationBarButtons = @[[self createBarButton:type]];
    }
}

// MARK: distance formatting methods

- (NSMeasurement<NSUnitLength *> *) getFormattedDistance:(int)meters
{
    NSString *distString = [OAOsmAndFormatter getFormattedDistance:meters withParams:[OsmAndFormatterParams useLowerBounds]];
    NSArray<NSString *> *components = [distString componentsSeparatedByString:@" "];
    if (components.count == 2)
        return [[NSMeasurement alloc] initWithDoubleValue:components.firstObject.doubleValue unit:[self getUnitByString:components.lastObject]];
    return nil;
}

- (NSUnitLength *)getUnitByString:(NSString *)unitStr
{
    if ([unitStr isEqualToString:kUnitsM])
        return NSUnitLength.meters;
    else if ([unitStr isEqualToString:kUnitsKm])
        return NSUnitLength.kilometers;
    else if ([unitStr isEqualToString:kUnitsMi])
        return NSUnitLength.miles;
    else if ([unitStr isEqualToString:kUnitsYd])
        return NSUnitLength.yards;
    else if ([unitStr isEqualToString:kUnitsFt])
        return NSUnitLength.feet;
    else if ([unitStr isEqualToString:kUnitsNm])
        return NSUnitLength.nauticalMiles;
    
    return NSUnitLength.meters;
}

- (NSString *)defineStreetName
{
    OANextDirectionInfo *directionInfo = [_routingHelper getNextRouteDirectionInfo:[[OANextDirectionInfo alloc] init] toSpeak:YES];
    return [self defineStreetName:directionInfo];
}

- (NSString *)defineStreetName:(OANextDirectionInfo *)nextDirInfo
{
    if (nextDirInfo)
    {
        OACurrentStreetName *currentStreetName = [[OACurrentStreetName alloc] initWithStreetName:nextDirInfo];
        NSString *streetName = currentStreetName.text;
        if (streetName.length > 0)
        {
            NSString *exitRef = currentStreetName.exitRef;
            return exitRef.length == 0
                ? streetName
                : [NSString stringWithFormat:OALocalizedString(@"ltr_or_rtl_combine_via_comma"), exitRef, streetName];
        }
    }
    return @"";
}

// MARK: Location updates

- (void)onLocationUpdate
{
    __weak __typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        __strong __typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf)
            return;
        
        if (strongSelf.navigationSession)
        {
            NSMutableArray<CPManeuver *> *upcomingManeuvers = [NSMutableArray array];
            CPManeuver *maneuver = [[CPManeuver alloc] init];
            OASTurnType *turnType;
            OASTurnType *nextTurnType;
            BOOL leftSide = [OADrivingRegion isLeftHandDriving:[strongSelf.settings.drivingRegion get]];
            BOOL deviatedFromRoute = [OARoutingHelper isDeviatedFromRoute];
            int turnImminent = 0;
            int nextTurnDistance = 0;
            OANextDirectionInfo *nextDirInfo;
            OANextDirectionInfo *nextNextDirInfo;
            OANextDirectionInfo *calc = [[OANextDirectionInfo alloc] init];
            if (deviatedFromRoute)
            {
                turnType = [OASTurnType.companion valueOfValue:OASTurnType.companion.OFFR leftSide:leftSide];
                nextTurnDistance = [strongSelf.routingHelper getRouteDeviation];
            }
            else
            {
                nextDirInfo = [strongSelf.routingHelper getNextRouteDirectionInfo:calc toSpeak:YES];
                if (nextDirInfo && nextDirInfo.distanceTo >= 0 && nextDirInfo.directionInfo)
                {
                    turnType = nextDirInfo.directionInfo.turnType;
                    nextTurnDistance = nextDirInfo.distanceTo;
                    turnImminent = nextDirInfo.imminent;
                }
            }

            if (turnType)
            {
                UIUserInterfaceStyle style = strongSelf.interfaceController.carTraitCollection.userInterfaceStyle;
                EOATurnDrawableThemeColor themeColor = style == UIUserInterfaceStyleDark
                    ? EOATurnDrawableThemeColorDark
                    : EOATurnDrawableThemeColorLight;
                OATurnDrawable *drawable = [[OATurnDrawable alloc] initWithMini:NO themeColor:themeColor];
                [drawable setTurnType:turnType];
                [drawable setTurnImminent:turnImminent deviatedFromRoute:deviatedFromRoute];
                drawable.textFont = [UIFont scaledSystemFontOfSize:16 weight:UIFontWeightSemibold];
                CGFloat size = MAX(drawable.pathForTurn.bounds.origin.x + drawable.pathForTurn.bounds.size.width,
                                   drawable.pathForTurn.bounds.origin.y + drawable.pathForTurn.bounds.size.height);
                drawable.frame = CGRectMake(0, 0, size, size);
                [drawable setNeedsDisplay];
                UIImage *turnImage = [drawable toUIImage];
                maneuver.symbolImage = turnImage;
            }

            OAAnnounceTimeDistances *atd = strongSelf.routingHelper.getVoiceRouter.getAnnounceTimeDistances;
            if (nextDirInfo && atd)
            {
                float speed = [atd getSpeed:[strongSelf.routingHelper getLastFixedLocation]];
                int dist = nextDirInfo.distanceTo;
                nextNextDirInfo = [strongSelf.routingHelper getNextRouteDirectionInfoAfter:nextDirInfo to:[[OANextDirectionInfo alloc] init] toSpeak:YES];
                nextTurnType = [strongSelf getNextTurnType:atd info:nextNextDirInfo speed:speed distance:dist];
            }

            maneuver.instructionVariants = @[
                [strongSelf getNextTurnDescription:nextDirInfo turnType:turnType nextTurnType:nextTurnType]
            ];

            CPManeuver *secondaryManeuver;
            nextDirInfo = [strongSelf.routingHelper getNextRouteDirectionInfo:calc toSpeak:NO];
            if (nextDirInfo && nextDirInfo.directionInfo && nextDirInfo.directionInfo.turnType)
            {
                OASKotlinIntArray *lanes = nextDirInfo.directionInfo.turnType.lanes;
                int locimminent = nextDirInfo.imminent;
                if (!strongSelf.timeDistances || strongSelf.timeDistances.appMode != [strongSelf.routingHelper getAppMode])
                    strongSelf.timeDistances = [[OAAnnounceTimeDistances alloc] initWithAppMode:[strongSelf.routingHelper getAppMode]];
                            
                // Do not show too far
                // (nextTurnDistance != nextDirInfo.distanceTo && nextDirInfo.distanceTo > 150))
                if (nextDirInfo.directionInfo.turnType == nil || [strongSelf.timeDistances tooFarToDisplayLanes:nextDirInfo.directionInfo.turnType.isSkipToSpeak distanceTo:nextDirInfo.distanceTo])
                    lanes = nil;

                if (lanes != nil && lanes.size > 0)
                {
                    [strongSelf.lanesDrawable setTurnLanes:lanes];
                    strongSelf.lanesDrawable.imminent = locimminent == 0;
                    [strongSelf.lanesDrawable updateBounds];
                    strongSelf.lanesDrawable.frame = CGRectMake(0, 0, strongSelf.lanesDrawable.width, strongSelf.lanesDrawable.height);
                    [strongSelf.lanesDrawable setNeedsDisplay];
                    UIImage *lanesImg = [strongSelf.lanesDrawable toUIImage];
                    secondaryManeuver = [[CPManeuver alloc] init];
                    secondaryManeuver.symbolImage = lanesImg;
                    secondaryManeuver.instructionVariants = @[];
                    strongSelf.secondaryStyle = CPManeuverDisplayStyleSymbolOnly;

                    NSMutableArray<NSNumber *> *userInfo = [NSMutableArray array];
                    for (int i = 0; i < lanes.size; i++)
                    {
                        [userInfo addObject:@([lanes getIndex:i])];
                    }
                    secondaryManeuver.userInfo = @{ @"lanes": userInfo };
                }
            }

            if (!deviatedFromRoute)
            {
                if (@available(iOS 17.4, *))
                {
                    NSString *streetName = [strongSelf defineStreetName];
                    if (streetName.length > 0)
                        strongSelf.navigationSession.currentRoadNameVariants = @[streetName];
                    else
                        strongSelf.navigationSession.currentRoadNameVariants = @[];
                }
            }
            NSMeasurement<NSUnitLength *> *dist = [strongSelf getFormattedDistance:nextTurnDistance];
            long leftTurnTimeSec = [strongSelf.routingHelper getLeftTimeNextTurn];
            CPTravelEstimates *estimates = [[CPTravelEstimates alloc] initWithDistanceRemaining:dist timeRemaining:leftTurnTimeSec];
            maneuver.initialTravelEstimates = estimates;
            maneuver.userInfo = @{
                @"streetName": maneuver.instructionVariants.firstObject ?: @"",
                @"turnType": turnType ? [turnType description] : @"",
                @"turnImminent": turnType ? @(turnImminent) : @(-1),
                @"deviatedFromRoute": turnType ? @(deviatedFromRoute) : @(NO),
            };
            [upcomingManeuvers addObject:maneuver];

            UIImage *nextTurnImage;
            if (nextNextDirInfo && nextNextDirInfo.distanceTo > 0 && nextNextDirInfo.imminent >= 0 && nextNextDirInfo.directionInfo)
            {
                nextTurnType = nextNextDirInfo.directionInfo.turnType;
                if (!secondaryManeuver && nextTurnType)
                {
                    UIUserInterfaceStyle style = strongSelf.interfaceController.carTraitCollection.userInterfaceStyle;
                    EOATurnDrawableThemeColor themeColor = style == UIUserInterfaceStyleDark
                        ? EOATurnDrawableThemeColorDark
                        : EOATurnDrawableThemeColorLight;
                    OATurnDrawable *drawable = [[OATurnDrawable alloc] initWithMini:NO
                                                                         themeColor:themeColor];
                    OASTurnType *turnType = nextNextDirInfo.directionInfo.turnType;
                    [drawable setTurnType:nextTurnType];
                    [drawable setTurnImminent:nextNextDirInfo.imminent
                            deviatedFromRoute:deviatedFromRoute];
                    drawable.textFont = [UIFont scaledSystemFontOfSize:16 weight:UIFontWeightSemibold];
                    drawable.frame = CGRectMake(0, 0, kTurnArrowRenderSize, kTurnArrowRenderSize);
                    [drawable setNeedsDisplay];
                    nextTurnImage = [drawable toUIImage];
                    secondaryManeuver = [[CPManeuver alloc] init];
                    strongSelf.secondaryStyle = CPManeuverDisplayStyleDefault;

                    OASTurnType *nextNextTurnType;
                    OAAnnounceTimeDistances *atd = strongSelf.routingHelper.getVoiceRouter.getAnnounceTimeDistances;
                    if (atd)
                    {
                        float speed = [atd getSpeed:[strongSelf.routingHelper getLastFixedLocation]];
                        OANextDirectionInfo *info = [strongSelf.routingHelper getNextRouteDirectionInfoAfter:nextNextDirInfo to:[[OANextDirectionInfo alloc] init] toSpeak:YES];
                        nextNextTurnType = [strongSelf getNextTurnType:atd info:info speed:speed distance:nextNextDirInfo.distanceTo];
                    }
                    NSString *nextStreetName = [strongSelf getSecondNextTurnDescription:nextNextDirInfo turnType:nextTurnType nextTurnType:nextNextTurnType];
                    secondaryManeuver.userInfo = @{
                        @"streetName": nextStreetName,
                    };

                    NSString *distanceString = [OAOsmAndFormatter getFormattedDistance:nextNextDirInfo.distanceTo
                                                                            withParams:[OsmAndFormatterParams useLowerBounds]];
                    NSMutableAttributedString *attributedString = [[NSMutableAttributedString alloc] init];
                    if (nextTurnImage)
                    {
                        NSTextAttachment *attachment = [[NSTextAttachment alloc] init];
                        attachment.image = [OAUtilities resizeImage:nextTurnImage
                                                            newSize:CGSizeMake(kTurnArrowSize, kTurnArrowSize)];
                        [attributedString appendAttributedString:
                            [NSAttributedString attributedStringWithAttachment:attachment]];
                    }
                    if (nextStreetName.length > 0)
                        [attributedString appendAttributedString:
                         [[NSAttributedString alloc] initWithString:[NSString stringWithFormat:@" %@",
                                                                     nextStreetName]]];
                    else
                        [attributedString appendAttributedString:
                         [[NSAttributedString alloc] initWithString:[NSString stringWithFormat:@" %@",
                                                                     distanceString]]];

                    secondaryManeuver.attributedInstructionVariants = @[attributedString];
                }
            }

            if (secondaryManeuver)
                [upcomingManeuvers addObject:secondaryManeuver];

            BOOL needToUpdate = strongSelf.navigationSession.upcomingManeuvers.count != upcomingManeuvers.count;
            if (!needToUpdate)
            {
                CPManeuver *firstMan = strongSelf.navigationSession.upcomingManeuvers.firstObject;
                CPManeuver *lastMan = strongSelf.navigationSession.upcomingManeuvers.lastObject;
                needToUpdate = ![((NSDictionary *) firstMan.userInfo) isEqualToDictionary:maneuver.userInfo];
                if (!needToUpdate && secondaryManeuver)
                    needToUpdate = ![((NSDictionary *) lastMan.userInfo) isEqualToDictionary:secondaryManeuver.userInfo];
            }
            if (needToUpdate)
            {
                strongSelf.navigationSession.upcomingManeuvers = upcomingManeuvers;
                [strongSelf.navigationSession updateTravelEstimates:estimates forManeuver:maneuver];
            }
            else if (strongSelf.navigationSession.upcomingManeuvers.count > 0)
            {
                [strongSelf.navigationSession updateTravelEstimates:estimates forManeuver:strongSelf.navigationSession.upcomingManeuvers.firstObject];
            }
            [strongSelf updateTripEstimates:strongSelf.navigationSession.trip];
        }
    });
    [self.delegate onLocationChanged];
}

- (OASTurnType *) getNextTurnType:(OAAnnounceTimeDistances *)atd info:(OANextDirectionInfo *)info speed:(float)speed distance:(int)distance
{
    if ([atd isTurnStateActive:speed dist:distance turnType:kStateTurnIn])
    {
        if (info && info.directionInfo &&
            ([atd isTurnStateActive:speed dist:info.distanceTo turnType:kStateTurnNow]
             || ![atd isTurnStateNotPassed:speed dist:info.distanceTo turnType:kStateTurnIn]))
            return info.directionInfo.turnType;
    }
    return nullptr;
}

- (BOOL) shouldKeepLeft:(OASTurnType *)type
{
    return type && [OASTurnType.companion isLeftTurnType:type.value];
}

- (BOOL) shouldKeepRight:(OASTurnType *)type
{
    return type && [OASTurnType.companion isRightTurnType:type.value];
}

- (NSString *) nextTurnsToString:(OASTurnType *)type nextTurnType:(OASTurnType *)nextTurnType
{
    if ([type isRoundAbout])
    {
        if ([self shouldKeepLeft:nextTurnType])
            return [NSString stringWithFormat:OALocalizedString(@"auto_25_chars_route_roundabout_kl"), type.exitOut];
        else if ([self shouldKeepRight:nextTurnType])
            return [NSString stringWithFormat:OALocalizedString(@"auto_25_chars_route_roundabout_kr"), type.exitOut];
        else
            return [NSString stringWithFormat:OALocalizedString(@"route_roundabout_exit"), type.exitOut];
    }
    else if (type.value == OASTurnType.companion.TU || type.value == OASTurnType.companion.TRU)
    {
        if ([self shouldKeepLeft:nextTurnType])
            return OALocalizedString(@"auto_25_chars_route_tu_kl");
        else if ([self shouldKeepRight:nextTurnType])
            return OALocalizedString(@"auto_25_chars_route_tu_kr");
        else
            return OALocalizedString(@"auto_25_chars_route_tu");
    }
    else if (type.value == OASTurnType.companion.C)
    {
        return OALocalizedString(@"route_head");
    }
    else if (type.value == OASTurnType.companion.TSLL)
    {
        return OALocalizedString(@"auto_25_chars_route_tsll");
    }
    else if (type.value == OASTurnType.companion.TL)
    {
        if ([self shouldKeepLeft:nextTurnType])
            return OALocalizedString(@"auto_25_chars_route_tl_kl");
        else if ([self shouldKeepRight:nextTurnType])
            return OALocalizedString(@"auto_25_chars_route_tl_kr");
        else
            return OALocalizedString(@"auto_25_chars_route_tl");
    }
    else if (type.value == OASTurnType.companion.TSHL)
    {
        return OALocalizedString(@"auto_25_chars_route_tshl");
    }
    else if (type.value == OASTurnType.companion.TSLR)
    {
        return OALocalizedString(@"auto_25_chars_route_tslr");
    }
    else if (type.value == OASTurnType.companion.TR)
    {
        if ([self shouldKeepLeft:nextTurnType])
            return OALocalizedString(@"auto_25_chars_route_tr_kl");
        else if ([self shouldKeepRight:nextTurnType])
            return OALocalizedString(@"auto_25_chars_route_tr_kr");
        else
            return OALocalizedString(@"auto_25_chars_route_tr");
    }
    else if (type.value == OASTurnType.companion.TSHR)
    {
        return OALocalizedString(@"auto_25_chars_route_tshr");
    }
    else if (type.value == OASTurnType.companion.KL)
    {
        return OALocalizedString(@"auto_25_chars_route_kl");
    }
    else if (type.value == OASTurnType.companion.KR)
    {
        return OALocalizedString(@"auto_25_chars_route_kr");
    }
    return @"";
}

- (NSString *) getNextTurnDescription:(OANextDirectionInfo *)info turnType:(OASTurnType *)turnType nextTurnType:(OASTurnType *)nextTurnType
{
    NSString *description = [self getTurnDescription:info];
    NSString *turnName = turnType ? [self nextTurnsToString:turnType nextTurnType:nextTurnType] : @"";

    if (turnType && [turnType isRoundAbout] && description.length > 0)
        return [NSString stringWithFormat:OALocalizedString(@"ltr_or_rtl_combine_via_comma"), turnName, description];
    
    return description.length > 0 ? description : turnName;
}

- (NSString *) getSecondNextTurnDescription:(OANextDirectionInfo *)info turnType:(OASTurnType *)turnType nextTurnType:(OASTurnType *)nextTurnType
{
    NSString *description = [self getTurnDescription:info];
    NSString *distance = [OAOsmAndFormatter getFormattedDistance:info.distanceTo withParams:OsmAndFormatterParams.useLowerBounds];

    if (description.length == 0)
        description = turnType ? [self nextTurnsToString:turnType nextTurnType:nextTurnType] : nil;
    
    return description.length == 0 ? distance : [NSString stringWithFormat:OALocalizedString(@"ltr_or_rtl_combine_via_comma"), distance, description];
}

- (NSString *) getTurnDescription:(OANextDirectionInfo *)info
{
    NSString *name = [self defineStreetName:info];
    NSString *ref = info && info.directionInfo ? info.directionInfo.ref : @"";
    return name.length > 0 ? name : ref;
}

// MARK: OACarPlayMapViewDelegate

- (void)onInterfaceControllerAttached
{
    _locationUpdateObserver = [[OAAutoObserverProxy alloc] initWith:self
                                                        withHandler:@selector(onLocationUpdate)
                                                         andObserve:[OsmAndApp instance].locationServices.updateLocationObserver];
    _map3DModeObserver = [[OAAutoObserverProxy alloc] initWith:self
                                                   withHandler:@selector(onMap3dModeUpdated)
                                                    andObserve:[OARootViewController instance].mapPanel.mapViewController.elevationAngleObservable];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(onTripStartTriggered) name:kCarPlayTripStartedNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onProfileSettingSet:) name:kNotificationSetProfileSetting object:nil];
}

- (void)onInterfaceControllerDetached
{
    [NSNotificationCenter.defaultCenter removeObserver:self];
    if (_locationUpdateObserver)
    {
        [_locationUpdateObserver detach];
        _locationUpdateObserver = nil;
    }
    if (_map3DModeObserver)
    {
        [_map3DModeObserver detach];
        _map3DModeObserver = nil;
    }
}

- (void)onMapViewAttached
{
    OARouteCalculationResult *route = [_routingHelper getRoute];
    CLLocation *start = _routingHelper.getLastFixedLocation;
    if (route && start && _routingHelper.isRouteCalculated)
    {
        [self enterRoutePreviewMode:NO];
        if ([_routingHelper isFollowingMode])
            [self onTripStartTriggered];
    }
}

- (void)onUpdateMapTemplateStyle
{
    UIUserInterfaceStyle style = self.interfaceController.carTraitCollection.userInterfaceStyle;
    BOOL isDarkStyle = style == UIUserInterfaceStyleDark;
    NSLog(@"onUpdateMapTemplateStyle: %d (%@)", int(style), isDarkStyle ? @"dark" : @"light");
    _mapTemplate.guidanceBackgroundColor = isDarkStyle ? _darkGuidanceBackgroundColor : _lightGuidanceBackgroundColor;
    _mapTemplate.tripEstimateStyle = isDarkStyle ? CPTripEstimateStyleDark : CPTripEstimateStyleLight;
    if (@available(iOS 27.0, *))
    {
        for (CPMapButton *mapButton in _mapTemplate.mapButtons)
        {
            NSNumber *type = [_mapButtonTypes objectForKey:mapButton];
            if (type)
                [self updateMapButton:mapButton forType:(EOACarPlayButtonType)type.integerValue];
        }
    }
}

@end
