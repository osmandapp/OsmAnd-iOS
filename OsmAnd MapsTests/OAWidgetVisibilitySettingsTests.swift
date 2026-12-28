import Foundation
import XCTest
@testable import OsmAnd_Maps

@MainActor
final class OAWidgetVisibilitySettingsTests: XCTestCase {

    func testRepairsStoredArraysForSharedAndSeparateLayouts() {
        let mode = makeProfile()
        let profileKey: String = mode.stringKey
        let settings = OAAppSettings.sharedManager()
        let shared = settings.mapInfoControls
        let portrait = settings.mapInfoControls(NSNumber(value: ScreenLayoutMode.portrait.rawValue))
        let landscape = settings.mapInfoControls(NSNumber(value: ScreenLayoutMode.landscape.rawValue))
        let cases: [(preference: OACommonString, stored: Any, expected: String)] = [
            (shared, ["speed", "-altitude"], "speed;-altitude"),
            (portrait, [["speed__1"], ["+altitude"]], "speed__1;+altitude"),
            (landscape, "-speed;", "-speed;")
        ]
        let defaults = UserDefaults.standard
        for (preference, stored, _) in cases {
            defaults.set(stored, forKey: "\(preference.key)_\(profileKey)")
        }

        XCTAssertEqual(shared.get(mode), "")
        let modifiedKey = "lastProfileSettingsModifiedTime_\(profileKey)"
        defaults.set(123, forKey: modifiedKey)
        let visibilityKeys = Set(cases.map { $0.preference.key })
        let center = NotificationCenter.default
        let observer = center.addObserver(forName: Notification.Name(kNotificationSetProfileSetting),
                                          object: nil, queue: nil) { notification in
            if let changedKeys = notification.userInfo?[kPreferenceKeysUserInfoKey] as? Set<String>,
               !changedKeys.isDisjoint(with: visibilityKeys) {
                XCTFail("Widget visibility migration posted a profile setting notification")
            }
        }

        OAAppSettings.performBatchedPreferenceNotifications {
            MigrationManager.shared.migrateWidgetVisibilityArrays([mode])
        }
        center.removeObserver(observer)

        XCTAssertEqual(defaults.integer(forKey: modifiedKey), 123)
        for (preference, _, expected) in cases {
            XCTAssertEqual(preference.get(mode), expected)
            XCTAssertEqual(defaults.object(forKey: "\(preference.key)_\(profileKey)") as? String, expected)
        }
    }

    func testInvalidVisibilityDoesNotPreventImportingOtherSettings() throws {
        let json: [String: Any] = [
            "portrait_map_info_controls": [["speed"]],
            "map_info_controls": "-speed;"
        ]
        let settings = try XCTUnwrap(MigrationManager.shared.changeJsonMigrationToV2(json))
        XCTAssertNil(settings["portrait_map_info_controls"])
        XCTAssertEqual(settings["map_info_controls"], "-speed;")
    }

    func testInvalidUnrelatedSettingIsReported() {
        let json: [String: Any] = ["map_info_controls": "speed;", "renderer": 42]
        XCTAssertNil(MigrationManager.shared.changeJsonMigrationToV2(json))
    }

    func testLegacyVisibilityMigratesWidgetIdsAndPrefersCurrentKey() throws {
        var json = ["mapInfoControls": "heartRate__1;speed;"]
        let legacySettings = try XCTUnwrap(MigrationManager.shared.changeJsonMigrationToV2(json))
        XCTAssertEqual(legacySettings["map_info_controls"], "ant_heart_rate__1;speed;")
        XCTAssertNil(legacySettings["mapInfoControls"])

        json["map_info_controls"] = "-altitude;"
        let settings = try XCTUnwrap(MigrationManager.shared.changeJsonMigrationToV2(json))
        XCTAssertEqual(settings["map_info_controls"], "-altitude;")
        XCTAssertNil(settings["mapInfoControls"])
    }

    func testImportsVisibilityKeysAsStrings() throws {
        let mode = makeProfile()
        let profileKey: String = mode.stringKey
        let item = try XCTUnwrap(OAProfileSettingsItem(appMode: mode))
        let storageKeys = [
            "map_info_controls": "mapInfoControls",
            "mapInfoControls": "mapInfoControls",
            "portrait_map_info_controls": "portrait_map_info_controls",
            "landscape_map_info_controls": "landscape_map_info_controls"
        ]
        let visibility = "-speed;-altitude"
        let defaults = UserDefaults.standard
        for (importKey, preferenceKey) in storageKeys {
            let storageKey = "\(preferenceKey)_\(profileKey)"
            defaults.set([["speed"]], forKey: storageKey)

            let settings = try XCTUnwrap(MigrationManager.shared.changeJsonMigrationToV2([importKey: visibility]))
            for (key, value) in settings {
                item.readPreference(fromJson: key, value: value)
            }

            XCTAssertEqual(defaults.object(forKey: storageKey) as? String, visibility)
        }
    }

    private func makeProfile() -> OAApplicationMode {
        let profileKey = UUID().uuidString
        addTeardownBlock {
            for key in [
                "mapInfoControls",
                "portrait_map_info_controls",
                "landscape_map_info_controls",
                "lastProfileSettingsModifiedTime"
            ] {
                UserDefaults.standard.removeObject(forKey: "\(key)_\(profileKey)")
            }
        }
        return OAApplicationMode(name: "Widget visibility test", stringKey: profileKey)
    }
}
