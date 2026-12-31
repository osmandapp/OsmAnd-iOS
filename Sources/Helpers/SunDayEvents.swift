//
//  SunDayEvents.swift
//  OsmAnd Maps
//
//  Copyright © 2026 OsmAnd. All rights reserved.
//

import Foundation
import OsmAndShared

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

    let dayStart: Date
    let dayEnd: Date

    var dayStartHour: Int {
        calendar.component(.hour, from: dayStart)
    }

    var solarNoons: [Date] {
        dates(events.solarNoons)
    }

    var dayLength: TimeInterval {
        TimeInterval(events.dayLength) / 1000
    }

    private let events: DailySunEvents
    private let calendar: Calendar

    init(latitude: Double, longitude: Double, date: Date, timeZone: TimeZone) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let dayStart = calendar.startOfDay(for: date)
        let nextDay = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(24 * 60 * 60)
        let dayEnd = calendar.startOfDay(for: nextDay)

        self.dayStart = dayStart
        self.dayEnd = dayEnd
        self.calendar = calendar
        self.events = SunEventsCalculator(latitude: latitude, longitude: longitude)
            .getDailyEvents(dayStart: Int64(dayStart.timeIntervalSince1970 * 1000), dayEnd: Int64(dayEnd.timeIntervalSince1970 * 1000))
        super.init()
    }

    func dawns(_ mode: TwilightMode) -> [Date] {
        dates(events.getDawns(twilight: mode.sunTwilight))
    }

    func dusks(_ mode: TwilightMode) -> [Date] {
        dates(events.getDusks(twilight: mode.sunTwilight))
    }

    func skySegments() -> [SunSkySegment] {
        events.skySegments.map {
            SunSkySegment(start: date($0.start), end: date($0.end), phase: SunSkyPhase(rawValue: Int($0.phase.ordinal)) ?? .day)
        }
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

    private func dates(_ times: [KotlinLong]) -> [Date] {
        times.map { date($0.int64Value) }
    }

    private func date(_ time: Int64) -> Date {
        Date(timeIntervalSince1970: TimeInterval(time) / 1000)
    }
}
