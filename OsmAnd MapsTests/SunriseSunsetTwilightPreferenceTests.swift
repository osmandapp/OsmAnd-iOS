// Copyright © 2026 OsmAnd. All rights reserved.

import XCTest
@testable import OsmAnd_Maps

@MainActor
final class SunriseSunsetTwilightPreferenceTests: XCTestCase {

    func testStandardWidgetsKeepSeparateTwilight() {
        let mode = makeProfile()
        let sunrise = makeState(.sunrise, customId: nil, cleaning: [mode])
        let sunset = makeState(.sunset, customId: nil, cleaning: [mode])
        let sunPosition = makeState(.sunPosition, customId: nil, cleaning: [mode])

        sunrise.twilightPreference().set(TwilightMode.civil.rawValue, mode: mode)

        XCTAssertEqual(sunrise.twilightPreference().key, "sunrise_widget_twilight")
        XCTAssertEqual(sunset.twilightPreference().key, "sunset_widget_twilight")
        XCTAssertEqual(sunPosition.twilightPreference().key, "sun_position_widget_twilight")
        XCTAssertEqual(sunrise.twilightPreference().get(mode), TwilightMode.civil.rawValue)
        XCTAssertEqual(sunset.twilightPreference().get(mode), TwilightMode.sunriseSunset.rawValue)
        XCTAssertEqual(sunPosition.twilightPreference().get(mode), TwilightMode.sunriseSunset.rawValue)
    }

    func testCustomWidgetHasOwnTwilight() {
        let mode = makeProfile()
        let customId = uniqueCustomId()
        let standard = makeState(.sunset, customId: nil, cleaning: [mode])
        let custom = makeState(.sunset, customId: customId, cleaning: [mode])

        custom.twilightPreference().set(TwilightMode.astronomical.rawValue, mode: mode)

        XCTAssertEqual(custom.twilightPreference().key, "sunset_widget_twilight" + customId)
        XCTAssertEqual(custom.twilightPreference().get(mode), TwilightMode.astronomical.rawValue)
        XCTAssertEqual(standard.twilightPreference().get(mode), TwilightMode.sunriseSunset.rawValue)
    }

    func testTwilightIsStoredByName() {
        let mode = makeProfile()
        let preference = makeState(.sunrise, customId: uniqueCustomId(), cleaning: [mode]).twilightPreference()

        XCTAssertEqual(preference.toStringValue(mode), "SUNRISE_SUNSET")

        preference.setValueFrom("NAUTICAL", appMode: mode)
        XCTAssertEqual(preference.get(mode), TwilightMode.nautical.rawValue)
        XCTAssertEqual(preference.toStringValue(mode), "NAUTICAL")

        preference.setValueFrom("UNKNOWN", appMode: mode)
        XCTAssertEqual(preference.get(mode), TwilightMode.nautical.rawValue)
    }

    func testWidgetParamsWriteToSelectedProfile() {
        let selectedMode = makeProfile()
        let currentMode = OAAppSettings.sharedManager().applicationMode.get()
        let state = makeState(.sunPosition,
                              customId: uniqueCustomId(),
                              widgetParams: ["selectedAppMode": selectedMode,
                                             "sun_position_widget_twilight": "CIVIL",
                                             "show_sun_position_info": "0",
                                             "sun_position_widget_mode": "SUNRISE_MODE"],
                              cleaning: [selectedMode])

        XCTAssertEqual(state.twilightPreference().get(selectedMode), TwilightMode.civil.rawValue)
        XCTAssertEqual(Int(state.getPreference().get(selectedMode)), EOASunriseSunsetMode.next.rawValue)
        XCTAssertEqual(state.getSunPositionPreference().toStringValue(selectedMode), "SUNRISE_MODE")
        XCTAssertEqual(state.twilightPreference().get(currentMode), TwilightMode.sunriseSunset.rawValue)
        XCTAssertEqual(Int(state.getPreference().get(currentMode)), EOASunriseSunsetMode.timeLeft.rawValue)
    }

    func testWidgetParamsWriteToFactoryProfileWithoutSelectedProfile() {
        let factoryMode = makeProfile()
        let currentMode = OAAppSettings.sharedManager().applicationMode.get()
        let state = makeState(.sunset,
                              customId: uniqueCustomId(),
                              appMode: factoryMode,
                              widgetParams: ["sunset_widget_twilight": "ASTRONOMICAL",
                                             "show_sunset_info": "0"],
                              cleaning: [factoryMode])

        XCTAssertEqual(state.twilightPreference().get(factoryMode), TwilightMode.astronomical.rawValue)
        XCTAssertEqual(Int(state.getPreference().get(factoryMode)), EOASunriseSunsetMode.next.rawValue)
        XCTAssertEqual(state.twilightPreference().get(currentMode), TwilightMode.sunriseSunset.rawValue)
        XCTAssertEqual(Int(state.getPreference().get(currentMode)), EOASunriseSunsetMode.timeLeft.rawValue)
    }

    func testWidgetParamsAcceptOnlyTwilightNames() {
        let mode = makeProfile()
        let values: [Any] = [1, "1", 99, "UNKNOWN"]
        for value in values {
            let state = makeState(.sunrise,
                                  customId: uniqueCustomId(),
                                  widgetParams: ["selectedAppMode": mode, "sunrise_widget_twilight": value],
                                  cleaning: [mode])

            XCTAssertEqual(state.twilightPreference().get(mode), TwilightMode.sunriseSunset.rawValue, "\(value)")
        }
    }

    func testWidgetParamsAcceptOnlySunPositionModeNames() {
        let mode = makeProfile()
        let values: [Any] = [1, "1", "UNKNOWN"]
        for value in values {
            let state = makeState(.sunPosition,
                                  customId: uniqueCustomId(),
                                  widgetParams: ["selectedAppMode": mode, "sun_position_widget_mode": value],
                                  cleaning: [mode])

            XCTAssertEqual(state.getSunPositionPreference().toStringValue(mode), "SUN_POSITION_MODE", "\(value)")
        }
    }

    func testCopyPrefsCopiesTwilightAndSunPositionMode() {
        let mode = makeProfile()
        let original = makeState(.sunPosition, customId: uniqueCustomId(), cleaning: [mode])
        original.twilightPreference().set(TwilightMode.civil.rawValue, mode: mode)
        original.getSunPositionPreference().setValueFrom("SUNSET_MODE", appMode: mode)

        let copyId = uniqueCustomId()
        original.copyPrefs(mode, customId: copyId)
        let copy = makeState(.sunPosition, customId: copyId, cleaning: [mode])

        XCTAssertEqual(copy.twilightPreference().get(mode), TwilightMode.civil.rawValue)
        XCTAssertEqual(copy.getSunPositionPreference().toStringValue(mode), "SUNSET_MODE")
    }

    func testCopyPrefsFromModeCopiesTwilightToOtherProfile() {
        let source = makeProfile()
        let target = makeProfile()
        let original = makeState(.sunrise, customId: uniqueCustomId(), cleaning: [source, target])
        original.twilightPreference().set(TwilightMode.nautical.rawValue, mode: source)

        let copyId = uniqueCustomId()
        original.copyPrefs(from: source, appMode: target, customId: copyId)
        let copy = makeState(.sunrise, customId: copyId, cleaning: [source, target])

        XCTAssertEqual(copy.twilightPreference().get(target), TwilightMode.nautical.rawValue)
    }

    func testShowPreviewNamesTwilightFromCreateParams() throws {
        let mode = makeProfile()
        let state = makeState(.sunrise, customId: uniqueCustomId(), appMode: mode, cleaning: [mode])
        let widget = OASunriseSunsetWidget(state: state, appMode: mode, widgetParams: nil)

        let rows = try settingsRows(widget, mode: mode, params: ["selectedAppMode": mode, "sunrise_widget_twilight": "CIVIL"], isCreate: true)
        let titles = (row(rows, state.getPreference())?.obj(forKey: "possible_values") as? [OATableRowData])?.map(\.title)

        XCTAssertEqual(titles, [localizedString("map_widget_sunrise_sunset_time_left"), TwilightMode.civil.nextDawnTitle])
        XCTAssertEqual(row(rows, state.twilightPreference())?.obj(forKey: "value") as? String, TwilightMode.civil.title)
    }

    func testShowPreviewUsesEditedProfileSettings() throws {
        let mode = makeProfile()
        let state = makeState(.sunPosition, customId: uniqueCustomId(), appMode: mode, cleaning: [mode])
        state.twilightPreference().set(TwilightMode.nautical.rawValue, mode: mode)
        state.getSunPositionPreference().setValueFrom("SUNSET_MODE", appMode: mode)
        state.getPreference().set(Int32(EOASunriseSunsetMode.next.rawValue), mode: mode)
        let widget = OASunriseSunsetWidget(state: state, appMode: mode, widgetParams: nil)

        let rows = try settingsRows(widget, mode: mode, params: [:], isCreate: false)

        XCTAssertEqual(row(rows, state.getSunPositionPreference())?.obj(forKey: "value") as? String, localizedString("map_widget_sunset"))
        XCTAssertEqual(row(rows, state.getPreference())?.obj(forKey: "value") as? String, TwilightMode.nautical.nextDuskTitle)
        XCTAssertEqual(row(rows, state.twilightPreference())?.obj(forKey: "value") as? String, TwilightMode.nautical.title)
    }

    func testModeSelectionIsSavedForEditedWidget() throws {
        let mode = makeProfile()
        let state = makeState(.sunPosition, customId: uniqueCustomId(), appMode: mode, cleaning: [mode])
        let widget = OASunriseSunsetWidget(state: state, appMode: mode, widgetParams: nil)
        let modeRow = try XCTUnwrap(row(try settingsRows(widget, mode: mode, params: [:], isCreate: false), state.getSunPositionPreference()))
        let options = try XCTUnwrap(modeRow.obj(forKey: "possible_values") as? [OATableRowData])
        let sunset = try XCTUnwrap(options.first { $0.title == localizedString("map_widget_sunset") })
        let sunsetValue = try XCTUnwrap(sunset.obj(forKey: "value") as? String)

        state.getSunPositionPreference().setValueFrom(sunsetValue, appMode: mode)

        XCTAssertEqual(Set(options.compactMap { $0.obj(forKey: "value") as? String }), ["SUN_POSITION_MODE", "SUNSET_MODE", "SUNRISE_MODE"])
        XCTAssertEqual(state.getSunPositionPreference().toStringValue(mode), "SUNSET_MODE")
        XCTAssertEqual(row(try settingsRows(widget, mode: mode, params: [:], isCreate: false), state.getSunPositionPreference())?.obj(forKey: "value") as? String,
                       localizedString("map_widget_sunset"))
    }

    func testCreatePreviewUsesSelectedModeAndTwilight() throws {
        let mode = makeProfile()
        let state = makeState(.sunPosition, customId: uniqueCustomId(), appMode: mode, cleaning: [mode])
        let widget = OASunriseSunsetWidget(state: state, appMode: mode, widgetParams: nil)

        let rows = try settingsRows(widget,
                                    mode: mode,
                                    params: ["selectedAppMode": mode,
                                             "sun_position_widget_mode": "SUNSET_MODE",
                                             "sun_position_widget_twilight": "ASTRONOMICAL"],
                                    isCreate: true)
        let showTitles = (row(rows, state.getPreference())?.obj(forKey: "possible_values") as? [OATableRowData])?.map(\.title)

        XCTAssertEqual(row(rows, state.getSunPositionPreference())?.obj(forKey: "value") as? String, localizedString("map_widget_sunset"))
        XCTAssertEqual(showTitles?.last, TwilightMode.astronomical.nextDuskTitle)
    }

    func testNextEventPreviewNamesResolvedEvent() throws {
        let mode = makeProfile()
        let state = makeState(.sunPosition, customId: uniqueCustomId(), appMode: mode, cleaning: [mode])
        state.getPreference().set(Int32(EOASunriseSunsetMode.next.rawValue), mode: mode)
        let widget = OASunriseSunsetWidget(state: state, appMode: mode, widgetParams: nil)
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm EE"

        for twilight in TwilightMode.allCases {
            state.twilightPreference().set(twilight.rawValue, mode: mode)

            let now = Date()
            let rows = try settingsRows(widget, mode: mode, params: [:], isCreate: false)
            let todayRows = try settingsRows(widget, mode: mode, params: [:], isCreate: false, section: 1)
            let events = try XCTUnwrap(todayRows.first?.obj(forKey: SunDayTodaySection.eventsKey) as? SunDayEvents)
            let phase = try XCTUnwrap(events.skySegments().first { $0.start <= now && now < $0.end }?.phase)
            let isLight = phase.rawValue >= twilight.skyPhase.rawValue
            let expectedTitle = isLight ? twilight.nextDuskTitle : twilight.nextDawnTitle
            let showRow = try XCTUnwrap(row(rows, state.getPreference()))
            let option = try XCTUnwrap((showRow.obj(forKey: "possible_values") as? [OATableRowData])?.last)

            XCTAssertEqual(row(rows, state.getSunPositionPreference())?.obj(forKey: "value") as? String, localizedString("shared_string_next_event"))
            XCTAssertEqual(showRow.obj(forKey: "value") as? String, expectedTitle)
            XCTAssertEqual(option.title, expectedTitle)
            if let eventDate = (isLight ? events.dusks(twilight) : events.dawns(twilight)).first(where: { $0 > now }) {
                XCTAssertEqual(option.descr, formatter.string(from: eventDate))
            }
        }
    }

    func testOpenParameterScreenShowsUpdatedRowsAndKeepsSelection() throws {
        let mode = makeProfile()
        let state = makeState(.sunrise, customId: uniqueCustomId(), appMode: mode, cleaning: [mode])
        let preference = state.twilightPreference()
        preference.set(TwilightMode.civil.rawValue, mode: mode)
        let controller = WidgetParameterViewController()
        controller.screenTitle = localizedString("map_widget_twilight")
        controller.appMode = mode
        controller.pref = preference
        controller.tableData.createNewSection().addRows(parameterRows(preference, descr: "05:00 – 19:00"))
        controller.loadViewIfNeeded()

        controller.updateRows(parameterRows(preference, descr: "05:01 – 18:59"))

        let cells = try TwilightMode.allCases.indices.map {
            try XCTUnwrap(controller.getRow(IndexPath(row: $0, section: 0)) as? OASimpleTableViewCell)
        }
        XCTAssertEqual(controller.tableData.sectionCount(), 1)
        XCTAssertEqual(controller.tableData.rowCount(0), UInt(TwilightMode.allCases.count))
        XCTAssertEqual(cells.map { $0.descriptionLabel.text }, Array(repeating: "05:01 – 18:59", count: TwilightMode.allCases.count))
        XCTAssertEqual(cells.map { $0.accessoryType == .checkmark }, TwilightMode.allCases.map { $0 == .civil })
    }

    func testTwilightRowListsOptionsWithTodayTimes() throws {
        let mode = makeProfile()
        let state = makeState(.sunrise, customId: uniqueCustomId(), appMode: mode, cleaning: [mode])
        state.twilightPreference().set(TwilightMode.civil.rawValue, mode: mode)
        let widget = OASunriseSunsetWidget(state: state, appMode: mode, widgetParams: nil)

        let rows = try settingsRows(widget, mode: mode, params: [:], isCreate: false)
        let twilightRow = try XCTUnwrap(row(rows, state.twilightPreference()))
        let options = try XCTUnwrap(twilightRow.obj(forKey: "possible_values") as? [OATableRowData])
        let timesPattern = try NSRegularExpression(pattern: "^(—|(\\d\\d:\\d\\d|—) – (\\d\\d:\\d\\d|—)(, (\\d\\d:\\d\\d|—) – (\\d\\d:\\d\\d|—))*)$")

        XCTAssertTrue(rows.last === twilightRow)
        XCTAssertEqual(twilightRow.title, localizedString("map_widget_twilight"))
        XCTAssertEqual(twilightRow.obj(forKey: "value") as? String, TwilightMode.civil.title)
        XCTAssertEqual(options.compactMap { $0.obj(forKey: "value") as? String }, ["SUNRISE_SUNSET", "CIVIL", "NAUTICAL", "ASTRONOMICAL"])
        XCTAssertEqual(options.map(\.title), TwilightMode.allCases.map(\.title))
        for option in options {
            let descr = try XCTUnwrap(option.descr)
            XCTAssertEqual(timesPattern.numberOfMatches(in: descr, range: NSRange(descr.startIndex..., in: descr)), 1, descr)
        }
    }

    func testTwilightSelectionIsSavedAndRenamesShowPreview() throws {
        let mode = makeProfile()
        let state = makeState(.sunrise, customId: uniqueCustomId(), appMode: mode, cleaning: [mode])
        let widget = OASunriseSunsetWidget(state: state, appMode: mode, widgetParams: nil)
        let twilightRow = try XCTUnwrap(row(try settingsRows(widget, mode: mode, params: [:], isCreate: false), state.twilightPreference()))
        let options = try XCTUnwrap(twilightRow.obj(forKey: "possible_values") as? [OATableRowData])
        let nautical = try XCTUnwrap(options.first { $0.title == TwilightMode.nautical.title }?.obj(forKey: "value") as? String)

        state.twilightPreference().setValueFrom(nautical, appMode: mode)

        let rows = try settingsRows(widget, mode: mode, params: [:], isCreate: false)
        let showTitles = (row(rows, state.getPreference())?.obj(forKey: "possible_values") as? [OATableRowData])?.map(\.title)
        XCTAssertEqual(state.twilightPreference().get(mode), TwilightMode.nautical.rawValue)
        XCTAssertEqual(row(rows, state.twilightPreference())?.obj(forKey: "value") as? String, TwilightMode.nautical.title)
        XCTAssertEqual(showTitles?.last, TwilightMode.nautical.nextDawnTitle)
    }

    func testTodaySectionListsEventsAndHighlightsSelectedTwilight() throws {
        let mode = makeProfile()
        let state = makeState(.sunset, customId: uniqueCustomId(), appMode: mode, cleaning: [mode])
        state.twilightPreference().set(TwilightMode.nautical.rawValue, mode: mode)
        let widget = OASunriseSunsetWidget(state: state, appMode: mode, widgetParams: nil)

        let data = try XCTUnwrap(widget.getSettingsData(mode, widgetConfigurationParams: [:], isCreate: false))
        let section = data.sectionData(for: 1)
        let rows = try settingsRows(widget, mode: mode, params: [:], isCreate: false, section: 1)
        let timelineRow = try XCTUnwrap(rows.first)
        let eventRows = Array(rows.dropFirst())
        let timePattern = try NSRegularExpression(pattern: "^(—|\\d\\d:\\d\\d(, \\d\\d:\\d\\d)*)$")
        let dayLength = try XCTUnwrap(eventRows.last?.string(forKey: SunDayTodaySection.valueKey))

        XCTAssertEqual(data.sectionCount(), 2)
        XCTAssertEqual(section.headerText, localizedString("today"))
        XCTAssertEqual(timelineRow.cellType, SunDayTimelineTableViewCell.reuseIdentifier)
        XCTAssertTrue(timelineRow.obj(forKey: SunDayTodaySection.eventsKey) is SunDayEvents)
        XCTAssertEqual(timelineRow.integer(forKey: SunDayTodaySection.twilightKey), Int(TwilightMode.nautical.rawValue))
        XCTAssertEqual(eventRows.map(\.title), [TwilightMode.astronomical.dawnTitle,
                                                TwilightMode.nautical.dawnTitle,
                                                TwilightMode.civil.dawnTitle,
                                                TwilightMode.sunriseSunset.dawnTitle,
                                                localizedString("map_widget_solar_noon"),
                                                TwilightMode.sunriseSunset.duskTitle,
                                                TwilightMode.civil.duskTitle,
                                                TwilightMode.nautical.duskTitle,
                                                TwilightMode.astronomical.duskTitle,
                                                localizedString("map_widget_day_length")])
        XCTAssertTrue(eventRows.allSatisfy { $0.cellType == SunDayEventTableViewCell.reuseIdentifier })
        XCTAssertEqual(eventRows.filter { $0.bool(forKey: SunDayTodaySection.selectedKey) }.map(\.title),
                       [TwilightMode.nautical.dawnTitle, TwilightMode.nautical.duskTitle])
        XCTAssertEqual(eventRows.map { ($0.obj(forKey: SunDayTodaySection.skyPhaseKey) as? NSNumber)?.intValue },
                       [1, 2, 3, 4, 4, 4, 3, 2, 1, nil])
        for eventRow in eventRows.dropLast() {
            let value = try XCTUnwrap(eventRow.string(forKey: SunDayTodaySection.valueKey))
            XCTAssertEqual(timePattern.numberOfMatches(in: value, range: NSRange(value.startIndex..., in: value)), 1, value)
        }
        XCTAssertTrue(dayLength.hasSuffix(localizedString("int_hour")), dayLength)
    }

    func testTodaySectionHighlightsTwilightFromCreateParams() throws {
        let mode = makeProfile()
        let state = makeState(.sunrise, customId: uniqueCustomId(), appMode: mode, cleaning: [mode])
        let widget = OASunriseSunsetWidget(state: state, appMode: mode, widgetParams: nil)

        let rows = try settingsRows(widget, mode: mode, params: ["selectedAppMode": mode, "sunrise_widget_twilight": "CIVIL"], isCreate: true, section: 1)

        XCTAssertEqual(rows.first?.integer(forKey: SunDayTodaySection.twilightKey), Int(TwilightMode.civil.rawValue))
        XCTAssertEqual(rows.filter { $0.bool(forKey: SunDayTodaySection.selectedKey) }.map(\.title),
                       [TwilightMode.civil.dawnTitle, TwilightMode.civil.duskTitle])
    }

    private func settingsRows(_ widget: OASunriseSunsetWidget,
                              mode: OAApplicationMode,
                              params: [String: Any],
                              isCreate: Bool,
                              section index: Int = 0) throws -> [OATableRowData] {
        let data = try XCTUnwrap(widget.getSettingsData(mode, widgetConfigurationParams: params, isCreate: isCreate))
        let section = data.sectionData(for: UInt(index))
        return (0..<section.rowCount()).map { section.getRow($0) }
    }

    private func parameterRows(_ preference: OACommonTwilightMode, descr: String) -> [OATableRowData] {
        TwilightMode.allCases.map { twilight in
            let row = OATableRowData()
            row.cellType = OASimpleTableViewCell.reuseIdentifier
            row.title = twilight.title
            row.descr = descr
            row.setObj(preference.toString(fromValue: NSNumber(value: twilight.rawValue)), forKey: "value")
            return row
        }
    }

    private func row(_ rows: [OATableRowData], _ preference: OACommonPreference) -> OATableRowData? {
        rows.first { ($0.obj(forKey: "pref") as? OACommonPreference)?.key == preference.key }
    }

    private func makeState(_ type: WidgetType,
                           customId: String?,
                           appMode: OAApplicationMode? = nil,
                           widgetParams: [AnyHashable: Any]? = nil,
                           cleaning modes: [OAApplicationMode]) -> OASunriseSunsetWidgetState {
        let state = OASunriseSunsetWidgetState(widgetType: type,
                                               customId: customId,
                                               appMode: appMode ?? OAAppSettings.sharedManager().applicationMode.get(),
                                               widgetParams: widgetParams)
        let prefKeys: [String] = [state.getPreference().key, state.getSunPositionPreference().key, state.twilightPreference().key]
        let storageKeys = modes.flatMap { mode -> [String] in
            let profileKey: String = mode.stringKey
            return prefKeys.map { "\($0)_\(profileKey)" }
        }
        addTeardownBlock {
            storageKeys.forEach { UserDefaults.standard.removeObject(forKey: $0) }
        }
        return state
    }

    private func makeProfile() -> OAApplicationMode {
        let profileKey = UUID().uuidString
        addTeardownBlock {
            UserDefaults.standard.removeObject(forKey: "lastProfileSettingsModifiedTime_\(profileKey)")
        }
        return OAApplicationMode(name: "Twilight test", stringKey: profileKey)
    }

    private func uniqueCustomId() -> String {
        "__twilight_test_\(UUID().uuidString)"
    }
}
