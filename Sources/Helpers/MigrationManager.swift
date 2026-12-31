//
//  MigrationManager.swift
//  OsmAnd Maps
//
//  Created by Skalii on 13.03.2024.
//  Copyright © 2024 OsmAnd. All rights reserved.
//

import Foundation

@objc(OAMigrationManager)
@objcMembers
final class MigrationManager: NSObject {

    enum MigrationKey: String, CaseIterable {
        case migrationChangeWidgetIds1Key
        case migrationChangeQuickActionIds1Key
        case migrationLocationNavigationIconsKey
        case migrationChangeTerrainIds1Key
        case migrationTerrainModeDefaultPreferences
        case migrateExternalInputDevicePreferenceType
        case migrationHudButtonPositionsKey
        case migrateRouteRecalculationValues
        case migrateLocationIconSizeAndCourseIconSize
        case migrateAstronomyPreferences
        case migrateCoordinateFormatPreferredIds
        case migrateWidgetLayoutPreferences
        case migrateTransparentWidgets
        case migrateTransparentWidgetsToPanelAppearance
        case migrateTracksSortModeKeysAndFormat
        case migrateCoordinateGridFormatIds
        case migrateKeepScreenOnMode
        case migrateLegacyRouteWidgets
        case migrateTerrainTransparencyToAlpha255
        case migrateLastUsedFavoriteIcons
        case migrateWidgetVisibilityArrays
        case migrateTerrainShadowsToRelief3D
    }
    
    private enum LegacyWidgetPanelOrder {
        static let top = [
            [WidgetType.coordinatesMapCenter.id, WidgetType.coordinatesCurrentLocation.id, WidgetType.streetName.id,
             WidgetType.markersTopBar.id, WidgetType.lanes.id],
            [WidgetType.nextTurn.id, WidgetType.coordinatesMapCenter.id, WidgetType.coordinatesCurrentLocation.id,
             WidgetType.streetName.id, WidgetType.markersTopBar.id, WidgetType.lanes.id]
        ]
        static let bottom = [
            [WidgetType.elevationProfile.id],
            [WidgetType.routeInfo.id, WidgetType.elevationProfile.id]
        ]
    }

    private struct HudMigrationScenario {
        let need: Bool
        let x: CGFloat
        let y: CGFloat
        let parentWidth: CGFloat
        let parentHeight: CGFloat
        let pref: OACommonLong
    }

    static let shared = MigrationManager()
    static let importExportVersionMigration2 = 2
    
    let defaults = UserDefaults.standard
    private let settings = OAAppSettings.sharedManager()
    private let routeRecalculationDisableMode = -1.0
    private let terrainShadowsMode = "terrainShadows"

    private override init() {}

    func migrateIfNeeded(_ isFirstLaunch: Bool) {
        if isFirstLaunch {
            MigrationKey.allCases.forEach { defaults.set(true, forKey: $0.rawValue) }
        } else {
            if !defaults.bool(forKey: MigrationKey.migrateWidgetVisibilityArrays.rawValue) {
                migrateWidgetVisibilityArrays(OAApplicationMode.allPossibleValues())
                defaults.set(true, forKey: MigrationKey.migrateWidgetVisibilityArrays.rawValue)
            }

            /*  Migration 1, sync with android

                widget panels:

                top_widget_panel_order -> widget_top_panel_order
                bottom_widget_panel_order -> widget_bottom_panel_order

                BLE sensor widget IDs:

                heartRate -> ant_heart_rate
                bicycleCadence -> ant_bicycle_cadence
                bicycleDistance -> ant_bicycle_distance
                bicycleSpeed -> ant_bicycle_speed
                temperature -> temperature_sensor

                saved device ids:

                OATrackRecordingNone -> ""
                OATrackRecordingAnyConnected -> any_connected_device_write_sensor_data_to_track_key */

            if !defaults.bool(forKey: MigrationKey.migrationChangeWidgetIds1Key.rawValue) {
                changeWidgetIdsMigration1()
                defaults.set(true, forKey: MigrationKey.migrationChangeWidgetIds1Key.rawValue)
            }
            if !defaults.bool(forKey: MigrationKey.migrationChangeQuickActionIds1Key.rawValue) {
                changeQuickActionIdsMigration1()
                migrateActionButtons()
                defaults.set(true, forKey: MigrationKey.migrationChangeQuickActionIds1Key.rawValue)
            }
            if !defaults.bool(forKey: MigrationKey.migrationLocationNavigationIconsKey.rawValue) {
                migrateLocationNavigationIcons()
                defaults.set(true, forKey: MigrationKey.migrationLocationNavigationIconsKey.rawValue)
            }
            if !defaults.bool(forKey: MigrationKey.migrationChangeTerrainIds1Key.rawValue) {
                changeTerrainSettingsMigration1()
                defaults.set(true, forKey: MigrationKey.migrationChangeTerrainIds1Key.rawValue)
            }
            if !defaults.bool(forKey: MigrationKey.migrationTerrainModeDefaultPreferences.rawValue) {
                migrateTerrainModeDefaultPreferences()
                defaults.set(true, forKey: MigrationKey.migrationTerrainModeDefaultPreferences.rawValue)
            }
            if !defaults.bool(forKey: MigrationKey.migrateExternalInputDevicePreferenceType.rawValue) {
                migrateExternalInputDevicePreferenceType()
                defaults.set(true, forKey: MigrationKey.migrateExternalInputDevicePreferenceType.rawValue)
            }
            if !defaults.bool(forKey: MigrationKey.migrationHudButtonPositionsKey.rawValue) {
                migrateHudButtonPositions()
                defaults.set(true, forKey: MigrationKey.migrationHudButtonPositionsKey.rawValue)
            }
            if !defaults.bool(forKey: MigrationKey.migrateRouteRecalculationValues.rawValue) {
                migrateRouteRecalulationValues()
                defaults.set(true, forKey: MigrationKey.migrateRouteRecalculationValues.rawValue)
            }
            if !defaults.bool(forKey: MigrationKey.migrateLocationIconSizeAndCourseIconSize.rawValue) {
                migrateLocationIconSizeAndCourseIconSize()
                defaults.set(true, forKey: MigrationKey.migrateLocationIconSizeAndCourseIconSize.rawValue)
            }
            if !defaults.bool(forKey: MigrationKey.migrateAstronomyPreferences.rawValue) {
                migrateAstronomyPreferences()
                defaults.set(true, forKey: MigrationKey.migrateAstronomyPreferences.rawValue)
            }
            if !defaults.bool(forKey: MigrationKey.migrateWidgetLayoutPreferences.rawValue) {
                migrateWidgetLayoutPreferences()
                defaults.set(true, forKey: MigrationKey.migrateWidgetLayoutPreferences.rawValue)
            }
            if !defaults.bool(forKey: MigrationKey.migrateTransparentWidgets.rawValue) {
                migrateTransparentWidgets()
                defaults.set(true, forKey: MigrationKey.migrateTransparentWidgets.rawValue)
            }
            if !defaults.bool(forKey: MigrationKey.migrateTransparentWidgetsToPanelAppearance.rawValue) {
                migrateTransparentWidgetsToPanelAppearance()
                defaults.set(true, forKey: MigrationKey.migrateTransparentWidgetsToPanelAppearance.rawValue)
            }
            if !defaults.bool(forKey: MigrationKey.migrateCoordinateFormatPreferredIds.rawValue) {
                settings.coordinateFormatSettingsStorage.migrateFromLegacyIfNeeded()
                defaults.set(true, forKey: MigrationKey.migrateCoordinateFormatPreferredIds.rawValue)
            }
            if !defaults.bool(forKey: MigrationKey.migrateTracksSortModeKeysAndFormat.rawValue) {
                migrateTracksSortModeKeysAndFormat()
                defaults.set(true, forKey: MigrationKey.migrateTracksSortModeKeysAndFormat.rawValue)
            }
            if !defaults.bool(forKey: MigrationKey.migrateKeepScreenOnMode.rawValue) {
                migrateKeepScreenOnMode()
                defaults.set(true, forKey: MigrationKey.migrateKeepScreenOnMode.rawValue)
            }
            if !defaults.bool(forKey: MigrationKey.migrateCoordinateGridFormatIds.rawValue) {
                migrateCoordinateGridFormatIds()
                defaults.set(true, forKey: MigrationKey.migrateCoordinateGridFormatIds.rawValue)
            }
            if !defaults.bool(forKey: MigrationKey.migrateTerrainShadowsToRelief3D.rawValue) {
                migrateTerrainShadowsToRelief3D()
                defaults.set(true, forKey: MigrationKey.migrateTerrainShadowsToRelief3D.rawValue)
            }
            if !defaults.bool(forKey: MigrationKey.migrateTerrainTransparencyToAlpha255.rawValue) {
                migrateTerrainTransparencyToAlpha255()
                defaults.set(true, forKey: MigrationKey.migrateTerrainTransparencyToAlpha255.rawValue)
            }
            if !defaults.bool(forKey: MigrationKey.migrateLastUsedFavoriteIcons.rawValue) {
                migrateLastUsedFavoriteIcons()
                defaults.set(true, forKey: MigrationKey.migrateLastUsedFavoriteIcons.rawValue)
            }
        }
    }

    private func migrateLastUsedFavoriteIcons() {
        let storedIcons = settings.lastUsedFavIcons.get()
        let icons = settings.lastUsedFavIcons.normalizedIcons(storedIcons)
        if icons != storedIcons {
            settings.lastUsedFavIcons.set(icons)
        }
    }

    private func migrateCoordinateGridFormatIds() {
        let pref = settings.coordinateGridFormat
        for mode in OAApplicationMode.allPossibleValues() {
            if pref.isSet(for: mode) {
                pref.set(pref.get(mode), mode: mode)
            } else {
                let legacyFormat = Int(settings.settingGeoFormat.get(mode))
                pref.set(
                    CoordinateFormatIds.fromOldFormat(legacyFormat) ?? GridFormatWrapper.defaultFormatId,
                    mode: mode
                )
            }
        }
    }

    private func migrateTransparentWidgets() {
        let legacyPreference = OACommonBoolean.withKey("transparentMapTheme", defValue: false).makeProfile()
        let layoutModes: [ScreenLayoutMode?] = [nil] + ScreenLayoutMode.allCases.map { Optional($0) }
        for appMode in OAApplicationMode.allPossibleValues() {
            guard legacyPreference.isSet(for: appMode) else { continue }
            let value = legacyPreference.get(appMode)
            for layoutMode in layoutModes {
                let preference = settings.transparentWidgets(
                    layoutMode.map { NSNumber(value: $0.rawValue) }
                )
                if !preference.isSet(for: appMode) {
                    preference.set(value, mode: appMode)
                }
            }
        }
    }

    private func migrateTransparentWidgetsToPanelAppearance() {
        OAAppSettings.performBatchedPreferenceNotifications { [self] in
            let layoutModes: [ScreenLayoutMode?] = [nil] + ScreenLayoutMode.allCases.map { Optional($0) }
            for appMode in OAApplicationMode.allPossibleValues() {
                for layoutMode in layoutModes {
                    let preference = settings.transparentWidgets(
                        layoutMode.map { NSNumber(value: $0.rawValue) }
                    )
                    guard preference.isSet(for: appMode) else { continue }
                    if preference.get(appMode) {
                        let appearanceSettings = WidgetPanelAppearanceSettings(appMode: appMode,
                                                                                layoutMode: layoutMode)
                        for panel in WidgetsPanel.values {
                            appearanceSettings.setBackgroundMode(.transparent, for: panel)
                        }
                    }
                    preference.resetMode(toDefault: appMode)
                }
            }
        }
    }

    @nonobjc
    func migrateWidgetVisibilityArrays(_ modes: [OAApplicationMode]) {
        let preferences = [settings.mapInfoControls] + ScreenLayoutMode.allCases.map {
            settings.mapInfoControls(NSNumber(value: $0.rawValue))
        }
        for mode in modes {
            for preference in preferences where preference.isSet(for: mode) {
                guard let entries = preference.getPrefValue(mode) as? [Any] else { continue }
                // Older imports split semicolon-separated IDs into arrays of arrays.
                let ids = entries.flatMap { entry in
                    (entry as? [Any] ?? [entry]).compactMap { $0 as? String }
                }
                let visibility = ids.filter { !$0.isEmpty }.joined(separator: SETTINGS_SEPARATOR)
                preference.restoreProfileString(visibility, mode: mode)
            }
        }
    }

    private func migrateWidgetLayoutPreferences() {
        let sourceVisibility = settings.mapInfoControls(nil)
        let sourceCustomKeys = settings.customWidgetKeys(nil)
        let sourcePanelOrders = WidgetsPanel.values.map { panel in
            (panel, settings.widgetPanelOrder(panel, screenLayoutMode: nil))
        }
        for appMode in OAApplicationMode.allPossibleValues() {
            for screenLayoutMode in ScreenLayoutMode.allCases {
                let layoutMode = NSNumber(value: screenLayoutMode.rawValue)
                let targetVisibility = settings.mapInfoControls(layoutMode)
                if sourceVisibility.isSet(for: appMode), !targetVisibility.isSet(for: appMode) {
                    targetVisibility.set(sourceVisibility.get(appMode), mode: appMode)
                }

                let targetCustomKeys = settings.customWidgetKeys(layoutMode)
                if sourceCustomKeys.isSet(for: appMode), !targetCustomKeys.isSet(for: appMode) {
                    targetCustomKeys.set(sourceCustomKeys.get(appMode), mode: appMode)
                }

                for (panel, sourceOrder) in sourcePanelOrders {
                    let targetOrder = settings.widgetPanelOrder(panel, screenLayoutMode: layoutMode)
                    if sourceOrder.isSet(for: appMode), !targetOrder.isSet(for: appMode) {
                        targetOrder.set(sourceOrder.get(appMode), mode: appMode)
                    }
                }
            }
            if !defaults.bool(forKey: MigrationKey.migrateLegacyRouteWidgets.rawValue) {
                keepLegacyRouteWidgetsForCustomizedProfiles()
                defaults.set(true, forKey: MigrationKey.migrateLegacyRouteWidgets.rawValue)
            }
        }
    }

    // Terrain shadows were a Terrain mode, now they belong to 3D Relief and have their own intensity in percent.
    // Runs before migrateTerrainTransparencyToAlpha255: its flag tells if the old value is in percent or 0-255.
    private func migrateTerrainShadowsToRelief3D() {
        guard let plugin = OAPluginsHelper.getPlugin(OASRTMPlugin.self) as? OASRTMPlugin else { return }
        let isAlpha255 = defaults.bool(forKey: MigrationKey.migrateTerrainTransparencyToAlpha255.rawValue)
        let transparencyPref = OACommonInteger.withKey(terrainShadowsMode + "_transparency", defValue: isAlpha255 ? 255 : 100).makeProfile()
        for mode in OAApplicationMode.allPossibleValues() where plugin.terrainModeTypePref.get(mode) == terrainShadowsMode {
            let transparency = transparencyPref.get(mode)
            let shadows = terrainShadowsSettings(transparency: transparency, isAlpha255: isAlpha255, terrainEnabled: plugin.terrainEnabledPref.get(mode))
            plugin.terrainShadowsIntensityPref.set(shadows.intensity, mode: mode)
            if shadows.enableRelief {
                plugin.terrainEnabledPref.set(false, mode: mode)
                plugin.enable3dMapsPref.set(true, mode: mode)
            }

            plugin.terrainModeTypePref.resetMode(toDefault: mode)
        }
    }
    
    private func terrainShadowsSettings(transparency: Int32, isAlpha255: Bool, terrainEnabled: Bool) -> (intensity: Int32, enableRelief: Bool) {
        let intensity = isAlpha255 ? Int32((Double(transparency) / 2.55).rounded()) : transparency
        return (intensity, terrainEnabled && OAIAPHelper.isOsmAndProAvailable())
    }

    // Terrain transparency was stored in percent, now it is 0-255 alpha like on Android.
    private func migrateTerrainTransparencyToAlpha255() {
        for type in TerrainMode.TerrainType.allCases {
            let pref = settings.registerIntPreference(type.name + "_transparency", defValue: Int32(TerrainMode.defaultTransparency(type))).makeProfile()
            for mode in OAApplicationMode.allPossibleValues() where pref.isSet(for: mode) {
                let percent = min(max(pref.get(mode), 0), 100)
                pref.set(Int32((Double(percent) * 2.55).rounded(.up)), mode: mode)
            }
        }
    }
    
    // Sync with android: profiles with customized widgets keep the old route widgets, others get the route info widget
    private func keepLegacyRouteWidgetsForCustomizedProfiles() {
        guard WidgetsAvailabilityHelper.hadLegacyRouteWidgets() else { return }
        let legacyWidgetIds = [WidgetType.intermediateDestination.id, WidgetType.distanceToDestination.id,
                               WidgetType.timeToIntermediate.id, WidgetType.timeToDestination.id]
        for appMode in OAApplicationMode.allPossibleValues() where isWidgetsCustomized(appMode) {
            var visibility = settings.mapInfoControls.get(appMode)
                .components(separatedBy: SETTINGS_SEPARATOR)
                .filter { !$0.isEmpty }
            for widgetId in legacyWidgetIds where !isVisibilityDefined(visibility, widgetId: widgetId) {
                visibility.append(widgetId)
            }
            if !isVisibilityDefined(visibility, widgetId: WidgetType.routeInfo.id) {
                visibility.append(HIDE_PREFIX + WidgetType.routeInfo.id)
            }
            settings.mapInfoControls.set(visibility.map { $0 + SETTINGS_SEPARATOR }.joined(), mode: appMode)
        }
    }

    private func isWidgetsCustomized(_ appMode: OAApplicationMode) -> Bool {
        settings.mapInfoControls.isSet(for: appMode)
            || settings.customWidgetKeys.isSet(for: appMode)
            || WidgetsPanel.values.contains { isWidgetPanelCustomized($0, appMode: appMode) }
    }

    private func isWidgetPanelCustomized(_ panel: WidgetsPanel, appMode: OAApplicationMode) -> Bool {
        let preference = panel.orderPreference(screenLayoutMode: nil)
        guard preference.isSet(for: appMode) else { return false }
        let pages = preference.get(appMode)
        var defaultOrders = [panel.originalOrder()]
        if panel == .topPanel {
            defaultOrders.append(contentsOf: LegacyWidgetPanelOrder.top)
        } else if panel == .bottomPanel {
            defaultOrders.append(contentsOf: LegacyWidgetPanelOrder.bottom)
        }
        return !defaultOrders.contains { order in
            pages == [order]
                || (panel.isPanelVertical && pages == WidgetsPanel.getPagedWidgetIdsWithPages([order]))
        }
    }

    private func isVisibilityDefined(_ visibility: [String], widgetId: String) -> Bool {
        visibility.contains(widgetId)
            || visibility.contains(COLLAPSED_PREFIX + widgetId)
            || visibility.contains(HIDE_PREFIX + widgetId)
    }

    private func changeWidgetIdsMigration1() {
        let externalPlugin = OAPluginsHelper.getPlugin(OAExternalSensorsPlugin.self) as? OAExternalSensorsPlugin
        let externalSensorsPluginPrefs: [OACommonPreference]? = externalPlugin?.getPreferences()
        let changeWidgetIds = [
            "heartRate": "ant_heart_rate",
            "bicycleCadence": "ant_bicycle_cadence",
            "bicycleDistance": "ant_bicycle_distance",
            "bicycleSpeed": "ant_bicycle_speed",
            "temperature": "temperature_sensor"
        ]
        for mode in OAApplicationMode.allPossibleValues() {
            updateExistingWidgetIds(mode,
                                    changeWidgetIds: changeWidgetIds,
                                    panelPreference: settings.topWidgetPanelOrderOld,
                                    newPanelPreference: settings.topWidgetPanelOrder)
            
            updateExistingWidgetIds(mode,
                                    changeWidgetIds: changeWidgetIds,
                                    panelPreference: settings.bottomWidgetPanelOrderOld,
                                    newPanelPreference: settings.bottomWidgetPanelOrder)
            
            updateExistingWidgetIds(mode,
                                    changeWidgetIds: changeWidgetIds,
                                    panelPreference: settings.leftWidgetPanelOrder)
            
            updateExistingWidgetIds(mode,
                                    changeWidgetIds: changeWidgetIds,
                                    panelPreference: settings.rightWidgetPanelOrder)
            
            updateCustomWidgetKeys(mode, changeWidgetIds: changeWidgetIds)
            updateMapInfoControls(mode, changeWidgetIds: changeWidgetIds)
            
            if let externalPlugin, let externalSensorsPluginPrefs {
                for pref in externalSensorsPluginPrefs {
                    let value = pref.toStringValue(mode)
                    if value == "OATrackRecordingNone" {
                        pref.setValueFrom("", appMode: mode)
                    } else if value == "OATrackRecordingAnyConnected" {
                        pref.setValueFrom(externalPlugin.getAnyConnectedDeviceId(), appMode: mode)
                    }
                }
            }
        }
    }

    private func updateExistingWidgetIds(_ appMode: OAApplicationMode,
                                         changeWidgetIds: [String: String],
                                         panelPreference: OACommonListOfStringList,
                                         newPanelPreference: OACommonListOfStringList? = nil) {
        let pages = panelPreference.get(appMode)
        if newPanelPreference == nil {
            guard (pages.flatMap({ $0 }).contains { changeWidgetIds.keys.contains(WidgetType.getDefaultWidgetId($0)) }) else { return }
        }

        var newPages = [[String]]()
        for page in pages {
            newPages.append(getUpdatedWidgetIds(page, changeWidgetIds: changeWidgetIds))
        }
        if pages != newPages {
            panelPreference.set(newPages, mode: appMode)
        }
        if let newPanelPreference {
            newPanelPreference.set(newPages, mode: appMode)
        }
    }

    private func updateCustomWidgetKeys(_ appMode: OAApplicationMode, changeWidgetIds: [String: String]) {
        let customWidgetKeys: OACommonStringList = OAAppSettings.sharedManager().customWidgetKeys
        let customIds = customWidgetKeys.get(appMode)
        guard (customIds.contains { changeWidgetIds.keys.contains(WidgetType.getDefaultWidgetId($0)) }) else { return }

        let newCustomIds = getUpdatedWidgetIds(customIds, changeWidgetIds: changeWidgetIds)
        if customIds != newCustomIds {
            customWidgetKeys.set(newCustomIds, mode: appMode)
        }
    }

    private func updateMapInfoControls(_ appMode: OAApplicationMode, changeWidgetIds: [String: String]) {
        let mapInfoControls: OACommonString = OAAppSettings.sharedManager().mapInfoControls
        let widgetsVisibilityString: String = mapInfoControls.get(appMode)

        let widgetsVisibility = widgetsVisibilityString.components(separatedBy: SETTINGS_SEPARATOR)
        if !widgetsVisibility.contains(where: { changeWidgetIds.keys.contains(WidgetType.getDefaultWidgetId($0)) }) {
            return
        }

        let newWidgetsVisibility = getUpdatedWidgetIds(widgetsVisibility, changeWidgetIds: changeWidgetIds)
        if widgetsVisibility != newWidgetsVisibility {
            mapInfoControls.set(newWidgetsVisibility.joined(separator: SETTINGS_SEPARATOR), mode: appMode)
            changeWidgetPrefs1(appMode, oldWidgetIds: widgetsVisibility, changeWidgetIds: changeWidgetIds)
        }
    }

    private func changeWidgetPrefs1(_ appMode: OAApplicationMode, oldWidgetIds: [String], changeWidgetIds: [String: String]) {
        if let plugin = OAPluginsHelper.getPlugin(OAExternalSensorsPlugin.self) as? OAExternalSensorsPlugin {
            for oldCustomWidgetId in oldWidgetIds {
                let oldOriginalWidgetId = oldCustomWidgetId.substring(to: Int(oldCustomWidgetId.index(of: MapWidgetInfo.DELIMITER)))
                if let newOriginalWidgetId = changeWidgetIds[oldOriginalWidgetId] {
                    let hasCustomSuffix = oldCustomWidgetId.contains(MapWidgetInfo.DELIMITER)
                    let newCustomWidgetId = oldCustomWidgetId.replacingOccurrences(of: oldOriginalWidgetId, with: newOriginalWidgetId)
                    if let widgetType = WidgetType.getById(newCustomWidgetId) {
                        let appModeStringKey: String = appMode.stringKey
                        var prefKeySuffix = hasCustomSuffix ? oldCustomWidgetId : ""

                        // sync preference key and value for saved BLE sensor devices

                        let useAnyDevicePrefKey = "\(widgetType.title)_useAnyDevicePref_\(prefKeySuffix)_\(appModeStringKey)"
                        if let useAnyDevicePref = defaults.object(forKey: useAnyDevicePrefKey) as? Bool,
                           let fieldType = plugin.getWidgetDataFieldTypeName(byWidgetId: newOriginalWidgetId) {
                            let newPrefKey = fieldType + (hasCustomSuffix ? newCustomWidgetId : "")
                            let newPref: OACommonString = settings.registerStringPreference(newPrefKey, defValue: plugin.getAnyConnectedDeviceId())
                            if !useAnyDevicePref {
                                let oldPrefKey = "\(widgetType.title)\(oldCustomWidgetId)_\(appModeStringKey)"
                                if let oldPref = defaults.string(forKey: oldPrefKey) {
                                    newPref.set(oldPref, mode: appMode)
                                }
                            }
                        }

                        // sync show_icon preference key of simple widgets

                        prefKeySuffix = hasCustomSuffix ? "_\(prefKeySuffix)" : ""
                        let hideIconPrefKey = "\(widgetType.title)kHideIconPref\(prefKeySuffix)_\(appModeStringKey)"
                        if let hideIconPref = defaults.object(forKey: hideIconPrefKey) as? Bool {
                            var newPrefKey = "simple_widget_show_icon\(widgetType.id)"
                            if hasCustomSuffix {
                                newPrefKey = newPrefKey.appending(newCustomWidgetId)
                            }
                            let newPref: OACommonBoolean = settings.registerBooleanPreference(newPrefKey, defValue: true)
                            if !hideIconPref {
                                newPref.set(hideIconPref, mode: appMode)
                            }
                        }

                        // sync size preference key of simple widgets

                        let sizeStylePrefKey = "\(widgetType.title)kSizeStylePref\(prefKeySuffix)_\(appModeStringKey)"
                        if let sizeStylePref = defaults.object(forKey: sizeStylePrefKey) as? Int {
                            var newPrefKey = "simple_widget_show_icon\(widgetType.id)"
                            if hasCustomSuffix {
                                newPrefKey = newPrefKey.appending(newCustomWidgetId)
                            }
                            let newPref: OACommonWidgetSizeStyle = settings.registerWidgetSizeStylePreference(newPrefKey, defValue: .medium)
                            if sizeStylePref != EOAWidgetSizeStyle.medium.rawValue {
                                newPref.set(EOAWidgetSizeStyle(rawValue: sizeStylePref) ?? .medium, mode: appMode)
                            }
                        }
                    }
                }
            }
        }
    }

    private func getUpdatedWidgetIds(_ widgetIds: [String], changeWidgetIds: [String: String]) -> [String] {
        var newWidgetsList = [String]()
        for widgetId in widgetIds {
            let originalId = WidgetType.getDefaultWidgetId(widgetId)
            if let newId = changeWidgetIds[originalId], !newId.isEmpty {
                newWidgetsList.append(widgetId.replacingOccurrences(of: originalId, with: newId))
            } else {
                newWidgetsList.append(widgetId)
            }
        }
        return newWidgetsList
    }

    private func changeQuickActionIdsMigration1() {
        let prefKey = "quickActionsList"
        if let pref = defaults.string(forKey: prefKey), let jsonData = pref.data(using: .utf8),
           let arr = try? JSONSerialization.jsonObject(with: jsonData, options: []) as? [[String: Any]] {
            let changeQuickActionIntStringIds = [
                Pair(4, "transport.showhide"): OAShowHideTransportLinesAction.getType(),
                Pair(31, "osmedit.showhide"): OAShowHideLocalOSMChanges.getType(),
                Pair(32, "nav.directions"): OANavDirectionsFromAction.getType(),
                Pair(36, "weather.temperature.showhide"): ShowHideTemperatureAction.getType(),
                Pair(37, "weather.pressure.showhide"): ShowHideAirPressureAction.getType(),
                Pair(38, "weather.wind.showhide"): ShowHideWindAction.getType(),
                Pair(39, "weather.cloud.showhide"): ShowHideCloudAction.getType(),
                Pair(40, "weather.precipitation.showhide"): ShowHidePrecipitationAction.getType()
            ]
            let excludedIds = [
                Pair(4, "favorites.showhide"),
                Pair(31, "transport.showhide"),
                Pair(32, "profile.change"),
                Pair(39, "temperature.layer.showhide"),
                Pair(40, "precipitation.layer.showhide")
            ]
            var mutableArr = arr
            for i in 0..<mutableArr.count {
                var data = mutableArr[i]
                let id = data["type"] as? Int
                let stringId = data["actionType"] as? String
                if let index = changeQuickActionIntStringIds.firstIndex(where: {
                    (id == -1 && $0.value.stringId == stringId)
                    || (($0.key.first == id || $0.key.second == stringId)
                        && !excludedIds.contains(where: { $0.first == id && $0.second == stringId }))
                }) {
                    let quickActionType = changeQuickActionIntStringIds[index].value
                    data["type"] = quickActionType.id
                    data["actionType"] = quickActionType.stringId
                    if let oldName = data["name"] as? String,
                       (oldName.contains(changeQuickActionIntStringIds[index].key.second) || oldName.contains(quickActionType.stringId)) {
                        data["name"] = quickActionType.name
                    }
                    mutableArr[i] = data
                } else {
                    let isMapSource = stringId == "mapsource.change"
                    let isProfile = stringId == "profile.change"
                    if isMapSource || isProfile, let params = data["params"] as? [AnyHashable: Any] {
                        var newParams = params
                        if isMapSource {
                            if let sourceParams = newParams["source"] as? [[String]] {
                                var newSourceParams = [[String]]()
                                for sourcePair in sourceParams {
                                    if sourcePair.first == "type_default", let sourceValue = sourcePair.last {
                                        newSourceParams.append(["LAYER_OSM_VECTOR", sourceValue])
                                    } else {
                                        newSourceParams.append(sourcePair)
                                    }
                                }
                                newParams["source"] = newSourceParams
                            }
                        } else if isProfile {
                            newParams.removeValue(forKey: "iconsColors")
                            newParams.removeValue(forKey: "iconsNames")
                            newParams.removeValue(forKey: "names")
                            newParams["profiles"] = newParams.removeValue(forKey: "stringKeys")
                        }
                        data["params"] = newParams
                        mutableArr[i] = data
                    }
                }
            }
            if !dictionariesAreEqual(arr, mutableArr) {
                if let newData = try? JSONSerialization.data(withJSONObject: mutableArr) {
                    if let newValue = String(data: newData, encoding: .utf8) {
                        defaults.set(newValue, forKey: prefKey)
                    }
                }
            }
        }
    }

    private func dictionariesAreEqual(_ leftArr: [[String: Any]], _ rightArr: [[String: Any]]) -> Bool {
        guard leftArr.count == rightArr.count else { return false }
        for (index, leftDict) in leftArr.enumerated() {
            let rightDict = rightArr[index]
            if !NSDictionary(dictionary: leftDict).isEqual(to: rightDict) {
                return false
            }
        }
        return true
    }
    
    private func migrateLocationNavigationIcons() {
        for appMode in OAApplicationMode.allPossibleValues() {
            let oldLocationIconPref = OACommonInteger.withKey("locationIcon", defValue: 0).makeProfile()
            switch oldLocationIconPref.get(appMode) {
            case 0:
                settings.locationIcon.set(OALocationIcon.default().name(), mode: appMode)
            case 1:
                settings.locationIcon.set(OALocationIcon.car().name(), mode: appMode)
            case 2:
                settings.locationIcon.set(OALocationIcon.bicycle().name(), mode: appMode)
            default:
                settings.locationIcon.set(OALocationIcon.default().name(), mode: appMode)
            }
            let oldNavigationIconPref = OACommonInteger.withKey("navigationIcon", defValue: 0).makeProfile()
            switch oldNavigationIconPref.get(appMode) {
            case 0:
                settings.navigationIcon.set(OALocationIcon.movement_DEFAULT().name(), mode: appMode)
            case 1:
                settings.navigationIcon.set(OALocationIcon.movement_NAUTICAL().name(), mode: appMode)
            case 2:
                settings.navigationIcon.set(OALocationIcon.movement_CAR().name(), mode: appMode)
            default:
                settings.navigationIcon.set(OALocationIcon.movement_DEFAULT().name(), mode: appMode)
            }
        }
    }

    private func migrateActionButtons() {
        let helper = OAMapButtonsHelper.sharedInstance()
        guard let buttonState = helper.getButtonState(byId: QuickActionButtonState.defaultButtonId) else {
            return
        }
        
        let oldStatePref = OACommonBoolean.withKey("qiuckActionIsOn", defValue: false).makeProfile()
        for appMode in OAApplicationMode.allPossibleValues() {
            buttonState.statePref.set(oldStatePref.get(appMode), mode: appMode)
            settings.quickActionButtons.set([QuickActionButtonState.defaultButtonId], mode: appMode)
        }
        
        if let value = defaults.string(forKey: "quickActionsList"), !value.isEmpty {
            for appMode in OAApplicationMode.allPossibleValues() {
                buttonState.quickActionsPref.set(value, mode: appMode)
            }
        }
        
        let oldQuickActionPortraitX = OACommonDouble.withKey("quickActionPortraitX", defValue: 0)
        let oldQuickActionPortraitY = OACommonDouble.withKey("quickActionPortraitY", defValue: 0)
        let oldQuickActionLandscapeX = OACommonDouble.withKey("quickActionLandscapeX", defValue: 0)
        let oldQuickActionLandscapeY = OACommonDouble.withKey("quickActionLandscapeY", defValue: 0)
            for appMode in OAApplicationMode.allPossibleValues() {
                buttonState.fabMarginPref.setPortraitFabMargin(appMode,
                                                               x: Int32(oldQuickActionPortraitX.get(appMode)),
                                                               y: Int32(oldQuickActionPortraitY.get(appMode)))
                buttonState.fabMarginPref.setLandscapeFabMargin(appMode,
                                                                x: Int32(oldQuickActionLandscapeX.get(appMode)),
                                                                y: Int32(oldQuickActionLandscapeY.get(appMode)))
            }

        helper.updateActiveActions()

        if let map3DModeState = helper.getMap3DButtonState() as Map3DButtonState? {
            let oldMap3DPortraitX = OACommonDouble.withKey("map3dModePortraitX", defValue: 0)
            let oldMap3DPortraitY = OACommonDouble.withKey("map3dModePortraitY", defValue: 0)
            let oldMap3DLandscapeX = OACommonDouble.withKey("map3dModeLandscapeX", defValue: 0)
            let oldMap3DLandscapeY = OACommonDouble.withKey("map3dModeLandscapeY", defValue: 0)
                for appMode in OAApplicationMode.allPossibleValues() {
                    map3DModeState.fabMarginPref.setPortraitFabMargin(appMode,
                                                                      x: Int32(oldMap3DPortraitX.get(appMode)),
                                                                      y: Int32(oldMap3DPortraitY.get(appMode)))
                    map3DModeState.fabMarginPref.setLandscapeFabMargin(appMode,
                                                                       x: Int32(oldMap3DLandscapeX.get(appMode)),
                                                                       y: Int32(oldMap3DLandscapeY.get(appMode)))
                }
        }

        if let compassState = helper.getCompassButtonState() as CompassButtonState? {
            let oldCompassMode = OACommonInteger.withKey("compassMode", defValue: CompassVisibility.visibleIfMapRotated.rawValue)
            for appMode in OAApplicationMode.allPossibleValues() {
                compassState.visibilityPref.set(oldCompassMode.get(appMode), mode: appMode)
            }
        }
    }

    private func changeTerrainSettingsMigration1() {
        if let plugin = OAPluginsHelper.getPlugin(OASRTMPlugin.self) as? OASRTMPlugin {
            if let newTerrain = plugin.terrainEnabledPref,
               let newTerrainMode = plugin.terrainModeTypePref {
                
                let oldTerrainMode = OACommonInteger.withKey("terrainType", defValue: 0)
                let oldLastTerrainMode = OACommonInteger.withKey("lastTerrainType", defValue: 1)
                
                for appMode in OAApplicationMode.allPossibleValues() {
                    let oldValue = oldTerrainMode.get(appMode)
                    if oldValue == 0 {
                        newTerrain.set(false, mode: appMode)
                        newTerrainMode.set(oldLastTerrainMode.get(appMode) == 2 ? "slope" : "hillshade", mode: appMode)
                    } else {
                        newTerrain.set(true, mode: appMode)
                        newTerrainMode.set(oldValue == 2 ? "slope" : "hillshade", mode: appMode)
                    }
                }
            }

            let oldHillshadeMinZoom = OACommonInteger.withKey("hillshadeMinZoom", defValue: 3)
            let oldHillshadeMaxZoom = OACommonInteger.withKey("hillshadeMaxZoom", defValue: 16)
            let oldSlopeMinZoom = OACommonInteger.withKey("slopeMinZoom", defValue: 3)
            let oldSlopeMaxZoom = OACommonInteger.withKey("slopeMaxZoom", defValue: 16)

            let oldHillshadeAlpha = OACommonDouble.withKey("hillshadeAlpha", defValue: 0.45)
            let oldSlopeAlpha = OACommonDouble.withKey("slopeAlpha", defValue: 0.35)

            let terrainMode = plugin.getTerrainMode()
            for appMode in OAApplicationMode.allPossibleValues() {
                if plugin.terrainModeTypePref.get(appMode) == TerrainMode.TerrainType.hillshade.name {
                    terrainMode?.setZoomValues(minZoom: oldHillshadeMinZoom.get(appMode), maxZoom: oldHillshadeMaxZoom.get(appMode), mode: appMode)
                    terrainMode?.setTransparency(Int32(oldHillshadeAlpha.get(appMode) / 0.01), mode: appMode)
                } else {
                    terrainMode?.setZoomValues(minZoom: oldSlopeMinZoom.get(appMode), maxZoom: oldSlopeMaxZoom.get(appMode), mode: appMode)
                    terrainMode?.setTransparency(Int32(oldSlopeAlpha.get(appMode) / 0.01), mode: appMode)
                }
            }
        }
    }

    private func migrateTerrainModeDefaultPreferences() {
        let oldDefaultMinZoomPref = OACommonInteger.withKey(TerrainMode.defaultKey + "_min_zoom", defValue: 0)
        let oldDefaultMaxZoomPref = OACommonInteger.withKey(TerrainMode.defaultKey + "_max_zoom", defValue: 0)
        let oldDefaultTransparencyPref = OACommonInteger.withKey(TerrainMode.defaultKey + "_transparency", defValue: 0)

        for mode in OAApplicationMode.allPossibleValues() {
            let oldMinZoom = oldDefaultMinZoomPref.get(mode)
            let oldMaxZoom = oldDefaultMaxZoomPref.get(mode)
            let oldTransparencyZoom = oldDefaultTransparencyPref.get(mode)
            for terrainMode in TerrainMode.values where terrainMode.isDefaultMode() && terrainMode.type != .height {
                if oldDefaultMinZoomPref.isSet(for: mode),
                   oldDefaultMaxZoomPref.isSet(for: mode) {
                    terrainMode.setZoomValues(minZoom: oldMinZoom,
                                              maxZoom: oldMaxZoom)
                }
                if oldDefaultTransparencyPref.isSet(for: mode) {
                    terrainMode.setTransparency(oldTransparencyZoom)
                }
            }
        }
    }
    
    private func migrateExternalInputDevicePreferenceType() {
        let settings = OAAppSettings.sharedManager()
        let oldExternalInputDevicePref = OACommonInteger.withKey("settingExternalInputDeviceKey", defValue: 1)
        
        for appMode in OAApplicationMode.allPossibleValues() {
            switch oldExternalInputDevicePref.get(appMode) {
            case 0:
                settings.settingExternalInputDevice.set(NoneDeviceProfile.deviceId, mode: appMode)
            case 1:
                settings.settingExternalInputDevice.set(KeyboardDeviceProfile.deviceId, mode: appMode)
            case 2:
                settings.settingExternalInputDevice.set(WunderLINQDeviceProfile.deviceId, mode: appMode)
            default:
                settings.settingExternalInputDevice.set(KeyboardDeviceProfile.deviceId, mode: appMode)
            }
        }
    }
    
    private func migrateHudButtonPositions() {
        let helper = OAMapButtonsHelper.sharedInstance()
        let screenWidth = CGFloat(OAUtilities.calculateScreenWidth())
        let screenHeight = CGFloat(OAUtilities.calculateScreenHeight())
        let portraitWidth = min(screenWidth, screenHeight)
        let portraitHeight = max(screenWidth, screenHeight)
        let landscapeWidth = max(screenWidth, screenHeight)
        let landscapeHeight = min(screenWidth, screenHeight)
        let cellSizePt = CGFloat(ButtonPositionSize.companion.CELL_SIZE_DP)
        let buttonCells = Int32(50 / cellSizePt) + 1
        let buttonSizePt = CGFloat(buttonCells) * cellSizePt
        var items: [(id: String, fab: FabMarginPreference)] = []
        let map3DState = helper.getMap3DButtonState()
        items.append((id: Map3DButtonState.map3DHudId, fab: map3DState.fabMarginPref))
        var quickIds = Set<String>()
        for mode in OAApplicationMode.allPossibleValues() {
            for qid in OAAppSettings.sharedManager().quickActionButtons.get(mode) {
                quickIds.insert(qid)
            }
        }
        
        if quickIds.isEmpty {
            quickIds.insert(QuickActionButtonState.defaultButtonId)
        }
        
        for qid in quickIds {
            if let quickState = helper.getButtonState(byId: qid) {
                items.append((id: qid, fab: quickState.fabMarginPref))
            }
        }
        
        for (hudId, fabPref) in items {
            let portraitPref = settings.registerLongPreference("\(hudId)_position_portrait", defValue: -1).makeProfile()
            let landscapePref = settings.registerLongPreference("\(hudId)_position_landscape", defValue: -1).makeProfile()
            for mode in OAApplicationMode.allPossibleValues() {
                let needPortrait = portraitPref.get(mode) == -1
                let needLandscape = landscapePref.get(mode) == -1
                if !needPortrait && !needLandscape {
                    continue
                }
                
                let portMargin = fabPref.getPortraitFabMargin(mode)
                let landMargin = fabPref.getLandscapeFabMargin(mode)
                let portX = CGFloat(portMargin.first?.doubleValue ?? 0)
                let portY = CGFloat(portMargin.last?.doubleValue ?? 0)
                let landX = CGFloat(landMargin.first?.doubleValue ?? 0)
                let landY = CGFloat(landMargin.last?.doubleValue ?? 0)
                let scenarios = [HudMigrationScenario(need: needPortrait, x: portX, y: portY, parentWidth: portraitWidth, parentHeight: portraitHeight, pref: portraitPref), HudMigrationScenario(need: needLandscape, x: landX, y: landY, parentWidth: landscapeWidth, parentHeight: landscapeHeight, pref: landscapePref)]
                for scn in scenarios where scn.need && scn.x > 0 && scn.y > 0 {
                    let distRight = max(0, scn.parentWidth - scn.x - buttonSizePt)
                    let distBottom = max(0, scn.parentHeight - scn.y - buttonSizePt)
                    let pos = ButtonPositionSize(id: hudId)
                    pos.setSize(width8dp: buttonCells, height8dp: buttonCells)
                    pos.setPositionHorizontal(posH: ButtonPositionSize.companion.POS_RIGHT)
                    pos.setPositionVertical(posV: ButtonPositionSize.companion.POS_BOTTOM)
                    pos.setMoveHorizontal()
                    pos.setMoveVertical()
                    pos.calcGridPositionFromPixel(dpToPix: 1.0, widthPx: Int32(scn.parentWidth.rounded()), heightPx: Int32(scn.parentHeight.rounded()), gravLeft: false, x: Int32(max(0, distRight.rounded())), gravTop: false, y: Int32(max(0, distBottom.rounded())))
                    scn.pref.set(Int(pos.toLongValue()), mode: mode)
                }
            }
        }
    }
    
    private func migrateRouteRecalulationValues() {
        let settings = OAAppSettings.sharedManager()
        for appMode in OAApplicationMode.allPossibleValues() {
            if settings.routeRecalculationDistance.get(appMode) == routeRecalculationDisableMode && !settings.disableOffrouteRecalc.get(appMode) {
                settings.routeRecalculationDistance.resetMode(toDefault: appMode)
            } else if settings.routeRecalculationDistance.get(appMode) != routeRecalculationDisableMode && settings.disableOffrouteRecalc.get(appMode) {
                settings.routeRecalculationDistance.set(routeRecalculationDisableMode, mode: appMode)
            }
        }
    }

    private func migrateAstronomyPreferences() {
        if let plugin = OAPluginsHelper.getPlugin(AstronomyPlugin.self) as? AstronomyPlugin {
            plugin.migrateLegacyStarWatcherSettingsIfNeeded()
        }
    }
    
    private func migrateTracksSortModeKeysAndFormat() {
        let validValues = Set(TracksSortMode.allCases.map(\.value))
        var tracksSortModes = settings.getTracksSortModes()
        let searchSortMode = settings.searchTracksSortModes.get()
        let needsTitleLookup = tracksSortModes.values.contains { !validValues.contains($0) }
        || !validValues.contains(searchSortMode)
        let valuesByLocalizedTitle = needsTitleLookup ? tracksSortModeValuesByLocalizedTitle() : [:]
        
        for (sortEntryId, storedValue) in tracksSortModes where !validValues.contains(storedValue) {
            if let value = valuesByLocalizedTitle[storedValue] {
                tracksSortModes[sortEntryId] = value
            }
        }

        if !tracksSortModes.isEmpty {
            settings.saveTracksSortModes(tracksSortModes)
        }

        if !validValues.contains(searchSortMode), let value = valuesByLocalizedTitle[searchSortMode] {
            settings.searchTracksSortModes.set(value)
        }
    }

    private func migrateKeepScreenOnMode() {
        for appMode in OAApplicationMode.allPossibleValues() {
            // This migration alone must not mark the profile as changed for Cloud sync.
            let lastModifiedTime = settings.getLastProfileSettingsModifiedTime(appMode)
            settings.keepScreenOn.set(.always, mode: appMode)
            settings.setLastProfileModifiedTime(lastModifiedTime, mode: appMode)
        }
    }

    private func tracksSortModeValuesByLocalizedTitle() -> [String: String] {
        let migrationEntries: [(value: String, localizationKeys: [String])] = [
            (TracksSortMode.nearestToCurrentLocation.value, ["shared_string_nearest", "sort_by_nearest_to_current_location"]),
            (TracksSortMode.nearestToMapCenter.value, ["sort_by_nearest_to_map_center"]),
            (TracksSortMode.lastModified.value, ["sort_last_modified"]),
            (TracksSortMode.nameAZ.value, ["track_sort_az"]),
            (TracksSortMode.nameZA.value, ["track_sort_za"]),
            (TracksSortMode.newestDateFirst.value, ["newest_date_first"]),
            (TracksSortMode.oldestDateFirst.value, ["oldest_date_first"]),
            (TracksSortMode.longestDistanceFirst.value, ["longest_distance_first"]),
            (TracksSortMode.shortestDistanceFirst.value, ["shortest_distance_first"]),
            (TracksSortMode.longestDurationFirst.value, ["longest_duration_first"]),
            (TracksSortMode.shorterDurationFirst.value, ["shorter_duration_first"])
        ]
        // Sentinel returned by Bundle when a localization key is missing, so it is not treated as a saved title.
        let missingTranslation = "__missing_track_sort_mode_translation__"
        let localizationBundles = Bundle.main.localizations.compactMap { languageCode -> Bundle? in
            guard let path = Bundle.main.path(forResource: languageCode, ofType: "lproj") else { return nil }
            return Bundle(path: path)
        }
        var valuesByLocalizedTitle = [String: String]()

        for entry in migrationEntries {
            for localizationKey in entry.localizationKeys {
                for bundle in localizationBundles {
                    let title = bundle.localizedString(forKey: localizationKey, value: missingTranslation, table: nil)
                    guard title != missingTranslation, !title.isEmpty else { continue }
                    // Some legacy translations are identical for two modes. The order above
                    // keeps the value that matches the meaning of the duplicated title.
                    if valuesByLocalizedTitle[title] == nil {
                        valuesByLocalizedTitle[title] = entry.value
                    }
                }
            }
        }

        return valuesByLocalizedTitle
    }

    // MARK: - Import old versions

    func changeJsonMigrationToV2(_ json: [String: Any]) -> [String: String]? {

        // change keys inside old json import file after "Migration 1"

        let changeSettingKeys = [
            "mapInfoControls": "map_info_controls",
            "top_widget_panel_order": "widget_top_panel_order",
            "bottom_widget_panel_order": "widget_bottom_panel_order",
            "shared_string_automatic": "driving_region_automatic",
            "external_input_device": "selected_external_input_device",
            "star_watcher_settings": "astronomy_settings",
            "HILLSHADE_min_zoom": "hillshade_min_zoom",
            "HILLSHADE_max_zoom": "hillshade_max_zoom",
            "HILLSHADE_transparency": "hillshade_transparency",
            "SLOPE_min_zoom": "slope_min_zoom",
            "SLOPE_max_zoom": "slope_max_zoom",
            "SLOPE_transparency": "slope_transparency",
            "HEIGHT_min_zoom": "height_min_zoom",
            "HEIGHT_max_zoom": "height_max_zoom",
            "HEIGHT_transparency": "height_transparency"
        ]

        let changeWidgetIds = [
            "heartRate": "ant_heart_rate",
            "bicycleCadence": "ant_bicycle_cadence",
            "bicycleDistance": "ant_bicycle_distance",
            "bicycleSpeed": "ant_bicycle_speed",
            "temperature": "temperature_sensor"
        ]

        let widgetSettingKeys = [
            "left_widget_panel_order",
            "right_widget_panel_order",
            "widget_top_panel_order",
            "widget_bottom_panel_order",
            "custom_widgets_keys",
            "map_info_controls"
        ]
        
        var settings = json
        let visibilityKeys = ["mapInfoControls", "map_info_controls"] + ScreenLayoutMode.allCases.map {
            "\($0.key)_map_info_controls"
        }
        for key in visibilityKeys where !(settings[key] is String) {
            settings.removeValue(forKey: key)
        }
        if settings["map_info_controls"] != nil {
            settings.removeValue(forKey: "mapInfoControls")
        }
        guard let stringSettings = settings as? [String: String] else { return nil }
        var json = changeRouteRecalculationValuesForJson(stringSettings)
        let replacedKeys = Set(json.keys.compactMap { changeSettingKeys[$0] })
        migrateTerrainShadows(in: &json, replacedKeys: replacedKeys)

        return Dictionary(uniqueKeysWithValues: json.filter { !replacedKeys.contains($0.key) }.map {
            var settingKey = $0
            var value = $1
            if let newKey = changeSettingKeys[settingKey], !newKey.isEmpty {
                settingKey = newKey
            }
            if widgetSettingKeys.contains(settingKey) {
                for (widgetIdOld, widgetIdNew) in changeWidgetIds {
                    value = value.replacingOccurrences(of: "(?<=^|;|,)(\(widgetIdOld))(?=(__|;|,|$)|$)",
                                                       with: widgetIdNew,
                                                       options: .regularExpression)
                }
            }
            return (settingKey, value)
        })
    }

    func changeJsonMigrationToV3(_ jsonArray: [[String: String]]) throws -> [[String: String]] {

        // change keys inside old json import file after "Migration 2"

        let changeQuickActionStringIds = [
            "weather.temperature.showhide": "temperature.layer.showhide",
            "weather.pressure.showhide": "pressure.layer.showhide",
            "weather.wind.showhide": "wind.layer.showhide",
            "weather.cloud.showhide": "cloud.layer.showhide",
            "weather.precipitation.showhide": "precipitation.layer.showhide"
        ]

        return try Array(jsonArray.map {
            var json = $0
            if let stringId = json["actionType"] {
                let isMapSource = stringId == "mapsource.change"
                let isProfile = stringId == "profile.change"
                if isMapSource || isProfile, let paramsString = json["params"], let paramsData = paramsString.data(using: .utf8) {
                    var needToChange = false
                    if let paramsJson = try JSONSerialization.jsonObject(with: paramsData) as? [AnyHashable: Any] {
                        let paramsDict = NSMutableDictionary(dictionary: paramsJson)
                        if isMapSource {
                            OAQuickActionsSettingsItem.parseParams(withKey: "source", params: paramsDict, toString: false)
                        } else if isProfile {
                            needToChange = paramsDict["names"] != nil || paramsDict["iconsNames"] != nil || paramsDict["iconsColors"] != nil
                            paramsDict.removeObject(forKey: "names")
                            paramsDict.removeObject(forKey: "iconsNames")
                            paramsDict.removeObject(forKey: "iconsColors")
                        }
                        if let sourceParams = paramsDict["source"] as? [[String]] {
                            var newSourceParams = [[String]]()
                            for sourcePair in sourceParams {
                                if sourcePair.first == "type_default", let sourceValue = sourcePair.last {
                                    newSourceParams.append(["LAYER_OSM_VECTOR", sourceValue])
                                    needToChange = true
                                } else {
                                    newSourceParams.append(sourcePair)
                                }
                            }
                            if !sourceParams.elementsEqual(newSourceParams) {
                                if let newParamsData = QuickActionSerializer.paramsToExportArray(newSourceParams) {
                                    paramsDict["source"] = String(data: newParamsData, encoding: .utf8)
                                }
                            }
                        }
                        if needToChange {
                            let lisKey = isMapSource ? "source" : "profiles"
                            let newParams = QuickActionSerializer.adjustParamsForExport(paramsDict as! [AnyHashable: Any], listKey: lisKey)
                            if let jsonData = try? JSONSerialization.data(withJSONObject: newParams) {
                                json["params"] = String(data: jsonData, encoding: .utf8)
                            }
                        }
                    }
                } else if changeQuickActionStringIds.keys.contains(stringId) {
                    return Dictionary(uniqueKeysWithValues: json.map({
                        let key = $0
                        let value = $1
                        if key == "actionType", let newValue = changeQuickActionStringIds[value] {
                            return (key, newValue)
                        } else {
                            return (key, value)
                        }
                    }))
                }
            }
            return json
        })
    }
    
    private func migrateTerrainShadows(in json: inout [String: String], replacedKeys: Set<String>) {
        guard json["terrain_mode"] == terrainShadowsMode else { return }
        let transparency = json.removeValue(forKey: terrainShadowsMode + "_transparency").flatMap(Int32.init) ?? 255
        let isAlpha255 = transparency > 100 || TerrainMode.TerrainType.allCases.contains { type in
            let value = json[type.name + "_transparency"].flatMap(Int32.init) ?? 0
            return value > 100 || replacedKeys.contains { $0.hasPrefix(type.name + "_") }
        }
        
        let shadows = terrainShadowsSettings(transparency: transparency, isAlpha255: isAlpha255, terrainEnabled: (json["terrain_layer"] ?? "true") == "true")
        json["terrain_mode"] = TerrainMode.TerrainType.hillshade.name
        if json["terrain_shadows_intensity"] == nil {
            json["terrain_shadows_intensity"] = String(min(max(shadows.intensity, 0), 100))
        }
        
        if shadows.enableRelief {
            json["terrain_layer"] = "false"
            json["enable_3d_maps"] = "true"
        }
    }

    private func changeRouteRecalculationValuesForJson(_ json: [String: String]) -> [String: String] {
        var json = json
        if let disableOffrouteRecalc = json["disable_offroute_recalc"],
           let routingRecalcDistance = json["routing_recalc_distance"] {
            let disableMode = String(routeRecalculationDisableMode)
            if routingRecalcDistance == disableMode && disableOffrouteRecalc == "false" {
                // Set default value
                json["routing_recalc_distance"] = "0.0"
            } else if routingRecalcDistance != disableMode && disableOffrouteRecalc == "true" {
                json["routing_recalc_distance"] = disableMode
            }
        }
        return json
    }
    
    private func migrateLocationIconSizeAndCourseIconSize() {
        let settings = OAAppSettings.sharedManager()
        for appMode in OAApplicationMode.allPossibleValues() {
            let locationIconSize = settings.locationIconSize.get(appMode)
            if locationIconSize <= 0 {
                settings.locationIconSize.resetToDefault()
            }
            let courseIconSize = settings.courseIconSize.get(appMode)
            if courseIconSize <= 0 {
                settings.courseIconSize.resetToDefault()
            }
        }
    }
}
