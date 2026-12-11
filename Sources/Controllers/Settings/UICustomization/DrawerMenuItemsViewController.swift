//
//  DrawerMenuItemsViewController.swift
//  OsmAnd Maps
//
//  Created by OsmAnd on 11.12.2026.
//  Copyright © 2026 OsmAnd. All rights reserved.
//

import UIKit

// Reorder or hide the items of the drawer (main menu) for one profile.
// iOS version of Android ConfigureMenuItemsFragment with ScreenType.DRAWER.
@objcMembers
final class DrawerMenuItemsViewController: OABaseSettingsViewController {

    private static let visibleSection = 0
    private static let hiddenSection = 1
    private static let itemIdKey = "itemId"
    private static let resetRowKey = "reset"

    private var initialVisibleIds: [String] = []
    private var initialHiddenIds: [String] = []
    private var visibleIds: [String] = []
    private var hiddenIds: [String] = []
    private var applyButton: UIBarButtonItem?

    private var hasChanges: Bool {
        visibleIds != initialVisibleIds || hiddenIds != initialHiddenIds
    }

    override func postInit() {
        super.postInit()
        let settings = DrawerMenuItemsSettings.settings(for: appMode)
        initialVisibleIds = settings.visibleIds()
        initialHiddenIds = settings.hiddenAvailableIds()
        visibleIds = initialVisibleIds
        hiddenIds = initialHiddenIds
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.setEditing(true, animated: false)
        tableView.allowsSelectionDuringEditing = true
    }

    // MARK: - Navbar

    override func getTitle() -> String? {
        localizedString("shared_string_drawer")
    }

    override func getRightNavbarButtons() -> [UIBarButtonItem] {
        let button = UIBarButtonItem(title: localizedString("shared_string_apply"), style: .done, target: self, action: #selector(onRightNavbarButtonPressed))
        button.isEnabled = hasChanges
        applyButton = button
        return [button]
    }

    override func onLeftNavbarButtonPressed() {
        if hasChanges {
            showExitWithoutSavingAlert()
        } else {
            navigationController?.popViewController(animated: true)
        }
    }

    override func onRightNavbarButtonPressed() {
        DrawerMenuItemsSettings.save(visibleIds: visibleIds, hiddenIds: hiddenIds, appMode: appMode)
        OARootViewController.instance().updateLeftPanelMenu()
        delegate?.onSettingsChanged()
        navigationController?.popViewController(animated: true)
    }

    override func onGestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer == navigationController?.interactivePopGestureRecognizer && hasChanges {
            showExitWithoutSavingAlert()
            return false
        }
        return true
    }

    // MARK: - Table

    override func getTableHeaderDescription() -> String? {
        String(format: localizedString("reorder_or_hide_from"), localizedString("shared_string_drawer"))
    }

    override func registerCells() {
        addCell(OASimpleTableViewCell.reuseIdentifier)
    }

    override func generateData() {
        tableData.clearAllData()

        let visibleSection = tableData.createNewSection()
        visibleSection.headerText = localizedString("shared_string_visible")
        for id in visibleIds {
            addItemRow(id, to: visibleSection)
        }

        let hiddenSection = tableData.createNewSection()
        hiddenSection.headerText = localizedString("shared_string_hidden")
        hiddenSection.footerText = localizedString("hidden_items_descr")
        for id in hiddenIds {
            addItemRow(id, to: hiddenSection)
        }

        let resetSection = tableData.createNewSection()
        let resetRow = resetSection.createNewRow()
        resetRow.key = Self.resetRowKey
        resetRow.cellType = OASimpleTableViewCell.reuseIdentifier
        resetRow.title = localizedString("reset_to_default")
        resetRow.iconName = "ic_custom_reset"
    }

    private func addItemRow(_ id: String, to section: OATableSectionData) {
        guard let item = DrawerMenuItemsSettings.item(for: id) else { return }
        let row = section.createNewRow()
        row.cellType = OASimpleTableViewCell.reuseIdentifier
        row.title = item.title
        row.iconName = item.iconName
        if item.isDivider {
            row.descr = localizedString("drawer_divider_descr")
        }
        row.setObj(id, forKey: Self.itemIdKey)
    }

    override func getRow(_ indexPath: IndexPath?) -> UITableViewCell? {
        guard let indexPath,
              let cell = tableView.dequeueReusableCell(withIdentifier: OASimpleTableViewCell.reuseIdentifier, for: indexPath) as? OASimpleTableViewCell else { return nil }
        let item = tableData.item(for: indexPath)
        let isReset = item.key == Self.resetRowKey
        let isDivider = (item.obj(forKey: Self.itemIdKey) as? String) == DrawerMenuItemsSettings.dividerId
        let iconName = item.iconName ?? ""

        cell.selectionStyle = isReset ? .default : .none
        cell.titleLabel.text = item.title
        cell.titleLabel.textColor = isReset || isDivider ? .textColorActive : .textColorPrimary
        cell.titleLabel.font = isDivider ? .preferredFont(forTextStyle: .headline) : .preferredFont(forTextStyle: .body)
        cell.descriptionVisibility(!(item.descr ?? "").isEmpty)
        cell.descriptionLabel.text = item.descr
        cell.leftIconVisibility(!iconName.isEmpty)
        cell.leftIconView.image = iconName.isEmpty ? nil : UIImage.templateImageNamed(iconName)
        cell.leftIconView.tintColor = isReset ? .iconColorActive : .iconColorDefault
        return cell
    }

    override func onRowSelected(_ indexPath: IndexPath?) {
        guard let indexPath else { return }
        tableView.deselectRow(at: indexPath, animated: true)
        if tableData.item(for: indexPath).key == Self.resetRowKey {
            resetToDefault()
        }
    }

    // MARK: - Editing

    override func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool {
        indexPath.section == Self.visibleSection || indexPath.section == Self.hiddenSection
    }

    override func tableView(_ tableView: UITableView, editingStyleForRowAt indexPath: IndexPath) -> UITableViewCell.EditingStyle {
        switch indexPath.section {
        case Self.visibleSection:
            return visibleIds[indexPath.row] == DrawerMenuItemsSettings.dividerId ? .none : .delete
        case Self.hiddenSection:
            return .insert
        default:
            return .none
        }
    }

    override func tableView(_ tableView: UITableView, titleForDeleteConfirmationButtonForRowAt indexPath: IndexPath) -> String? {
        localizedString("shared_string_hide")
    }

    override func tableView(_ tableView: UITableView, shouldIndentWhileEditingRowAt indexPath: IndexPath) -> Bool {
        indexPath.section != Self.visibleSection || visibleIds[indexPath.row] != DrawerMenuItemsSettings.dividerId
    }

    override func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        if editingStyle == .delete && indexPath.section == Self.visibleSection {
            let id = visibleIds.remove(at: indexPath.row)
            hiddenIds.append(id)
        } else if editingStyle == .insert && indexPath.section == Self.hiddenSection {
            let id = hiddenIds.remove(at: indexPath.row)
            // Show again above the divider, at the end of the top group.
            let dividerIndex = visibleIds.firstIndex(of: DrawerMenuItemsSettings.dividerId) ?? visibleIds.count
            visibleIds.insert(id, at: dividerIndex)
        }
        reloadDraft()
    }

    override func tableView(_ tableView: UITableView, canMoveRowAt indexPath: IndexPath) -> Bool {
        indexPath.section == Self.visibleSection
    }

    override func tableView(_ tableView: UITableView, targetIndexPathForMoveFromRowAt sourceIndexPath: IndexPath, toProposedIndexPath proposedDestinationIndexPath: IndexPath) -> IndexPath {
        if proposedDestinationIndexPath.section == Self.visibleSection {
            return proposedDestinationIndexPath
        }
        return IndexPath(row: max(visibleIds.count - 1, 0), section: Self.visibleSection)
    }

    override func tableView(_ tableView: UITableView, moveRowAt sourceIndexPath: IndexPath, to destinationIndexPath: IndexPath) {
        guard sourceIndexPath.section == Self.visibleSection,
              destinationIndexPath.section == Self.visibleSection,
              visibleIds.indices.contains(sourceIndexPath.row) else { return }
        let id = visibleIds.remove(at: sourceIndexPath.row)
        visibleIds.insert(id, at: min(destinationIndexPath.row, visibleIds.count))
        generateData()
        applyButton?.isEnabled = hasChanges
    }

    // MARK: - Actions

    private func reloadDraft() {
        generateData()
        tableView.reloadData()
        applyButton?.isEnabled = hasChanges
    }

    private func resetToDefault() {
        let defaults = DrawerMenuItemsSettings(jsonString: nil)
        visibleIds = defaults.visibleIds()
        hiddenIds = defaults.hiddenAvailableIds()
        reloadDraft()
    }

    private func showExitWithoutSavingAlert() {
        let alert = UIAlertController(title: localizedString("exit_without_saving"), message: nil, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: localizedString("shared_string_exit"), style: .destructive) { [weak self] _ in
            self?.navigationController?.popViewController(animated: true)
        })
        alert.addAction(UIAlertAction(title: localizedString("shared_string_cancel"), style: .cancel))
        present(alert, animated: true)
    }
}
