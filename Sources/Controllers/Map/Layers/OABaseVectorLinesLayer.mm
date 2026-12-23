//
//  OABaseVectorLinesLayer.m
//  OsmAnd
//
//  Created by Paul on 17/01/2019.
//  Copyright © 2019 OsmAnd. All rights reserved.
//

#import "OABaseVectorLinesLayer.h"
#import "OANativeUtilities.h"
#import "OAMapViewController.h"
#import "OAMapRendererView.h"
#import "OAUtilities.h"
#import "OAAutoObserverProxy.h"
#import "OARouteStatisticsHelper.h"
#import "OARouteImporter.h"
#import "OARouteStatistics.h"
#import "OARootViewController.h"
#import "OsmAnd_Maps-Swift.h"

#include <OsmAndCore.h>
#include <OsmAndCore/Utilities.h>
#include <OsmAndCore/Map/VectorLine.h>
#include <OsmAndCore/Map/MapMarker.h>
#include <OsmAndCore/Map/MapMarkerBuilder.h>
#include <OsmAndCore/Map/MapMarkersCollection.h>
#include <OsmAndCore/Map/VectorLineArrowsProvider.h>
#include <OsmAndCore/Map/OnSurfaceRasterMapSymbol.h>
#include <OsmAndCore/Map/MapStylesCollection.h>
#include <OsmAndCore/Map/ResolvedMapStyle.h>
#include <OsmAndCore/SingleSkImage.h>
#include <SkCanvas.h>
#import "GeneratedAssetSymbols.h"

#define kZoomDelta 0.1

@implementation OABaseVectorLinesLayer
{
    OAAutoObserverProxy* _mapZoomObserver;

    QReadWriteLock _lock;
    std::shared_ptr<OsmAnd::VectorLinesCollection> _vectorLinesCollection;
    std::shared_ptr<OsmAnd::VectorLineArrowsProvider> _vectorLinesArrowsProvider;
    
    std::shared_ptr<OsmAnd::MapMarkersCollection> _currentGraphXAxisPositions;
    
    std::shared_ptr<OsmAnd::MapMarkersCollection> _currentGraphPosition;
    std::shared_ptr<OsmAnd::MapMarker> _locationMarker;
    OsmAnd::MapMarker::OnSurfaceIconKey _locationIconKey;
    
    sk_sp<SkImage> _xAxisLocationIcon;
    sk_sp<SkImage> _directionArrowIcon;
    sk_sp<SkImage> _directionArrowSmallIcon;
    sk_sp<SkImage> _directionArrowDarkIcon;
}

- (void)initLayer
{
    [super initLayer];
    
    _currentGraphPosition = std::make_shared<OsmAnd::MapMarkersCollection>();
    _currentGraphXAxisPositions = std::make_shared<OsmAnd::MapMarkersCollection>();

    _xAxisLocationIcon = [OANativeUtilities skImageFromAssetNamed:ACImageNameMapMapillaryLocation];
    
    OsmAnd::MapMarkerBuilder locationMarkerBuilder;
    locationMarkerBuilder.setIsAccuracyCircleSupported(false);
    locationMarkerBuilder.setBaseOrder(self.pointsOrder - 25);
    locationMarkerBuilder.setIsHidden(true);
    
    _locationIconKey = reinterpret_cast<OsmAnd::MapMarker::OnSurfaceIconKey>(1);
    locationMarkerBuilder.addOnMapSurfaceIcon(_locationIconKey,
        OsmAnd::SingleSkImage([OANativeUtilities skImageFromAssetNamed:ACImageNameMapPedestrianLocation]));
    _locationMarker = locationMarkerBuilder.buildAndAddToCollection(_currentGraphPosition);
    
    [self.mapView addKeyedSymbolsProvider:_currentGraphPosition];
    [self.mapView addKeyedSymbolsProvider:_currentGraphXAxisPositions];
}

- (NSString *) layerId
{
    return nil; //override
}

- (void) show
{
    [self.mapViewController runWithRenderSync:^{
        [self.mapView addKeyedSymbolsProvider:_vectorLinesArrowsProvider];
    }];
}

- (void) hide
{
    [self.mapViewController runWithRenderSync:^{
        [self.mapView removeKeyedSymbolsProvider:_vectorLinesArrowsProvider];
    }];
}

- (void) resetLayer
{
    [self hide];
    _vectorLinesArrowsProvider.reset();
    [self.mapView removeKeyedSymbolsProvider:_currentGraphXAxisPositions];
    
    _currentGraphXAxisPositions = std::make_shared<OsmAnd::MapMarkersCollection>();
    _locationMarker->setIsHidden(true);
    [self show];
}

- (BOOL) updateLayer
{
    if (![super updateLayer])
        return NO;

    return YES;
}

- (BOOL) isVisible
{
    return YES;
}

- (void) setVectorLineProvider:(std::shared_ptr<OsmAnd::VectorLinesCollection> &)collection sync:(BOOL)sync
{
    QWriteLocker scopedLocker(&_lock);

    if (_vectorLinesArrowsProvider)
        [self.mapView removeKeyedSymbolsProvider:_vectorLinesArrowsProvider];

    _vectorLinesCollection = collection;
    _vectorLinesArrowsProvider = _vectorLinesCollection->getVectorLineArrowsProvider();
    if (sync)
        [self.mapViewController runWithRenderSync:^{
            [self.mapView addKeyedSymbolsProvider:_vectorLinesArrowsProvider];
        }];
    else
        [self.mapView addKeyedSymbolsProvider:_vectorLinesArrowsProvider];
}

- (sk_sp<SkImage>)directionArrowBitmapForColor:(UIColor *)color
{
    if (![OAUtilities isColorBright:color])
        return [self directionArrowIcon];

    @synchronized (self)
    {
        if (!_directionArrowDarkIcon)
        {
            UIImage *image = [OAUtilities tintImageWithColor:[UIImage imageNamed:ACImageNameMapDirectionArrow] color:UIColor.blackColor];
            _directionArrowDarkIcon = [OANativeUtilities skImageFromCGImage:image.CGImage];
        }
        return _directionArrowDarkIcon;
    }
}

- (sk_sp<SkImage>)directionArrowIcon
{
    @synchronized (self)
    {
        if (!_directionArrowIcon)
            _directionArrowIcon = [OANativeUtilities skImageFromAssetNamed:ACImageNameMapDirectionArrow];
        return _directionArrowIcon;
    }
}

- (sk_sp<SkImage>)directionArrowSmallIcon
{
    @synchronized (self)
    {
        if (!_directionArrowSmallIcon)
            _directionArrowSmallIcon = [OANativeUtilities skImageFromAssetNamed:ACImageNameMapDirectionArrowSmall];
        return _directionArrowSmallIcon;
    }
}

- (sk_sp<SkImage>) specialBitmapWithColor:(OsmAnd::ColorARGB)color
{
    SkBitmap bitmap;
    CGFloat bitmapSize = 20. * UIScreen.mainScreen.scale;
    CGFloat strokeWidth = 2.5 * UIScreen.mainScreen.scale;
    if (!bitmap.tryAllocPixels(SkImageInfo::MakeN32Premul(bitmapSize, bitmapSize)))
    {
        LogPrintf(OsmAnd::LogSeverityLevel::Error,
                  "Failed to allocate bitmap of size %dx%d",
                  bitmapSize,
                  bitmapSize);
        return nullptr;
    }

    bitmap.eraseColor(SK_ColorTRANSPARENT);

    SkCanvas canvas(bitmap);
    SkPaint paint;
    paint.setStyle(SkPaint::Style::kStroke_Style);
    paint.setColor(SkColorSetARGB(0x33, 0x00, 0x00, 0x00));
    paint.setStrokeWidth(strokeWidth);
    canvas.drawCircle(bitmapSize / 2, bitmapSize / 2, (bitmapSize - strokeWidth) / 2, paint);

    paint.reset();
    paint.setStyle(SkPaint::Style::kFill_Style);
    paint.setColor(SkColorSetARGB(color.a, color.r, color.g, color.b));
    canvas.drawCircle(bitmapSize / 2, bitmapSize  / 2, (bitmapSize - strokeWidth) / 2, paint);

    const auto arrowImage = [self directionArrowSmallIcon];
    if (arrowImage)
        canvas.drawImage(arrowImage,
                        (bitmapSize - arrowImage->width()) / 2.0f,
                        (bitmapSize - arrowImage->height()) / 2.0f);

    canvas.flush();
    return bitmap.asImage();
}

- (sk_sp<SkImage>) walkBitmapWithColor:(OsmAnd::ColorARGB)color lineWidth:(CGFloat)lineWidth
{
    SkBitmap bitmap;
    CGFloat walkCircleH = lineWidth / VECTOR_LINE_SCALE_COEF * 1.33f;
    CGFloat walkCircleW = lineWidth / VECTOR_LINE_SCALE_COEF;
    CGFloat strokeWidth = 1.0 * UIScreen.mainScreen.scale;

    CGFloat density = UIScreen.mainScreen.scale;
    CGFloat margin = 1.5 * density;

    // create walk arrow bitmap
    CGFloat width = walkCircleW - margin * 2.0;
    CGFloat height = walkCircleH - margin * 2.0;
    CGFloat walkCircleRadius = (width - margin) / 2.0;

    if (!bitmap.tryAllocPixels(SkImageInfo::MakeN32Premul(width, height)))
    {
        LogPrintf(OsmAnd::LogSeverityLevel::Error, "Failed to allocate walk bitmap of size %dx%d", width, height);
        return nullptr;
    }

    bitmap.eraseColor(SK_ColorTRANSPARENT);

    SkRRect rrect;
    rrect.setNinePatch(SkRect::MakeLTRB(margin, margin, width - margin, height - margin), walkCircleRadius, walkCircleRadius, walkCircleRadius, walkCircleRadius);
    
    SkCanvas canvas(bitmap);
    SkPaint paint;
    paint.setStyle(SkPaint::Style::kFill_Style);
    paint.setColor(SkColorSetARGB(color.a, color.r, color.g, color.b));
    canvas.drawRRect(rrect, paint);

    paint.reset();
    paint.setStyle(SkPaint::Style::kStroke_Style);
    paint.setColor(SkColorSetARGB(0x66, 0x00, 0x00, 0x00));
    paint.setStrokeWidth(strokeWidth);
    canvas.drawRRect(rrect, paint);

    const auto arrowImage = [self directionArrowIcon];
    if (arrowImage)
    {
        SkScalar imageHeight = arrowImage->height();
        SkScalar targetWidth = width * 0.6f;
        SkScalar scaleFactor = targetWidth / imageHeight;
        SkScalar targetHeight = imageHeight * scaleFactor;
        
        SkScalar left = (width - targetWidth) / 2.0f;
        SkScalar top = (height - targetHeight) / 2.0f;
        SkScalar right = left + targetWidth;
        SkScalar bottom = top + targetHeight;
        
        canvas.drawImageRect(arrowImage, SkRect::MakeLTRB(left, top, right, bottom), SkSamplingOptions(SkCubicResampler::Mitchell()));
    }
    canvas.flush();
    return bitmap.asImage();
}

- (void) calculateSegmentsColor:(QList<OsmAnd::FColorARGB> &)colors
                       attrName:(NSString *)attrName
                  segmentResult:(NSArray<OASRouteSegmentResult *> *)segs
                      locations:(NSArray<CLLocation *> *)locations
{
    [self calculateSegmentsColor:colors attrName:attrName segmentResult:segs locations:locations highlightedValue:nil];
}

- (void) calculateSegmentsColor:(QList<OsmAnd::FColorARGB> &)colors
                       attrName:(NSString *)attrName
                  segmentResult:(NSArray<OASRouteSegmentResult *> *)segs
                      locations:(NSArray<CLLocation *> *)locations
               highlightedValue:(NSString *)highlightedValue
{
    const auto& env = [OsmAndApp instance].defaultRenderer;
    OARouteStatisticsComputer *statsComputer = [[OARouteStatisticsComputer alloc] initWithPresentationEnvironment:env];
    int firstSegmentLocationIdx = [self getIdxOfFirstSegmentLocation:locations routeSegments:segs];
    for (NSInteger i = 0; i < (NSInteger) segs.count; i++)
    {
        OASRouteSegmentResult *segment = segs[i];
        OARouteSegmentWithIncline *routeSeg = [[OARouteSegmentWithIncline alloc] init];
        routeSeg.obj = [segment getObject];
        OARouteSegmentAttribute *attribute = [statsComputer classifySegment:attrName slopeClass:-1 segment:routeSeg];
        OsmAnd::ColorARGB color((int)attribute.color);
        if (highlightedValue && ![attribute.propertyName isEqualToString:highlightedValue])
            color = OsmAnd::ColorARGB(0x66A0A0A8);
//        color = color == 0 ? RouteColorize.LIGHT_GREY : color;

        if (i == 0)
        {
            for (int j = 0; j < firstSegmentLocationIdx; j++)
            {
                colors.push_back(color);
            }
        }

        int pointsSize = abs([segment getStartPointIndex] - [segment getEndPointIndex]);
        for (int j = 0; j < pointsSize; j++)
        {
            colors.push_back(color);
        }

        if (i == (NSInteger) segs.count - 1)
        {
            int start = colors.size();
            for (int j = start; j < locations.count; j++)
            {
                colors.push_back(color);
            }
        }
    }
}

- (int) getIdxOfFirstSegmentLocation:(NSArray<CLLocation *> *)locations
                       routeSegments:(NSArray<OASRouteSegmentResult *> *)routeSegments
{
    int locationsIdx = 0;
    if (routeSegments.count == 0)
        return locationsIdx;
    OASKLatLon *segmentStartPoint = [routeSegments[0] getStartPoint];
    while (locationsIdx < locations.count)
    {
        CLLocation *location = locations[locationsIdx];
        if (location.coordinate.latitude == segmentStartPoint.latitude
            && location.coordinate.longitude == segmentStartPoint.longitude)
        {
            break;
        }
        locationsIdx++;
    }
    return locationsIdx == locations.count ? 0 : locationsIdx;
}

- (void)showCurrentHighlitedLocation:(TrackChartPoints *)trackPoints
{
    BOOL hasHighlitedPoint = CLLocationCoordinate2DIsValid(trackPoints.highlightedPoint);
    if (_locationMarker)
    {
        if (hasHighlitedPoint)
        {
            _locationMarker->setPosition(OsmAnd::Utilities::convertLatLonTo31(OsmAnd::LatLon(trackPoints.highlightedPoint.latitude,
                                                                                             trackPoints.highlightedPoint.longitude)));
        }
        _locationMarker->setIsHidden(!hasHighlitedPoint);
    }
}

- (void)showCurrentStatisticsLocation:(TrackChartPoints *)trackPoints
{
    OsmAnd::MapMarkerBuilder xAxisMarkerBuilder;
    xAxisMarkerBuilder.setIsAccuracyCircleSupported(false);
    xAxisMarkerBuilder.setBaseOrder(self.pointsOrder - 15);
    xAxisMarkerBuilder.setIsHidden(false);
    if (trackPoints.axisPointsInvalidated)
    {
        [self.mapView removeKeyedSymbolsProvider:_currentGraphXAxisPositions];
        _currentGraphXAxisPositions = std::make_shared<OsmAnd::MapMarkersCollection>();
        
        for (CLLocation *location in trackPoints.xAxisPoints)
        {
            if (_xAxisLocationIcon)
                xAxisMarkerBuilder.addOnMapSurfaceIcon(_locationIconKey, OsmAnd::SingleSkImage(_xAxisLocationIcon));
            const auto& marker = xAxisMarkerBuilder.buildAndAddToCollection(_currentGraphXAxisPositions);
            marker->setPosition(OsmAnd::Utilities::convertLatLonTo31(OsmAnd::LatLon(location.coordinate.latitude, location.coordinate.longitude)));
        }
        [self.mapView addKeyedSymbolsProvider:_currentGraphXAxisPositions];
        trackPoints.axisPointsInvalidated = false;
    }
}

- (void) hideCurrentStatisticsLocation
{
    if (_locationMarker)
        _locationMarker->setIsHidden(true);
    
    [self.mapView removeKeyedSymbolsProvider:_currentGraphXAxisPositions];
    _currentGraphXAxisPositions = std::make_shared<OsmAnd::MapMarkersCollection>();
}

@end
