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
    private let sydney = Place(latitude: -33.8688, longitude: 151.2093, timeZoneId: "Australia/Sydney")
    private let lulea = Place(latitude: 65.5848, longitude: 22.1547, timeZoneId: "Europe/Stockholm")
    private let santiago = Place(latitude: -33.4489, longitude: -70.6693, timeZoneId: "America/Santiago")
    private let tromsoGrazing = Place(latitude: 69.673823, longitude: 18.9553, timeZoneId: "Europe/Oslo")
    private let equatorInNewYorkTime = Place(latitude: 0, longitude: 15, timeZoneId: "America/New_York")
    private let pacificInNewYorkTime = Place(latitude: 0, longitude: -165, timeZoneId: "America/New_York")
    private let solarMidnightInNewYorkTime = Place(latitude: 0, longitude: 111, timeZoneId: "America/New_York")
    private let sunriseAtMidnight = Place(latitude: 0, longitude: 85.79, timeZoneId: "UTC")
    private let sunsetAtMidnight = Place(latitude: 0, longitude: -92.54, timeZoneId: "UTC")

    func testKyivTimesMatchReference() throws {
        let events = try makeEvents(kyiv, day: "2026-10-09")

        XCTAssertEqual(time(events.dawn(.astronomical), kyiv), "05:21")
        XCTAssertEqual(time(events.dawn(.nautical), kyiv), "06:00")
        XCTAssertEqual(time(events.dawn(.civil), kyiv), "06:37")
        XCTAssertEqual(time(events.dawn(.sunriseSunset), kyiv), "07:10")
        XCTAssertEqual(time(events.solarNoon, kyiv), "12:45")
        XCTAssertEqual(time(events.dusk(.sunriseSunset), kyiv), "18:19")
        XCTAssertEqual(time(events.dusk(.civil), kyiv), "18:51")
        XCTAssertEqual(time(events.dusk(.nautical), kyiv), "19:29")
        XCTAssertEqual(time(events.dusk(.astronomical), kyiv), "20:07")
        XCTAssertEqual(events.dayLength, (11 * 60 + 9) * 60)
    }

    func testShortSummerNightHasNoAstronomicalTwilight() throws {
        let events = try makeEvents(kyiv, day: "2026-06-21")

        XCTAssertNil(events.dawn(.astronomical))
        XCTAssertNil(events.dusk(.astronomical))
        XCTAssertTrue(events.isSunAboveAllDay(.astronomical))
        XCTAssertEqual(time(events.dawn(.nautical), kyiv), "02:53")
        XCTAssertEqual(time(events.dusk(.nautical), kyiv), "23:07")
        XCTAssertEqual(time(events.dawn(.sunriseSunset), kyiv), "04:46")
        XCTAssertEqual(time(events.dusk(.sunriseSunset), kyiv), "21:13")
    }

    func testPolarNightHasTwilightWithoutSunrise() throws {
        let events = try makeEvents(tromso, day: "2026-12-21")

        XCTAssertNil(events.dawn(.sunriseSunset))
        XCTAssertNil(events.dusk(.sunriseSunset))
        XCTAssertTrue(events.isSunBelowAllDay(.sunriseSunset))
        XCTAssertFalse(events.isSunAboveAllDay(.sunriseSunset))
        XCTAssertEqual(events.dayLength, 0)
        XCTAssertEqual(time(events.dawn(.civil), tromso), "09:31")
        XCTAssertEqual(time(events.dusk(.civil), tromso), "13:54")
        XCTAssertEqual(time(events.solarNoon, tromso), "11:42")
    }

    func testPolarDayLastsWholeDay() throws {
        let events = try makeEvents(tromso, day: "2026-06-21")

        for mode in TwilightMode.allCases {
            XCTAssertNil(events.dawn(mode))
            XCTAssertNil(events.dusk(mode))
            XCTAssertTrue(events.isSunAboveAllDay(mode))
            XCTAssertFalse(events.isSunBelowAllDay(mode))
        }
        XCTAssertEqual(events.dayLength, 24 * 60 * 60)
        XCTAssertEqual(time(events.solarNoon, tromso), "12:46")
    }

    func testWesternLongitudeOnDaylightSavingDay() throws {
        let events = try makeEvents(newYork, day: "2026-03-08")

        XCTAssertEqual(time(events.dawn(.sunriseSunset), newYork), "07:19")
        XCTAssertEqual(time(events.dusk(.sunriseSunset), newYork), "18:56")
        XCTAssertEqual(time(events.solarNoon, newYork), "13:07")
        XCTAssertEqual(events.dayEnd.timeIntervalSince(events.dayStart), 23 * 60 * 60)
    }

    func testSouthernHemisphereSummer() throws {
        let events = try makeEvents(sydney, day: "2026-12-21")

        XCTAssertEqual(time(events.dawn(.astronomical), sydney), "03:56")
        XCTAssertEqual(time(events.dawn(.sunriseSunset), sydney), "05:41")
        XCTAssertEqual(time(events.dusk(.sunriseSunset), sydney), "20:05")
        XCTAssertEqual(time(events.dusk(.astronomical), sydney), "21:50")
    }

    func testEventBeforeDaylightSavingSwitchKeepsWinterOffset() throws {
        let events = try makeEvents(lulea, day: "2026-03-29")

        XCTAssertEqual(time(events.dawn(.astronomical), lulea), "01:32")
        XCTAssertEqual(events.dawn(.astronomical)?.timeIntervalSince(events.dayStart), 92 * 60)
        XCTAssertEqual(time(events.dawn(.nautical), lulea), "04:00")
        XCTAssertEqual(time(events.dusk(.astronomical), lulea), "22:48")
        XCTAssertEqual(events.dayEnd.timeIntervalSince(events.dayStart), 23 * 60 * 60)
    }

    func testShortSunriseWithinOneHourIsFound() throws {
        let events = try makeEvents(tromso, day: "2026-11-27")

        XCTAssertEqual(time(events.dawn(.sunriseSunset), tromso), "11:20")
        XCTAssertEqual(time(events.dusk(.sunriseSunset), tromso), "11:43")
        XCTAssertFalse(events.isSunBelowAllDay(.sunriseSunset))
        XCTAssertEqual(events.dayLength, 23 * 60)
    }

    func testDayWithoutMidnightEndsAtNextMidnight() throws {
        let events = try makeEvents(santiago, day: "2026-09-06")

        XCTAssertEqual(dateTime(events.dayStart, santiago), "2026-09-06 01:00")
        XCTAssertEqual(dateTime(events.dayEnd, santiago), "2026-09-07 00:00")
        XCTAssertEqual(events.dayEnd.timeIntervalSince(events.dayStart), 23 * 60 * 60)
        XCTAssertEqual(time(events.dawn(.sunriseSunset), santiago), "07:53")
        XCTAssertEqual(time(events.dusk(.sunriseSunset), santiago), "19:28")
    }

    func testEventBeforeMidnightIsNotRoundedIntoNextDay() throws {
        let events = try makeEvents(kyiv, day: "2026-05-22")
        let dusk = try XCTUnwrap(events.dusk(.astronomical))

        XCTAssertEqual(dateTime(dusk, kyiv), "2026-05-22 23:59")
        XCTAssertLessThan(dusk, events.dayEnd)
    }

    func testSunriseAndSunsetInSameMinuteAreIgnored() throws {
        let events = try makeEvents(tromsoGrazing, day: "2026-11-27")

        XCTAssertNil(events.dawn(.sunriseSunset))
        XCTAssertNil(events.dusk(.sunriseSunset))
        XCTAssertTrue(events.isSunBelowAllDay(.sunriseSunset))
        XCTAssertEqual(events.dayLength, 0)
    }

    func testSecondSunriseOnLongDayKeepsFirstOne() throws {
        let events = try makeEvents(equatorInNewYorkTime, day: "2026-11-01")

        XCTAssertEqual(events.dayEnd.timeIntervalSince(events.dayStart), 25 * 60 * 60)
        XCTAssertEqual(time(events.dawn(.sunriseSunset), equatorInNewYorkTime), "00:40")
        XCTAssertEqual(time(events.dusk(.sunriseSunset), equatorInNewYorkTime), "11:47")
        XCTAssertEqual(events.dayLength, (12 * 60 + 27) * 60)
    }

    func testEventsBelongToRequestedDay() throws {
        for day in ["2026-01-15", "2026-10-09", "2027-04-30"] {
            let events = try makeEvents(kyiv, day: day)
            for mode in TwilightMode.allCases {
                for event in [events.dawn(mode), events.dusk(mode)].compactMap({ $0 }) {
                    XCTAssertEqual(dayString(event, kyiv), day)
                }
            }
            XCTAssertEqual(dayString(events.dayStart, kyiv), day)
        }
    }

    func testDefaultInitializerUsesSunriseZenith() throws {
        let date = try XCTUnwrap(date("2026-10-09", kyiv))
        let legacy = SunriseSunset(latitude: kyiv.latitude, longitude: kyiv.longitude, dateInputIn: date, tzIn: kyiv.timeZone)
        let explicit = SunriseSunset(latitude: kyiv.latitude, longitude: kyiv.longitude, dateInputIn: date, tzIn: kyiv.timeZone, zenith: TwilightMode.sunriseSunset.zenith)

        XCTAssertEqual(legacy.getSunrise(), explicit.getSunrise())
        XCTAssertEqual(legacy.getSunset(), explicit.getSunset())
    }

    func testNextSunsetIsNearestOnDayWithTwoSunsets() throws {
        let place = pacificInNewYorkTime

        XCTAssertEqual(try nextSunset(after: "2026-11-01 00:10", place), "2026-11-01 00:47")
        XCTAssertEqual(try nextSunset(after: "2026-11-01 12:00", place), "2026-11-01 23:47")
        XCTAssertEqual(try nextSunset(after: "2026-11-01 23:55", place), "2026-11-02 23:47")
    }

    func testNextSunriseIsAfterPassedOne() throws {
        XCTAssertEqual(try nextSunrise(after: "2026-10-09 07:10", kyiv), "2026-10-10 07:12")
    }

    func testNextSunriseAfterPolarNight() throws {
        XCTAssertEqual(try nextSunrise(after: "2027-01-12 12:00", tromso), "2027-01-15 11:34")
        XCTAssertNil(try nextSunrise(after: "2026-12-21 12:00", tromso))
    }

    func testNextEventsUseTwilightZenith() throws {
        XCTAssertEqual(try nextSunrise(after: "2026-10-09 05:00", kyiv, .civil), "2026-10-09 06:37")
        XCTAssertEqual(try nextSunset(after: "2026-10-09 12:00", kyiv, .nautical), "2026-10-09 19:29")
        XCTAssertEqual(try nextSunrise(after: "2026-10-09 05:00", kyiv, .astronomical), "2026-10-09 05:21")
        XCTAssertEqual(try nextSunset(after: "2026-10-09 18:20", kyiv, .civil), "2026-10-09 18:51")
    }

    func testDaytimeFollowsTwilightZenith() throws {
        let date = try XCTUnwrap(formatter("yyyy-MM-dd HH:mm", kyiv).date(from: "2026-10-09 06:50"))
        let sunrise = SunriseSunset(latitude: kyiv.latitude, longitude: kyiv.longitude, dateInputIn: date, tzIn: kyiv.timeZone, zenith: TwilightMode.sunriseSunset.zenith)
        let civil = SunriseSunset(latitude: kyiv.latitude, longitude: kyiv.longitude, dateInputIn: date, tzIn: kyiv.timeZone, zenith: TwilightMode.civil.zenith)

        XCTAssertFalse(sunrise.isDaytime())
        XCTAssertTrue(civil.isDaytime())
    }

    func testPolarNightHasNextCivilDawnButNoSunrise() throws {
        XCTAssertNil(try nextSunrise(after: "2026-12-21 06:00", tromso))
        let civilDawn = try XCTUnwrap(try nextSunrise(after: "2026-12-21 06:00", tromso, .civil))
        XCTAssertTrue(civilDawn.hasPrefix("2026-12-21 "))
    }

    func testTwilightWrapperFallsBackToSunriseForUnknownValue() {
        XCTAssertEqual(TwilightModeWrapper.zenith(forValue: TwilightMode.nautical.rawValue), 102)
        XCTAssertEqual(TwilightModeWrapper.zenith(forValue: 99), OASunriseSunsetDefaultZenith)
        XCTAssertEqual(TwilightModeWrapper.dawnTitle(forValue: 99), TwilightMode.sunriseSunset.dawnTitle)
        XCTAssertEqual(TwilightModeWrapper.duskTitle(forValue: -1), TwilightMode.sunriseSunset.duskTitle)
        XCTAssertEqual(TwilightModeWrapper.duskTitle(forValue: TwilightMode.astronomical.rawValue), TwilightMode.astronomical.duskTitle)
    }

    func testSkySegmentsFollowTwilightOnOrdinaryDay() throws {
        let events = try makeEvents(kyiv, day: "2026-10-09")
        let segments = events.skySegments()
        let crossings = [events.dawn(.astronomical), events.dawn(.nautical), events.dawn(.civil), events.dawn(.sunriseSunset),
                         events.dusk(.sunriseSunset), events.dusk(.civil), events.dusk(.nautical), events.dusk(.astronomical)].compactMap { $0 }

        XCTAssertEqual(segments.map(\.phase), [.night, .astronomicalTwilight, .nauticalTwilight, .civilTwilight, .day,
                                               .civilTwilight, .nauticalTwilight, .astronomicalTwilight, .night])
        XCTAssertEqual(segments.dropFirst().map(\.start), crossings)
        assertSegmentsCoverDay(segments, events)
    }

    func testSkySegmentsHaveNoNightOnShortSummerNight() throws {
        let events = try makeEvents(kyiv, day: "2026-06-21")
        let segments = events.skySegments()

        XCTAssertEqual(segments.map(\.phase), [.astronomicalTwilight, .nauticalTwilight, .civilTwilight, .day,
                                               .civilTwilight, .nauticalTwilight, .astronomicalTwilight])
        assertSegmentsCoverDay(segments, events)
    }

    func testSkySegmentsHaveNoDayInPolarNight() throws {
        let events = try makeEvents(tromso, day: "2026-12-21")
        let segments = events.skySegments()

        XCTAssertEqual(segments.map(\.phase), [.night, .astronomicalTwilight, .nauticalTwilight, .civilTwilight,
                                               .nauticalTwilight, .astronomicalTwilight, .night])
        XCTAssertEqual(segments[3].start, events.dawn(.civil))
        XCTAssertEqual(segments[3].end, events.dusk(.civil))
        assertSegmentsCoverDay(segments, events)
    }

    func testSkySegmentsArePolarDayWholeDay() throws {
        let events = try makeEvents(tromso, day: "2026-06-21")

        XCTAssertEqual(events.skySegments(), [SunSkySegment(start: events.dayStart, end: events.dayEnd, phase: .day)])
    }

    func testSkySegmentsCoverLongDaylightSavingDay() throws {
        let events = try makeEvents(newYork, day: "2026-11-01")

        XCTAssertEqual(events.skySegments().map(\.phase).filter { $0 == .day }.count, 1)
        assertSegmentsCoverDay(events.skySegments(), events)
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

    func testDayWithTwoSunsetsKeepsBoth() throws {
        let events = try makeEvents(pacificInNewYorkTime, day: "2026-11-01")

        XCTAssertEqual(events.dusks(.sunriseSunset).map { time($0, pacificInNewYorkTime) }, ["00:47", "23:47"])
        XCTAssertEqual(events.dawns(.sunriseSunset).count, 1)
        XCTAssertEqual(time(events.dusk(.sunriseSunset), pacificInNewYorkTime), "23:47")
        XCTAssertEqual(events.dawns(.astronomical).count + events.dusks(.astronomical).count, 2)
    }

    func testTodaySectionListsBothSunsets() throws {
        let events = try makeEvents(pacificInNewYorkTime, day: "2026-11-01")
        let data = OATableDataModel()

        SunDayTodaySection.addSection(to: data, events: events, twilight: TwilightMode.sunriseSunset.rawValue)

        let section = data.sectionData(for: 0)
        let rows = (0..<section.rowCount()).map { section.getRow($0) }
        let sunsetRow = try XCTUnwrap(rows.first { $0.title == TwilightMode.sunriseSunset.duskTitle })
        let expected = events.dusks(.sunriseSunset).map { SunDayTodaySection.timeString($0) }.joined(separator: ", ")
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
                       "\(SunDayTodaySection.timeString(kyivDay.dawn(.civil))) – \(SunDayTodaySection.timeString(kyivDay.dusk(.civil)))")
        XCTAssertEqual(dusks.count, 2)
        XCTAssertEqual(SunDayTodaySection.twilightTimesString(twoSunsets, twilight: sunrise),
                       "— – \(SunDayTodaySection.timeString(dusks.first)), "
                       + "\(SunDayTodaySection.timeString(twoSunsets.dawn(.sunriseSunset))) – \(SunDayTodaySection.timeString(dusks.last))")
        XCTAssertEqual(SunDayTodaySection.twilightTimesString(polarNight, twilight: sunrise), "—")
        XCTAssertEqual(SunDayTodaySection.twilightTimesString(polarDay, twilight: sunrise), "—")
        XCTAssertEqual(SunDayTodaySection.twilightTimesString(polarNight, twilight: 99), "—")
    }

    func testTwilightTimesKeepSunriseAtMidnight() throws {
        let events = try makeEvents(sunriseAtMidnight, day: "2026-10-09")
        let dawn = try XCTUnwrap(events.dawn(.sunriseSunset))
        let dusk = try XCTUnwrap(events.dusk(.sunriseSunset))

        XCTAssertEqual(dawn, events.dayStart)
        XCTAssertEqual(dateTime(dawn, sunriseAtMidnight), "2026-10-09 00:00")
        XCTAssertEqual(SunDayTodaySection.twilightTimesString(events, twilight: TwilightMode.sunriseSunset.rawValue),
                       "\(SunDayTodaySection.timeString(dawn)) – \(SunDayTodaySection.timeString(dusk))")
    }

    func testTwilightTimesKeepSunsetAtMidnight() throws {
        let events = try makeEvents(sunsetAtMidnight, day: "2026-10-09")
        let dusk = try XCTUnwrap(events.dusks(.sunriseSunset).first)
        let dawn = try XCTUnwrap(events.dawn(.sunriseSunset))

        XCTAssertEqual(dusk, events.dayStart)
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

        let section = data.sectionData(for: 0)
        let noonRow = (0..<section.rowCount()).map { section.getRow($0) }.first { $0.title == localizedString("map_widget_solar_noon") }
        XCTAssertEqual(noons.count, 2)
        XCTAssertEqual(events.solarNoon, noons.first)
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

    private func nextSunrise(after dateString: String, _ place: Place, _ mode: TwilightMode = .sunriseSunset) throws -> String? {
        let date = try XCTUnwrap(formatter("yyyy-MM-dd HH:mm", place).date(from: dateString))
        let next = SunriseSunset.nextSunrise(after: date, latitude: place.latitude, longitude: normalizedLongitude(place), timeZone: place.timeZone, zenith: mode.zenith)
        return next.map { dateTime($0, place) }
    }

    private func nextSunset(after dateString: String, _ place: Place, _ mode: TwilightMode = .sunriseSunset) throws -> String? {
        let date = try XCTUnwrap(formatter("yyyy-MM-dd HH:mm", place).date(from: dateString))
        let next = SunriseSunset.nextSunset(after: date, latitude: place.latitude, longitude: normalizedLongitude(place), timeZone: place.timeZone, zenith: mode.zenith)
        return next.map { dateTime($0, place) }
    }

    private func normalizedLongitude(_ place: Place) -> Double {
        place.longitude < 0 ? 360 + place.longitude : place.longitude
    }

    private func makeEvents(_ place: Place, day: String) throws -> SunDayEvents {
        let date = try XCTUnwrap(date(day, place))
        return SunDayEvents(latitude: place.latitude, longitude: place.longitude, date: date, timeZone: place.timeZone)
    }

    private func date(_ day: String, _ place: Place) -> Date? {
        formatter("yyyy-MM-dd HH:mm", place).date(from: day + " 09:00")
    }

    private func time(_ date: Date?, _ place: Place) -> String? {
        date.map { formatter("HH:mm", place).string(from: $0) }
    }

    private func dateTime(_ date: Date, _ place: Place) -> String {
        formatter("yyyy-MM-dd HH:mm", place).string(from: date)
    }

    private func dayString(_ date: Date, _ place: Place) -> String {
        formatter("yyyy-MM-dd", place).string(from: date)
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
