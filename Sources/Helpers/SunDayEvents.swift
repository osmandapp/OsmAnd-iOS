//
//  SunDayEvents.swift
//  OsmAnd Maps
//
//  Copyright © 2026 OsmAnd. All rights reserved.
//

import Foundation

@objcMembers
final class SunDayEvents: NSObject {

    private struct Crossing {
        let dawn: Date?
        let dusk: Date?
        let isSunAboveAllDay: Bool
        let isSunBelowAllDay: Bool
    }

    let dayStart: Date
    let dayEnd: Date
    let solarNoon: Date?
    let dayLength: TimeInterval

    private let crossings: [TwilightMode: Crossing]

    init(latitude: Double, longitude: Double, date: Date, timeZone: TimeZone) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let dayStart = calendar.startOfDay(for: date)
        let nextDay = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(24 * 60 * 60)
        let dayEnd = calendar.startOfDay(for: nextDay)
        let dayNoon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: dayStart) ?? date
        let normalizedLongitude = longitude < 0 ? 360 + longitude : longitude

        var crossings = [TwilightMode: Crossing]()
        var solarNoon: Date?
        var dayLength: TimeInterval = 0
        for mode in TwilightMode.allCases {
            let calculation = SunriseSunset(latitude: latitude,
                                            longitude: normalizedLongitude,
                                            dateInputIn: dayNoon,
                                            tzIn: timeZone,
                                            zenith: mode.zenith)
            crossings[mode] = Crossing(dawn: calculation.getSunrise(),
                                       dusk: calculation.getSunset(),
                                       isSunAboveAllDay: calculation.isSunUpAllDay(),
                                       isSunBelowAllDay: calculation.isSunDownAllDay())
            if mode == .sunriseSunset {
                solarNoon = calculation.solarNoon()
                dayLength = calculation.daylightDuration()
            }
        }

        self.dayStart = dayStart
        self.dayEnd = dayEnd
        self.solarNoon = solarNoon
        self.crossings = crossings
        self.dayLength = dayLength
        super.init()
    }

    func dawn(_ mode: TwilightMode) -> Date? {
        crossings[mode]?.dawn
    }

    func dusk(_ mode: TwilightMode) -> Date? {
        crossings[mode]?.dusk
    }

    func isSunAboveAllDay(_ mode: TwilightMode) -> Bool {
        crossings[mode]?.isSunAboveAllDay ?? false
    }

    func isSunBelowAllDay(_ mode: TwilightMode) -> Bool {
        crossings[mode]?.isSunBelowAllDay ?? false
    }
}
