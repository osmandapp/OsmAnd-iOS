// Copyright © 2026 OsmAnd. All rights reserved.

import XCTest
@testable import OsmAnd_Maps

final class SunDayEventsTests: XCTestCase {

    private struct Place {
        let latitude: Double
        let longitude: Double
        let timeZone: TimeZone

        init(latitude: Double, longitude: Double, timeZoneId: String) {
            self.latitude = latitude
            self.longitude = longitude
            self.timeZone = TimeZone(identifier: timeZoneId) ?? .current
        }
    }

    private let kyiv = Place(latitude: 50.4501, longitude: 30.5234, timeZoneId: "Europe/Kyiv")
    private let tromso = Place(latitude: 69.6492, longitude: 18.9553, timeZoneId: "Europe/Oslo")
    private let newYork = Place(latitude: 40.7128, longitude: -74.0060, timeZoneId: "America/New_York")
    private let santiago = Place(latitude: -33.4489, longitude: -70.6693, timeZoneId: "America/Santiago")
    private let pacificInNewYorkTime = Place(latitude: 0, longitude: -165, timeZoneId: "America/New_York")
    private let solarMidnightInNewYorkTime = Place(latitude: 0, longitude: 111, timeZoneId: "America/New_York")
    private let sunsetAtMidnight = Place(latitude: 0, longitude: -92.54, timeZoneId: "UTC")

    func testKyivTimesMatchReference() throws {
        let events = try makeEvents(kyiv, day: "2026-10-09")

        XCTAssertEqual(times(events.dawns(.astronomical), kyiv), ["05:21"])
        XCTAssertEqual(times(events.dawns(.nautical), kyiv), ["06:00"])
        XCTAssertEqual(times(events.dawns(.civil), kyiv), ["06:37"])
        XCTAssertEqual(times(events.dawns(.sunriseSunset), kyiv), ["07:10"])
        XCTAssertEqual(times(events.solarNoons, kyiv), ["12:45"])
        XCTAssertEqual(times(events.dusks(.sunriseSunset), kyiv), ["18:19"])
        XCTAssertEqual(times(events.dusks(.civil), kyiv), ["18:51"])
        XCTAssertEqual(times(events.dusks(.nautical), kyiv), ["19:29"])
        XCTAssertEqual(times(events.dusks(.astronomical), kyiv), ["20:07"])
    }

    func testDayLengthIsRoundedToMinutes() throws {
        let events = try makeEvents(kyiv, day: "2026-10-09")
        let data = OATableDataModel()

        SunDayTodaySection.addSection(to: data, events: events, twilight: TwilightMode.sunriseSunset.rawValue)

        let value = try XCTUnwrap(row(titled: localizedString("map_widget_day_length"), in: data)?.string(forKey: SunDayTodaySection.valueKey))
        XCTAssertTrue(value.contains("11:09"), value)
    }

    func testDayWithoutMidnightEndsAtNextMidnight() throws {
        let events = try makeEvents(santiago, day: "2026-09-06")

        XCTAssertEqual(dateTime(events.dayStart, santiago), "2026-09-06 01:00")
        XCTAssertEqual(dateTime(events.dayEnd, santiago), "2026-09-07 00:00")
        XCTAssertEqual(events.dayEnd.timeIntervalSince(events.dayStart), 23 * 60 * 60)
    }

    func testTwilightWrapperFallsBackToSunriseForUnknownValue() {
        XCTAssertEqual(TwilightModeWrapper.dawnTitle(forValue: 99), TwilightMode.sunriseSunset.dawnTitle)
        XCTAssertEqual(TwilightModeWrapper.duskTitle(forValue: -1), TwilightMode.sunriseSunset.duskTitle)
        XCTAssertEqual(TwilightModeWrapper.duskTitle(forValue: TwilightMode.astronomical.rawValue), TwilightMode.astronomical.duskTitle)
    }

    func testSkySegmentsFollowTwilightOnOrdinaryDay() throws {
        let events = try makeEvents(kyiv, day: "2026-10-09")
        let segments = events.skySegments()
        let crossings = TwilightMode.allCases.flatMap { events.dawns($0) + events.dusks($0) }.sorted()

        XCTAssertEqual(segments.map(\.phase), [.night, .astronomicalTwilight, .nauticalTwilight, .civilTwilight, .day,
                                               .civilTwilight, .nauticalTwilight, .astronomicalTwilight, .night])
        XCTAssertEqual(segments.dropFirst().map(\.start), crossings)
        assertSegmentsCoverDay(segments, events)
    }

    func testSkySegmentsArePolarDayWholeDay() throws {
        let events = try makeEvents(tromso, day: "2026-06-21")

        XCTAssertEqual(events.skySegments(), [SunSkySegment(start: events.dayStart, end: events.dayEnd, phase: .day)])
    }

    func testPositionIsFractionOfDay() throws {
        let events = try makeEvents(kyiv, day: "2026-10-09")

        XCTAssertEqual(events.position(of: events.dayStart), 0)
        XCTAssertEqual(events.position(of: events.dayEnd), 1)
        XCTAssertEqual(events.position(of: events.dayStart.addingTimeInterval(6 * 60 * 60)), 0.25, accuracy: 1e-9)
        XCTAssertEqual(events.position(of: events.dayStart.addingTimeInterval(-60)), 0)
        XCTAssertEqual(events.position(of: events.dayEnd.addingTimeInterval(60)), 1)
    }

    func testHourPositionsFollowDaylightSavingDay() throws {
        let springDay = try makeEvents(newYork, day: "2026-03-08")
        let autumnDay = try makeEvents(newYork, day: "2026-11-01")

        XCTAssertEqual(springDay.position(ofHour: 0), 0)
        XCTAssertEqual(springDay.position(ofHour: 6), 5.0 / 23, accuracy: 1e-9)
        XCTAssertEqual(springDay.position(ofHour: 12), 11.0 / 23, accuracy: 1e-9)
        XCTAssertEqual(springDay.position(ofHour: 18), 17.0 / 23, accuracy: 1e-9)
        XCTAssertEqual(springDay.position(ofHour: 24), 1)
        XCTAssertEqual(autumnDay.position(ofHour: 6), 7.0 / 25, accuracy: 1e-9)
        XCTAssertEqual(autumnDay.position(ofHour: 18), 19.0 / 25, accuracy: 1e-9)
    }

    func testTodaySectionListsBothSunsets() throws {
        let events = try makeEvents(pacificInNewYorkTime, day: "2026-11-01")
        let data = OATableDataModel()

        SunDayTodaySection.addSection(to: data, events: events, twilight: TwilightMode.sunriseSunset.rawValue)

        let sunsetRow = try XCTUnwrap(row(titled: TwilightMode.sunriseSunset.duskTitle, in: data))
        let expected = events.dusks(.sunriseSunset).map { SunDayTodaySection.timeString($0) }.joined(separator: ", ")
        XCTAssertEqual(events.dusks(.sunriseSunset).count, 2)
        XCTAssertEqual(sunsetRow.string(forKey: SunDayTodaySection.valueKey), expected)
        XCTAssertTrue(sunsetRow.bool(forKey: SunDayTodaySection.selectedKey))
    }

    func testTodayTimeStrings() throws {
        let morning = try XCTUnwrap(date("2026-10-09", kyiv))
        let localFormatter = DateFormatter()
        localFormatter.dateFormat = "HH:mm"
        let morningTime = localFormatter.string(from: morning)

        XCTAssertEqual(SunDayTodaySection.timeString(nil), "—")
        XCTAssertEqual(SunDayTodaySection.timeString(morning), morningTime)
    }

    func testDayStartHourLabelsDayWithoutMidnight() throws {
        let santiagoDay = try makeEvents(santiago, day: "2026-09-06")
        let kyivDay = try makeEvents(kyiv, day: "2026-10-09")

        XCTAssertEqual(santiagoDay.dayStartHour, 1)
        XCTAssertEqual(santiagoDay.position(ofHour: 6), 5.0 / 23, accuracy: 1e-9)
        XCTAssertEqual(kyivDay.dayStartHour, 0)
    }

    func testTwilightTimesShowEveryLightInterval() throws {
        let kyivDay = try makeEvents(kyiv, day: "2026-10-09")
        let twoSunsets = try makeEvents(pacificInNewYorkTime, day: "2026-11-01")
        let polarNight = try makeEvents(tromso, day: "2026-12-21")
        let polarDay = try makeEvents(tromso, day: "2026-06-21")
        let civil = TwilightMode.civil.rawValue
        let sunrise = TwilightMode.sunriseSunset.rawValue
        let dusks = twoSunsets.dusks(.sunriseSunset)

        XCTAssertEqual(SunDayTodaySection.twilightTimesString(kyivDay, twilight: civil),
                       "\(SunDayTodaySection.timeString(kyivDay.dawns(.civil).first)) – \(SunDayTodaySection.timeString(kyivDay.dusks(.civil).first))")
        XCTAssertEqual(dusks.count, 2)
        XCTAssertEqual(SunDayTodaySection.twilightTimesString(twoSunsets, twilight: sunrise),
                       "— – \(SunDayTodaySection.timeString(dusks.first)), "
                       + "\(SunDayTodaySection.timeString(twoSunsets.dawns(.sunriseSunset).first)) – \(SunDayTodaySection.timeString(dusks.last))")
        XCTAssertEqual(SunDayTodaySection.twilightTimesString(polarNight, twilight: sunrise), "—")
        XCTAssertEqual(SunDayTodaySection.twilightTimesString(polarDay, twilight: sunrise), "—")
        XCTAssertEqual(SunDayTodaySection.twilightTimesString(polarNight, twilight: 99), "—")
    }

    func testTwilightTimesKeepSunsetAtMidnight() throws {
        let events = try makeEvents(sunsetAtMidnight, day: "2026-10-09")
        let dusk = try XCTUnwrap(events.dusks(.sunriseSunset).first)
        let dawn = try XCTUnwrap(events.dawns(.sunriseSunset).first)

        XCTAssertEqual(times([dusk], sunsetAtMidnight), ["00:00"])
        XCTAssertEqual(events.dusks(.sunriseSunset).count, 1)
        XCTAssertEqual(events.dawns(.sunriseSunset).count, 1)
        XCTAssertEqual(SunDayTodaySection.twilightTimesString(events, twilight: TwilightMode.sunriseSunset.rawValue),
                       "— – \(SunDayTodaySection.timeString(dusk)), \(SunDayTodaySection.timeString(dawn)) – —")
    }

    func testLongDayHasTwoSolarNoons() throws {
        let events = try makeEvents(solarMidnightInNewYorkTime, day: "2026-11-01")
        let noons = events.solarNoons
        let data = OATableDataModel()

        SunDayTodaySection.addSection(to: data, events: events, twilight: TwilightMode.sunriseSunset.rawValue)

        let noonRow = row(titled: localizedString("map_widget_solar_noon"), in: data)
        XCTAssertEqual(noons.count, 2)
        XCTAssertEqual(noons.last?.timeIntervalSince(noons.first ?? events.dayStart) ?? 0, 24 * 60 * 60, accuracy: 5 * 60)
        XCTAssertEqual(noonRow?.string(forKey: SunDayTodaySection.valueKey), noons.map { SunDayTodaySection.timeString($0) }.joined(separator: ", "))
        XCTAssertEqual(try makeEvents(kyiv, day: "2026-10-09").solarNoons.count, 1)
    }

    private func assertSegmentsCoverDay(_ segments: [SunSkySegment], _ events: SunDayEvents, line: UInt = #line) {
        XCTAssertEqual(segments.first?.start, events.dayStart, line: line)
        XCTAssertEqual(segments.last?.end, events.dayEnd, line: line)
        for (previous, next) in zip(segments, segments.dropFirst()) {
            XCTAssertEqual(previous.end, next.start, line: line)
            XCTAssertNotEqual(previous.phase, next.phase, line: line)
            XCTAssertLessThan(previous.start, previous.end, line: line)
        }
    }

    private func makeEvents(_ place: Place, day: String) throws -> SunDayEvents {
        let date = try XCTUnwrap(date(day, place))
        return SunDayEvents(latitude: place.latitude, longitude: place.longitude, date: date, timeZone: place.timeZone)
    }

    private func date(_ day: String, _ place: Place) -> Date? {
        formatter("yyyy-MM-dd HH:mm", place).date(from: day + " 09:00")
    }

    private func row(titled title: String, in data: OATableDataModel) -> OATableRowData? {
        let section = data.sectionData(for: 0)
        return (0..<section.rowCount()).map { section.getRow($0) }.first { $0.title == title }
    }

    private func times(_ dates: [Date], _ place: Place) -> [String] {
        dates.map { formatter("HH:mm", place).string(from: $0) }
    }

    private func dateTime(_ date: Date, _ place: Place) -> String {
        formatter("yyyy-MM-dd HH:mm", place).string(from: date)
    }

    private func formatter(_ format: String, _ place: Place) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = place.timeZone
        formatter.dateFormat = format
        return formatter
    }
}
