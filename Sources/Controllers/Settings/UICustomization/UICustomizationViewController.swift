//
//  UICustomizationViewController.swift
//  OsmAnd Maps
//
//  Created by OsmAnd on 11.12.2026.
//  Copyright © 2026 OsmAnd. All rights reserved.
//

import UIKit

// Profile → UI Customization, iOS version of Android ConfigureMenuRootFragment.
// Only the drawer can be customized for now; Android also has "Configure map"
// and "Context menu actions" here.
@objcMembers
final class UICustomizationViewController: OABaseSettingsViewController {

    private static let drawerRowKey = "drawer"

    // MARK: - Navbar

    override func getTitle() -> String? {
        localizedString("ui_customization")
    }

    // MARK: - Table

    override func getTableHeaderDescription() -> String? {
        localizedString("ui_customization_ios_descr")
    }

    override func registerCells() {
        addCell(OAValueTableViewCell.reuseIdentifier)
    }

    override func generateData() {
        tableData.clearAllData()
        let section = tableData.createNewSection()
        let drawerRow = section.createNewRow()
        drawerRow.key = Self.drawerRowKey
        drawerRow.cellType = OAValueTableViewCell.reuseIdentifier
        drawerRow.title = localizedString("shared_string_drawer")
        drawerRow.iconName = "ic_custom_drawer"
        drawerRow.descr = drawerItemsCount()
    }

    private func drawerItemsCount() -> String {
        let settings = DrawerMenuItemsSettings.settings(for: appMode)
        let visible = settings.visibleIds().filter { $0 != DrawerMenuItemsSettings.dividerId }.count
        let all = visible + settings.hiddenAvailableIds().count
        return String(format: localizedString("ltr_or_rtl_combine_via_of"), "\(visible)", "\(all)")
    }

    override func getRow(_ indexPath: IndexPath?) -> UITableViewCell? {
        guard let indexPath,
              let cell = tableView.dequeueReusableCell(withIdentifier: OAValueTableViewCell.reuseIdentifier, for: indexPath) as? OAValueTableViewCell else { return nil }
        let item = tableData.item(for: indexPath)
        cell.descriptionVisibility(false)
        cell.titleLabel.text = item.title
        cell.valueLabel.text = item.descr
        cell.leftIconView.image = UIImage.templateImageNamed(item.iconName)
        cell.leftIconView.tintColor = .iconColorActive
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    override func onRowSelected(_ indexPath: IndexPath?) {
        guard let indexPath else { return }
        if tableData.item(for: indexPath).key == Self.drawerRowKey {
            guard let vc = DrawerMenuItemsViewController(appMode: appMode) else { return }
            vc.delegate = self
            navigationController?.pushViewController(vc, animated: true)
        }
    }

    override func onSettingsChanged() {
        generateData()
        tableView.reloadData()
    }
}
