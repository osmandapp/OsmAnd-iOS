//
//  RulerDistanceWidget.swift
//  OsmAnd Maps
//
//  Created by Paul on 20.06.2023.
//  Copyright © 2023 OsmAnd. All rights reserved.
//

@objcMembers
final class RulerDistanceWidget: OASimpleWidget {

    private let settings = OAAppSettings.sharedManager()
    
    init(customId: String?, appMode: OAApplicationMode, widgetParams: ([String: Any])? = nil) {
        super.init(type: .radiusRuler)
        onClickFunction = { [weak self] _ in
            guard let self else { return }
            let mode = settings.rulerMode.get()
            if mode == .RULER_MODE_DARK {
                settings.rulerMode.set(.RULER_MODE_LIGHT)
            } else if mode == .RULER_MODE_LIGHT {
                settings.rulerMode.set(.RULER_MODE_NO_CIRCLES)
            } else if mode == .RULER_MODE_NO_CIRCLES {
                settings.rulerMode.set(.RULER_MODE_DARK)
            }
            onRulerUpdate()
        }
        configurePrefs(withId: customId, appMode: appMode, widgetParams: widgetParams)
        applySettingsWith(params: widgetParams, appMode: appMode)
        updateRulerIcon()
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func updateInfo() -> Bool {
        updateRulerIcon()
        if let currentLocation = OsmAndApp.swiftInstance().locationServices?.lastKnownLocation {
            let centerLocation = OARootViewController.instance().mapPanel.mapViewController.getMapLocation()
            let trackingUtilities = OAMapViewTrackingUtilities.instance()!
            if trackingUtilities.isMapLinkedToLocation() {
                setText(OAOsmAndFormatter.getFormattedDistance(0), subtext: nil)
            } else {
                let distance = OAOsmAndFormatter.getFormattedDistance(Float(currentLocation.distance(from: centerLocation)))!
                if let ls = distance.range(of: " ", options: .backwards)?.lowerBound {
                    setText(String(distance[..<ls]), subtext: String(distance[distance.index(after: ls)...]))
                }
            }
        } else {
            setText("-", subtext: nil)
        }
        return true
    }

    override func getSettingsData(_ appMode: OAApplicationMode,
                                  widgetConfigurationParams: [String: Any]?,
                                  isCreate: Bool) -> OATableDataModel? {
        let pref = settings.rulerMode
        let mode = rulerMode(for: widgetConfigurationParams)
        let data = OATableDataModel()
        let section = data.createNewSection()
        section.headerText = localizedString("shared_string_settings")
        
        let settingRow = section.createNewRow()
        settingRow.cellType = OAValueTableViewCell.getIdentifier()
        settingRow.key = "value_pref"
        settingRow.title = localizedString("distance_circles")
        settingRow.iconName = mode == .RULER_MODE_NO_CIRCLES ? "ic_action_ruler_circle_hide" : "ic_action_ruler_circle"
        settingRow.descr = localizedString("ruler_circles")
        settingRow.setObj(pref, forKey: "pref")
        settingRow.setObj(getModeTitle(mode), forKey: "value")
        settingRow.setObj(pref.toStringValue(appMode), forKey: "initial_value")
        settingRow.setObj(getPossibleValues(), forKey: "possible_values")
        
        let compassPref = settings.showCompassControlRuler
        let compassRow = section.createNewRow()
        compassRow.cellType = OASwitchTableViewCell.getIdentifier()
        compassRow.title = localizedString("compass_on_circles")
        compassRow.iconName = "ic_custom_compass_widget"
        compassRow.setObj("ic_custom_compass_widget_hide", forKey: "hide_icon")
        compassRow.setObj(compassPref, forKey: "pref")
        compassRow.setObj(compassPref.get(appMode), forKey: "initial_value")
        
        return data
    }
    
    func rulerIconName(for widgetParams: [String: Any]? = nil) -> String {
        rulerMode(for: widgetParams) == .RULER_MODE_NO_CIRCLES ? "widget_hidden" : WidgetType.radiusRuler.iconName
    }
    
    func onRulerUpdate() {
        updateRulerIcon()
        let mapInfoController = OARootViewController.instance().mapPanel.hudViewController?.mapInfoController
        mapInfoController?.updateRuler()
        mapInfoController?.updateInfo()
    }
    
    private func applySettingsWith(params: ([String: Any])?, appMode: OAApplicationMode) {
        if let value = params?[settings.rulerMode.key] as? String {
            settings.rulerMode.setValueFrom(value, appMode: appMode)
        }
        if let value = params?[settings.showCompassControlRuler.key] as? Bool {
            settings.showCompassControlRuler.set(value, mode: appMode)
        }
    }
    
    private func getPossibleValues() -> [OATableRowData] {
        let darkRow = OATableRowData()
        darkRow.cellType = OASimpleTableViewCell.getIdentifier()
        darkRow.setObj(OACommonRulerWidgetMode.rulerWidgetMode(toString: .RULER_MODE_DARK), forKey: "value")
        darkRow.title = getModeTitle(.RULER_MODE_DARK)
        
        let lightRow = OATableRowData()
        lightRow.cellType = OASimpleTableViewCell.getIdentifier()
        lightRow.setObj(OACommonRulerWidgetMode.rulerWidgetMode(toString: .RULER_MODE_LIGHT), forKey: "value")
        lightRow.title = getModeTitle(.RULER_MODE_LIGHT)
        
        let disabledRow = OATableRowData()
        disabledRow.cellType = OASimpleTableViewCell.getIdentifier()
        disabledRow.setObj(OACommonRulerWidgetMode.rulerWidgetMode(toString: .RULER_MODE_NO_CIRCLES), forKey: "value")
        disabledRow.title = getModeTitle(.RULER_MODE_NO_CIRCLES)
        
        return [darkRow, lightRow, disabledRow]
    }
    
    private func modeFrom(value: String) -> EOARulerWidgetMode {
        switch value {
        case "FIRST": .RULER_MODE_DARK
        case "SECOND": .RULER_MODE_LIGHT
        case "EMPTY": .RULER_MODE_NO_CIRCLES
        default: fatalError("Unexpected value: \(value)")
        }
    }
    
    private func getModeTitle(_ mode: EOARulerWidgetMode) -> String {
        switch mode {
        case .RULER_MODE_DARK:
            return localizedString("shared_string_dark")
        case .RULER_MODE_LIGHT:
            return localizedString("shared_string_light")
        case .RULER_MODE_NO_CIRCLES:
            return localizedString("shared_string_hide")
        @unknown default:
            fatalError("getModeTitle unknown mode")
        }
    }
    
    private func rulerMode(for widgetParams: [String: Any]?) -> EOARulerWidgetMode {
        let pref = settings.rulerMode
        return (widgetParams?[pref.key] as? String).map { modeFrom(value: $0) } ?? pref.get()
    }
    
    private func updateRulerIcon() {
        setIcon(rulerIconName())
    }
}
