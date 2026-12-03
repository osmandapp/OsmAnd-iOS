//
//  WhatsNewViewController.swift
//  OsmAnd Maps
//
//  Created by Dmitry Svetlichny on 03.12.2026.
//  Copyright © 2026 OsmAnd. All rights reserved.
//

import UIKit

@objcMembers
final class WhatsNewViewController: OABaseButtonsViewController {
    private static var releaseNotes: String? {
        let key = "ios_release_" + OAAppVersion.getWithSeparator("_")
        let releaseNotes = localizedString(key)
        return !releaseNotes.isEmpty && releaseNotes != key ? releaseNotes : nil
    }

    static func hasUnseenReleaseNotes() -> Bool {
        guard let releaseNotes else { return false }
        return HashHelper.md5Hex(releaseNotes) != OAAppSettings.sharedManager().lastShownReleaseNotes
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        if let releaseNotes = Self.releaseNotes {
            OAAppSettings.sharedManager().lastShownReleaseNotes = HashHelper.md5Hex(releaseNotes)
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        OutdatedMapsWarning().showAfterUpgrade()
    }

    override func systemLeftBarButtonItem() -> UIBarButtonItem? {
        UIBarButtonItem(barButtonSystemItem: .close, target: self, action: #selector(onLeftNavbarButtonPressed))
    }

    override func getTitle() -> String {
        String(format: localizedString("ltr_or_rtl_combine_via_space"), localizedString("whats_new"), OAAppVersion.getVersion())
    }

    override func getBottomColorScheme() -> EOABaseBottomColorScheme {
        .blank
    }

    override func isBottomSeparatorVisible() -> Bool {
        false
    }

    override func getTopButtonTitle() -> String {
        localizedString("shared_string_read_more")
    }

    override func getTopButtonColorScheme() -> EOABaseButtonColorScheme {
        .purple
    }

    override func registerCells() {
        addCell(OASimpleTableViewCell.reuseIdentifier)
    }

    override func generateData() {
        tableData.clearAllData()
        guard let releaseNotes = Self.releaseNotes else { return }
        let row = tableData.createNewSection().createNewRow()
        row.cellType = OASimpleTableViewCell.reuseIdentifier
        row.title = releaseNotes
    }

    override func getRow(_ indexPath: IndexPath) -> UITableViewCell? {
        let item = tableData.item(for: indexPath)
        let cell = tableView.dequeueReusableCell(withIdentifier: OASimpleTableViewCell.reuseIdentifier, for: indexPath) as! OASimpleTableViewCell
        cell.selectionStyle = .none
        cell.backgroundColor = .clear
        cell.leftIconVisibility(false)
        cell.descriptionVisibility(false)
        cell.titleLabel.text = item.title
        return cell
    }

    override func onTopButtonPressed() {
        dismiss(animated: true) {
            OARootViewController.instance().openSafari(withURL: kDocsLatestVersion.localizedURLIfAvailable())
        }
    }
}
