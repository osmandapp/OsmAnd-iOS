//
//  SunDayEvents.swift
//  OsmAnd Maps
//
//  Copyright © 2026 OsmAnd. All rights reserved.
//

import Foundation

enum SunSkyPhase: Int, CaseIterable {
    case night
    case astronomicalTwilight
    case nauticalTwilight
    case civilTwilight
    case day
}

struct SunSkySegment: Equatable {
    let start: Date
    let end: Date
    let phase: SunSkyPhase
}

@objcMembers
final class SunDayEvents: NSObject {

    private struct Crossing {
        let dawn: Date?
        let dusk: Date?
        let isSunAboveAllDay: Bool
        let isSunBelowAllDay: Bool
        let dawns: [Date]
        let dusks: [Date]
        let sunAboveIntervals: [DateInterval]
    }

    let dayStart: Date
    let dayEnd: Date
    let solarNoon: Date?
    let solarNoons: [Date]
    let dayLength: TimeInterval

    var dayStartHour: Int {
        calendar.component(.hour, from: dayStart)
    }

    private let crossings: [TwilightMode: Crossing]
    private let calendar: Calendar

    init(latitude: Double, longitude: Double, date: Date, timeZone: TimeZone) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let dayStart = calendar.startOfDay(for: date)
        let nextDay = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(24 * 60 * 60)
        let dayEnd = calendar.startOfDay(for: nextDay)
        let dayNoon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: dayStart) ?? date
        let normalizedLongitude = longitude < 0 ? 360 + longitude : longitude

        var crossings = [TwilightMode: Crossing]()
        var solarNoons = [Date]()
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
                                       isSunBelowAllDay: calculation.isSunDownAllDay(),
                                       dawns: calculation.sunrises(),
                                       dusks: calculation.sunsets(),
                                       sunAboveIntervals: calculation.daylightIntervals())
            if mode == .sunriseSunset {
                solarNoons = calculation.solarNoons()
                dayLength = calculation.daylightDuration()
            }
        }

        self.dayStart = dayStart
        self.dayEnd = dayEnd
        self.solarNoon = solarNoons.first
        self.solarNoons = solarNoons
        self.crossings = crossings
        self.calendar = calendar
        self.dayLength = dayLength
        super.init()
    }

    func dawn(_ mode: TwilightMode) -> Date? {
        crossings[mode]?.dawn
    }

    func dusk(_ mode: TwilightMode) -> Date? {
        crossings[mode]?.dusk
    }

    func dawns(_ mode: TwilightMode) -> [Date] {
        crossings[mode]?.dawns ?? []
    }

    func dusks(_ mode: TwilightMode) -> [Date] {
        crossings[mode]?.dusks ?? []
    }

    func sunAboveIntervals(_ mode: TwilightMode) -> [DateInterval] {
        crossings[mode]?.sunAboveIntervals ?? []
    }

    func isSunAboveAllDay(_ mode: TwilightMode) -> Bool {
        crossings[mode]?.isSunAboveAllDay ?? false
    }

    func isSunBelowAllDay(_ mode: TwilightMode) -> Bool {
        crossings[mode]?.isSunBelowAllDay ?? false
    }

    func skySegments() -> [SunSkySegment] {
        let intervals = TwilightMode.allCases.map { sunAboveIntervals($0) }
        let boundaries = Set(intervals.joined().flatMap { [$0.start, $0.end] } + [dayStart, dayEnd])
            .filter { $0 >= dayStart && $0 <= dayEnd }
            .sorted()
        var segments = [SunSkySegment]()
        for (start, end) in zip(boundaries, boundaries.dropFirst()) {
            let middle = start.addingTimeInterval(end.timeIntervalSince(start) / 2)
            let level = intervals.filter { $0.contains { $0.contains(middle) } }.count
            let phase = SunSkyPhase(rawValue: level) ?? .day
            if let last = segments.last, last.phase == phase {
                segments[segments.count - 1] = SunSkySegment(start: last.start, end: end, phase: phase)
            } else {
                segments.append(SunSkySegment(start: start, end: end, phase: phase))
            }
        }
        return segments
    }

    func position(of date: Date) -> Double {
        let length = dayEnd.timeIntervalSince(dayStart)
        guard length > 0 else { return 0 }
        return min(max(date.timeIntervalSince(dayStart) / length, 0), 1)
    }

    func position(ofHour hour: Int) -> Double {
        if hour <= 0 {
            return 0
        }
        if hour >= 24 {
            return 1
        }
        guard let date = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: dayStart) else { return Double(hour) / 24 }
        return position(of: date)
    }
}
