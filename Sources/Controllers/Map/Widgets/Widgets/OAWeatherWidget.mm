//
//  OAWeatherWidget.m
//  OsmAnd Maps
//
//  Created by Paul on 08.06.2023.
//  Copyright © 2023 OsmAnd. All rights reserved.
//

#import "OAWeatherWidget.h"
#import "OsmAnd_Maps-Swift.h"
#import "OARootViewController.h"
#import "OAMapViewController.h"
#import "OAMapPanelViewController.h"
#import "OAMapRendererView.h"
#import "OAMapLayers.h"
#import "OsmAndApp.h"
#import "OAAppData.h"
#import "OANativeUtilities.h"
#import "OAWeatherHelper.h"
#import "OAWeatherToolbar.h"

#include <OsmAndCore/Map/WeatherTileResourcesManager.h>

@interface OAWeatherWidget ()

@property (nonatomic, assign) EOAWeatherBand band;
@property (nonatomic) double undefined;
@property (nonatomic) double cachedValue;

@end

@implementation OAWeatherWidget
{
    OsmAnd::PointI _cachedTarget31;
    OsmAnd::PointI _cachedFixedPixel;
    OsmAnd::PointI _cachedCenterPixel;
    OsmAnd::PointI _cachedMarkerCenterPixel;
    OsmAnd::ZoomLevel _cachedZoom;
    NSDate *_cachedDate;
    NSString *_cachedWeatherSource;
    NSUInteger _cachedWeatherSourceGeneration;
    NSUInteger _requestGeneration;
    CGSize _cachedViewFrame;
    
    NSMeasurementFormatter *_formatter;
    NSString *_cachedBandUnit;
    NSString *_displayedBandUnit;
    
    OsmAndAppInstance _app;
}

- (instancetype)initWithType:(OAWidgetType *)type
                         band:(EOAWeatherBand)band
                     customId:(nullable NSString *)customId
                      appMode:(OAApplicationMode *)appMode
	                widgetParams:(nullable NSDictionary *)widgetParams;
{
    self = [super initWithType:type];
    if (self) {
        [self configurePrefsWithId:customId appMode:appMode widgetParams:widgetParams];
        [self setIconForWidgetType:type];
        _app = OsmAndApp.instance;
        _band = band;
        _undefined = -10000.0;
        _cachedValue = _undefined;
        _formatter = [[NSMeasurementFormatter alloc] init];
        _formatter.unitStyle = NSFormattingUnitStyleShort;
        _formatter.locale = NSLocale.autoupdatingCurrentLocale;
        _cachedBandUnit = [_formatter displayStringFromUnit:[[OAWeatherBand withWeatherBand:band] getBandUnit]];
    }
    return self;
}

- (BOOL)updateInfo
{
    OAMapViewController *mapCtrl = [OARootViewController instance].mapPanel.mapViewController;
                                    
    OsmAnd::PointI target31 = mapCtrl.mapView.target31;
    OsmAnd::PointI fixedPixel = mapCtrl.mapView.fixedPixel;
    OsmAnd::PointI centerPixel = mapCtrl.mapView.getCenterPixel;
    OsmAnd::ZoomLevel zoom = mapCtrl.mapView.zoomLevel;
    OAMapHudViewController *hud = [OARootViewController instance].mapPanel.hudViewController;
    BOOL weatherToolbarVisible = hud.mapInfoController.weatherToolbarVisible;
    NSDate *date = weatherToolbarVisible ? hud.weatherToolbar.resolvedForecastDate : nil;
    if (!date)
        date = [OAWeatherHelper roundForecastTimeToDataStep:weatherToolbarVisible ? mapCtrl.mapLayers.weatherDate : [NSDate date]];

    NSString *bandUnit = [_formatter displayStringFromUnit:[[OAWeatherBand withWeatherBand:_band] getBandUnit]];
    BOOL needToUpdate = ![_cachedBandUnit isEqualToString:bandUnit];
    CGSize viewFrame = mapCtrl.view.frame.size;
    BOOL frameChanged = !CGSizeEqualToSize(_cachedViewFrame, viewFrame);
    BOOL centerPixelChanged = _cachedCenterPixel != centerPixel;
    NSUInteger weatherSourceGeneration = _app.data.weatherSourceGeneration;
    NSString *currentWeatherSource = _app.data.weatherSource;
    BOOL weatherSourceChanged = _cachedWeatherSourceGeneration != weatherSourceGeneration || ![_cachedWeatherSource isEqualToString:currentWeatherSource];

    if (_cachedTarget31 == target31 && _cachedFixedPixel == fixedPixel && !centerPixelChanged && _cachedZoom == zoom && !frameChanged && _cachedDate && [_cachedDate isEqualToDate:date] && !needToUpdate && !weatherSourceChanged)
        return false;

    NSUInteger requestGeneration = ++_requestGeneration;
    if ([currentWeatherSource isEqualToString:@"ecmwf"])
    {
        if (_band == WEATHER_BAND_CLOUD || _band == WEATHER_BAND_WIND_SPEED)
        {
            _cachedWeatherSource = nil;
            _cachedValue = _undefined;
            [self setText:@"-" subtext:nil];
            return NO;
        }
    }

    _cachedTarget31 = target31;
    _cachedFixedPixel = fixedPixel;
    _cachedCenterPixel = centerPixel;
    _cachedZoom = zoom;
    _cachedDate = date;
    _cachedBandUnit = bandUnit;
    _cachedViewFrame = viewFrame;
    _cachedWeatherSource = currentWeatherSource;
    _cachedWeatherSourceGeneration = weatherSourceGeneration;

    OsmAnd::PointI elevated31 = [OANativeUtilities get31FromElevatedPixel:centerPixel];

    OsmAnd::WeatherTileResourcesManager::ValueRequest _request;
    _request.clientId = QStringLiteral("OAWeatherWidget");
    _request.dateTime = date.timeIntervalSince1970 * 1000;
    _request.point31 = elevated31;
    _request.zoom = zoom;
    _request.band = (OsmAnd::BandIndex)_band;
    _request.localData = _app.data.weatherUseOfflineData;
    _request.abortIfNotRecent = true;
    
    __weak OAWeatherWidget *selfWeak = self;
    
    OsmAnd::WeatherTileResourcesManager::ObtainValueAsyncCallback _callback =
        [selfWeak, requestGeneration, weatherSourceGeneration, bandUnit]
        (const bool succeeded,
            OsmAnd::PointI requestedPoint31,
            int64_t requestedTime,
            const double value,
            const std::shared_ptr<OsmAnd::Metric>& metric)
        {
            dispatch_async(dispatch_get_main_queue(), ^{
                OAWeatherWidget *widget = selfWeak;
                if (!widget || widget->_requestGeneration != requestGeneration || widget->_app.data.weatherSourceGeneration != weatherSourceGeneration)
                    return;

                if (succeeded)
                {
                    if (widget.cachedValue != value || ![widget->_displayedBandUnit isEqualToString:bandUnit])
                    {
                        widget.cachedValue = value;
                        widget->_displayedBandUnit = bandUnit;
                        const auto bandValue = [OsmAndApp instance].resourcesManager->getWeatherResourcesManager()->getConvertedBandValue(widget.band, value);
                        const auto bandValueStr = [OsmAndApp instance].resourcesManager->getWeatherResourcesManager()->getFormattedBandValue(widget.band, bandValue, true);

                        BOOL unitsWithBigFont = widget.band == WEATHER_BAND_TEMPERATURE;
                        if (unitsWithBigFont && !widget.shouldAlwaysSeparateValueAndUnitText)
                        {
                            NSString *fullText = [NSString stringWithFormat:@"%@ %@", bandValueStr.toNSString(), bandUnit];
                            [widget setText:fullText subtext:nil];
                        }
                        else
                        {
                            [widget setText:bandValueStr.toNSString() subtext:bandUnit];
                        }
                    }
                }
                else if (widget.cachedValue != widget.undefined)
                {
                    widget.cachedValue = widget.undefined;
                    if (widget.useDashSymbolWhenTextIsEmpty)
                        [widget setText:@"-" subtext:nil];
                    else
                        [widget setText:nil subtext:nil];
                }
            });
        };
        
    _app.resourcesManager->getWeatherResourcesManager()->obtainValueAsync(_request, _callback);

    return YES;
}

@end
