import UIKit

final class AnalyticsScreen: NSObject {
    static let names = [
        "QuickSearchViewController": "quick_search",
        "OAQuickSearchCoordinatesViewController": "quick_search_coordinates",
        "OACustomPOIViewController": "quick_search_custom_poi",
        "OAPOIFilterViewController": "quick_search_poi_filter",
        "OASelectSubcategoryViewController": "quick_search_sub_categories",
        "SearchHistoryViewController": "quick_search_history",
        "OARearrangeCustomFiltersViewController": "rearrange_poi_filters",
        "MyPlacesContainerViewController": "my_places",
        "FavoriteListViewController": "favorites_tree",
        "FavoriteGroupEditorViewController": "favourite_group_editor",
        "TracksFiltersViewController": "tracks_filter",
        "OrganizeTracksByViewController": "organize_tracks_by",
        "ImportTracksViewController": "import_tracks",
        "SelectPointsViewController": "select_points",
        "OASelectTrackFolderViewController": "select_track_folder",
        "TracksChangeAppearanceViewController": "change_appearance",
        "OATrackMenuHudViewController": "track_menu",
        "OATrackMenuAppearanceHudViewController": "track_appearance",
        "FavoritesChangeAppearanceViewController": "favorite_appearance",
        "OAEditDescriptionViewController": "edit_description",
        "SelectRouteActivityViewController": "select_route_activity",
        "PlanRouteScrollableViewController": "measurement_tool",
        "OAGpxApproximationViewController": "gpx_approximation",
        "OASnapTrackWarningViewController": "snap_track_warning",
        "OAFollowTrackBottomSheetViewController": "follow_track",
        "OARouteDetailsViewController": "route_details",
        "OARouteLineAppearanceHudViewController": "route_line_appearance",
        "OAWaypointsViewController": "waypoints",
        "OARequiredMapsResourceViewController": "required_maps",
        "DestinationsListViewController": "map_markers",
        "OADirectionAppearanceViewController": "direction_indication",
        "OAManageResourcesViewController": "download",
        "OALocalResourceInformationViewController": "local_item",
        "DeletedMapsViewController": "deleted_maps",
        "OAOsmAndLiveViewController": "live_updates",
        "OAOnlineTilesEditingViewController": "edit_map_source",
        "OADownloadMapViewController": "download_tiles",
        "DownloadMapProgressViewController": "tiles_download_progress",
        "MapSettingsMapModeParametersViewController": "map_mode",
        "OANauticalDepthParametersViewController": "nautical_depth_contour",
        "OAWeatherForecastViewController": "weather_forecast",
        "OAWeatherLayerSettingsViewController": "weather_layer",
        "OAWeatherSettingsViewController": "weather_settings",
        "OAWeatherBandSettingsViewController": "weather_contours",
        "OAMainSettingsViewController": "main_settings",
        "OAConfigureProfileViewController": "configure_profile",
        "OAProfileGeneralSettingsViewController": "general_profile_settings",
        "OAProfileNavigationSettingsViewController": "navigation_settings",
        "OAProfileAppearanceViewController": "profile_appearance",
        "OARearrangeProfilesViewController": "edit_profiles",
        "OARouteParametersViewController": "route_parameters",
        "OAScreenAlertsViewController": "screen_alerts",
        "OAVoicePromptsViewController": "voice_announces",
        "OAVehicleParametersViewController": "vehicle_parameters",
        "DetailedTrackGuidanceViewController": "detailed_track_guidance",
        "OASimulationNavigationSettingViewController": "simulation_navigation_setting",
        "CoordinatesFormatViewController": "coordinates_format",
        "CoordinatesFormatAddViewController": "add_coordinate_format",
        "CoordinatesFormatEditViewController": "coordinates_format_edit",
        "MainExternalInputDeviceViewController": "main_external_input_devices",
        "EditKeyAssignmentController": "edit_key_assignment",
        "OAExportItemsViewController": "export_settings",
        "OAImportSettingsViewController": "file_import_settings",
        "OAImportDuplicatesViewController": "file_import_duplicates",
        "OAImportCompleteViewController": "import_complete",
        "OACloudAccountLoginViewController": "backup_authorize",
        "OACloudAccountVerificationViewController": "backup_authorization",
        "OACloudBackupViewController": "backup_cloud",
        "OASettingsBackupViewController": "backup_settings",
        "OABackupTypesViewController": "backup_types",
        "OAStatusBackupViewController": "backup_changes",
        "CloudTrashViewController": "cloud_trash",
        "DeleteAccountViewController": "delete_account",
        "OAChoosePlanViewController": "choose_plan",
        "OAPurchasesViewController": "purchases",
        "OAPurchaseDetailsViewController": "purchase_item",
        "OAPluginsViewController": "plugins",
        "OAPluginDetailsViewController": "plugin_info",
        "OATripRecordingSettingsViewController": "monitoring_settings",
        "OAOsmEditingSettingsViewController": "osm_editing_settings",
        "OAOsmEditingViewController": "edit_poi",
        "OAMappersViewController": "mappers",
        "OAOsmandDevelopmentViewController": "development_settings",
        "OAOsmandDevelopmentSimulateLocationViewController": "simulate_location",
        "AisTrackerSettingsViewController": "ais_tracker_settings",
        "ExternalSettingsWriteToTrackSettingsViewController": "external_settings_write_to_track_settings",
        "BLESearchViewController": "external_devices_search",
        "BLEDescriptionViewController": "external_device_details",
        "BLEPairedSensorsViewController": "external_devices_list",
        "VehicleMetricsSearchViewController": "obd_devices_search",
        "VehicleMetricsSensorsController": "obd_devices_list",
        "VehicleMetricsTripRecordingCommandsViewController": "vehicle_metrics_recording",
        "ConfigureScreenViewController": "configure_screen",
        "WidgetsAppearanceViewController": "widgets_appearance",
        "PanelsLayoutViewController": "panels_layout",
        "WidgetsListViewController": "widgets_list",
        "WidgetConfigurationViewController": "widget_info",
        "SpeedometerWidgetSettingsViewController": "speedometer_settings",
        "DistanceByTapViewController": "distance_by_tap",
        "CustomMapButtonsViewController": "custom_map_buttons",
        "DefaultMapButtonViewController": "default_map_button",
        "DefaultMapButtonsViewController": "default_map_buttons",
        "MapButtonAppearanceViewController": "map_button_appearance",
        "OAQuickActionListViewController": "quick_action_list",
        "OAAddQuickActionViewController": "add_quick_action",
        "OAActionConfigurationViewController": "create_edit_action",
        "OAActionAddCategoryViewController": "add_category_quick_action",
        "StarMapViewController": "star_map",
        "StarMapSearchViewController": "star_map_search",
        "AstroContextMenuViewController": "astro_context_menu",
        "GalleryGridViewController": "gallery_grid",
        "ImageCarouselViewController": "gallery_photo_pager",
        "ImageViewerController": "gallery_photo_viewer",
        "GalleryGridDetailViewController": "gallery_details",
        "OAHelpViewController": "help_main",
        "HelpDetailsViewController": "help_article",
        "TravelExploreViewController": "wikivoyage_explore",
        "TravelArticleDialogViewController": "wikivoyage_article",
        "SavedArticlesTabViewController": "wikivoyage_saved_articles",
        "OAFirstUsageWizardController": "first_usage_wizard"
    ]

    @objc static func opened(_ controller: UIViewController) {
        guard OAAppSettings.sharedManager().sendAnonymousAppUsageData.get(),
              let name = name(for: controller) else { return }
        AnalyticsService.shared.logScreen(name)
    }

    static func name(for controller: UIViewController) -> String? {
        if let tracks = controller as? TracksViewController {
            if tracks.isRootFolder { return "available_tracks" }
            return tracks.isSmartFolder ? "smart_folder" : "track_folder"
        }
        if let settings = controller as? OAGlobalSettingsViewController {
            switch settings.settingsType {
            case EOAGlobalSettingsMain: return "global_settings"
            case EOADialogsAndNotifications: return "dialogs_and_notifications_settings"
            case EOAHistory: return "history_settings_main"
            default: return nil
            }
        }
        if let history = controller as? OAHistorySettingsViewController {
            switch history.historyType {
            case EOAHistorySettingsTypeSearch: return "search_history_settings"
            case EOAHistorySettingsTypeNavigation: return "navigation_history_settings"
            case EOAHistorySettingsTypeMapMarkers: return "markers_history_settings"
            default: return nil
            }
        }
        if let terrain = controller as? OAMapSettingsTerrainParametersViewController {
            switch terrain.terrainType {
            case .EOATerrainSettingsTypeVisibility: return "terrain_visibility"
            case .EOATerrainSettingsTypeZoomLevels, .EOATerrainSettingsTypeCoordinatesGridZoomLevels: return "zoom_levels"
            case .EOATerrainSettingsTypeVerticalExaggeration: return "relief_3d_exaggeration"
            case .EOAGPXSettingsTypeWallHeight: return "track_wall_height"
            default: return nil
            }
        }
        if let map = controller as? OAMapSettingsViewController {
            switch map.settingsScreen {
            case .main: return "configure_map"
            case .coordinatesGrid: return "coordinates_grid"
            case .terrain: return "terrain"
            case .wikipedia: return "wikipedia"
            case .weather: return "weather_main"
            case .mapillaryFilter: return "mapillary_filters"
            case .nauticalDepth: return "nautical_depth_contour"
            case .buildings3DVisibility: return "buildings_3d_visibility"
            default: return nil
            }
        }
        return names[String(describing: type(of: controller))]
    }
}
