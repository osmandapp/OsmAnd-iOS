//
//  OARulerWidget.m
//  OsmAnd
//
//  Created by Paul on 10/5/18.
//  Copyright © 2018 OsmAnd. All rights reserved.
//

#import "OARulerWidget.h"
#import "OsmAndApp.h"
#import "OAAppSettings.h"
#import "OALocationServices.h"
#import "OAUtilities.h"
#import "OAMapUtils.h"
#import "OATextInfoWidget.h"
#import "OARootViewController.h"
#import "OAMapViewController.h"
#import "OAMapPanelViewController.h"
#import "OAMapRendererView.h"
#import "OAMapWidgetRegistry.h"
#import "OAMapWidgetRegInfo.h"
#import "OAFingerRulerDelegate.h"
#import "OAMapViewTrackingUtilities.h"
#import "OAAutoObserverProxy.h"
#import "OAOsmAndFormatter.h"
#import "OsmAnd_Maps-Swift.h"
#import "OsmAndSharedWrapper.h"
#import "GeneratedAssetSymbols.h"

#include <OsmAndCore/Utilities.h>

#define kMapRulerMaxWidth 120
#define DRAW_TIME 2
#define LABEL_OFFSET 15
#define CIRCLE_ANGLE_STEP 5
#define TITLE_PADDING 2
#define COMPASS_INDEX 2

#define SHOW_RULER_MIN_ZOOM 3
#define SHOW_COMPASS_MIN_ZOOM 8
#define ZOOM_UPDATING_THRESHOLD 0.05
#define RULER_ROTATION_UPDATING_THRESHOLD 1
#define ARROW_ROTATION_UPDATING_THRESHOLD 2
#define ELEVATION_UPDATING_THRESHOLD 2
#define TARGET31_UPDATING_THRESHOLD 1000000
#define FRAMES_PER_SECOND 10

static const double kProjectedStepSlack = 4.0;
static const double kMinProjectedStep = 24.0;
static const double kCenterProjectionTolerance = 2.0;
static const float kCircleStepZoomThreshold = 2.0;

static double maxGlobeDistance()
{
    static const double distance = M_PI * OASKMapUtils.shared.HAVERSINE_EARTH_RADIUS_METERS;
    return distance;
}

static double earthRadius()
{
    static const double radius = OASKMapUtils.shared.EARTH_CIRCUMFERENCE / (2 * M_PI);
    return radius;
}

static double maxProjectableGlobeLatitude()
{
    static const double latitude = qRadiansToDegrees(atan(sinh(2 * M_PI)));
    return latitude;
}

typedef NS_ENUM(NSInteger, EOATextSide) {
    EOATextSideVertical = 0,
    EOATextSideHorizontal
};

@interface OARulerWidget ()

@property (weak, nonatomic) IBOutlet UIImageView *imageView;

@end

@implementation OARulerWidget
{
    OsmAndAppInstance _app;
    OAAppSettings *_settings;
    OAMapViewController *_mapViewController;
    EOATextSide _textSide;
    double _radius;
    double _maxRadius;
    double _roundedDist;
    
    BOOL _firstUpdate;
    float _cachedViewportYScale;
    float _cachedViewportXScale;
    CGFloat _cachedWidth;
    CGFloat _cachedHeight;
    float _cachedMapElevation;
    float _cachedMapAzimuth;
    CLLocationDirection _cachedHeading;
    float _cachedMapZoom;
    int _cacheIntZoom;
    float _circleStepZoom;
    BOOL _circleStepKept;
    double _mapScaleUnrounded;
    NSTimeInterval _cachedTimestamp;
    
    OACommonDouble *_mapDensity;
    double _cachedMapDensity;
    EOAMetricsConstant _cacheMetricSystem;
    EOARulerWidgetMode _cachedRulerMode;
    BOOL _cachedMapMode;
    BOOL _sphericalMap;
    BOOL _cachedSphericalMap;
    BOOL _hasGlobeHorizon;
    double _globeNadirLatitudeSin;
    double _globeNadirLatitudeCos;
    double _globeNadirLongitude;
    double _globeHorizonCos;
    BOOL _isPlanRoutePreview;
    BOOL _rulerDrawingSuppressed;
    
    OsmAnd::PointI _cachedCenter31;
    OsmAnd::LatLon _cachedCenterLatLon;
    BOOL _hasCachedCenterLatLon;
    CGPoint _cachedCenter;
    NSMutableArray<NSString *> *_cacheDistances;
    CGPoint _cachedCenter2;

    NSMutableArray<NSNumber *> *_degrees;
    NSArray<NSString *> *_cardinalDirections;

    NSDictionary<NSString *, NSNumber *> *_rulerCircleAttrs;
    NSDictionary<NSString *, NSNumber *> *_rulerCircleAltAttrs;

    UIColor *_circleColor;
    UIColor *_cardinalLinesColor;
    float _strokeWidth;
    UIColor *_textColor;
    UIColor *_textShadowColor;
    UIFont *_font;
    UIFont *_boldFont;
    float _strokeWidthText;
    CGColor *_shadowColor;
    float _shadowRadius;
    UIColor *_northArrowColor;
    UIColor *_headingArrowColor;
    
    UIImage *_centerIconDay;
    UIImage *_centerIconNight;
    BOOL _needUpdate;
    OAMapWidgetRegistry *_widgetRegistry;
}

- (instancetype) init
{
    NSArray *bundle = [[NSBundle mainBundle] loadNibNamed:@"OARulerWidget" owner:nil options:nil];
    for (UIView *v in bundle)
    {
        if ([v isKindOfClass:[OARulerWidget class]])
        {
            self = (OARulerWidget *)v;
            break;
        }
    }
    if (self)
    {
        self.frame = CGRectMake(0.0, 0.0, DeviceScreenWidth, DeviceScreenHeight);
        [self commonInit];
    }
    return self;
}

- (instancetype) initWithFrame:(CGRect)frame
{
    NSArray *bundle = [[NSBundle mainBundle] loadNibNamed:NSStringFromClass([self class]) owner:nil options:nil];
    for (UIView *v in bundle)
    {
        if ([v isKindOfClass:[OARulerWidget class]])
        {
            self = (OARulerWidget *)v;
            break;
        }
    }
    if (self)
    {
        self.frame = frame;
        [self commonInit];
    }
    return self;
}

- (void) commonInit
{
    _firstUpdate = YES;
    _settings = [OAAppSettings sharedManager];
    _app = [OsmAndApp instance];
    _mapViewController = [OARootViewController instance].mapPanel.mapViewController;
    _widgetRegistry = [OARootViewController instance].mapPanel.mapWidgetRegistry;

    _mapDensity = _settings.mapDensity;
    _cachedMapDensity = [_mapDensity get];
    _cacheMetricSystem = [_settings.metricSystem get];
    _cacheDistances = [NSMutableArray new];
    _cachedCenter = CGPointMake(0, 0);
    
    _cardinalDirections = @[ @"N", @"NE", @"E", @"SE", @"S", @"SW", @"W", @"NW"];
    _centerIconDay = [UIImage imageNamed:ACImageNameIcRulerCenter];
    _centerIconNight = [UIImage imageNamed:ACImageNameIcRulerCenterLight];
    _imageView.image = _settings.isAppMapNightMode ? _centerIconNight : _centerIconDay;
    self.hidden = YES;
    self.layer.drawsAsynchronously = YES;

    _degrees = [NSMutableArray arrayWithCapacity:72];
    for (int i = 0; i < 72; i++)
    {
        _degrees[i] = [NSNumber numberWithDouble:[self toRadians:(i * 5)]];
    }
    
    _cachedTimestamp = [[NSDate date] timeIntervalSince1970];
}

- (void) updateStyles
{
    _cachedMapMode = _settings.isAppMapNightMode;

    _rulerCircleAttrs = [_mapViewController getLineRenderingAttributes:@"rulerCircle"];
    _rulerCircleAltAttrs = [_mapViewController getLineRenderingAttributes:@"rulerCircleAlt"];
 
    BOOL hasAttributes = _rulerCircleAttrs && _rulerCircleAltAttrs && [_rulerCircleAttrs count] != 0 && [_rulerCircleAltAttrs count] != 0;
    double scaleFactor = [_settings.mapDensity get];
    
    NSNumber *circleColorAttr = hasAttributes ? (_cachedRulerMode == RULER_MODE_DARK ? [_rulerCircleAttrs valueForKey:@"color"] : [_rulerCircleAltAttrs valueForKey:@"color"]) :
                nil;
    _circleColor = circleColorAttr ? UIColorFromARGB(circleColorAttr.intValue) : [UIColor blackColor];
    
    NSNumber *textShadowColorAttr = hasAttributes ? (_cachedRulerMode == RULER_MODE_DARK ? [_rulerCircleAttrs valueForKey:@"color_3"] : [_rulerCircleAltAttrs valueForKey:@"color_3"]) :
                nil;
    _textShadowColor =  textShadowColorAttr ? UIColorFromARGB(textShadowColorAttr.intValue) : [[UIColor whiteColor] colorWithAlphaComponent:0.5];
    
    NSNumber *shadowColorAttr = hasAttributes ? (_cachedRulerMode == RULER_MODE_DARK ? [_rulerCircleAttrs valueForKey:@"shadowColor"] : [_rulerCircleAltAttrs valueForKey:@"shadowColor"]) :
                nil;
    _shadowColor = shadowColorAttr ? UIColorFromARGB(shadowColorAttr.intValue).CGColor : nil;
    
    _strokeWidth = (hasAttributes && [_rulerCircleAttrs valueForKey:@"strokeWidth"]) ? [_rulerCircleAttrs valueForKey:@"strokeWidth"].floatValue : 1.0;
    _strokeWidth = scaleFactor < 1.0 ? 1.0 : _strokeWidth / [[UIScreen mainScreen] scale];
    _strokeWidthText = ((hasAttributes && [_rulerCircleAttrs valueForKey:@"strokeWidth_3"]) ? [_rulerCircleAttrs valueForKey:@"strokeWidth_3"].floatValue : 6.0) * 3.0;
                
    _shadowRadius = hasAttributes && [_rulerCircleAttrs valueForKey:@"shadowRadius"] ? [_rulerCircleAttrs valueForKey:@"shadowRadius"].floatValue : 3.0;
                
    NSNumber *textColorAttr = hasAttributes ? (_cachedRulerMode == RULER_MODE_DARK ? [_rulerCircleAttrs valueForKey:@"color_2"] : [_rulerCircleAltAttrs valueForKey:@"color_2"]) :
                nil;
    _textColor =  textColorAttr ? UIColorFromARGB(textColorAttr.intValue) : [UIColor blackColor];
                
    _font = [UIFont systemFontOfSize:14.0 weight:UIFontWeightRegular];
    _boldFont = [UIFont systemFontOfSize:14.0 weight:UIFontWeightSemibold];
    
    _cardinalLinesColor = UIColor.redColor;
    _northArrowColor = UIColor.redColor;
    _headingArrowColor = UIColor.blueColor;
    
    [self updateCenterImageStyle];
}

- (void) updateCenterImageStyle
{
    if (_isPlanRoutePreview)
    {
        _imageView.image = [UIImage imageNamed:@"map_ruler_center"];
        _imageView.tintColor = [UIColor colorNamed:@"iconColorBlack"].appMapThemeColor;
        return;
    }

    BOOL showLightCenterIcon;
    if (_cachedRulerMode == RULER_MODE_NO_CIRCLES)
        showLightCenterIcon = _settings.isAppMapNightMode;
    else if (!_settings.isAppMapNightMode)
        showLightCenterIcon = _cachedRulerMode == RULER_MODE_LIGHT;
    else
        showLightCenterIcon = YES;
    _imageView.image = showLightCenterIcon ? _centerIconNight : _centerIconDay;
}

- (void) drawLayer:(CALayer *)layer inContext:(CGContextRef)ctx
{
    if (_rulerDrawingSuppressed || ![self isRulerWidgetOn] || [_mapViewController getMapZoom] <= SHOW_RULER_MIN_ZOOM)
        return;

    UIGraphicsPushContext(ctx);
    CGContextSaveGState(ctx);

    CGPoint circleCenterPoint = [self getCenterPoint];
    _imageView.center = circleCenterPoint;
    _sphericalMap = [_settings.sphericalMap get];
    [self updateGlobeHorizon];
    if ([self rulerModeOn])
    {
        [self updateStyles];

        EOARulerWidgetMode mode = _settings.rulerMode.get;
        BOOL showCompass = _settings.showCompassControlRuler.get && [_mapViewController getMapZoom] > SHOW_COMPASS_MIN_ZOOM;

        if (mode == RULER_MODE_DARK || mode == RULER_MODE_LIGHT )
        {
            [self updateData:circleCenterPoint];
            if (showCompass)
                [self updateHeading];
            
            int compassCircleId = [self getCompassCircleIndex:circleCenterPoint];
            for (NSUInteger i = _cacheDistances.count; i >= 1; i--)
            {
                if (showCompass && i == compassCircleId)
                    [self drawCompassCircle:compassCircleId center:circleCenterPoint inContext:ctx];
                else
                    [self drawRulerCircle:((int)i) center:circleCenterPoint inContext:ctx];
            }
        }
    }
    else
    {
        [self updateCenterImageStyle];
    }

    CGContextRestoreGState(ctx);
    UIGraphicsPopContext();
}

- (BOOL) rulerModeOn
{
    return [self isRulerWidgetOn] && _settings.rulerMode.get != RULER_MODE_NO_CIRCLES;
}

- (int) getCompassCircleIndex:(CGPoint)center
{
    int compassCircleIndex = 2;
    CGFloat radiusLength = _radius * compassCircleIndex;
    CGFloat width = self.bounds.size.width;
    CGFloat height = self.bounds.size.height;

    NSNumber *leftMargin = [NSNumber numberWithFloat: center.x];
    NSNumber *rightMargin = [NSNumber numberWithFloat: width - center.x];
    NSNumber *topMargin = [NSNumber numberWithFloat: center.y];
    NSNumber *bottomMargin = [NSNumber numberWithFloat: height - center.y];
    NSArray<NSNumber *> *allMargins = @[leftMargin, rightMargin, topMargin, bottomMargin];
    
    NSNumber *nearestScreenMargin = [[allMargins sortedArrayUsingSelector: @selector(compare:)] firstObject];
    if (radiusLength > nearestScreenMargin.floatValue)
        compassCircleIndex = 1;
    
    return compassCircleIndex;
}

- (void) updateHeading
{
    CLLocationDirection heading = _app.locationServices.lastKnownHeading;
    if (heading && (int(_cachedHeading) != int(heading)))
        _cachedHeading = heading;
}

- (void) updateData:(CGPoint)center
{
    if (self.bounds.size.height > 0 && self.bounds.size.width > 0 && _maxRadius > 0)
    {
        if (_cachedCenter.y != center.y || _cachedCenter.x != center.x)
        {
            _cachedCenter = center;
            [self updateCenter:center];
        }
    }
    
    EOAMetricsConstant currentMetricSystem = [_settings.metricSystem get];
    _cacheMetricSystem = currentMetricSystem;
    _cachedMapZoom = _mapViewController.mapView.zoom;
    _cacheIntZoom = int(_mapViewController.getMapZoom);
    _cachedCenter31 = [self getCenter31];
    _cachedCenterLatLon = [self getCenterLatLon];
    _hasCachedCenterLatLon = [self isLatLonAtCenterPoint:_cachedCenterLatLon];
    _cachedMapElevation = _mapViewController.mapView.elevationAngle;
    _cachedHeading = _app.locationServices.lastKnownHeading;
    _cachedMapAzimuth = _mapViewController.mapView.azimuth;
    _cachedTimestamp = [[NSDate date] timeIntervalSince1970];
    _cachedViewportYScale = _mapViewController.mapView.viewportYScale;
    _cachedViewportXScale = _mapViewController.mapView.viewportXScale;
    _cachedWidth = self.bounds.size.width;
    _cachedHeight = self.bounds.size.height;

    _circleStepKept = [self shouldKeepCircleStep];
    if (!_circleStepKept)
    {
        _circleStepZoom = _cachedMapZoom;
        [self updateDistance];
    }
}

- (BOOL)shouldKeepCircleStep
{
    return _radius > 0
        && _hasCachedCenterLatLon
        && [self isZoomingOrRotatingMap]
        && fabsf(_cachedMapZoom - _circleStepZoom) < kCircleStepZoomThreshold;
}

- (BOOL)isZoomingOrRotatingMap
{
    return _mapViewController.zoomingByGesture
        || _mapViewController.zoomingByTapGesture
        || _mapViewController.rotatingByGesture
        || [self isZoomAnimating];
}

- (BOOL)isZoomAnimating
{
    OAMapRendererView *mapView = _mapViewController.mapView;
    if (!_mapViewController.mapViewLoaded || !mapView || !mapView.mapAnimator)
        return NO;

    const auto zoomAnimation = mapView.mapAnimator->getCurrentAnimation(kUserInteractionAnimationKey, OsmAnd::MapAnimator::AnimatedValue::Zoom);
    return zoomAnimation && !zoomAnimation->isPaused();
}

- (void) updateCenter:(CGPoint)center
{
    CGFloat topDist = center.y;
    CGFloat bottomDist = self.bounds.size.height - center.y;
    CGFloat leftDist = center.x;
    CGFloat rightDist = self.bounds.size.width - center.x;
    CGFloat maxVertical = topDist >= bottomDist ? topDist : bottomDist;
    CGFloat maxHorizontal = rightDist >= leftDist ? rightDist : leftDist;
    
    if (maxVertical >= maxHorizontal)
    {
        _maxRadius = maxVertical;
        _textSide = EOATextSideVertical;
    }
    else
    {
        _maxRadius = maxHorizontal;
        _textSide = EOATextSideHorizontal;
    }
    if (_radius != 0)
        [self updateText];
}

- (void) updateDistance
{
    _cachedMapDensity = _mapViewController.mapView.currentPixelsToMetersScaleFactor;
    double fullMapScale = _cachedMapDensity * kMapRulerMaxWidth * [[UIScreen mainScreen] scale];
    _mapScaleUnrounded = fullMapScale;
    double referenceDistance = fullMapScale;
    if (_sphericalMap)
    {
        double globeDistance = [self globeDistanceForPixelRadius:kMapRulerMaxWidth];
        if ([self.class isValidGlobeDistance:globeDistance])
            referenceDistance = globeDistance;
        if (!isfinite(referenceDistance) || referenceDistance <= 0)
            referenceDistance = maxGlobeDistance();
        else
            referenceDistance = MIN(referenceDistance, maxGlobeDistance());
    }
    _roundedDist = [OAOsmAndFormatter calculateRoundedDist:referenceDistance];
    _radius = _sphericalMap
        ? MAX(1, kMapRulerMaxWidth * _roundedDist / referenceDistance)
        : _roundedDist / _cachedMapDensity / [[UIScreen mainScreen] scale];
    [self updateText];
}

- (double)globeDistanceForPixelRadius:(double)pixelRadius
{
    // currentPixelsToMetersScaleFactor follows Web Mercator, so calibrate it against the active globe projection.
    double distance = pixelRadius * _cachedMapDensity * [[UIScreen mainScreen] scale];
    if (![self.class isValidGlobeDistance:distance])
        return NAN;

    CGPoint center = [self getCenterPoint];
    for (int i = 0; i < 2; i++)
    {
        double projectedRadius = [self globePixelRadiusForDistance:distance center:center];
        if (!isfinite(projectedRadius) || projectedRadius < 1)
            return NAN;
        double correctedDistance = distance * pixelRadius / projectedRadius;
        if (![self.class isValidGlobeDistance:correctedDistance])
            return NAN;
        distance = correctedDistance;
    }
    return distance;
}

- (double)globePixelRadiusForDistance:(double)distance center:(CGPoint)center
{
    if (![self.class isVisibleGlobeDistance:distance])
        return NAN;

    double radiusSum = 0;
    int samplesCount = 0;
    for (int bearing = -90; bearing <= 90; bearing += 180)
    {
        auto latLon = [self calculateDestinationPoint:_cachedCenterLatLon distance:distance bearing:bearing];
        CGPoint screenPoint;
        if ([self convertLatLon:latLon toScreenPoint:&screenPoint])
        {
            radiusSum += hypot(screenPoint.x - center.x, screenPoint.y - center.y);
            samplesCount++;
        }
    }
    return samplesCount > 0 ? radiusSum / samplesCount : NAN;
}

- (void) updateText
{
    _cacheDistances = [NSMutableArray new];
    if (!_hasCachedCenterLatLon)
        return;

    double maxCircleRadius = _maxRadius;
    int i = 1;
    while ((maxCircleRadius -= _radius) > 0)
    {
        double circleDistance = _roundedDist * i++;
        if (_sphericalMap && ![self.class isVisibleGlobeDistance:circleDistance])
            break;
        [_cacheDistances addObject:[OAOsmAndFormatter getFormattedDistance:circleDistance withParams:[OsmAndFormatterParams noTrailingZeros]]];
    }
}

- (void) drawRulerCircle:(int)circleNumber center:(CGPoint)center inContext:(CGContextRef)ctx
{
    [self drawCircle:circleNumber center:center inContext:ctx];
    
    NSString *text = _cacheDistances[circleNumber - 1];
    double circleRadius = _radius * circleNumber;
    NSArray<id> *textCoords = [self calculateTextCoords:text rightOrBottomText:text drawingTextRadius:circleRadius center:center];
    [self drawTextCoords: text textCoords:textCoords font:_font];
}

- (void) drawCircle:(int)circleNumber center:(CGPoint)center inContext:(CGContextRef)ctx
{
    double circleRadius = _radius * circleNumber;
    double distance = [self distanceForPixelRadius:circleRadius];
    if (_sphericalMap && ![self.class isVisibleGlobeDistance:distance])
        return;

    NSMutableArray<NSMutableArray<NSValue *> *> *arrays = [NSMutableArray array];
    NSMutableArray<NSValue *> *points = [NSMutableArray array];
    for (int a = -180; a <= 180; a+= CIRCLE_ANGLE_STEP)
    {
        auto latLon = [self calculateDestinationPoint:_cachedCenterLatLon distance:distance bearing:a];
        CGPoint screenPoint;
        BOOL projected = [self convertLatLon:latLon toScreenPoint:&screenPoint];
        // Do not connect points across a gap or a globe projection discontinuity.
        if (points.count > 0 && (!projected || [self isProjectionDiscontinuity:points.lastObject.CGPointValue currentPoint:screenPoint pixelRadius:circleRadius]))
        {
            [arrays addObject:points];
            points = [NSMutableArray array];
        }
        if (projected)
            [points addObject:[NSValue valueWithCGPoint:screenPoint]];
    }
    if (points.count > 0)
        [arrays addObject:points];

    for (NSMutableArray<NSValue *> *points in arrays)
    {
        [self drawLineByPoints:points color:_textShadowColor strokeWidth:_strokeWidth*3 inContext:ctx];
        [self drawLineByPoints:points color:_circleColor strokeWidth:_strokeWidth inContext:ctx];
    }
}

- (void)drawTextCoords:(NSString *)text textCoords:(NSArray<id> *)textCoords font:(UIFont *)font
{
    NSAttributedString *distString = [OAUtilities createAttributedString:text font:font color:_textColor strokeColor:nil strokeWidth:0 alignment:NSTextAlignmentCenter];
    NSAttributedString *distShadowString = [OAUtilities createAttributedString:text font:font color:_textColor strokeColor:_textShadowColor strokeWidth:_strokeWidthText alignment:NSTextAlignmentCenter];
    
    for (NSUInteger i = 0; i < MIN(textCoords.count, 2); i++)
    {
        if (![textCoords[i] isKindOfClass:NSValue.class])
            continue;
        CGPoint textCoord = [textCoords[i] CGPointValue];
        [distShadowString drawAtPoint:textCoord];
        [distString drawAtPoint:textCoord];
    }
}

- (NSArray<NSValue *> *) calculateTextCoords:(NSString *)topOrLeftText rightOrBottomText:(NSString *)rightOrBottomText topOrLeftPoint:(CGPoint)topOrLeftPoint rightOrBottomPoint:(CGPoint)rightOrBottomPoint
{
    CGSize boundsDistance;
    CGSize boundsHeading;
    
    boundsDistance = [[OAUtilities createAttributedString:topOrLeftText font:_font color:_textColor strokeColor:nil strokeWidth:0 alignment:NSTextAlignmentCenter] size];
    if ([topOrLeftText isEqualToString:rightOrBottomText])
        boundsHeading = boundsDistance;
    else
        boundsHeading = [[OAUtilities createAttributedString:rightOrBottomText font:_font color:_textColor strokeColor:nil strokeWidth:0 alignment:NSTextAlignmentCenter] size];
    
    CGPoint topOrLeftCoordinate = CGPointZero;
    CGPoint rightOrBottomCoordinate = CGPointZero;
    topOrLeftCoordinate.x = topOrLeftPoint.x - boundsHeading.width / 2;
    topOrLeftCoordinate.y = topOrLeftPoint.y - boundsHeading.height / 2;
    rightOrBottomCoordinate.x = rightOrBottomPoint.x - boundsDistance.width / 2;
    rightOrBottomCoordinate.y = rightOrBottomPoint.y - boundsDistance.height / 2;
    return @[ [NSValue valueWithCGPoint:topOrLeftCoordinate], [NSValue valueWithCGPoint:rightOrBottomCoordinate]];
}

- (NSArray<id> *)calculateTextCoords:(NSString *)topOrLeftText rightOrBottomText:(NSString *)rightOrBottomText drawingTextRadius:(double)drawingTextRadius center:(CGPoint)center
{
    CGSize boundsDistance;
    CGSize boundsHeading;
    
    boundsDistance = [[OAUtilities createAttributedString:rightOrBottomText font:_font color:_textColor strokeColor:nil strokeWidth:0 alignment:NSTextAlignmentCenter] size];
    if ([topOrLeftText isEqualToString:rightOrBottomText])
        boundsHeading = boundsDistance;
    else
        boundsHeading = [[OAUtilities createAttributedString:topOrLeftText font:_boldFont color:_textColor strokeColor:nil strokeWidth:0 alignment:NSTextAlignmentCenter] size];

    CGPoint topOrLeftCoordinate = CGPointZero;
    CGPoint rightOrBottomCoordinate = CGPointZero;
    
    if (_textSide == EOATextSideVertical)
    {
        topOrLeftCoordinate.x = center.x - boundsHeading.width / 2;
        topOrLeftCoordinate.y = center.y - drawingTextRadius - boundsHeading.height / 2;
        rightOrBottomCoordinate.x = center.x - boundsDistance.width / 2;
        rightOrBottomCoordinate.y = center.y + drawingTextRadius - boundsDistance.height / 2;
        CGPoint topOrLeftScreenPoint, rightOrBottomScreenPoint;
        BOOL hasTopOrLeft = [self convertPoint:topOrLeftCoordinate compensateMapRotation:YES toScreenPoint:&topOrLeftScreenPoint];
        BOOL hasRightOrBottom = [self convertPoint:rightOrBottomCoordinate compensateMapRotation:YES toScreenPoint:&rightOrBottomScreenPoint];
        return @[hasTopOrLeft ? [NSValue valueWithCGPoint:topOrLeftScreenPoint] : NSNull.null,
                 hasRightOrBottom ? [NSValue valueWithCGPoint:rightOrBottomScreenPoint] : NSNull.null];
    }
    else if (_textSide == EOATextSideHorizontal)
    {
        CGPoint leftScreenPoint = CGPointZero, rightScreenPoint = CGPointZero;
        BOOL hasLeft = [self convertPoint:CGPointMake(center.x - drawingTextRadius, center.y) compensateMapRotation:YES toScreenPoint:&leftScreenPoint];
        BOOL hasRight = [self convertPoint:CGPointMake(center.x + drawingTextRadius, center.y) compensateMapRotation:YES toScreenPoint:&rightScreenPoint];
        CGPoint leftTextPoint = CGPointMake(leftScreenPoint.x - boundsHeading.width, leftScreenPoint.y - boundsHeading.height / 2);
        CGPoint rightTextPoint = CGPointMake(rightScreenPoint.x, rightScreenPoint.y - boundsDistance.height / 2);
        return @[hasLeft ? [NSValue valueWithCGPoint:leftTextPoint] : NSNull.null,
                 hasRight ? [NSValue valueWithCGPoint:rightTextPoint] : NSNull.null];
    }
    return @[[NSValue valueWithCGPoint:topOrLeftCoordinate], [NSValue valueWithCGPoint:rightOrBottomCoordinate]];
}

- (void) drawCompassCircle:(int)circleNumber center:(CGPoint)center inContext:(CGContextRef)ctx
{
    double radiusLength = _radius * circleNumber;
    double innerRadiusLength = radiusLength - _strokeWidth / 2;

    [self drawCircle:circleNumber center:center inContext:ctx];
    [self drawCompassCents:center innerRadiusLength:innerRadiusLength radiusLength:radiusLength inContext:ctx];
    [self drawCardinalDirections:center radiusLength:radiusLength];
    [self drawTriangleArrowByRadius:radiusLength angle:0 center:center color:_northArrowColor inContext:ctx];
    [self drawTriangleArrowByRadius:radiusLength angle:_cachedHeading center:center color:_headingArrowColor inContext:ctx];
    [self drawCompassCircleText:circleNumber center:center radiusLength:radiusLength inContext:ctx];
}

- (void) drawCompassCircleText:(int)circleNumber center:(CGPoint)center radiusLength:(double)radiusLength inContext:(CGContextRef)ctx
{
    NSString *distance = _cacheDistances[circleNumber - 1];
    NSString *heading = [NSString stringWithFormat:@"%@ %@", [OAOsmAndFormatter getFormattedAzimuth:_cachedHeading], [self getCardinalDirectionForDegrees:_cachedHeading]];
    
    double offset = _textSide == EOATextSideHorizontal ? 5 : 20;
    double drawingTextRadius = radiusLength + offset;
    
    NSArray<id> *textCoords = [self calculateTextCoords:heading rightOrBottomText:distance drawingTextRadius:drawingTextRadius center:center];
    [self drawTextCoords: heading textCoords:@[textCoords[0]] font:_boldFont];
    [self drawTextCoords: distance textCoords:@[textCoords[1]] font:_font];
}

- (void) drawCompassCents:(CGPoint)center innerRadiusLength:(double)innerRadiusLength radiusLength:(double)radiusLength inContext:(CGContextRef)ctx
{
    for (int i = 0; i < _degrees.count; i++)
    {
        double degree = _degrees[i].floatValue;
        CGFloat x = cos(degree);
        CGFloat y = -sin(degree);
        
        CGFloat lineStartX = center.x + x * innerRadiusLength;
        CGFloat lineStartY = center.y + y * innerRadiusLength;
        
        CGFloat lineLength = [self getCompassLineHeight:i];
        
        CGFloat lineStopX = center.x + x * (innerRadiusLength - lineLength);
        CGFloat lineStopY = center.y + y * (innerRadiusLength - lineLength);
        
        if (i == 18)
        {
            CGFloat shortLineMargin = 5.66;
            CGFloat shortLineHeight = 5.66;
            CGFloat startY = center.y + y * (radiusLength - shortLineMargin);
            CGFloat stopY = center.y + y * (radiusLength - shortLineMargin - shortLineHeight);

            CGPoint startScreenPoint, stopScreenPoint;
            if ([self convertPoint:CGPointMake(center.x, startY) toScreenPoint:&startScreenPoint]
                && [self convertPoint:CGPointMake(center.x, stopY) toScreenPoint:&stopScreenPoint])
            {
                [self drawLineFrom:startScreenPoint stopPoint:stopScreenPoint color:_textShadowColor strokeWidth:_strokeWidth*3 inContext:ctx];
                [self drawLineFrom:startScreenPoint stopPoint:stopScreenPoint color:_cardinalLinesColor strokeWidth:_strokeWidth inContext:ctx];
            }
        }
        else
        {
            CGPoint startScreenPoint, stopScreenPoint;
            if ([self convertPoint:CGPointMake(lineStartX, lineStartY) toScreenPoint:&startScreenPoint]
                && [self convertPoint:CGPointMake(lineStopX, lineStopY) toScreenPoint:&stopScreenPoint])
            {
                [self drawLineFrom:startScreenPoint stopPoint:stopScreenPoint color:_textShadowColor strokeWidth:_strokeWidth*3 inContext:ctx];
                [self drawLineFrom:startScreenPoint stopPoint:stopScreenPoint color:_circleColor strokeWidth:_strokeWidth inContext:ctx];
            }
        }
        if (i % 9 == 0 && i != 18)
        {
            CGPoint startScreenPoint, stopScreenPoint;
            if ([self convertPoint:CGPointMake(lineStartX, lineStartY) toScreenPoint:&startScreenPoint]
                && [self convertPoint:CGPointMake(lineStopX, lineStopY) toScreenPoint:&stopScreenPoint])
            {
                [self drawLineFrom:startScreenPoint stopPoint:stopScreenPoint color:_textShadowColor strokeWidth:_strokeWidth*3 inContext:ctx];
                [self drawLineFrom:startScreenPoint stopPoint:stopScreenPoint color:_cardinalLinesColor strokeWidth:_strokeWidth inContext:ctx];
            }
        }
    }
}

- (NSInteger) getCompassLineHeight:(int)index
{
    if (index % 6 == 0)
        return 8;
    else if (index % 9 == 0 || index % 2 != 0)
        return 3;
    else
        return 6;
}

- (void) drawCardinalDirections:(CGPoint)center radiusLength:(double)radiusLength
{
    double textMargin = 24; //was 14
    
    for (int i = 0; i < _degrees.count; i += 9)
    {
        NSString *cardinalDirection = [self getCardinalDirection:i];
        if (cardinalDirection)
        {
            NSAttributedString *cardinalString = [OAUtilities createAttributedString:cardinalDirection font:_boldFont color:_textColor strokeColor:nil strokeWidth:0 alignment:NSTextAlignmentCenter];
            NSAttributedString *cardinalShadowString = [OAUtilities createAttributedString:cardinalDirection font:_boldFont color:_textColor strokeColor:_textShadowColor strokeWidth:_strokeWidthText alignment:NSTextAlignmentCenter];
            CGFloat textWidth = cardinalString.size.width;
            CGFloat textHeight = cardinalString.size.height;
            
            double textRadius = radiusLength - textMargin;
            CGPoint point;
            if (![self convertRadius:textRadius angle:-i*5 + 90 toScreenPoint:&point])
                continue;
            [cardinalShadowString drawAtPoint:CGPointMake(point.x - textWidth / 2, point.y - textHeight / 2)];
            [cardinalString drawAtPoint:CGPointMake(point.x - textWidth / 2, point.y - textHeight / 2)];
        }
    }
}

- (NSString *) getCardinalDirection:(int)i
{
    if (i == 0)
        return _cardinalDirections[2];
    else if (i == 9)
        return _cardinalDirections[1];
    else if (i == 18)
        return _cardinalDirections[0];
    else if (i == 27)
        return _cardinalDirections[7];
    else if (i == 36)
        return _cardinalDirections[6];
    else if (i == 45)
        return _cardinalDirections[5];
    else if (i == 54)
        return _cardinalDirections[4];
    else if (i == 63)
        return _cardinalDirections[3];
    return nil;
}

- (NSString *) getCardinalDirectionForDegrees:(double)doubleDegrees
{
    int degrees = (int)(doubleDegrees);
    while (degrees < 0)
        degrees += 360;
    
    int index = floor(((degrees + 23) % 360) / 45);
    if (index >= 0 && _cardinalDirections.count > index)
        return _cardinalDirections[index];
    else
        return @"";
}

- (void) drawLineFrom:(CGPoint)startPoint stopPoint:(CGPoint)stopPoint color:(UIColor *)color strokeWidth:(CGFloat)strokeWidth inContext:(CGContextRef)ctx
{
    [color set];
    CGContextSetLineWidth(ctx, strokeWidth);
    CGContextMoveToPoint(ctx, startPoint.x, startPoint.y);
    CGContextAddLineToPoint(ctx, stopPoint.x, stopPoint.y);
    CGContextStrokePath(ctx);
}

- (void) drawLineByPoints:(NSMutableArray<NSValue *> *)points color:(UIColor *)color strokeWidth:(CGFloat)strokeWidth inContext:(CGContextRef)ctx
{
    BOOL isEmpty = YES;
    for (NSValue *pointValue in points)
    {
        CGPoint point = pointValue.CGPointValue;
        if (isEmpty)
        {
            isEmpty = NO;
            CGContextMoveToPoint(ctx, point.x, point.y);
        }
        else
        {
            CGContextAddLineToPoint(ctx, point.x, point.y);
        }
    }
    [color set];
    CGContextSetLineWidth(ctx, strokeWidth);
    CGContextStrokePath(ctx);
}

- (void) drawTriangleArrowByRadius:(double)radius angle:(double)angle center:(CGPoint)center color:(UIColor*)color inContext:(CGContextRef)ctx
{
    double headOffsesFromRadius = 6;
    double triangleSideLength = 9;
    double triangleHeadAngle = 60;
    double zeroAngle = angle - 90;
    
    double radians = [self toRadians:zeroAngle];
    CGFloat firstPointX = center.x + cos(radians) * (radius + headOffsesFromRadius);
    CGFloat firstPointY = center.y + sin(radians) * (radius + headOffsesFromRadius);
    
    double radians2 = [self toRadians:zeroAngle + triangleHeadAngle / 2 + 180];
    CGFloat secondPointX = firstPointX + cos(radians2) * triangleSideLength;
    CGFloat secondPointY = firstPointY + sin(radians2) * triangleSideLength;
    
    double radians3 = [self toRadians:zeroAngle - triangleHeadAngle / 2 + 180];
    CGFloat thirdPointX = firstPointX + cos(radians3) * triangleSideLength;
    CGFloat thirdPointY = firstPointY + sin(radians3) * triangleSideLength;
    
    CGPoint firstScreenPoint, secondScreenPoint, thirdScreenPoint;
    if (![self convertPoint:CGPointMake(firstPointX, firstPointY) toScreenPoint:&firstScreenPoint]
        || ![self convertPoint:CGPointMake(secondPointX, secondPointY) toScreenPoint:&secondScreenPoint]
        || ![self convertPoint:CGPointMake(thirdPointX, thirdPointY) toScreenPoint:&thirdScreenPoint])
        return;
    
    [_textShadowColor set];
    CGContextSetLineWidth(ctx, _strokeWidth*2);
    CGContextMoveToPoint(ctx, firstScreenPoint.x, firstScreenPoint.y);
    CGContextAddLineToPoint(ctx, secondScreenPoint.x, secondScreenPoint.y);
    CGContextAddLineToPoint(ctx, thirdScreenPoint.x, thirdScreenPoint.y);
    CGContextAddLineToPoint(ctx, firstScreenPoint.x, firstScreenPoint.y);
    CGContextClosePath(ctx);
    CGContextStrokePath(ctx);
    
    CGContextSetFillColorWithColor(ctx, color.CGColor);
    CGContextMoveToPoint(ctx, firstScreenPoint.x, firstScreenPoint.y);
    CGContextAddLineToPoint(ctx, secondScreenPoint.x, secondScreenPoint.y);
    CGContextAddLineToPoint(ctx, thirdScreenPoint.x, thirdScreenPoint.y);
    CGContextClosePath(ctx);
    CGContextFillPath(ctx);
}

- (CGPoint) getCenterPoint
{
    CGFloat screenScale = _mapViewController.displayDensityFactor;
    auto centerPixel = _mapViewController.mapView.getCenterPixel;
    return CGPointMake(centerPixel.x / screenScale, centerPixel.y / screenScale);
}

- (OsmAnd::LatLon) getCenterLatLon
{
    return OsmAnd::Utilities::convert31ToLatLon([self getCenter31]);
}

- (BOOL)isLatLonAtCenterPoint:(OsmAnd::LatLon)latLon
{
    if (!_sphericalMap || ABS(latLon.latitude) < MAX_LATITUDE_KEY)
        return YES;

    CGPoint screenPoint;
    CGPoint centerPoint = [self getCenterPoint];
    return [self projectGlobeLatLon:latLon toScreenPoint:&screenPoint]
        && hypot(screenPoint.x - centerPoint.x, screenPoint.y - centerPoint.y) <= kCenterProjectionTolerance;
}

- (OsmAnd::PointI) getCenter31
{
    OAMapRendererView *mapRendererView = _mapViewController.mapView;
    OsmAnd::PointI target31;
    auto centerPixel = mapRendererView.getCenterPixel;
    [mapRendererView convert:CGPointMake(centerPixel.x, centerPixel.y) toLocation:&target31];
    return target31;
}

- (BOOL)convertPoint:(CGPoint)point toScreenPoint:(CGPoint *)screenPoint
{
    return [self convertPoint:point compensateMapRotation:NO toScreenPoint:screenPoint];
}

- (BOOL)convertPoint:(CGPoint)point compensateMapRotation:(BOOL)disableMapRotation toScreenPoint:(CGPoint *)screenPoint
{
    CGPoint circleCenterPoint = [self getCenterPoint];
    
    double dX = circleCenterPoint.x - point.x;
    double dY = circleCenterPoint.y - point.y;
    double distanceFromCenter = sqrt(dX * dX + dY * dY);
    double angleFromCenter = [self toDegrees:atan2(dY, dX)] - 90;
    angleFromCenter = disableMapRotation ? angleFromCenter + _cachedMapAzimuth : angleFromCenter;
    
    return [self convertRadius:distanceFromCenter angle:angleFromCenter toScreenPoint:screenPoint];
}

- (BOOL)convertRadius:(double)radius angle:(double)angle toScreenPoint:(CGPoint *)screenPoint
{
    double distance = [self distanceForPixelRadius:radius];
    auto pointLatLon = [self calculateDestinationPoint:_cachedCenterLatLon distance:distance bearing:angle];
    return [self convertLatLon:pointLatLon toScreenPoint:screenPoint];
}

- (double)distanceForPixelRadius:(double)pixelRadius
{
    return _radius > 0
        ? _roundedDist * pixelRadius / _radius
        : pixelRadius * _cachedMapDensity * [[UIScreen mainScreen] scale];
}

- (BOOL)convertLatLon:(OsmAnd::LatLon)latLon toScreenPoint:(CGPoint *)screenPoint
{
    // Flat maps have no drawable surface beyond the Web Mercator latitude boundary.
    double absoluteLatitude = ABS(latLon.latitude);
    if (absoluteLatitude > (_sphericalMap ? maxProjectableGlobeLatitude() : MAX_LATITUDE_KEY))
        return NO;

    OAMapRendererView *mapView = _mapViewController.mapView;
    if (!_sphericalMap)
    {
        auto pos31 = OsmAnd::Utilities::convertLatLonTo31(latLon);
        return [mapView convert:&pos31 toScreen:screenPoint checkOffScreen:YES];
    }

    return [self projectGlobeLatLon:latLon toScreenPoint:screenPoint] && [self isVisibleOnGlobe:latLon];
}

- (BOOL)projectGlobeLatLon:(OsmAnd::LatLon)latLon toScreenPoint:(CGPoint *)screenPoint
{
    OAMapRendererView *mapView = _mapViewController.mapView;
    if (ABS(latLon.latitude) > MAX_LATITUDE_KEY)
    {
        auto pos31 = [self.class calculateGlobePoint31:latLon];
        return [mapView obtainScreenPointFromPosition:&pos31 toScreen:screenPoint checkOffScreen:YES];
    }
    auto pos31 = OsmAnd::Utilities::convertLatLonTo31(latLon);
    return [mapView convert:&pos31 toScreen:screenPoint checkOffScreen:YES];
}

- (void)updateGlobeHorizon
{
    _hasGlobeHorizon = NO;
    if (!_sphericalMap)
        return;

    OAMapRendererView *mapView = _mapViewController.mapView;
    auto state = mapView.renderer->getState();
    double elevation = qDegreesToRadians(state.elevationAngle);
    double cameraHeightAboveTargetPlane = [mapView getCameraHeightInMeters];
    if (elevation <= 0 || cameraHeightAboveTargetPlane <= 0)
        return;

    double cameraUp = earthRadius() + cameraHeightAboveTargetPlane;
    double cameraAside = cameraHeightAboveTargetPlane / tan(elevation);
    auto targetAngles = OsmAnd::Utilities::getAnglesFrom31(state.target31);
    OsmAnd::LatLon targetLatLon(qRadiansToDegrees(targetAngles.y), qRadiansToDegrees(targetAngles.x));
    auto nadir = [self calculateDestinationPoint:targetLatLon distance:atan2(cameraAside, cameraUp) * earthRadius() bearing:state.azimuth + 180];
    double nadirLatitude = qDegreesToRadians(nadir.latitude);
    _globeNadirLatitudeSin = sin(nadirLatitude);
    _globeNadirLatitudeCos = cos(nadirLatitude);
    _globeNadirLongitude = qDegreesToRadians(nadir.longitude);
    _globeHorizonCos = earthRadius() / hypot(cameraUp, cameraAside);
    _hasGlobeHorizon = YES;
}

- (BOOL)isVisibleOnGlobe:(OsmAnd::LatLon)latLon
{
    if (!_hasGlobeHorizon)
        return YES;

    double latitude = qDegreesToRadians(latLon.latitude);
    double longitudeDelta = qDegreesToRadians(latLon.longitude) - _globeNadirLongitude;
    return _globeNadirLatitudeSin * sin(latitude) + _globeNadirLatitudeCos * cos(latitude) * cos(longitudeDelta) > _globeHorizonCos;
}

- (BOOL) isProjectionDiscontinuity:(CGPoint)previousPoint currentPoint:(CGPoint)currentPoint pixelRadius:(double)pixelRadius
{
    double expectedStep = 2 * ABS(pixelRadius) * sin([self toRadians:CIRCLE_ANGLE_STEP] / 2);
    double maxProjectedStep = MAX(kMinProjectedStep, expectedStep * kProjectedStepSlack);
    return hypot(currentPoint.x - previousPoint.x, currentPoint.y - previousPoint.y) > maxProjectedStep;
}

- (OsmAnd::LatLon) calculateDestinationPoint:(OsmAnd::LatLon)center distance:(double)distance bearing:(double)bearing
{
    if (!_sphericalMap)
        return OsmAnd::Utilities::rhumbDestinationPoint(center, distance, bearing);

    double angularDistance = distance / earthRadius();
    double latRad = [self toRadians:center.latitude];
    double lonRad = [self toRadians:center.longitude];
    double bearingRad = [self toRadians:bearing];
    double destLatRad = asin(sin(latRad) * cos(angularDistance) + cos(latRad) * sin(angularDistance) * cos(bearingRad));
    double y = sin(bearingRad) * sin(angularDistance) * cos(latRad);
    double x = cos(angularDistance) - sin(latRad) * sin(destLatRad);
    double destLon = fmod([self toDegrees:lonRad + atan2(y, x)] + 540, 360) - 180;
    return OsmAnd::LatLon([self toDegrees:destLatRad], destLon);
}

+ (OsmAnd::PointI) calculateGlobePoint31:(OsmAnd::LatLon)latLon
{
    // The globe renderer accepts Point31 y values beyond the Web Mercator tile range;
    // like the renderer, truncate the extended 64-bit value to the signed Point31 representation.
    auto location64 = OsmAnd::Utilities::get64FromAngles(OsmAnd::PointD(qDegreesToRadians(latLon.longitude), qDegreesToRadians(latLon.latitude)));
    return OsmAnd::PointI(static_cast<int32_t>(location64.x), static_cast<int32_t>(location64.y));
}

+ (BOOL) isValidGlobeDistance:(double)distance
{
    return isfinite(distance) && distance > 0 && distance <= maxGlobeDistance();
}

+ (BOOL) isVisibleGlobeDistance:(double)distance
{
    return [self isValidGlobeDistance:distance] && distance <= maxGlobeDistance() / 2;
}

- (double) toRadians:(double)degrees
{
    return degrees * M_PI / 180;
}

- (double) toDegrees:(double)radians
{
    return radians / M_PI * 180;
}

- (BOOL) updateInfo
{
    OAMapPanelViewController *mapPanel = OARootViewController.instance.mapPanel;
    BOOL isPlanRoutePreview = mapPanel.suspendedPlanRouteController != nil && [mapPanel isContextMenuVisible];
    if (_isPlanRoutePreview != isPlanRoutePreview)
    {
        _isPlanRoutePreview = isPlanRoutePreview;
        [self updateCenterImageStyle];
    }
    BOOL visible = [self isRulerWidgetOn] || isPlanRoutePreview;
    _imageView.hidden = mapPanel.activeTargetType == OATargetRoutePlanning;
    if (visible)
    {
        if (_firstUpdate || _cachedMapMode != _settings.isAppMapNightMode)
        {
            [self updateCenterImageStyle];
            _cachedMapMode = _settings.isAppMapNightMode;
        }
        
        OAMapRendererView *mapRendererView = _mapViewController.mapView;
        BOOL rulerVisible = _mapViewController.mapViewLoaded && mapRendererView.currentPixelsToMetersScaleFactor != 0;
        if (_rulerDrawingSuppressed != !rulerVisible)
        {
            _rulerDrawingSuppressed = !rulerVisible;
            [self setNeedsDisplay];
        }
        visible = isPlanRoutePreview || rulerVisible;

        CGSize viewSize = self.bounds.size;
        float viewportYScale = mapRendererView.viewportYScale;
        float viewportXScale = mapRendererView.viewportXScale;
        BOOL viewportChanged = _cachedViewportYScale != viewportYScale
            || _cachedViewportXScale != viewportXScale
            || _cachedWidth != viewSize.width
            || _cachedHeight != viewSize.height;

        CGPoint centerPoint = [self getCenterPoint];
        BOOL centerChanged = !CGPointEqualToPoint(_cachedCenter2, centerPoint);
		if (centerChanged)
            [self updateCenterImage];

        BOOL modeChanged = _cachedRulerMode != _settings.rulerMode.get;
        BOOL sphericalMap = [_settings.sphericalMap get];
        BOOL sphericalMapChanged = _cachedSphericalMap != sphericalMap;
        if (_firstUpdate || (visible && _cachedRulerMode != RULER_MODE_NO_CIRCLES) || centerChanged || viewportChanged || modeChanged)
        {
            float mapAzimuth = mapRendererView.azimuth;
            float mapZoom = mapRendererView.zoom;
            int targetUpdatingThreshold = TARGET31_UPDATING_THRESHOLD;
            auto target31 = mapRendererView.target31;
            if (mapRendererView.heightmapSupported)
            {
                auto centerPixel = mapRendererView.getCenterPixel;
                [mapRendererView convert:CGPointMake(centerPixel.x, centerPixel.y) toLocation:&target31];
                targetUpdatingThreshold = 1;
            }
            const auto target31Delta = _cachedCenter31 - target31;
            BOOL wasTargetChanged = abs(target31Delta.y) > targetUpdatingThreshold;
            if (wasTargetChanged)
                _cachedCenter31 = target31;
            
            //BOOL wasZoomed = abs(_cachedMapZoom - mapZoom) > ZOOM_UPDATING_THRESHOLD;
            BOOL wasRotated = abs(mapAzimuth - _cachedMapAzimuth) > RULER_ROTATION_UPDATING_THRESHOLD;
            BOOL wasElevated = abs(_cachedMapElevation - _mapViewController.mapView.elevationAngle) > ELEVATION_UPDATING_THRESHOLD;

            BOOL zoomingOrRotating = [self isZoomingOrRotatingMap];
            BOOL circleStepOutdated = _circleStepKept && !zoomingOrRotating;

            double oneFrameTime = 1.0 / FRAMES_PER_SECOND;
            BOOL wasUpdatedRecently = ([[NSDate date] timeIntervalSince1970] - _cachedTimestamp) < oneFrameTime
                && !modeChanged
                && !zoomingOrRotating
                && !circleStepOutdated;

            BOOL mapMoved = (wasTargetChanged || centerChanged || viewportChanged
                             || _cachedWidth != viewSize.width
                             || wasElevated
                             || wasRotated
                             || _cachedMapZoom != mapZoom
                             || modeChanged
                             || sphericalMapChanged
                             || zoomingOrRotating
                             || circleStepOutdated);
            
            BOOL compassVisible = _settings.showCompassControlRuler.get && [_mapViewController getMapZoom] > SHOW_COMPASS_MIN_ZOOM;
            double heading = _app.locationServices.lastKnownHeading;
            BOOL headingChanged = abs(int(_cachedHeading) - int(heading)) >= ARROW_ROTATION_UPDATING_THRESHOLD;
            BOOL shouldUpdateCompass = compassVisible && headingChanged;
            
            _cachedCenter2 = centerPoint;
            _cachedSphericalMap = sphericalMap;
            _cachedWidth = viewSize.width;
            _cachedHeight = viewSize.height;
            _cachedHeading = heading;
            _cachedMapAzimuth = mapAzimuth;
            _cachedViewportYScale = viewportYScale;
            _cachedViewportXScale = viewportXScale;
            _cachedHeading = _app.locationServices.lastKnownHeading;
            _maxRadius = [self calculateMaxRadiusInPx];
            
             _needUpdate |= _firstUpdate || mapMoved || shouldUpdateCompass;
            if (_needUpdate && !wasUpdatedRecently)
            {
                _needUpdate = NO;
                [self setNeedsDisplay];
            }
            _firstUpdate = NO;
        }
        _cachedRulerMode = _settings.rulerMode.get;
    }
    [self updateVisibility:visible];
    return YES;
}

- (float) calculateMaxRadiusInPx
{
    float centerY = self.center.y * _cachedViewportYScale;
    float centerX = self.center.x;
    return MAX(centerY, centerX);
}

-(void) drawRect:(CGRect)rect
{
    [super drawRect:rect];
}

- (void) updateCenterImage
{
    CGPoint circleCenterPoint = [self getCenterPoint];
    _imageView.center = circleCenterPoint;
}

- (void) onMapSourceUpdated
{
    if ([self isRulerWidgetOn])
        [self setNeedsDisplay];
}

- (BOOL)isRulerWidgetOn
{
    NSArray<OAMapWidgetInfo *> *widgets = [_widgetRegistry getWidgetInfosForType:OAWidgetType.radiusRuler];

    BOOL isWidgetVisible = NO;
    for (OAMapWidgetInfo *widget in widgets)
    {
        isWidgetVisible = [self isWidgetVisible:widget] && [self isPanelVisible:widget.widgetPanel];
        if (isWidgetVisible)
            break;
    }
    return isWidgetVisible;
}

- (BOOL)isWidgetVisible:(OAMapWidgetInfo *)widgetInfo
{
    return [_widgetRegistry isWidgetVisible:widgetInfo.key];
}

- (BOOL)isPanelVisible:(WidgetsPanel *)widgetsPanel
{
    BOOL isPanelVisible = NO;
    OAMapHudViewController *mapHudViewController = [[OARootViewController instance] mapPanel].hudViewController;
    if (widgetsPanel == WidgetsPanel.topPanel)
    {
        isPanelVisible = [mapHudViewController hasTopWidget];
    }
    else if (widgetsPanel == WidgetsPanel.bottomPanel)
    {
        isPanelVisible = [mapHudViewController hasBottomWidget];
    }
    else if (widgetsPanel == WidgetsPanel.leftPanel)
    {
        isPanelVisible = [mapHudViewController hasLeftWidget];
    }
    else if (widgetsPanel == WidgetsPanel.rightPanel)
    {
        isPanelVisible = [mapHudViewController hasRightWidget];
    }
    
    return isPanelVisible;
}

- (BOOL) updateVisibility:(BOOL)visible
{
    if (visible == self.hidden)
    {
        self.hidden = !visible;
        return YES;
    }
    return NO;
}

@end
