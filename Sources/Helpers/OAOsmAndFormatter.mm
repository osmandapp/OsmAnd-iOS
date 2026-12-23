//
//  OAOsmAndFormatter.m
//  OsmAnd Maps
//
//  Created by nnngrach on 08.09.2021.
//  Copyright © 2021 OsmAnd. All rights reserved.
//

#import "OAOsmAndFormatter.h"
#import "OAApplicationMode.h"
#import "Localization.h"
#import "OALocationConvert.h"
#import "OsmAnd_Maps-Swift.h"

#include <GeographicLib/GeoCoords.hpp>

#define MIN_DURATION_FOR_DATE_FORMAT (48 * 60)

static const int kSecondsInHour = 3600;

@interface OASpeedToleranceValue : NSObject

@property (nonatomic, readonly) float value;
@property (nonatomic, readonly) NSInteger decimalPlaces;

@end

@implementation OASpeedToleranceValue

- (instancetype)initWithValue:(float)value decimalPlaces:(NSInteger)decimalPlaces
{
    self = [super init];
    if (self)
    {
        _value = value;
        _decimalPlaces = decimalPlaces;
    }
    return self;
}

@end

@implementation OAOsmAndFormatter

static NSString * const _unitsKm = OALocalizedString(@"km");
static NSString * const _unitsM = OALocalizedString(@"m");
static NSString * const _unitsMi = OALocalizedString(@"mile");
static NSString * const _unitsYd = OALocalizedString(@"yard");
static NSString * const _unitsFt = OALocalizedString(@"foot");
static NSString * const _unitsNm = OALocalizedString(@"nm");
static NSString * const _unitsNmh = OALocalizedString(@"nm_h");
static NSString * const _unitsKmh = OALocalizedString(@"km_h");
static NSString * const _unitsMph = OALocalizedString(@"mile_per_hour");
static NSString * const _unitsMinKm = OALocalizedString(@"min_km");
static NSString * const _unitsMinMi = OALocalizedString(@"min_mile");
static NSString * const _unitsmps = OALocalizedString(@"m_s");
static NSString * const _unitsfts = OALocalizedString(@"ft_s");
static NSArray<NSNumber *> *roundingBounds = nil;

+ (NSString*) getFormattedTimeHM:(NSTimeInterval)timeInterval
{
    int hours, minutes, seconds;
    [OAUtilities getHMS:timeInterval hours:&hours minutes:&minutes seconds:&seconds];
    
    NSMutableString *time = [NSMutableString string];
    [time appendFormat:@"%02d:", hours];
    [time appendFormat:@"%02d", minutes];
    
    return time;
}

+ (NSString*) getFormattedTimeInterval:(NSTimeInterval)interval
{
    return [self getFormattedTimeInterval:interval withUnit:YES];
}

+ (NSString*) getFormattedTimeInterval:(NSTimeInterval)interval withUnit:(BOOL)withUnit
{
    NSString *unitsStr;
    double intervalInUnits;
    if (interval < 60)
    {
        unitsStr = OALocalizedString(@"shared_string_sec");
        intervalInUnits = interval;
    }
    else if (((int)interval) % 60 == 0)
    {
        unitsStr = OALocalizedString(@"int_min");
        intervalInUnits = ((int)interval) / 60;
    }
    else
    {
        unitsStr = OALocalizedString(@"int_min");
        intervalInUnits = interval / 60.0;
    }
    
    NSString *formattedInterval = floor(intervalInUnits) == intervalInUnits
        ? [NSString stringWithFormat:@"%ld", (long)intervalInUnits]
        : [NSString stringWithFormat:@"%@", @(intervalInUnits)];
    return withUnit
        ? [NSString stringWithFormat:@"%@ %@", formattedInterval, unitsStr]
        : formattedInterval;
}

+ (NSString *) getFormattedDate:(NSTimeInterval)time
{
    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    [formatter setFormatterBehavior:NSDateFormatterBehavior10_4];
    [formatter setDateStyle:NSDateFormatterMediumStyle];
    return [formatter stringFromDate:[NSDate dateWithTimeIntervalSince1970:time]];
}

+ (NSString *)getFormattedDateTime:(NSTimeInterval)time
{
    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    [formatter setFormatterBehavior:NSDateFormatterBehavior10_4];
    [formatter setDateStyle:NSDateFormatterShortStyle];
    [formatter setTimeStyle:NSDateFormatterShortStyle];
    return [formatter stringFromDate:[NSDate dateWithTimeIntervalSince1970:time]];
}

+ (NSString*) getFormattedTimeInterval:(NSTimeInterval)timeInterval shortFormat:(BOOL)shortFormat
{
    int hours, minutes, seconds;
    [OAUtilities getHMS:timeInterval hours:&hours minutes:&minutes seconds:&seconds];
    
    NSMutableString *time = [NSMutableString string];
    if (shortFormat)
    {
        if (hours > 0)
            [time appendFormat:@"%02d:", hours];
        
        [time appendFormat:@"%02d:", minutes];
        [time appendFormat:@"%02d", seconds];
    }
    else
    {
        if (hours > 0)
            [time appendFormat:@"%d %@", hours, OALocalizedString(@"int_hour")];
        if (minutes > 0)
        {
            if (time.length > 0)
                [time appendString:@" "];
            [time appendFormat:@"%d %@", minutes, OALocalizedString(@"int_min")];
        }
        if (minutes == 0 && hours == 0)
        {
            if (time.length > 0)
                [time appendString:@" "];
            [time appendFormat:@"%d %@", seconds, OALocalizedString(@"shared_string_sec")];
        }
    }
    return time;
}

+ (NSString *)getFormattedTimeRuntime:(NSInteger)seconds
{
    NSInteger totalMinutes = seconds / 60;
    NSInteger hours = totalMinutes / 60;
    NSInteger minutes = totalMinutes % 60;
    return [NSString stringWithFormat:@"%ld:%02ld", (long)hours, (long)minutes];
}

+ (NSString *) getFormattedAlarmInfoDistance:(float)meters
{
    OAAppSettings* settings = [OAAppSettings sharedManager];
    BOOL kmAndMeters = [settings.metricSystem get] == KILOMETERS_AND_METERS;
    float mainUnitInMeters = kmAndMeters ? METERS_IN_KILOMETER : METERS_IN_ONE_MILE;
    return [NSString stringWithFormat:@"%.1f %@", meters / mainUnitInMeters, kmAndMeters ? _unitsKm : _unitsMi];
}

+ (NSString *) getFormattedAzimuth:(float)bearing
{
    while (bearing < -180.0)
        bearing += 360;
    
    while (bearing > 360.0)
        bearing -= 360;
    
    int azimuth = (int) round(bearing);
    EOAAngularConstant angularConstant = [[OAAppSettings sharedManager].angularUnits get];
    switch (angularConstant)
    {
        case DEGREES360:
        {
            bearing += bearing < 0 ? 360 : 0;
            int b = round(bearing);
            b = b == 360 ? 0 : b;
            return [NSString stringWithFormat:@"%d%@", b, [OAAngularConstant getUnitSymbol:DEGREES360]];
        }
        case MILLIRADS:
        {
            bearing += bearing < 0 ? 360 : 0;
            return [NSString stringWithFormat:@"%d %@", (int) round(bearing * MILS_IN_DEGREE), [OAAngularConstant getUnitSymbol:MILLIRADS]];
        }
        default:
            return [NSString stringWithFormat:@"%d%@", azimuth, [OAAngularConstant getUnitSymbol:DEGREES]];
    }
}

+ (NSString *)getLocalizedCardinalDirection:(double)degrees
{
    while (degrees < 0)
        degrees += 360;
    
    NSString *north = OALocalizedString(@"north_abbreviation");
    NSString *east = OALocalizedString(@"east_abbreviation");
    NSString *south = OALocalizedString(@"south_abbreviation");
    NSString *west = OALocalizedString(@"west_abbreviation");
    NSArray<NSString *> *directions = @[
        north, [north stringByAppendingString:east], east, [south stringByAppendingString:east],
        south, [south stringByAppendingString:west], west, [north stringByAppendingString:west]
    ];
    
    return directions[(int) floor(fmod(degrees + 22.5, 360) / 45)];
}

+ (NSString *) getFormattedDistance:(float)meters
{
    return [self getFormattedDistance:meters withParams:nil];
}

+ (NSString *)getFormattedDistance:(float)meters withParams:(OsmAndFormatterParams *)params
{
    return [self getFormattedDistance:meters withParams:params valueUnitArray:nil];
}

+ (NSString *)getFormattedDistance:(float)meters withParams:(OsmAndFormatterParams *)params valueUnitArray:(NSMutableArray <NSString *>*)valueUnitArray
{
    return [self getFormattedDistance:meters mode:nil withParams:params valueUnitArray:valueUnitArray];
}

+ (NSString *)getFormattedDistance:(float)meters mode:(OAApplicationMode *)mode
{
    return [self getFormattedDistance:meters mode:mode withParams:nil];
}

+ (NSString *)getFormattedDistance:(float)meters mode:(OAApplicationMode *)mode withParams:(OsmAndFormatterParams *)params
{
    return [self getFormattedDistance:meters mode:mode withParams:params valueUnitArray:nil];
}

+ (NSString *)getFormattedDistance:(float)meters mode:(OAApplicationMode *)mode withParams:(OsmAndFormatterParams *)params valueUnitArray:(NSMutableArray <NSString *>*)valueUnitArray
{
    OAAppSettings *settings = [OAAppSettings sharedManager];
    EOAMetricsConstant mc = mode ? [settings.metricSystem get:mode] : [settings.metricSystem get];
    
    NSString *mainUnitStr;
    float mainUnitInMeters;
    if (!params || ([params isUseLowerBound] && [settings.preciseDistanceNumbers get]))
        params = [OsmAndFormatterParams defaultParams];
    
    if (mc == KILOMETERS_AND_METERS)
    {
        mainUnitStr = _unitsKm;
        mainUnitInMeters = METERS_IN_KILOMETER;
    }
    else if (mc == NAUTICAL_MILES_AND_METERS || mc == NAUTICAL_MILES_AND_FEET)
    {
        mainUnitStr = _unitsNm;
        mainUnitInMeters = METERS_IN_ONE_NAUTICALMILE;
    }
    else
    {
        mainUnitStr = _unitsMi;
        mainUnitInMeters = METERS_IN_ONE_MILE;
    }

    float floatDistance = meters / mainUnitInMeters;
    BOOL forceTrailingZeroes = params.forceTrailingZerosInDecimalMainUnit;
    NSInteger decimalPrecision = params.extraDecimalPrecision;
    if (params.forcePreciseValue)
    {
        return [self formatValue:floatDistance unit:mainUnitStr forceTrailingZeroes:forceTrailingZeroes decimalPlacesNumber:decimalPrecision valueUnitArray:valueUnitArray];
    }
    else if (meters >= 100 * mainUnitInMeters)
    {
        return [self formatValue:(int) (meters / mainUnitInMeters + 0.5) unit:mainUnitStr forceTrailingZeroes:forceTrailingZeroes decimalPlacesNumber:0 valueUnitArray:valueUnitArray];
    }
    else if (meters > 9.99f * mainUnitInMeters)
    {
        return [self formatValue:floatDistance unit:mainUnitStr forceTrailingZeroes:forceTrailingZeroes decimalPlacesNumber:decimalPrecision valueUnitArray:valueUnitArray];
    }
    else if (meters > 0.999f * mainUnitInMeters && (mc != NAUTICAL_MILES_AND_METERS || mc != NAUTICAL_MILES_AND_FEET))
    {
        return [self formatValue:floatDistance unit:mainUnitStr forceTrailingZeroes:forceTrailingZeroes decimalPlacesNumber:1 + decimalPrecision valueUnitArray:valueUnitArray];
    }
    else if (mc == MILES_AND_FEET && meters > 0.249f * mainUnitInMeters && ![self isCleanValue:meters inUnits:FEET_IN_ONE_METER])
    {
        return [self formatValue:floatDistance unit:mainUnitStr forceTrailingZeroes:forceTrailingZeroes decimalPlacesNumber:1 + decimalPrecision valueUnitArray:valueUnitArray];
    }
    else if (mc == MILES_AND_METERS && meters > 0.249f * mainUnitInMeters && ![self isCleanValue:meters inUnits:1.0000f])
    {
        return [self formatValue:floatDistance unit:mainUnitStr forceTrailingZeroes:forceTrailingZeroes decimalPlacesNumber:1 + decimalPrecision valueUnitArray:valueUnitArray];
    }
    else if (mc == MILES_AND_YARDS && meters > 0.249f * mainUnitInMeters && ![self isCleanValue:meters inUnits:YARDS_IN_ONE_METER])
    {
        return [self formatValue:floatDistance unit:mainUnitStr forceTrailingZeroes:forceTrailingZeroes decimalPlacesNumber:1 + decimalPrecision valueUnitArray:valueUnitArray];
    }
    else if (mc == NAUTICAL_MILES_AND_METERS && meters > 0.99f * mainUnitInMeters && ![self isCleanValue:meters inUnits:1.0000f])
    {
        return [self formatValue:floatDistance unit:mainUnitStr forceTrailingZeroes:forceTrailingZeroes decimalPlacesNumber:1 + decimalPrecision valueUnitArray:valueUnitArray];
    }
    else if (mc == NAUTICAL_MILES_AND_FEET && meters > 0.99f * mainUnitInMeters && ![self isCleanValue:meters inUnits:1.0000f])
    {
        return [self formatValue:floatDistance unit:mainUnitStr forceTrailingZeroes:forceTrailingZeroes decimalPlacesNumber:1 + decimalPrecision valueUnitArray:valueUnitArray];
    }
    else
    {
        if (mc == MILES_AND_FEET || mc == NAUTICAL_MILES_AND_FEET)
        {
            int feet = (int) (meters * FEET_IN_ONE_METER + 0.5);
            if ([params isUseLowerBound])
                feet = [self lowerTo10BaseRoundingBounds:feet withRoundRange:[self generate10BaseRoundingBoundsWithMax:100 multCoef:5]];
            return [self formatValue:feet unit:_unitsFt forceTrailingZeroes:forceTrailingZeroes decimalPlacesNumber:0 valueUnitArray:valueUnitArray];
        }
        else if (mc == MILES_AND_YARDS)
        {
            int yards = (int) (meters * YARDS_IN_ONE_METER + 0.5);
            if ([params isUseLowerBound])
                yards = [self lowerTo10BaseRoundingBounds:yards withRoundRange:[self generate10BaseRoundingBoundsWithMax:100 multCoef:5]];
            return [self formatValue:yards unit:_unitsYd forceTrailingZeroes:forceTrailingZeroes decimalPlacesNumber:0 valueUnitArray:valueUnitArray];
        }
        
        int m = (int) (meters + 0.5);
        if ([params isUseLowerBound])
            m = [self lowerTo10BaseRoundingBounds:m withRoundRange:[self generate10BaseRoundingBoundsWithMax:100 multCoef:5]];
        return [self formatValue:m unit:_unitsM forceTrailingZeroes:forceTrailingZeroes decimalPlacesNumber:0 valueUnitArray:valueUnitArray];
    }
}

+ (NSString *)formatValue:(float)value
                     unit:(NSString *)unit
      forceTrailingZeroes:(BOOL)forceTrailingZeroes
      decimalPlacesNumber:(NSInteger)decimalPlacesNumber
{
    return [self formatValue:value unit:unit forceTrailingZeroes:forceTrailingZeroes decimalPlacesNumber:decimalPlacesNumber valueUnitArray:nil];
}

+ (NSString *)formatValue:(float)value
                     unit:(NSString *)unit
      forceTrailingZeroes:(BOOL)forceTrailingZeroes
      decimalPlacesNumber:(NSInteger)decimalPlacesNumber
           valueUnitArray:(NSMutableArray <NSString *>*)valueUnitArray
{
    
    static NSNumberFormatter *numberFormatter = nil;
    static dispatch_once_t onceToken;
    
    dispatch_once(&onceToken, ^{
        numberFormatter = [NSNumberFormatter new];
        [numberFormatter setFormatterBehavior:NSNumberFormatterBehavior10_4];
        [numberFormatter setNumberStyle:NSNumberFormatterDecimalStyle];
        numberFormatter.groupingSeparator = @" ";
        NSString *preferredLocale = OAUtilities.currentLang;
        NSLocale *locale = [NSLocale localeWithLocaleIdentifier:preferredLocale];
        numberFormatter.locale = locale;
    });

    NSMutableString *pattern = [NSMutableString string];
    [pattern appendString:@"0"];
    if (decimalPlacesNumber > 0)
    {
        [pattern appendString:@"."];
        NSString *fractionDigitPattern = forceTrailingZeroes ? @"0" : @"#";
        for (NSInteger i = 0; i < decimalPlacesNumber; i++)
        {
            [pattern appendString:fractionDigitPattern];
        }
    }
    numberFormatter.positiveFormat = pattern;

    BOOL fiveOrMoreDigits = ABS(value) >= 10000;
    numberFormatter.usesGroupingSeparator = fiveOrMoreDigits;
    if (fiveOrMoreDigits)
        numberFormatter.groupingSize = 3;

    NSMutableString *formattedValue = [NSMutableString stringWithString:[numberFormatter stringFromNumber:@(value)]];
    if (decimalPlacesNumber > 0 && forceTrailingZeroes)
    {
        while ([formattedValue hasSuffix:@"0"])
        {
            [formattedValue deleteCharactersInRange:NSMakeRange(formattedValue.length - 1, 1)];
        }
        if ([formattedValue hasSuffix:@","] || [formattedValue hasSuffix:@"."])
            [formattedValue deleteCharactersInRange:NSMakeRange(formattedValue.length - 1, 1)];
    }
    [valueUnitArray addObject:formattedValue];
    [valueUnitArray addObject:unit];

    return [OAUtilities formattedValue:formattedValue unit:unit];
}

+ (BOOL) isCleanValue:(float)meters inUnits:(float)unitsInOneMeter
{
    if ( int(meters) % int(METERS_IN_ONE_NAUTICALMILE) == 0)
        return NO;

    return (int((meters * unitsInOneMeter) * 100) % 100) < 1;
}

+ (NSString *)getFormattedAlt:(double)alt
{
    OAAppSettings* settings = [OAAppSettings sharedManager];
    EOAltitudeMetricsConstant mc = [settings.altitudeMetric get];
    return [self getFormattedAlt:alt mc:mc];
}

+ (NSString *)getFormattedAlt:(double)alt mc:(EOAltitudeMetricsConstant)mc valueUnitArray:(NSMutableArray <NSString *>*)valueUnitArray {
    BOOL useFeet = [OAAltitudeMetricsConstant shouldUseFeet:mc];
    if (useFeet)
    {
        int feet = (int) (alt * FEET_IN_ONE_METER + 0.5);
        return [self formatValue:feet unit:_unitsFt forceTrailingZeroes:NO decimalPlacesNumber:0 valueUnitArray:valueUnitArray];
    }
    else
    {
        int meters = (int) (alt + 0.5);
        return [self formatValue:meters unit:_unitsM forceTrailingZeroes:NO decimalPlacesNumber:0 valueUnitArray:valueUnitArray];
    }
}

+ (NSString *)getFormattedAlt:(double)alt mc:(EOAltitudeMetricsConstant)mc
{
    return [self getFormattedAlt:alt mc:mc valueUnitArray:nil];
}

+ (NSString *)getFormattedSpeed:(float)metersperseconds
{
    return [self getFormattedSpeed:metersperseconds
                       speedSystem:[[OAAppSettings sharedManager].speedSystem get]];
}

+ (NSString *)getFormattedSpeed:(float)metersperseconds
                    speedSystem:(EOASpeedConstant)speedSystem
{
    return [self getFormattedSpeed:metersperseconds
                       speedSystem:speedSystem
                             drive:[[[OAAppSettings sharedManager].applicationMode get] hasFastSpeed]
                    valueUnitArray:nil];
}

+ (NSString *)getFormattedSpeed:(float)metersperseconds valueUnitArray:(NSMutableArray <NSString *>*)valueUnitArray
{
    return [self getFormattedSpeed:metersperseconds mode:nil valueUnitArray:valueUnitArray];
}

+ (NSString *)getFormattedSpeed:(float)metersperseconds mode:(OAApplicationMode *)mode
{
    return [self getFormattedSpeed:metersperseconds mode:mode valueUnitArray:nil];
}

+ (NSString *)getFormattedSpeed:(float)metersperseconds mode:(OAApplicationMode *)mode valueUnitArray:(NSMutableArray <NSString *>*)valueUnitArray
{
    OAAppSettings *settings = [OAAppSettings sharedManager];
    OAApplicationMode *appMode = mode ?: [settings.applicationMode get];
    return [self getFormattedSpeed:metersperseconds
                       speedSystem:[settings.speedSystem get:appMode]
                             drive:[appMode hasFastSpeed]
                    valueUnitArray:valueUnitArray];
}

+ (NSString *)getFormattedSpeed:(float)metersperseconds
                    speedSystem:(EOASpeedConstant)speedSystem
                          drive:(BOOL)drive
                 valueUnitArray:(NSMutableArray <NSString *>*)valueUnitArray
{
    float kmh = metersperseconds * 3.6f;
    if (speedSystem == KILOMETERS_PER_HOUR)
    {
        // e.g. car case and for high-speeds: Display rounded to 1 km/h (5% precision at 20 km/h)
        if (kmh >= 20 || drive)
            return [self getFormattedSpeed:roundf(kmh) unit:_unitsKmh valueUnitArray:valueUnitArray];
        
        // for smaller values display 1 decimal digit x.y km/h, (0.5% precision at 20 km/h)
        int kmh10 = roundf(kmh * 10.0f);
        return [self getFormattedLowSpeed:kmh10 / 10.0f unit:_unitsKmh valueUnitArray:valueUnitArray];
    }
    else if (speedSystem == MILES_PER_HOUR)
    {
        float mph = kmh * METERS_IN_KILOMETER / METERS_IN_ONE_MILE;
        if (mph >= 20 || drive)
            return [self getFormattedSpeed:roundf(mph) unit:_unitsMph valueUnitArray:valueUnitArray];
        
        int mph10 = roundf(mph * 10.0f);
        return [self getFormattedLowSpeed:mph10 / 10.0f unit:_unitsMph valueUnitArray:valueUnitArray];
    }
    else if (speedSystem == NAUTICALMILES_PER_HOUR)
    {
        float mph = kmh * METERS_IN_KILOMETER / METERS_IN_ONE_NAUTICALMILE;
        if (mph >= 20 || drive)
            return [self getFormattedSpeed:roundf(mph) unit:_unitsNmh valueUnitArray:valueUnitArray];
        
        int mph10 = roundf(mph * 10.0f);
        return [self getFormattedLowSpeed:mph10 / 10.0f unit:_unitsNmh valueUnitArray:valueUnitArray];
    }
    else if (speedSystem == MINUTES_PER_KILOMETER)
    {
        if (metersperseconds < 0.111111111)
        {
            [valueUnitArray addObject:@"-"];
            [valueUnitArray addObject:_unitsMinKm];
            return [OAUtilities formattedValue:@"-" unit:_unitsMinKm];
        }
        float minPerKm = METERS_IN_KILOMETER / (metersperseconds * 60);
        if (minPerKm >= 10)
        {
            return [self getFormattedSpeed:round(minPerKm) unit:_unitsMinKm valueUnitArray:valueUnitArray];
        }
        else
        {
            int seconds = round(minPerKm * 60);
            NSString *value = [self getFormattedDurationShort:seconds fullForm:NO];
            [valueUnitArray addObject:value];
            [valueUnitArray addObject:_unitsMinKm];
            return [OAUtilities formattedValue:value unit:_unitsMinKm];
        }
    }
    else if (speedSystem == MINUTES_PER_MILE)
    {
        if (metersperseconds < 0.111111111)
        {
            [valueUnitArray addObject:@"-"];
            [valueUnitArray addObject:_unitsMinMi];
            return [OAUtilities formattedValue:@"-" unit:_unitsMinMi];
        }
        float minPerM = (METERS_IN_ONE_MILE) / (metersperseconds * 60);
        if (minPerM >= 10)
        {
            int rounded = round(minPerM);
            return [self getFormattedSpeed:rounded unit:_unitsMinMi valueUnitArray:valueUnitArray];
        }
        else
        {
            int mph10 = round(minPerM * 10.0f);
            return [self getFormattedLowSpeed: mph10/10.0f unit:_unitsMinMi valueUnitArray:valueUnitArray];
        }
    }
    else if (speedSystem == FEET_PER_SECOND)
    {
        float fts = metersperseconds * FEET_IN_ONE_METER;
        if (fts >= 10)
        {
            return [self getFormattedSpeed:fts unit:_unitsfts valueUnitArray:valueUnitArray];
        }
        int fts10 = round(fts * 10.0f);
        return [self getFormattedLowSpeed:fts10 / 10.0f unit:_unitsfts valueUnitArray:valueUnitArray];
    }
    else
    {
        if (metersperseconds >= 10)
        {
            return [self getFormattedSpeed:metersperseconds unit:_unitsmps valueUnitArray:valueUnitArray];
        }
        // for smaller values display 1 decimal digit x.y km/h, (0.5% precision at 20 km/h)
        int kmh10 = round(metersperseconds * 10.0f);
        return [self getFormattedLowSpeed:kmh10 / 10.0f unit:_unitsmps valueUnitArray:valueUnitArray];
    }
}

+ (NSString *)getFormattedSpeed:(float)speed unit:(NSString *)unit valueUnitArray:(NSMutableArray <NSString *>*)valueUnitArray
{
    return [self formatValue:speed unit:unit forceTrailingZeroes:false decimalPlacesNumber:0 valueUnitArray:valueUnitArray];
}

+ (NSString *)getFormattedSpeed:(float) speed unit:(NSString*) unit
{
    return [self formatValue:speed unit:unit forceTrailingZeroes:false decimalPlacesNumber:0];
}

+ (NSString *)getFormattedLowSpeed:(float) speed unit:(NSString*) unit
{
    return [self formatValue:speed unit:unit forceTrailingZeroes:false decimalPlacesNumber:1 valueUnitArray:nil];
}

+ (NSString *)getFormattedLowSpeed:(float)speed unit:(NSString *)unit valueUnitArray:(NSMutableArray <NSString *>*)valueUnitArray
{
    return [self formatValue:speed unit:unit forceTrailingZeroes:false decimalPlacesNumber:1 valueUnitArray:valueUnitArray];
}

+ (NSString *)speedToleranceString:(float)metersperseconds
                       speedSystem:(EOASpeedConstant)speedSystem
                      hasFastSpeed:(BOOL)hasFastSpeed
                    valueUnitArray:(NSMutableArray<NSString *> *)valueUnitArray
{
    FormattedValue *formattedValue = [self formattedSpeedToleranceValue:metersperseconds speedSystem:speedSystem hasFastSpeed:hasFastSpeed];
    [valueUnitArray addObject:formattedValue.value];
    [valueUnitArray addObject:formattedValue.unit];
    return [OAUtilities formattedValue:formattedValue.value unit:formattedValue.unit];
}

+ (FormattedValue *)formattedSpeedToleranceValue:(float)metersperseconds
                                   speedSystem:(EOASpeedConstant)speedSystem
                                  hasFastSpeed:(BOOL)hasFastSpeed
{
    speedSystem = [self speedModeForPaceMode:speedSystem];
    OASpeedToleranceValue *tolerance = [self calculateSpeedTolerance:metersperseconds speedSystem:speedSystem hasFastSpeed:hasFastSpeed];
    NSNumberFormatter *formatter = [NSNumberFormatter speedToleranceFormatterWithDecimalPlaces:tolerance.decimalPlaces];
    NSString *value = [formatter stringFromNumber:@(tolerance.value)];
    NSString *unit = speedSystem == FEET_PER_SECOND ? _unitsfts : [OASpeedConstant toShortString:speedSystem];
    return [[FormattedValue alloc] initWithValueSrc:tolerance.value value:value unit:unit];
}

+ (OASpeedToleranceValue *)calculateSpeedTolerance:(float)metersperseconds
                                     speedSystem:(EOASpeedConstant)speedSystem
                                    hasFastSpeed:(BOOL)hasFastSpeed
{
    float kmh = metersperseconds * 3.6f;
    float speed;
    switch (speedSystem)
    {
        case MILES_PER_HOUR:
            speed = kmh * METERS_IN_KILOMETER / (float)METERS_IN_ONE_MILE;
            break;
        case NAUTICALMILES_PER_HOUR:
            speed = kmh * METERS_IN_KILOMETER / (float)METERS_IN_ONE_NAUTICALMILE;
            break;
        case METERS_PER_SECOND:
            speed = metersperseconds;
            break;
        case FEET_PER_SECOND:
            speed = metersperseconds * FEET_IN_ONE_METER;
            break;
        default:
            speed = kmh;
            break;
    }
    BOOL shouldRoundToInteger = speedSystem == METERS_PER_SECOND || speedSystem == FEET_PER_SECOND
        ? speed >= 10
        : speed >= 20 || hasFastSpeed;
    float roundingMultiplier = shouldRoundToInteger ? 1.f : 10.f;

    float scaledSpeed = speed * roundingMultiplier;
    float lowerInteger = floorf(scaledSpeed);
    float upperInteger = ceilf(scaledSpeed);
    // Choose the nearest integer; on a tie, choose the greater one, as Android Math.round does.
    int roundedSpeed = scaledSpeed - lowerInteger < upperInteger - scaledSpeed ? lowerInteger : upperInteger;
    return [[OASpeedToleranceValue alloc] initWithValue:roundedSpeed / roundingMultiplier decimalPlaces:shouldRoundToInteger ? 0 : 1];
}

+ (EOASpeedConstant)speedModeForPaceMode:(EOASpeedConstant)speedSystem
{
    if (speedSystem == MINUTES_PER_KILOMETER)
        return KILOMETERS_PER_HOUR;
    if (speedSystem == MINUTES_PER_MILE)
        return MILES_PER_HOUR;
    return speedSystem;
}

+ (float)mpSFromFormattedValue:(float)value speedSystem:(EOASpeedConstant)speedSystem
{
    return (value * [self metersInModeUnit:speedSystem] / METERS_IN_KILOMETER) / 3.6f;
}

+ (float)metersInModeUnit:(EOASpeedConstant)speedFormat
{
    float metersInUnit = 0.f;

    switch (speedFormat)
    {
        case MILES_PER_HOUR:
        case MINUTES_PER_MILE:
            metersInUnit = METERS_IN_ONE_MILE;
            break;
        case KILOMETERS_PER_HOUR:
        case MINUTES_PER_KILOMETER:
            metersInUnit = METERS_IN_KILOMETER;
            break;
        case METERS_PER_SECOND:
            metersInUnit = 1.f * kSecondsInHour;
            break;
        case NAUTICALMILES_PER_HOUR:
            metersInUnit = METERS_IN_ONE_NAUTICALMILE;
            break;
        case FEET_PER_SECOND:
            metersInUnit = 1.f * kSecondsInHour / (float)FEET_IN_ONE_METER;
            break;
        default:
            break;
    }
    return metersInUnit;
}

+ (double) calculateRoundedDist:(double)baseMetersDist
{
    OAAppSettings* settings = [OAAppSettings sharedManager];
    EOAMetricsConstant mc = [settings.metricSystem get];
    double mainUnitInMeter = 1;
    double metersInSecondUnit = METERS_IN_KILOMETER;
    if (mc == MILES_AND_FEET)
    {
        mainUnitInMeter = FEET_IN_ONE_METER;
        metersInSecondUnit = METERS_IN_ONE_MILE;
    }
    else if (mc == MILES_AND_METERS)
    {
        mainUnitInMeter = 1;
        metersInSecondUnit = METERS_IN_ONE_MILE;
    }
    else if (mc == NAUTICAL_MILES_AND_METERS)
    {
        mainUnitInMeter = 1;
        metersInSecondUnit = METERS_IN_ONE_NAUTICALMILE;
    }
    else if (mc == NAUTICAL_MILES_AND_FEET)
    {
        mainUnitInMeter = FEET_IN_ONE_METER;
        metersInSecondUnit = METERS_IN_ONE_NAUTICALMILE;
    }
    else if (mc == MILES_AND_YARDS)
    {
        mainUnitInMeter = YARDS_IN_ONE_METER;
        metersInSecondUnit = METERS_IN_ONE_MILE;
    }
    
    // 1, 2, 5, 10, 20, 50, 100, 200, 500, 1000 ...
    int generator = 1;
    int pointer = 1;
    double point = mainUnitInMeter;
    double roundDist = 1;
    while (baseMetersDist * point >= generator)
    {
        roundDist = (generator / point);
        if (pointer++ % 3 == 2)
            generator = generator * 5 / 2;
        else
            generator *= 2;
        
        if (point == mainUnitInMeter && metersInSecondUnit * mainUnitInMeter * 0.9f <= generator)
        {
            point = 1 / metersInSecondUnit;
            generator = 1;
            pointer = 1;
        }
    }
    //Miles exceptions: 2000ft->0.5mi, 1000ft->0.25mi, 1000yd->0.5mi, 500yd->0.25mi, 1000m ->0.5mi, 500m -> 0.25mi
    if (mc == MILES_AND_METERS && roundDist == 1000)
        roundDist = 0.5f * METERS_IN_ONE_MILE;
    else if (mc == MILES_AND_METERS && roundDist == 500)
        roundDist = 0.25f * METERS_IN_ONE_MILE;
    else if (mc == MILES_AND_FEET && roundDist == 2000 / (double) FEET_IN_ONE_METER)
        roundDist = 0.5f * METERS_IN_ONE_MILE;
    else if (mc == MILES_AND_FEET && roundDist == 1000 / (double) FEET_IN_ONE_METER)
        roundDist = 0.25f * METERS_IN_ONE_MILE;
    else if (mc == MILES_AND_YARDS && roundDist == 1000 / (double) YARDS_IN_ONE_METER)
        roundDist = 0.5f * METERS_IN_ONE_MILE;
    else if (mc == MILES_AND_YARDS && roundDist == 500 / (double) YARDS_IN_ONE_METER)
        roundDist = 0.25f * METERS_IN_ONE_MILE;

    return roundDist;
}

+ (NSString *) getFormattedCoordinatesWithLat:(double)lat lon:(double)lon outputFormat:(NSInteger)outputFormat
{
    NSMutableString *result = [NSMutableString new];
    
    if (outputFormat == FORMAT_DEGREES_SHORT)
    {
        [result appendString:[self formatCoordinate:lat outputType:outputFormat]];
        [result appendString:@" "];
        [result appendString:[self formatCoordinate:lon outputType:outputFormat]];
    }
    else if (outputFormat == FORMAT_DEGREES || outputFormat == FORMAT_MINUTES || outputFormat == FORMAT_SECONDS)
    {
        [result appendString:kLTRMark];
        [result appendString:[self formatCoordinate:lat outputType:outputFormat]];
        [result appendString:@" "];
        [result appendString:lat > 0 ? NORTH : SOUTH];
        [result appendString:@", "];
        [result appendString:[self formatCoordinate:lon outputType:outputFormat]];
        [result appendString:@" "];
        [result appendString:lon > 0 ? EAST : WEST];
        [result appendString:kLTRMark];
    }
    else if (outputFormat == FORMAT_UTM)
    {
        NSString *r = [OALocationConvert getUTMCoordinateString:lat lon:lon];
        if (!r)
            r = @"0, 0";
        [result appendString:r];
    }
    else if (outputFormat == FORMAT_OLC)
    {
        NSString *r = [OALocationConvert getLocationOlcName:lat lon:lon];
        if (!r)
            r = @"0, 0";
        [result appendString:r];
    }
    else if (outputFormat == FORMAT_MGRS)
    {
        NSString *r = [OALocationConvert getMgrsCoordinateString:lat lon:lon];
        if (!r)
            r = @"0, 0";
        [result appendString:r];
    }
    else if (outputFormat == SWISS_GRID_FORMAT)
    {
        [result appendString:[CoordinateGridFormatting formatSwissGridLV03WithLat:lat lon:lon]];
        [result insertString:kLTRMark atIndex:0];
    }
    else if (outputFormat == SWISS_GRID_PLUS_FORMAT)
    {
        [result appendString:[CoordinateGridFormatting formatSwissGridLV95WithLat:lat lon:lon]];
        [result insertString:kLTRMark atIndex:0];
    }
    else if (outputFormat == MAIDENHEAD_FORMAT)
    {
        [result appendString:[CoordinateGridFormatting formatMaidenheadWithLat:lat lon:lon]];
        [result insertString:kLTRMark atIndex:0];
    }

    return [NSString stringWithString:result];
}

+ (NSString *) formatCoordinate:(double)coordinate outputType:(NSInteger)outputType
{
    if (coordinate < -180.0 || coordinate > 180.0 || isnan(coordinate))
    {
        return @"Error. Wrong coordinates data!";
    }
    if ((outputType != FORMAT_DEGREES) && (outputType != FORMAT_MINUTES) && (outputType != FORMAT_SECONDS) && (outputType != FORMAT_DEGREES_SHORT))
    {
        return @"Unknown Output Format!";
    }
    
    NSNumberFormatter *degDf = [[NSNumberFormatter alloc] init];
    [degDf setLocale:[NSLocale localeWithLocaleIdentifier:@"en-US"]];
    [degDf setPositiveFormat:@"##0.00000"];
    NSNumberFormatter *minDf = [[NSNumberFormatter alloc] init];
    [minDf setLocale:[NSLocale localeWithLocaleIdentifier:@"en-US"]];
    [minDf setPositiveFormat:@"00.000"];
    NSNumberFormatter *secDf = [[NSNumberFormatter alloc] init];
    [secDf setLocale:[NSLocale localeWithLocaleIdentifier:@"en-US"]];
    [secDf setPositiveFormat:@"00.0"];
    
    NSMutableString *result = [NSMutableString new];
    
    if (coordinate < 0)
    {
        if (outputType == FORMAT_DEGREES_SHORT)
        {
            [result appendString:@"-"];
        }
        coordinate = -coordinate;
    }
    
    if (outputType == FORMAT_DEGREES_SHORT)
    {
        [result appendString:[degDf stringFromNumber:@(coordinate)]];
    }
    else if (outputType == FORMAT_DEGREES)
    {
        [result appendString:[degDf stringFromNumber:@(coordinate)]];
        [result appendString:DELIMITER_DEGREES];
    }
    else if (outputType == FORMAT_MINUTES)
    {
        double processedCoordinate = [self formatCoordinate:coordinate text:result delimiter:DELIMITER_DEGREES];
        [result appendString:[minDf stringFromNumber:@(processedCoordinate)]];
        [result appendString:DELIMITER_MINUTES];
    }
    else
    {
        double processedCoordinate = [self formatCoordinate:coordinate text:result delimiter:DELIMITER_DEGREES];
        double postprocessedCoordinate = [self formatCoordinate:processedCoordinate text:result delimiter:DELIMITER_MINUTES];
        [result appendString:[secDf stringFromNumber:@(postprocessedCoordinate)]];
        [result appendString:DELIMITER_SECONDS];
    }
    return [NSString stringWithString:result];
}

+ (double) formatCoordinate:(double)coordinate text:(NSMutableString *)text delimiter:(NSString *)delimiter
{
    int deg = (int) floor(coordinate);
    if (deg < 10)
        [text appendString:@"0"];
    [text appendString:[NSString stringWithFormat:@"%d", deg]];
    [text appendString:delimiter];
    coordinate -= deg;
    coordinate *= 60.0;
    return coordinate;
}

+ (NSString *) getFormattedDistanceInterval:(double)interval withParams:(OsmAndFormatterParams *)params
{
    double roundedDist = [self.class calculateRoundedDist:interval];
    return [self.class getFormattedDistance:(float) roundedDist withParams:params];
}

+ (NSString *) getFormattedOsmTagValue:(NSString *)tagValue
{
    if ([tagValue rangeOfCharacterFromSet: [ [NSCharacterSet characterSetWithCharactersInString:@"0123456789.-"] invertedSet] ].location == NSNotFound)
    {
        NSNumberFormatter *numberFormatter = [[NSNumberFormatter alloc] init];
        [numberFormatter setFormatterBehavior:NSNumberFormatterBehavior10_4];
        [numberFormatter setNumberStyle:NSNumberFormatterDecimalStyle];
        [numberFormatter setGroupingSeparator:@"\u00a0"];
        NSNumber *numberValue = [NSNumber numberWithDouble:[tagValue doubleValue]];
        if (numberValue && numberValue.doubleValue != 0)
            return [numberFormatter stringFromNumber:numberValue];
    }
    return tagValue;
}

+ (NSString *) getFormattedDurationShort:(NSTimeInterval)seconds fullForm:(BOOL) fullForm
{
    NSString *sec = [NSString stringWithFormat:@"%02ld", (long)seconds % 60];
    
    long minutes = seconds / 60;
      if (!fullForm && minutes < 60) {
          return [NSString stringWithFormat:@"%ld:%@", minutes, sec];
      } else {
          NSString *min = [NSString stringWithFormat:@"%02ld", minutes % 60];
          long hours = minutes / 60;
          return [NSString stringWithFormat:@"%ld:%@:%@", hours, min, sec];
      }
}

+ (NSString *)getFormattedDuration:(NSTimeInterval)seconds
{
    NSInteger secondsInt = (NSInteger) seconds;
    NSInteger hours = secondsInt / (60 * 60);
    NSInteger minutes = (secondsInt / 60) % 60;
    
    NSString *minFormat = OALocalizedString(@"int_min");
    if (hours > 0)
    {
        NSString *durationString = [NSString stringWithFormat:@"%ld %@", hours, OALocalizedString(@"int_hour")];
        if (minutes > 0)
            durationString = [durationString stringByAppendingFormat:@" %ld %@", minutes, minFormat];
        return durationString;
    }
    else if (minutes > 0)
    {
        return [NSString stringWithFormat:@"%ld %@", minutes, minFormat];
    }
    else
    {
        return [NSString stringWithFormat:@"<1 %@", minFormat];
    }
}

+ (NSString *)getFormattedFuelCapacity:(EOAVolumeConstant)volumeUnit mode:(OAApplicationMode *)mode value:(double)value
{
    OAAppSettings* settings = [OAAppSettings sharedManager];
    
    if (value == 0.0f)
        return OALocalizedString(@"shared_string_none");
    else
    {
        NSString *textValue;
        NSString *textUnit;
        NSNumberFormatter *formatter = [[NSNumberFormatter alloc] init];
        [formatter setLocale:[NSLocale localeWithLocaleIdentifier:@"en-US"]];
        [formatter setNumberStyle:NSNumberFormatterDecimalStyle];
        formatter.minimumIntegerDigits = 1;
        formatter.minimumFractionDigits = 0;
        formatter.maximumFractionDigits = 2;
        
        textValue = [formatter stringFromNumber:@(value)];
        textUnit = [OAVolumeConstant getUnitSymbol:[settings.volumeUnits get:mode]];
        
        return [NSString stringWithFormat:@"%@ %@", textValue, textUnit];
    }
}

+ (double)readSavedFuelTankCapacity:(EOAVolumeConstant)volumeUnit mode:(OAApplicationMode *)mode value:(double)value
{
    if (value == 0.0f)
        return value;
    
    if (volumeUnit == US_GALLONS)
    {
        return value / US_GALLONS_IN_LITER;
    }
    else if (volumeUnit == IMPERIAL_GALLONS)
    {
        return value / IMPERIAL_GALLONS_IN_LITER;
    }
    else
    {
        return value;
    }
}

+ (double)prepareFuelTankCapacityToSave:(EOAVolumeConstant)volumeUnit value:(double)value
{
    double preparedValueToSave = 0;
    if (value != 0.0f)
    {
        if (volumeUnit == US_GALLONS)
        {
            preparedValueToSave = value * US_GALLONS_IN_LITER;
        }
        else if (volumeUnit == IMPERIAL_GALLONS)
        {
            preparedValueToSave = value * IMPERIAL_GALLONS_IN_LITER;
        }
        else
        {
            preparedValueToSave = value;
        }
    }
    return preparedValueToSave;
}

+ (float)convertLiterToVolumeUnitWithVolumeUnit:(EOAVolumeConstant)volumeUnit value:(float)value
{
    switch (volumeUnit) {
        case US_GALLONS:
            return value / (float)US_GALLONS_IN_LITER;
        case IMPERIAL_GALLONS:
            return value / (float)IMPERIAL_GALLONS_IN_LITER;
        case LITRES:
        default:
            return value;
    }
}

+ (NSArray<NSNumber *> *)generate10BaseRoundingBoundsWithMax:(int)max multCoef:(int)multCoef
{
    int basenum = 1;
    int mult = 1;
    int num = basenum * mult;
    int ind = 0;
    NSMutableArray<NSNumber *> *bounds = [NSMutableArray array];
    
    while (num < max)
    {
        ind++;
        if (ind % 3 == 1)
        {
            mult = 2;
        }
        else if (ind % 3 == 2)
        {
            mult = 5;
        }
        else
        {
            basenum *= 10;
            mult = 1;
        }
        
        if (ind > 1)
        {
            int bound = num * multCoef;
            while (bound % (basenum * mult) != 0 && bound > basenum * mult)
            {
                bound += num;
            }
            
            [bounds addObject:@(bound)];
        }
        
        num = basenum * mult;
        [bounds addObject:@(num)];
    }
    
    NSMutableArray<NSNumber *> *reversedBounds = [[NSMutableArray alloc] initWithCapacity:[bounds count]];
    for (NSNumber *bound in [bounds reverseObjectEnumerator])
    {
        [reversedBounds addObject:bound];
    }
    
    return reversedBounds;
}

+ (int)lowerTo10BaseRoundingBounds:(int)num withRoundRange:(NSArray<NSNumber *> *)roundRange
{
    int k = 1;
    while (k < [roundRange count] && ([roundRange[k] intValue] > num || [roundRange[k - 1] intValue] > num))
    {
        k += 2;
    }

    if (k < [roundRange count])
        return (num / [roundRange[k - 1] intValue]) * [roundRange[k - 1] intValue];
    
    return num;
}

+ (NSTimeInterval) getStartOfDayForTime:(NSTimeInterval)timestamp
{
    NSCalendar *calendar = [NSCalendar currentCalendar];
    NSDateComponents *components = [calendar components:(NSCalendarUnitEra | NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay) fromDate:[NSDate dateWithTimeIntervalSince1970:timestamp]];
    [components setHour:0];
    [components setMinute:0];
    [components setSecond:0];
    [components setNanosecond:0];
    NSDate *formattedDate = [calendar dateFromComponents:components];
    return [formattedDate timeIntervalSince1970];
}

+ (NSTimeInterval) getStartOfToday
{
    return [self.class getStartOfDayForTime:[[NSDate now] timeIntervalSince1970]];
}

@end
