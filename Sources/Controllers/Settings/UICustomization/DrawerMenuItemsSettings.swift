//
//  DrawerMenuItemsSettings.swift
//  OsmAnd Maps
//
//  Created by OsmAnd on 11.12.2026.
//  Copyright © 2026 OsmAnd. All rights reserved.
//

import Foundation

@objcMembers
final class DrawerMenuItem: NSObject {
    let id: String
    let titleKey: String
    let iconName: String

    var title: String {
        localizedString(titleKey)
    }

    var isDivider: Bool {
        id == DrawerMenuItemsSettings.dividerId
    }

    init(id: String, titleKey: String, iconName: String) {
        self.id = id
        self.titleKey = titleKey
        self.iconName = iconName
        super.init()
    }
}

// Same preference ("drawer_items") and JSON format as Android DrawerMenuItemsSettings:
// {"hidden":[ids],"order":[ids]}, ids without the "drawer.action." scheme.
// Ids that iOS does not know (Android-only items) are kept on save, so a profile
// imported from Android and exported back does not lose them.
@objcMembers
final class DrawerMenuItemsSettings: NSObject {

    static let dividerId = "divider"

    static let configureMapId = "configure_map"
    static let myPlacesId = "my_places"
    static let favoritesId = "favorites"
    static let tracksId = "tracks"
    static let osmEditsId = "osm_edits"
    static let mapMarkersId = "map_markers"
    static let searchId = "search"
    static let downloadMapsId = "download_maps"
    static let travelGuidesId = "travel_guides"
    static let directionsId = "directions"
    static let measureDistanceId = "measure_distance"
    static let tripRecordingId = "trip_recording"
    static let weatherForecastId = "weather_forecast"
    static let starMapId = "star_map"
    static let antPlusId = "ant_plus"
    static let backupRestoreId = "backup_restore"
    static let configureScreenId = "configure_screen"
    static let pluginsId = "plugins"
    static let settingsId = "settings.new"
    static let helpId = "help"

    private static let hiddenKey = "hidden"
    private static let orderKey = "order"

    // iOS drawer order before customization existed. Items above the divider are
    // listed from the top, items below it are pinned to the bottom of the drawer.
    private static let allItems: [DrawerMenuItem] = [
        DrawerMenuItem(id: configureMapId, titleKey: "configure_map", iconName: "left_menu_icon_map"),
        DrawerMenuItem(id: myPlacesId, titleKey: "shared_string_my_places", iconName: "left_menu_icon_my_places"),
        DrawerMenuItem(id: favoritesId, titleKey: "shared_string_favorites", iconName: "ic_custom_favorites"),
        DrawerMenuItem(id: tracksId, titleKey: "shared_string_gpx_tracks", iconName: "ic_custom_trip"),
        DrawerMenuItem(id: osmEditsId, titleKey: "osm_edits_title", iconName: "ic_custom_osm_edits"),
        DrawerMenuItem(id: mapMarkersId, titleKey: "map_markers", iconName: "left_menu_icon_waypoints"),
        DrawerMenuItem(id: searchId, titleKey: "shared_string_search", iconName: "ic_custom_search"),
        DrawerMenuItem(id: downloadMapsId, titleKey: "res_mapsres", iconName: "left_menu_icon_download_map"),
        DrawerMenuItem(id: travelGuidesId, titleKey: "travel_guides_beta", iconName: "ic_custom_backpack"),
        DrawerMenuItem(id: directionsId, titleKey: "shared_string_navigation", iconName: "left_menu_icon_navigation"),
        DrawerMenuItem(id: measureDistanceId, titleKey: "plan_route", iconName: "ic_custom_routes"),
        DrawerMenuItem(id: tripRecordingId, titleKey: "record_plugin_name", iconName: "ic_custom_trip_rec_start"),
        DrawerMenuItem(id: weatherForecastId, titleKey: "shared_string_weather", iconName: "left_menu_icon_umbrella"),
        DrawerMenuItem(id: starMapId, titleKey: "star_map", iconName: "ic_custom_telescope"),
        DrawerMenuItem(id: antPlusId, titleKey: "external_sensors_plugin_name", iconName: "ic_custom_sensor"),
        DrawerMenuItem(id: backupRestoreId, titleKey: "osmand_cloud", iconName: "ic_custom_cloud"),
        DrawerMenuItem(id: dividerId, titleKey: "shared_string_divider", iconName: ""),
        DrawerMenuItem(id: configureScreenId, titleKey: "layer_map_appearance", iconName: "left_menu_configure_screen"),
        DrawerMenuItem(id: pluginsId, titleKey: "plugins_menu_group", iconName: "left_menu_icon_plugins"),
        DrawerMenuItem(id: settingsId, titleKey: "shared_string_settings", iconName: "left_menu_icon_settings"),
        DrawerMenuItem(id: helpId, titleKey: "shared_string_help", iconName: "left_menu_icon_about")
    ]

    // Android hides these by default; search and trip recording were never in the
    // iOS drawer, so they start hidden too and the default iOS drawer does not change.
    private static let hiddenByDefaultIds: [String] = [
        favoritesId, tracksId, osmEditsId, backupRestoreId, searchId, tripRecordingId
    ]

    private static let originalOrderIds: [String] = allItems.map(\.id)

    private(set) var hiddenIds: [String] = []
    private(set) var orderIds: [String] = []

    init(jsonString: String?) {
        super.init()
        read(jsonString)
        updateMissingItems()
    }

    // MARK: - Profile preference

    static func settings(for appMode: OAApplicationMode) -> DrawerMenuItemsSettings {
        DrawerMenuItemsSettings(jsonString: OAAppSettings.sharedManager().drawerItems.get(appMode))
    }

    // visibleIds and hiddenIds hold only available items. Items of disabled plugins
    // and Android-only items keep their stored state.
    static func save(visibleIds: [String], hiddenIds: [String], appMode: OAApplicationMode) {
        let current = settings(for: appMode)
        let keptOrder = current.orderIds.filter { !isAvailable($0) }
        let keptHidden = current.hiddenIds.filter { !isAvailable($0) }
        let hiddenAvailable = originalOrderIds.filter { hiddenIds.contains($0) }
        let order = visibleIds + hiddenAvailable + keptOrder
        let hidden = hiddenAvailable + keptHidden
        OAAppSettings.sharedManager().drawerItems.set(json(hidden: hidden, order: order), mode: appMode)
    }

    static func reset(appMode: OAApplicationMode) {
        OAAppSettings.sharedManager().drawerItems.resetMode(toDefault: appMode)
    }

    static func item(for id: String) -> DrawerMenuItem? {
        allItems.first { $0.id == id }
    }

    // Items that iOS can show for the current state of plugins, in the original order.
    static func availableItems() -> [DrawerMenuItem] {
        allItems.filter { isAvailable($0.id) }
    }

    static func isAvailable(_ id: String) -> Bool {
        switch id {
        case osmEditsId:
            return OAPluginsHelper.getEnabledPlugin(OAOsmEditingPlugin.self) != nil
        case tripRecordingId:
            return OAPluginsHelper.getEnabledPlugin(OAMonitoringPlugin.self) != nil
        case weatherForecastId:
            return OAPluginsHelper.getEnabledPlugin(OAWeatherPlugin.self) != nil
        case starMapId:
            return OAPluginsHelper.getEnabledPlugin(AstronomyPlugin.self) != nil
        case antPlusId:
            return OAPluginsHelper.getEnabledPlugin(OAExternalSensorsPlugin.self) != nil
        default:
            return originalOrderIds.contains(id)
        }
    }

    // MARK: - Ordered lists

    // Visible available ids in the user's order, the divider included.
    func visibleIds() -> [String] {
        orderIds.filter { !hiddenIds.contains($0) && Self.isAvailable($0) || $0 == Self.dividerId }
    }

    // Hidden available ids in the original order. The divider is never hidden.
    func hiddenAvailableIds() -> [String] {
        Self.originalOrderIds.filter { $0 != Self.dividerId && hiddenIds.contains($0) && Self.isAvailable($0) }
    }

    // Visible ids above the divider (top of the drawer).
    func topIds() -> [String] {
        let visible = visibleIds()
        guard let index = visible.firstIndex(of: Self.dividerId) else { return visible }
        return Array(visible[..<index])
    }

    // Visible ids below the divider (pinned to the bottom of the drawer).
    func bottomIds() -> [String] {
        let visible = visibleIds()
        guard let index = visible.firstIndex(of: Self.dividerId) else { return [] }
        return Array(visible[(index + 1)...])
    }

    // MARK: - JSON

    private func read(_ jsonString: String?) {
        guard let jsonString, !jsonString.isEmpty,
              let data = jsonString.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        hiddenIds = (json[Self.hiddenKey] as? [String]) ?? []
        orderIds = (json[Self.orderKey] as? [String]) ?? []
        hiddenIds.removeAll { $0 == Self.dividerId }
    }

    private static func json(hidden: [String], order: [String]) -> String {
        let json: [String: Any] = [hiddenKey: hidden, orderKey: order]
        guard let data = try? JSONSerialization.data(withJSONObject: json),
              let string = String(data: data, encoding: .utf8) else { return "" }
        return string
    }

    // Port of Android DrawerMenuItemsSettings.updateMissingDrawerItems().
    private func updateMissingItems() {
        for id in Self.originalOrderIds {
            let unavailable = !hiddenIds.contains(id) && !orderIds.contains(id)
            if unavailable && Self.hiddenByDefaultIds.contains(id) {
                hiddenIds.append(id)
            }
            if !orderIds.contains(id) {
                insertByOriginalOrder(id)
            }
        }
    }

    private func insertByOriginalOrder(_ id: String) {
        guard let originalIndex = Self.originalOrderIds.firstIndex(of: id) else { return }
        var i = originalIndex
        while i > 0 {
            let prevId = Self.originalOrderIds[i - 1]
            if let prevIndex = orderIds.firstIndex(of: prevId) {
                orderIds.insert(id, at: prevIndex + 1)
                return
            }
            i -= 1
        }
        orderIds.insert(id, at: 0)
    }
}
