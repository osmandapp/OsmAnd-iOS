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
    private static let titleSeparator: Character = "•"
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
        tableView.separatorStyle = .none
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
        let section = tableData.createNewSection()
        for line in releaseNotes.components(separatedBy: .newlines) {
            let parts = line.split(separator: Self.titleSeparator, maxSplits: 1, omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) } .filter { !$0.isEmpty }
            guard let title = parts.first, title.contains(where: { !$0.isWhitespace && $0 != Self.titleSeparator }) else { continue }
            let row = section.createNewRow()
            row.cellType = OASimpleTableViewCell.reuseIdentifier
            row.title = title
            row.descr = parts.count > 1 ? parts[1] : nil
        }
    }

    override func getRow(_ indexPath: IndexPath) -> UITableViewCell? {
        let item = tableData.item(for: indexPath)
        let cell = tableView.dequeueReusableCell(withIdentifier: OASimpleTableViewCell.reuseIdentifier, for: indexPath) as! OASimpleTableViewCell
        cell.selectionStyle = .none
        cell.backgroundColor = .clear
        cell.leftIconVisibility(false)
        cell.descriptionVisibility(item.descr != nil)
        cell.titleLabel.text = item.title
        cell.descriptionLabel.text = item.descr
        return cell
    }

    override func onTopButtonPressed() {
        dismiss(animated: true) {
            OARootViewController.instance().openSafari(withURL: kDocsLatestVersion.localizedURLIfAvailable())
        }
    }
}
