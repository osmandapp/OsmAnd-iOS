// Copyright © 2026 OsmAnd. All rights reserved.

import Foundation

enum DeepLinkAppRoute: String {
    case main = ""
    case lastReleaseNotes = "help/last-release-notes"
    case helpWhatsNew = "help/whats-new"
    case settings = "settings"
    case cloud = "cloud"
    case plugins = "plugins"
    case pluginsTripRecording = "plugins/trip-recording"
    case pluginsTopography = "plugins/topography"
    case pluginsWeather = "plugins/weather"
    case pluginsExternalSensors = "plugins/external-sensors"
    case pluginsVehicleMetrics = "plugins/vehicle-metrics"
    case help = "help"
    case planRoute = "plan-a-route"
    case configureScreenWidgetsLeft = "configure-screen/widgets/left"
    case configureScreenWidgetsRight = "configure-screen/widgets/right"
    case configureScreenWidgetsTop = "configure-screen/widgets/top"
    case configureScreenWidgetsBottom = "configure-screen/widgets/bottom"
    case mapSettingsMain = "map-settings"
    case mapSettingsMapType = "map-settings/map-type"
    case mapSettingsWikipedia = "map-settings/wikipedia"
    case mapSettingsOverlay = "map-settings/overlay"
    case mapSettingsUnderlay = "map-settings/underlay"
    case destinations = "destinations"
    case destinationsDirectionAppearance = "destinations/direction-appearance"
    case myPlacesFavorites = "my-places/favorites"
    case myPlacesTracks = "my-places/tracks"
    case myPlacesOsmEdits = "my-places/osm-edits"
    case mapsAndResources = "maps-and-resources"
    case mapsAndResourcesLocal = "maps-and-resources/local"
    case mapsAndResourcesUpdates = "maps-and-resources/updates"
    case purchases = "purchases"
    case purchasesOsmAndPro = "purchases/osmand-pro"
    case purchasesMapsPlus = "purchases/maps-plus"
    case quickActionsLockScreenAdd = "quick-actions/lock-screen/add"
    case tripRecordingAppMode = "settings/profile-settings/trip-recording/"
    case distanceByTapAppMode = "settings/profile-settings/configure-screen/distance-by-tap/"
    case speedometerCar = "settings/profile-settings/configure-screen/speedometer/car"
    case navigationScreenAppMode = "navigation-screen/"
    case tripRecording = "trip-recording"
    case tripRecordingExternalSensors = "trip-recording/external-sensors"

    var url: URL? {
        var components = URLComponents()
        components.scheme = kHttpsScheme
        components.host = kOsmAndHost
        components.path = "\(kOsmAndAppPathPrefix)/\(rawValue)"
        return components.url
    }
}
