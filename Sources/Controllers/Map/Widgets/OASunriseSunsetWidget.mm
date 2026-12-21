//
//  OASunriseSunsetWidget.m
//  OsmAnd Maps
//
//  Created by Dmitry Svetlichny on 09.03.2023.
//  Copyright © 2023 OsmAnd. All rights reserved.
//

#import "OASunriseSunsetWidget.h"
#import "OASunriseSunsetWidgetState.h"
#import "SunriseSunset.h"
#import "OAOsmAndFormatter.h"
#import "Localization.h"
#import "OsmAndApp.h"
#import "OAAppSettings.h"
#import "OAApplicationMode.h"
#import "OsmAnd_Maps-Swift.h"
#import "OAResourcesUIHelper.h"

static const NSTimeInterval updateInterval = 60;
static const double locationChangeAccuracy = 0.0001;

@implementation OASunriseSunsetWidget
{
    OsmAndAppInstance _app;
    OAAppSettings *_settings;
    OASunriseSunsetWidgetState *_state;
    NSArray<NSString *> *_items;
    CLLocationCoordinate2D _cachedCenterLatLon;
    NSTimeInterval _timeToNextUpdate;
    NSTimeInterval _cachedNextTime;
    NSTimeInterval _lastUpdateTime;
    NSArray<NSNumber *> *_cachedSettings;
    NSString *_cachedWidgetName;
    BOOL _isForceUpdate;
    BOOL _isLocationChanged;
}

- (instancetype)initWithState:(OASunriseSunsetWidgetState *)state
                      appMode:(OAApplicationMode *)appMode
                 widgetParams:(NSDictionary *)widgetParams
{
    self = [super init];
    if (self)
    {
        _app = [OsmAndApp instance];
        _settings = [OAAppSettings sharedManager];
        _state = state;
        self.widgetType = [state widgetType];
        [self configurePrefsWithId:state.customId appMode:appMode widgetParams:widgetParams];
        
        __weak OASunriseSunsetWidget *selfWeak = self;
        self.updateInfoFunction = ^BOOL{
            [selfWeak updateInfo];
            return NO;
        };
        self.onClickFunction = ^(id sender) {
            [selfWeak onWidgetClicked];
        };
        
        [self setText:@"-" subtext:@""];
        [self setIcon:[_state getWidgetIconName]];
        _isForceUpdate = YES;
    }
    return self;
}

- (BOOL) updateInfo
{
    [self updateCachedLocation];
    if (![self isUpdateNeeded])
        return  NO;
    
    if ([self isShowTimeLeft])
    {
        NSTimeInterval leftTime = [self getTimeLeft];
        NSString *left = [self formatTimeLeft:leftTime];
        _items = [left componentsSeparatedByString:@" "];
    }
    else
    {
        NSTimeInterval nextTime = [self getNextTime];
        NSString *next = [self formatNextTime:nextTime];
        _items = [next componentsSeparatedByString:@" "];
    }
    NSString *widgetName = [self getWidgetName];
    BOOL isWidgetNameChanged = ![_cachedWidgetName isEqualToString:widgetName];
    _cachedWidgetName = widgetName;
    [self setContentTitle:widgetName];
    
    if (_items.count > 1)
        [self setText:_items.firstObject subtext:_items.lastObject];
    else
        [self setText:_items.firstObject ?: @"—" subtext:nil];
    
    if (isWidgetNameChanged && self.isSimpleLayout && [self isEnabledTextInfoComponents])
        [self configureSimpleLayout];
    
    if (OAWidgetType.sunPosition == self.widgetType)
    {
        [self setIcon:[_state getWidgetIconName]];
    }
    
    _isForceUpdate = NO;
    _isLocationChanged = NO;
    _cachedSettings = [self currentSettings];
    _lastUpdateTime = [[NSDate date] timeIntervalSince1970];
    NSTimeInterval timeDifference = _cachedNextTime - _lastUpdateTime;
    if (timeDifference > updateInterval)
        _timeToNextUpdate = timeDifference - floor(timeDifference / updateInterval) * updateInterval;
    else
        _timeToNextUpdate = timeDifference;
    
    return YES;
}

- (BOOL)isUpdateNeeded
{
    if (_isForceUpdate || _isLocationChanged || ![_cachedSettings isEqualToArray:[self currentSettings]])
        return YES;
    
    NSTimeInterval currentTime = [[NSDate date] timeIntervalSince1970];
    if (_cachedNextTime <= 0)
        return (_lastUpdateTime + updateInterval) <= currentTime;
    if ([self isShowTimeLeft])
        return (_lastUpdateTime + _timeToNextUpdate) <= currentTime;
    else
        return _cachedNextTime <= currentTime;
}

- (NSArray<NSNumber *> *)currentSettings
{
    return @[@([[self getPreference] get]), @([[_state getSunPositionPreference] get]), @([[_state twilightPreference] get])];
}

- (int)twilightValue
{
    return [[_state twilightPreference] get];
}

- (void) onWidgetClicked
{
    _isForceUpdate = YES;
    if ([self isShowTimeLeft])
        [[self getPreference] set:EOASunriseSunsetNext];
    else
        [[self getPreference] set:EOASunriseSunsetTimeLeft];
    [self updateInfo];
}

- (BOOL) isShowTimeLeft
{
    return [[self getPreference] get] == EOASunriseSunsetTimeLeft;
}

- (OACommonInteger *) getPreference
{
    return [_state getPreference];
}

- (OAWidgetState *)storedWidgetState
{
    return _state;
}

- (OATableDataModel *)getSettingsData:(OAApplicationMode *)appMode
            widgetConfigurationParams:(NSDictionary<NSString *,id> * _Nullable)widgetConfigurationParams
                             isCreate:(BOOL)isCreate
{
    OAWidgetType *type = [_state widgetType];
    
    OATableDataModel *data = [[OATableDataModel alloc] init];
    OATableSectionData *section = [data createNewSection];
    section.headerText = OALocalizedString(@"shared_string_settings");
    
    EOASunPositionMode currentValue = (EOASunPositionMode)[self enumSettingValue:[_state getSunPositionPreference]
                                                                          prefix:@"sun_position_widget_mode"
                                                                         appMode:appMode
                                                                          params:widgetConfigurationParams
                                                                        isCreate:isCreate];
    int twilight = [self enumSettingValue:[_state twilightPreference]
                                   prefix:[_state twilightPrefId]
                                  appMode:appMode
                                   params:widgetConfigurationParams
                                 isCreate:isCreate];

    if (type == OAWidgetType.sunPosition)
    {
        OATableRowData *row = section.createNewRow;
        row.cellType = OAValueTableViewCell.getCellIdentifier;
        row.key = @"value_pref";
        row.title = OALocalizedString(@"shared_string_mode");
        row.descr = OALocalizedString(@"shared_string_mode");
        [row setObj:_state.getSunPositionPreference forKey:@"pref"];
        [row setObj:[self getTitleForSunPositionMode:currentValue] forKey:@"value"];
        [row setObj:self.getPossibleFormatValues forKey:@"possible_values"];
    }
    
    OATableRowData *row = section.createNewRow;
    row.cellType = OAValueTableViewCell.getCellIdentifier;
    row.key = @"value_pref";
    NSString *title = OALocalizedString(type == OAWidgetType.sunPosition ? @"shared_string_format" : @"recording_context_menu_show");

    row.title = title;
    row.descr = title;

    [row setObj:_state.getPreference forKey:@"pref"];
    
    EOASunriseSunsetMode currentSunriseSunsetMode = (EOASunriseSunsetMode)[self settingValue:_state.getPreference
                                                                                      prefix:[_state getPrefId]
                                                                                     appMode:appMode
                                                                                      params:widgetConfigurationParams
                                                                                    isCreate:isCreate];
    
    [row setObj:[self getTitle:currentSunriseSunsetMode sunPositionMode:currentValue twilight:twilight] forKey:@"value"];
    [row setObj:[self getPossibleValuesWithSunPositionMode:currentValue twilight:twilight] forKey:@"possible_values"];
    
    OATableRowData *twilightRow = section.createNewRow;
    twilightRow.cellType = OAValueTableViewCell.getCellIdentifier;
    twilightRow.key = @"value_pref";
    twilightRow.title = OALocalizedString(@"map_widget_twilight");
    twilightRow.descr = twilightRow.title;
    [twilightRow setObj:[_state twilightPreference] forKey:@"pref"];
    [twilightRow setObj:[TwilightModeWrapper titleForValue:twilight] forKey:@"value"];
    [twilightRow setObj:[self twilightPossibleValues] forKey:@"possible_values"];
   
    return data;
}

- (NSArray<OATableRowData *> *)twilightPossibleValues
{
    [self updateCachedLocation];
    SunDayEvents *events = [[SunDayEvents alloc] initWithLatitude:_cachedCenterLatLon.latitude
                                                        longitude:_cachedCenterLatLon.longitude
                                                             date:[NSDate date]
                                                         timeZone:[NSTimeZone localTimeZone]];
    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    formatter.dateFormat = @"HH:mm";
    OACommonTwilightMode *preference = [_state twilightPreference];
    NSMutableArray<OATableRowData *> *res = [NSMutableArray array];
    for (NSNumber *value in [TwilightModeWrapper allValues])
    {
        TwilightMode mode = (TwilightMode)value.intValue;
        NSDate *dawn = [events dawn:mode];
        NSDate *dusk = [events dusk:mode];
        OATableRowData *row = [[OATableRowData alloc] init];
        row.cellType = OASimpleTableViewCell.getCellIdentifier;
        [row setObj:[preference toStringFromValue:value] forKey:@"value"];
        row.title = [TwilightModeWrapper titleForValue:mode];
        row.descr = dawn || dusk
            ? [NSString stringWithFormat:@"%@ – %@", dawn ? [formatter stringFromDate:dawn] : @"—", dusk ? [formatter stringFromDate:dusk] : @"—"]
            : @"—";
        [res addObject:row];
    }
    return res;
}

- (int)settingValue:(OACommonInteger *)preference
             prefix:(NSString *)prefix
            appMode:(OAApplicationMode *)appMode
             params:(nullable NSDictionary<NSString *, id> *)params
           isCreate:(BOOL)isCreate
{
    NSString *key = [self findKeyWithPrefixInParams:params prefix:prefix];
    id widgetValue = key ? params[key] : nil;
    if ([widgetValue isKindOfClass:NSString.class] || [widgetValue isKindOfClass:NSNumber.class])
        return [widgetValue intValue];
    return isCreate ? preference.defValue : [preference get:appMode];
}

- (int)enumSettingValue:(OACommonInteger *)preference
                 prefix:(NSString *)prefix
                appMode:(OAApplicationMode *)appMode
                 params:(nullable NSDictionary<NSString *, id> *)params
               isCreate:(BOOL)isCreate
{
    NSString *key = [self findKeyWithPrefixInParams:params prefix:prefix];
    id widgetValue = key ? params[key] : nil;
    NSNumber *value = [widgetValue isKindOfClass:NSString.class] ? [preference valueFromString:widgetValue appMode:appMode] : nil;
    if (value)
        return value.intValue;
    return isCreate ? preference.defValue : [preference get:appMode];
}

- (NSString *)findKeyWithPrefixInParams:(NSDictionary *)widgetConfigurationParams prefix:(NSString *)prefix
{
    for (NSString *paramKey in widgetConfigurationParams)
    {
        if ([paramKey hasPrefix:prefix])
        {
            return paramKey;
        }
    }
    return nil;
}

- (NSArray<OATableRowData *> *)getPossibleFormatValues
{
    NSMutableArray<OATableRowData *> *res = [NSMutableArray array];
    
    NSDictionary *dict = @{
        @(EOASunPositionModeSunPositionMode):OALocalizedString(@"shared_string_next_event"),
        @(EOASunPositionModeSunsetMode):OALocalizedString(@"map_widget_sunset"),
        @(EOASunPositionModeSunriseMode):OALocalizedString(@"map_widget_sunrise")
    };
    
    OACommonSunPositionMode *preference = [_state getSunPositionPreference];
    for (NSNumber *key in dict)
    {
        OATableRowData *row = [[OATableRowData alloc] init];
        row.cellType = OASimpleTableViewCell.getCellIdentifier;
        [row setObj:[preference toStringFromValue:key] forKey:@"value"];
        row.title = dict[key];
        [res addObject:row];
    }
    
    return res;
}

- (NSArray<OATableRowData *> *) getPossibleValuesWithSunPositionMode:(EOASunPositionMode)sunPositionMode twilight:(int)twilight
{
    NSMutableArray<OATableRowData *> *res = [NSMutableArray array];
    NSDate *nextEventDate = [self previewEventDate:sunPositionMode twilight:twilight];
    
    OATableRowData *row = [[OATableRowData alloc] init];
    row.cellType = OASimpleTableViewCell.getCellIdentifier;
    [row setObj:@(EOASunriseSunsetTimeLeft) forKey:@"value"];
    row.title = [self getTitle:EOASunriseSunsetTimeLeft sunPositionMode:sunPositionMode twilight:twilight];
    row.descr = nextEventDate ? [self formatTimeLeft:[nextEventDate timeIntervalSinceDate:[NSDate date]]] : nil;
    [res addObject:row];

    row = [[OATableRowData alloc] init];
    row.cellType = OASimpleTableViewCell.getCellIdentifier;
    [row setObj:@(EOASunriseSunsetNext) forKey:@"value"];
    row.title = [self getTitle:EOASunriseSunsetNext sunPositionMode:sunPositionMode twilight:twilight];
    row.descr = [self formatNextTime:nextEventDate ? nextEventDate.timeIntervalSince1970 : 0];
    [res addObject:row];

    return res;
}

- (NSString *)getWidgetName {
    EOASunPositionMode sunPositionMode = (EOASunPositionMode)[[_state getSunPositionPreference] get];
    
    NSString *duskTitle = [TwilightModeWrapper duskTitleForValue:[self twilightValue]];
    NSString *dawnTitle = [TwilightModeWrapper dawnTitleForValue:[self twilightValue]];
    NSMutableString *result = [NSMutableString string];
    
    if (OAWidgetType.sunset == self.widgetType || (OAWidgetType.sunPosition == self.widgetType && sunPositionMode == EOASunPositionModeSunsetMode)) {
        [result appendString:duskTitle];
    } else if (OAWidgetType.sunPosition == self.widgetType && sunPositionMode == EOASunPositionModeSunPositionMode) {
        [result appendString:_state.lastIsDayTime ? duskTitle : dawnTitle];
    } else {
        [result appendString:dawnTitle];
    }
    
    EOASunriseSunsetMode sunriseSunsetMode = (EOASunriseSunsetMode)[[self getPreference] get];
    if (sunriseSunsetMode == EOASunriseSunsetNext)
    {
        [result appendFormat:@", %@", OALocalizedString(@"shared_string_next")];
    }
    else if (sunriseSunsetMode == EOASunriseSunsetTimeLeft)
    {
        [result appendFormat:@", %@", OALocalizedString(@"map_widget_sunrise_sunset_time_left")];
    }
    
    return result;
}

- (NSString *)getTitleForSunPositionMode:(EOASunPositionMode)mode {
    switch (mode)
    {
        case EOASunPositionModeSunPositionMode:
            return OALocalizedString(@"shared_string_next_event");
        case EOASunPositionModeSunsetMode:
            return OALocalizedString(@"map_widget_sunset");
        case EOASunPositionModeSunriseMode:
            return OALocalizedString(@"map_widget_sunrise");
    }
}

- (NSString *)getTitle:(EOASunriseSunsetMode)ssm sunPositionMode:(EOASunPositionMode)sunPositionMode twilight:(int)twilight
{
    switch (ssm)
    {
        case EOASunriseSunsetTimeLeft:
            return OALocalizedString(@"map_widget_sunrise_sunset_time_left");
        case EOASunriseSunsetNext:
            return [self getNextEventString:sunPositionMode twilight:twilight];
        default:
            return @"";
    }
}

- (NSString *)getNextEventString:(EOASunPositionMode)sunPositionMode twilight:(int)twilight {
    OAWidgetType *type = [_state widgetType];
    
    if (OAWidgetType.sunPosition == type)
    {
        switch (sunPositionMode)
        {
            case EOASunPositionModeSunriseMode:
                return [TwilightModeWrapper nextDawnTitleForValue:twilight];
            case EOASunPositionModeSunsetMode:
                return [TwilightModeWrapper nextDuskTitleForValue:twilight];
            default:
                return OALocalizedString(@"shared_string_next_event");
        }
    }
    return OAWidgetType.sunrise == type
        ? [TwilightModeWrapper nextDawnTitleForValue:twilight]
        : [TwilightModeWrapper nextDuskTitleForValue:twilight];
}

- (NSTimeInterval)getTimeLeft
{
    NSTimeInterval nextTime = [self getNextTime];
    return nextTime > 0 ? abs(nextTime - NSDate.date.timeIntervalSince1970) : -1;
}

- (NSTimeInterval)getNextTime
{
    NSDate *now = [NSDate date];
    double zenith = [TwilightModeWrapper zenithForValue:[self twilightValue]];
    EOASunPositionMode sunPositionMode = (EOASunPositionMode)[[_state getSunPositionPreference] get];
    BOOL nextSunrise = [self isNextEventSunrise:sunPositionMode zenith:zenith date:now];
    if (OAWidgetType.sunPosition == [_state widgetType] && sunPositionMode == EOASunPositionModeSunPositionMode)
        _state.lastIsDayTime = !nextSunrise;
    
    NSDate *nextTimeDate = [self nextEventDate:nextSunrise zenith:zenith after:now];
    _cachedNextTime = nextTimeDate ? nextTimeDate.timeIntervalSince1970 : 0;
    return _cachedNextTime;
}

- (nullable NSDate *)previewEventDate:(EOASunPositionMode)sunPositionMode twilight:(int)twilight
{
    [self updateCachedLocation];
    NSDate *now = [NSDate date];
    double zenith = [TwilightModeWrapper zenithForValue:twilight];
    return [self nextEventDate:[self isNextEventSunrise:sunPositionMode zenith:zenith date:now] zenith:zenith after:now];
}

- (BOOL)isNextEventSunrise:(EOASunPositionMode)sunPositionMode zenith:(double)zenith date:(NSDate *)date
{
    OAWidgetType *type = [_state widgetType];
    if (OAWidgetType.sunset == type || (OAWidgetType.sunPosition == type && sunPositionMode == EOASunPositionModeSunsetMode))
        return NO;
    if (OAWidgetType.sunPosition == type && sunPositionMode == EOASunPositionModeSunPositionMode)
        return ![[self createSunriseSunset:date zenith:zenith] isDaytime];
    return YES;
}

- (nullable NSDate *)nextEventDate:(BOOL)sunrise zenith:(double)zenith after:(NSDate *)date
{
    double latitude = _cachedCenterLatLon.latitude;
    double longitude = _cachedCenterLatLon.longitude < 0 ? 360 + _cachedCenterLatLon.longitude : _cachedCenterLatLon.longitude;
    NSTimeZone *timeZone = [NSTimeZone localTimeZone];
    return sunrise
        ? [SunriseSunset nextSunriseAfter:date latitude:latitude longitude:longitude timeZone:timeZone zenith:zenith]
        : [SunriseSunset nextSunsetAfter:date latitude:latitude longitude:longitude timeZone:timeZone zenith:zenith];
}

- (SunriseSunset *) createSunriseSunset:(NSDate *)date zenith:(double)zenith
{
    double longitude = _cachedCenterLatLon.longitude;
    SunriseSunset *sunriseSunset = [[SunriseSunset alloc] initWithLatitude:_cachedCenterLatLon.latitude longitude:longitude < 0 ? 360 + longitude : longitude dateInputIn:date tzIn:[NSTimeZone localTimeZone] zenith:zenith];
    return sunriseSunset;
}

- (NSString *) formatTimeLeft:(NSTimeInterval)timeLeft
{
    if (timeLeft < 0)
        return nil;
    return [self getFormattedTime:timeLeft];
}

- (NSString *)getFormattedTime:(NSTimeInterval)timeInterval
{
    NSString *formattedDuration = [self formatMinutesDuration:timeInterval / 60];
    return [NSString stringWithFormat:OALocalizedString(@"ltr_or_rtl_combine_via_space"), formattedDuration, OALocalizedString(@"int_hour")];
}

- (NSString *)formatMinutesDuration:(int)minutes
{
    int min = minutes % 60;
    int hours = minutes / 60;
   
    return [NSString stringWithFormat:@"%02d:%02d", hours, min];
}

- (NSString *) formatNextTime:(NSTimeInterval)nextTime
{
    if (nextTime <= 0)
        return nil;
    NSDate *nextDate = [NSDate dateWithTimeIntervalSince1970:nextTime];
    NSDateFormatter *dateFormatter = [[NSDateFormatter alloc] init];
    [dateFormatter setDateFormat:@"HH:mm EE"];
    return [dateFormatter stringFromDate:nextDate];
}

- (void) updateCachedLocation
{
    CLLocationCoordinate2D newCenterLatLon = [OAResourcesUIHelper getMapLocation];
    if (![self isLocationsEqual:_cachedCenterLatLon with:newCenterLatLon])
    {
        _cachedCenterLatLon = newCenterLatLon;
        _isLocationChanged = YES;
    }
}

- (BOOL) isLocationsEqual:(CLLocationCoordinate2D)firstCoordinate with:(CLLocationCoordinate2D)secondCoordinate
{
    return [OAMapUtils areLatLonEqual:firstCoordinate coordinate2:secondCoordinate precision:locationChangeAccuracy];
}

@end
