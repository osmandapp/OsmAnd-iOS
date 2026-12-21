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

        let showRow = try settingsRows(widget, mode: mode, params: ["selectedAppMode": mode, "sunrise_widget_twilight": "CIVIL"], isCreate: true).last
        let titles = (showRow?.obj(forKey: "possible_values") as? [OATableRowData])?.map(\.title)

        XCTAssertEqual(titles, [localizedString("map_widget_sunrise_sunset_time_left"), TwilightMode.civil.nextDawnTitle])
    }

    func testShowPreviewUsesEditedProfileSettings() throws {
        let mode = makeProfile()
        let state = makeState(.sunPosition, customId: uniqueCustomId(), appMode: mode, cleaning: [mode])
        state.twilightPreference().set(TwilightMode.nautical.rawValue, mode: mode)
        state.getSunPositionPreference().setValueFrom("SUNSET_MODE", appMode: mode)
        state.getPreference().set(Int32(EOASunriseSunsetMode.next.rawValue), mode: mode)
        let widget = OASunriseSunsetWidget(state: state, appMode: mode, widgetParams: nil)

        let rows = try settingsRows(widget, mode: mode, params: [:], isCreate: false)

        XCTAssertEqual(rows.first?.obj(forKey: "value") as? String, localizedString("map_widget_sunset"))
        XCTAssertEqual(rows.last?.obj(forKey: "value") as? String, TwilightMode.nautical.nextDuskTitle)
    }

    func testModeSelectionIsSavedForEditedWidget() throws {
        let mode = makeProfile()
        let state = makeState(.sunPosition, customId: uniqueCustomId(), appMode: mode, cleaning: [mode])
        let widget = OASunriseSunsetWidget(state: state, appMode: mode, widgetParams: nil)
        let modeRow = try XCTUnwrap(try settingsRows(widget, mode: mode, params: [:], isCreate: false).first)
        let options = try XCTUnwrap(modeRow.obj(forKey: "possible_values") as? [OATableRowData])
        let sunset = try XCTUnwrap(options.first { $0.title == localizedString("map_widget_sunset") })
        let sunsetValue = try XCTUnwrap(sunset.obj(forKey: "value") as? String)

        state.getSunPositionPreference().setValueFrom(sunsetValue, appMode: mode)

        XCTAssertEqual(Set(options.compactMap { $0.obj(forKey: "value") as? String }), ["SUN_POSITION_MODE", "SUNSET_MODE", "SUNRISE_MODE"])
        XCTAssertEqual(state.getSunPositionPreference().toStringValue(mode), "SUNSET_MODE")
        XCTAssertEqual(try settingsRows(widget, mode: mode, params: [:], isCreate: false).first?.obj(forKey: "value") as? String,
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
        let showTitles = (rows.last?.obj(forKey: "possible_values") as? [OATableRowData])?.map(\.title)

        XCTAssertEqual(rows.first?.obj(forKey: "value") as? String, localizedString("map_widget_sunset"))
        XCTAssertEqual(showTitles?.last, TwilightMode.astronomical.nextDuskTitle)
    }

    private func settingsRows(_ widget: OASunriseSunsetWidget,
                              mode: OAApplicationMode,
                              params: [String: Any],
                              isCreate: Bool) throws -> [OATableRowData] {
        let data = try XCTUnwrap(widget.getSettingsData(mode, widgetConfigurationParams: params, isCreate: isCreate))
        let section = data.sectionData(for: 0)
        return (0..<section.rowCount()).map { section.getRow($0) }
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
