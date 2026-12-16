//
//  OAWeatherTimeSegmentedSlider.m
//  OsmAnd Maps
//
//  Created by Max Kojin on 13/08/24.
//  Copyright © 2024 OsmAnd. All rights reserved.
//

#import "OAWeatherTimeSegmentedSlider.h"
#import "OARootViewController.h"
#import "OAMapViewController.h"
#import "OAMapPanelViewController.h"
#import "OAMapLayers.h"
#import "OAWeatherToolbarHandlers.h"

static const double kForecastStepDuration = 2.5; // 2.5 minutes step
static const int kForecastStepsPerHour = 60.0 / kForecastStepDuration; // 24 steps in hour

@implementation OAWeatherTimeSegmentedSlider
{
    NSCalendar *_currentTimezoneCalendar;
    NSArray<NSDate *> *_timeValues;
    NSArray<NSNumber *> *_markIndices;
    NSArray<NSString *> *_markTitles;
}

+ (int) getForecastStepsPerHour
{
    return kForecastStepsPerHour;
}

- (void) commonInit
{
    _currentTimezoneCalendar = NSCalendar.autoupdatingCurrentCalendar;
    _currentTimezoneCalendar.timeZone = [NSTimeZone timeZoneWithAbbreviation:@"GMT"];
    
    [self clearTouchEventsUpInsideUpOutside];
    [self setUsingExtraThumbInset:YES];
}

- (void)updateTimeValues:(NSDate *)date currentDate:(NSDate *)now forecastStartHour:(NSInteger)hour
{
    NSCalendar *calendar = NSCalendar.autoupdatingCurrentCalendar;
    NSDateComponents *dayComponents = [_currentTimezoneCalendar components:NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay fromDate:date];
    NSDate *startOfDay;
    NSTimeInterval duration;
    [calendar rangeOfUnit:NSCalendarUnitDay startDate:&startOfDay interval:&duration forDate:[calendar dateFromComponents:dayComponents]];
    BOOL today = now != nil;
    self.maximumForCurrentMark = duration;
    self.currentMarkX = today ? MAX(0, MIN([now timeIntervalSinceDate:startOfDay], duration)) : -1;
    NSMutableArray<NSDate *> *timeValues = [NSMutableArray array];
    NSMutableArray<NSNumber *> *markIndices = [NSMutableArray array];
    NSMutableArray<NSString *> *markTitles = [NSMutableArray array];
    NSInteger lastTitledHour = -1;
    for (NSInteger step = 0; ; step++)
    {
        NSTimeInterval offset = MIN(round(step * kForecastStepDuration) * 60, duration);
        NSDate *time = [startOfDay dateByAddingTimeInterval:offset];
        [timeValues addObject:time];
        NSDateComponents *clock = [calendar components:NSCalendarUnitHour | NSCalendarUnitMinute fromDate:time];
        BOOL showTitle = step == 0 || offset == duration || (clock.minute == 0 && clock.hour % 3 == 0 && clock.hour != lastTitledHour);
        if (showTitle || (today && clock.minute == 0))
        {
            NSString *title = showTitle ? [NSString stringWithFormat:@"%02ld", (long)clock.hour] : @"";
            [markIndices addObject:@(step)];
            [markTitles addObject:title];
            if (showTitle)
                lastTitledHour = clock.hour;
        }
        if (offset == duration)
            break;
    }

    _timeValues = timeValues;
    _markIndices = markIndices;
    _markTitles = markTitles;
    self.stepsAmountWithoutDrawMark = timeValues.count;
    [self setNumberOfMarks:markIndices.count];
    NSDate *selection;
    if (today)
    {
        [calendar rangeOfUnit:NSCalendarUnitHour startDate:&selection interval:NULL forDate:now];
        NSDate *clockChange = [calendar.timeZone nextDaylightSavingTimeTransitionAfterDate:selection];
        if (clockChange && [clockChange compare:now] != NSOrderedDescending)
            selection = clockChange;
    }
    else
    {
        selection = [calendar dateBySettingHour:hour minute:0 second:0 ofDate:startOfDay options:0];
    }

    NSInteger lastIndex = self.stepsAmountWithoutDrawMark - 1;
    NSInteger index = lround([selection timeIntervalSinceDate:startOfDay] / (kForecastStepDuration * 60));
    self.value = (CGFloat)MAX(0, MIN(index, lastIndex)) / lastIndex;
    [self setNeedsLayout];
}


- (NSArray<NSDate *> *) getTimeValues
{
    return _timeValues;
}

- (NSInteger)getTimeValuesCount
{
    return _timeValues.count;
}

- (NSDate *)getSelectedDate
{
    return _timeValues[[self getIndexForOptionStepsAmountWithoutDrawMark]];
}

- (NSInteger) getIndexForOptionStepsAmountWithoutDrawMark
{
    return lround(self.value * MAX(0, self.stepsAmountWithoutDrawMark - 1));
}

- (NSDate *) getSelectedGMTDate
{
    return [OARootViewController instance].mapPanel.mapViewController.mapLayers.weatherDate;
}

- (NSInteger) getSelectedDateIndex
{
    NSInteger day = [_currentTimezoneCalendar components:NSCalendarUnitDay fromDate:[self getSelectedGMTDate]].day;
    NSArray<NSDictionary *> *datesData = [_datesHandler getData];
    for (NSInteger i = 0; i < datesData.count; i++)
    {
        NSDate *itemDate = datesData[i][@"value"];
        NSInteger itemDay = [_currentTimezoneCalendar components:NSCalendarUnitDay fromDate:itemDate].day;
        if (day == itemDay)
            return i;
    }

    return 0;
}

- (NSString *)customMarkAtIndex:(NSInteger)index value:(CGFloat *)value
{
    if (value && _markIndices)
        *value = _markIndices[index].doubleValue / (self.stepsAmountWithoutDrawMark - 1);

    return _markTitles[index];
}

- (NSString *) getSelectingMarkTitleTextAtIndex:(NSInteger)index
{
    if (index < 0 || index >= _timeValues.count)
    {
        return @"00:00";
    }

    NSDateComponents *timeComponents = [NSCalendar.autoupdatingCurrentCalendar components:NSCalendarUnitHour | NSCalendarUnitMinute fromDate:_timeValues[index]];
    NSInteger hours = timeComponents.hour;
    NSInteger minutes = timeComponents.minute; // 0, 3, 5, 8, 10, 13, 15 ...
    NSString *hourString = [NSString stringWithFormat:@"%02ld", (long)hours];
    NSString *minuteString = [NSString stringWithFormat:@"%02ld", minutes];
    return [NSString stringWithFormat:@"%@:%@", hourString, minuteString];
}

@end
