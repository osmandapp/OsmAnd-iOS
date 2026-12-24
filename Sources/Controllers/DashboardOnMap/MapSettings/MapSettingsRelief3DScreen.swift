//
//  MapSettingsRelief3DScreen.swift
//  OsmAnd Maps
//
//  Created by Dmitry Svetlichny on 21.12.2026.
//  Copyright © 2026 OsmAnd. All rights reserved.
//

import UIKit

private enum RowKey: String {
    case showHideRelief3D
    case enabled
    case verticalExaggeration
    case terrainShadows
    case disabled
    case mapItem
}

@objcMembers
final class MapSettingsRelief3DScreen: NSObject, OAMapSettingsScreen {
    var settingsScreen: EMapSettingsScreen = .relief3D
    var vwController: OADashboardViewController?
    var tblView: UITableView?
    var title: String?
    var isOnlineMapSource = false
    var tableData: [Any]?
    
    private let srtmPlugin = OAPluginsHelper.getPlugin(OASRTMPlugin.self) as? OASRTMPlugin
    private let data = OATableDataModel()
    private let downloadingHelper = DownloadingCellResourceHelper()

    private var mapItems: [OAResourceSwiftItem] = []
    
    init(table tableView: UITableView, viewController: OADashboardViewController) {
        super.init()
        self.tblView = tableView
        self.vwController = viewController
        self.title = localizedString("shared_string_relief_3d")
        setupDownloadingHelper()
    }
    
    init(table tableView: UITableView, viewController: OADashboardViewController, param: Any) {
        fatalError("init(table:viewController:param:)")
    }
    
    func setupView() {
        registerCells()
        updateData()
    }
    
    func initData() {
        data.clearAllData()
        let isRelief3DEnabled = srtmPlugin?.enable3dMapsPref.get() ?? false
        
        let switchSection = data.createNewSection()
        let showHideRelief3DRow = switchSection.createNewRow()
        showHideRelief3DRow.cellType = OASwitchTableViewCell.reuseIdentifier
        showHideRelief3DRow.key = RowKey.showHideRelief3D.rawValue
        showHideRelief3DRow.title = localizedString(isRelief3DEnabled ? "shared_string_enabled" : "rendering_value_disabled_name")
        showHideRelief3DRow.icon = .templateImageNamed("ic_custom_3d_relief")
        showHideRelief3DRow.iconTintColor = isRelief3DEnabled ? .iconColorSelected : .tertiaryLabel
        showHideRelief3DRow.setObj(isRelief3DEnabled, forKey: RowKey.enabled.rawValue)
        
        guard isRelief3DEnabled else { return }
        let exaggerationScale = OsmAndApp.swiftInstance().data.verticalExaggerationScale
        let isExaggerated = exaggerationScale > kExaggerationDefScale
        let settingsSection = data.createNewSection()
        let verticalExaggerationRow = settingsSection.createNewRow()
        verticalExaggerationRow.cellType = OAValueTableViewCell.reuseIdentifier
        verticalExaggerationRow.key = RowKey.verticalExaggeration.rawValue
        verticalExaggerationRow.title = localizedString("vertical_exaggeration")
        verticalExaggerationRow.icon = .icCustomTerrainScale
        verticalExaggerationRow.iconTintColor = isExaggerated ? .iconColorSelected : .secondaryLabel
        verticalExaggerationRow.descr = isExaggerated ? String(format: "x%.1f", exaggerationScale) : localizedString("shared_string_none")
        
        let isShadedByHillshade = srtmPlugin?.isReliefShadedByHillshade() ?? false
        let terrainShadowsRow = settingsSection.createNewRow()
        terrainShadowsRow.cellType = OAValueTableViewCell.reuseIdentifier
        terrainShadowsRow.key = RowKey.terrainShadows.rawValue
        terrainShadowsRow.title = localizedString("terrain_shadows")
        terrainShadowsRow.icon = .icCustomTerrain
        terrainShadowsRow.iconTintColor = isShadedByHillshade ? .tertiaryLabel : .iconColorSelected
        terrainShadowsRow.descr = srtmPlugin?.terrainShadowsDescription()
        terrainShadowsRow.setObj(isShadedByHillshade, forKey: RowKey.disabled.rawValue)
        settingsSection.footerText = localizedString(isShadedByHillshade ? "terrain_shadows_hillshade_footer" : "terrain_shadows_footer")
        
        guard !mapItems.isEmpty else { return }
        let availableMapsSection = data.createNewSection()
        availableMapsSection.headerText = localizedString("available_maps")
        availableMapsSection.footerText = localizedString("relief_3d_download_description")
        for mapItem in mapItems {
            let mapItemRow = availableMapsSection.createNewRow()
            mapItemRow.cellType = DownloadingCell.reuseIdentifier
            mapItemRow.key = RowKey.mapItem.rawValue
            mapItemRow.setObj(mapItem, forKey: RowKey.mapItem.rawValue)
        }
    }
    
    func numberOfSections(in tableView: UITableView) -> Int {
        Int(data.sectionCount())
    }
    
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        Int(data.rowCount(UInt(section)))
    }
    
    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        data.sectionData(for: UInt(section)).headerText
    }
    
    func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        data.sectionData(for: UInt(section)).footerText
    }
    
    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let item = data.item(for: indexPath)
        if item.cellType == OASwitchTableViewCell.reuseIdentifier, let cell = tableView.dequeueReusableCell(withIdentifier: OASwitchTableViewCell.reuseIdentifier, for: indexPath) as? OASwitchTableViewCell {
            cell.descriptionVisibility(false)
            cell.titleLabel.text = item.title
            cell.leftIconView.image = item.icon
            cell.leftIconView.tintColor = item.iconTintColor
            cell.switchView.setOn(item.bool(forKey: RowKey.enabled.rawValue), animated: true)
            cell.switchView.removeTarget(nil, action: nil, for: .allEvents)
            cell.switchView.addTarget(self, action: #selector(onRelief3DSwitchChanged(_:)), for: .valueChanged)
            return cell
        }
        if item.cellType == OAValueTableViewCell.reuseIdentifier, let cell = tableView.dequeueReusableCell(withIdentifier: OAValueTableViewCell.reuseIdentifier, for: indexPath) as? OAValueTableViewCell {
            let isDisabled = item.bool(forKey: RowKey.disabled.rawValue)
            cell.isUserInteractionEnabled = !isDisabled
            cell.accessoryType = isDisabled ? .none : .disclosureIndicator
            cell.descriptionVisibility(false)
            cell.titleLabel.text = item.title
            cell.titleLabel.textColor = isDisabled ? .secondaryLabel : .label
            cell.valueLabel.text = item.descr
            cell.leftIconView.image = item.icon
            cell.leftIconView.tintColor = item.iconTintColor
            return cell
        }
        if item.cellType == DownloadingCell.reuseIdentifier, let mapItem = item.obj(forKey: RowKey.mapItem.rawValue) as? OAResourceSwiftItem, let cell = downloadingHelper.getOrCreateCell(mapItem.resourceId(), swiftResourceItem: mapItem) {
            return cell
        }
        
        return UITableViewCell()
    }
    
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        let item = data.item(for: indexPath)
        tableView.deselectRow(at: indexPath, animated: true)
        if item.key == RowKey.verticalExaggeration.rawValue {
            showParametersScreen(.EOATerrainSettingsTypeVerticalExaggeration)
        } else if item.key == RowKey.terrainShadows.rawValue {
            showParametersScreen(.EOATerrainSettingsTypeTerrainShadows)
        } else if item.key == RowKey.mapItem.rawValue, let mapItem = item.obj(forKey: RowKey.mapItem.rawValue) as? OAResourceSwiftItem {
            downloadingHelper.onCellClicked(mapItem.resourceId())
        }
    }
    
    private func registerCells() {
        tblView?.register(UINib(nibName: OASwitchTableViewCell.reuseIdentifier, bundle: nil), forCellReuseIdentifier: OASwitchTableViewCell.reuseIdentifier)
        tblView?.register(UINib(nibName: OAValueTableViewCell.reuseIdentifier, bundle: nil), forCellReuseIdentifier: OAValueTableViewCell.reuseIdentifier)
    }
    
    private func setupDownloadingHelper() {
        downloadingHelper.hostViewController = vwController
        downloadingHelper.setHostTableView(tblView)
        downloadingHelper.delegate = self
        downloadingHelper.rightIconStyle = .hideIconAfterDownloading
    }
    
    private func updateData() {
        mapItems = OAResourcesUISwiftHelper.findGeoTiffRegionsAtCurrentMapLocation()
        initData()
        downloadingHelper.cleanCellCache()
        guard let tblView else { return }
        UIView.transition(with: tblView, duration: 0.35, options: .transitionCrossDissolve) {
            tblView.reloadData()
        }
    }
    
    private func showParametersScreen(_ settingsType: EOATerrainSettingsType) {
        let parametersScreen = OAMapSettingsTerrainParametersViewController(settingsType: settingsType)
        parametersScreen.delegate = self
        vwController?.hide(true, animated: true)
        OARootViewController.instance()?.mapPanel.showScrollableHudViewController(parametersScreen)
    }
    
    @objc private func onRelief3DSwitchChanged(_ sender: UISwitch) {
        srtmPlugin?.set3DMapsEnabled(sender.isOn)
        updateData()
    }
}

extension MapSettingsRelief3DScreen: DownloadingCellResourceHelperDelegate {
    func onDownloadingCellResourceNeedUpdate(_ task: OADownloadTask?) {
        DispatchQueue.main.async { [weak self] in
            self?.updateData()
        }
    }
}

extension MapSettingsRelief3DScreen: OATerrainParametersDelegate {
    func onBackTerrainParameters() {
        OARootViewController.instance()?.mapPanel.showRelief3DScreen()
    }
}
