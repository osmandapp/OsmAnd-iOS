//
//  UnfoldedScreenViewController.swift
//  OsmAnd Maps
//
//  Created by Vladyslav Lysenko on 24.11.2026.
//  Copyright © 2026 OsmAnd. All rights reserved.
//

final class UnfoldedScreenViewController: OABaseNavbarViewController {
    private enum RawKey: String {
        case preview
        case mode
    }

    weak var delegate: OASettingsDataDelegate?

    private let tableTopInset: CGFloat = 16
    private let previewCornerRadius: CGFloat = 26
    private let selectedIconSize: CGFloat = 30
    private let separatorLeftOffset: CGFloat = 8
    private let separatorRightInset: CGFloat = 16
    private let appMode: OAApplicationMode
    private let preference: OACommonUnfoldedScreenMode
    private let initialMode: UnfoldedScreenMode

    private var selectedMode: UnfoldedScreenMode

    init(appMode: OAApplicationMode) {
        let preference = OAAppSettings.sharedManager().unfoldedScreenMode
        let mode = UnfoldedScreenMode(rawValue: preference.get(appMode)) ?? .defaultMode
        self.appMode = appMode
        self.preference = preference
        initialMode = mode
        selectedMode = mode
        super.init()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        var contentInset = tableView.contentInset
        contentInset.top = tableTopInset
        tableView.contentInset = contentInset
    }

    override func getTitle() -> String {
        localizedString("unfolded_screen")
    }

    override func systemLeftBarButtonItem() -> UIBarButtonItem? {
        UIBarButtonItem(barButtonSystemItem: .close, target: self, action: #selector(onClosePressed))
    }

    override func systemRightBarButtonItems() -> [UIBarButtonItem]? {
        let doneButton = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(onDonePressed))
        doneButton.isEnabled = selectedMode != initialMode
        return [doneButton]
    }

    override func hideFirstHeader() -> Bool {
        true
    }

    override func registerCells() {
        addCell(DoubleImageHeaderCell.reuseIdentifier)
        addCell(OASimpleTableViewCell.reuseIdentifier)
    }

    override func generateData() {
        tableData.clearAllData()

        let previewSection = tableData.createNewSection()
        previewSection.footerText = selectedMode.description
        let previewRow = previewSection.createNewRow()
        previewRow.key = RawKey.preview.rawValue
        previewRow.cellType = DoubleImageHeaderCell.reuseIdentifier

        let modesSection = tableData.createNewSection()
        for mode in UnfoldedScreenMode.allCases {
            let row = modesSection.createNewRow()
            row.cellType = OASimpleTableViewCell.reuseIdentifier
            row.title = mode.title
            row.setObj(mode, forKey: RawKey.mode.rawValue)
        }
    }

    override func getRow(_ indexPath: IndexPath) -> UITableViewCell {
        let item = tableData.item(for: indexPath)
        if item.key == RawKey.preview.rawValue {
            guard let cell = tableView.dequeueReusableCell(withIdentifier: DoubleImageHeaderCell.reuseIdentifier, for: indexPath) as? DoubleImageHeaderCell else {
                return UITableViewCell()
            }
            let uprightPreview = preview(isHeldSideways: false)
            let sidewaysPreview = preview(isHeldSideways: true)
            cell.backgroundConfiguration = .clear()
            cell.configure(leftImage: uprightPreview.image,
                           rightImage: sidewaysPreview.image,
                           secondImage: sidewaysPreview.image,
                           isSingleView: false,
                           cornerRadius: previewCornerRadius,
                           leftTitle: uprightPreview.title,
                           leftBadgeTitle: uprightPreview.badgeTitle,
                           rightTitle: sidewaysPreview.title,
                           rightBadgeTitle: sidewaysPreview.badgeTitle)
            return cell
        }

        guard let mode = item.obj(forKey: RawKey.mode.rawValue) as? UnfoldedScreenMode,
              let cell = tableView.dequeueReusableCell(withIdentifier: OASimpleTableViewCell.reuseIdentifier, for: indexPath) as? OASimpleTableViewCell else {
            return UITableViewCell()
        }
        let isSelected = mode == selectedMode
        cell.selectionStyle = .default
        cell.descriptionVisibility(false)
        cell.leftIconVisibility(true)
        cell.leftIconView.image = isSelected ? .icCheckmarkDefault : nil
        cell.leftIconView.tintColor = .iconColorActive
        cell.setLeftIconSize(selectedIconSize)
        cell.titleLabel.text = item.title
        cell.accessoryType = .none
        cell.setCustomLeftSeparatorInset(true)
        cell.updateSeparatorInset()
        cell.separatorInset = UIEdgeInsets(top: .zero,
                                           left: cell.separatorInset.left - separatorLeftOffset,
                                           bottom: .zero,
                                           right: separatorRightInset)
        cell.configureAccessibility(withTitle: item.title, selected: isSelected)
        return cell
    }

    override func onRowSelected(_ indexPath: IndexPath) {
        let item = tableData.item(for: indexPath)
        guard let mode = item.obj(forKey: RawKey.mode.rawValue) as? UnfoldedScreenMode,
              mode != selectedMode else {
            return
        }
        selectedMode = mode
        navigationItem.rightBarButtonItem?.isEnabled = selectedMode != initialMode
        generateData()
        tableView.reloadData()
    }

    override func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        UITableView.automaticDimension
    }

    private func preview(isHeldSideways: Bool) -> (image: UIImage, title: String, badgeTitle: String) {
        let settings = OAAppSettings.sharedManager()
        let screenElementsMode = ScreenElementsMode(usesSeparateLayouts: settings.useSeparateLayouts.get(appMode))
        // Preview the selected option using this profile's Shared or Independent panel preferences.
        let layoutMode = selectedMode.layoutMode(isHeldSideways: isHeldSideways)
        let preference = settings.panelsLayoutMode(layoutMode.rawValue,
                                                   screenElementsMode: screenElementsMode.rawValue)
        let panelsLayoutMode = PanelsLayoutMode(rawValue: preference.get(appMode)) ?? .defaultMode
        // Match the holding position while preserving the selected layout's Wide/Compact style.
        let image: UIImage
        switch (isHeldSideways, panelsLayoutMode) {
        case (false, .wide):
            image = .imgUnfoldedPanelsLayoutPortraitWide
        case (false, .compact):
            image = .imgUnfoldedPanelsLayoutPortraitCompact
        case (true, .wide):
            image = .imgUnfoldedPanelsLayoutLandscapeWide
        case (true, .compact):
            image = .imgUnfoldedPanelsLayoutLandscapeCompact
        }
        let title = localizedString(isHeldSideways ? "unfolded_screen_held_sideways" : "unfolded_screen_held_upright")
        let badgeTitle = localizedString(layoutMode == .portrait ? "portrait_layout" : "landscape_layout")
        return (image, title, badgeTitle)
    }

    @objc private func onClosePressed() {
        dismiss(animated: true)
    }

    @objc private func onDonePressed() {
        if selectedMode != initialMode {
            preference.set(selectedMode.rawValue, mode: appMode)
            delegate?.onSettingsChanged()
        }
        dismiss(animated: true)
    }
}
