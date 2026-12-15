//
//  MoveTracksViewController.swift
//  OsmAnd Maps
//
//  Copyright © 2026 OsmAnd. All rights reserved.
//

import UIKit

// Full screen destination picker for moving tracks and track folders in My Places.
// Each folder level is its own screen in a navigation stack: a tap on a subfolder pushes it,
// back (system button or swipe) goes to the parent, Cancel closes the picker from any level,
// and "Move here" moves the items shown at the bottom into the folder on screen.
final class MoveTracksViewController: OABaseButtonsViewController, OAAddTrackFolderDelegate {

    private static let addFolderKey = "addFolder"
    private static let folderKey = "folder"
    private static let trackKey = "track"
    private static let folderObjectKey = "folderObject"
    private static let enabledKey = "enabled"

    private weak var delegate: OASelectTrackFolderDelegate?
    private var folder: TrackFolder
    private var isRoot: Bool
    // relative paths ("" for the root) of the moved folders and of the folders the moved tracks are in
    private var movedFolderPaths: [String]
    private var movedTracks: [TrackItem]
    private var movedTracksCount: Int

    private let bottomContainer = UIView()
    private let movedItemIcon = UIImageView()
    private let movedItemTitle = UILabel()
    private let movedItemDescription = UILabel()
    private let moveButton = UIButton(type: .system)

    init(folder: TrackFolder, isRoot: Bool, movedFolderPaths: [String], movedTracks: [TrackItem], movedTracksCount: Int, delegate: OASelectTrackFolderDelegate?) {
        self.folder = folder
        self.isRoot = isRoot
        self.movedFolderPaths = movedFolderPaths
        self.movedTracks = movedTracks
        self.movedTracksCount = movedTracksCount
        self.delegate = delegate
        super.init()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // Presents the picker full screen at the tracks root.
    static func present(from presenter: UIViewController, rootFolder: TrackFolder, movedFolders: [TrackFolder], movedTracks: [TrackItem], delegate: OASelectTrackFolderDelegate?) {
        let tracksCount = movedTracks.count + movedFolders.reduce(0) { $0 + $1.getFlattenedTrackItems().count }
        let vc = MoveTracksViewController(folder: rootFolder,
                                          isRoot: true,
                                          movedFolderPaths: movedFolders.map { $0.relativePath },
                                          movedTracks: movedTracks,
                                          movedTracksCount: tracksCount,
                                          delegate: delegate)
        let navController = UINavigationController(rootViewController: vc)
        navController.modalPresentationStyle = .fullScreen
        presenter.present(navController, animated: true)
    }

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        setupBottomContainer()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let inset = bottomContainer.frame.height - view.safeAreaInsets.bottom
        if tableView.contentInset.bottom != inset {
            tableView.contentInset.bottom = inset
            tableView.verticalScrollIndicatorInsets.bottom = inset
        }
    }

    // MARK: - Navbar

    override func getTitle() -> String {
        localizedString("shared_string_move")
    }

    override func getSubtitle() -> String {
        isRoot ? "" : folder.relativePath
    }

    override func getLeftNavbarButtonTitle() -> String? {
        isRoot ? localizedString("shared_string_cancel") : nil
    }

    override func useSystemBackButton() -> Bool {
        !isRoot
    }

    override func getRightNavbarButtons() -> [UIBarButtonItem] {
        // in a subfolder the left button goes up a level, so closing needs its own button
        guard !isRoot else { return [] }
        let cancelButton = UIBarButtonItem(title: localizedString("shared_string_cancel"), style: .plain, target: self, action: #selector(onCancelButtonPressed))
        cancelButton.accessibilityLabel = localizedString("shared_string_cancel")
        return [cancelButton]
    }

    override func onLeftNavbarButtonPressed() {
        if isRoot {
            close()
        } else {
            super.onLeftNavbarButtonPressed()
        }
    }

    @objc private func onCancelButtonPressed() {
        close()
    }

    // MARK: - Table data

    override func registerCells() {
        addCell(OASimpleTableViewCell.reuseIdentifier)
    }

    override func hideFirstHeader() -> Bool {
        true
    }

    override func generateData() {
        tableData.clearAllData()

        let addSection = tableData.createNewSection()
        let addRow = addSection.createNewRow()
        addRow.cellType = OASimpleTableViewCell.reuseIdentifier
        addRow.key = Self.addFolderKey
        addRow.title = localizedString("add_new_folder")
        addRow.iconName = "ic_custom_folder_add_outlined"

        let listSection = tableData.createNewSection()
        let subfolders = folder.getSubFolders().sorted {
            $0.getDirName(includingSubdirs: false).localizedCaseInsensitiveCompare($1.getDirName(includingSubdirs: false)) == .orderedAscending
        }
        for subfolder in subfolders {
            let row = listSection.createNewRow()
            row.cellType = OASimpleTableViewCell.reuseIdentifier
            row.key = Self.folderKey
            row.title = subfolder.getDirName(includingSubdirs: false)
            row.descr = TracksSortModeHelper.descriptionForFolder(folder: subfolder, currentFolderPath: folder.relativePath)
            row.iconName = "ic_custom_folder"
            row.setObj(subfolder, forKey: Self.folderObjectKey)
            row.setObj(!isMovedFolderOrInside(subfolder.relativePath), forKey: Self.enabledKey)
        }
        let tracks = folder.getTrackItems().sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        for track in tracks {
            // tracks only tell what the folder contains, they are not destinations
            let row = listSection.createNewRow()
            row.cellType = OASimpleTableViewCell.reuseIdentifier
            row.key = Self.trackKey
            row.title = track.name
            row.descr = TracksSortModeHelper.getTrackDescription(trackItem: track, sortMode: .nameAZ).string
            row.iconName = "ic_custom_trip"
            row.setObj(false, forKey: Self.enabledKey)
        }
    }

    override func getRow(_ indexPath: IndexPath) -> UITableViewCell? {
        let item = tableData.item(for: indexPath)
        guard let cell = tableView.dequeueReusableCell(withIdentifier: OASimpleTableViewCell.reuseIdentifier) as? OASimpleTableViewCell else {
            return nil
        }
        cell.leftIconVisibility(true)
        cell.leftIconView.image = item.iconName.flatMap { UIImage.templateImageNamed($0) }
        cell.titleLabel.text = item.title
        cell.descriptionLabel.text = item.descr
        cell.descriptionVisibility(item.descr?.isEmpty == false)
        cell.descriptionLabel.numberOfLines = 1
        cell.accessoryType = .none
        if item.key == Self.addFolderKey {
            cell.titleLabel.textColor = .textColorActive
            cell.leftIconView.tintColor = .iconColorActive
            cell.selectionStyle = .default
            cell.contentView.alpha = 1
        } else {
            let enabled = item.bool(forKey: Self.enabledKey)
            cell.titleLabel.textColor = .textColorPrimary
            cell.descriptionLabel.textColor = .textColorSecondary
            cell.leftIconView.tintColor = item.key == Self.folderKey ? .iconColorSelected : .iconColorDefault
            cell.selectionStyle = enabled ? .default : .none
            cell.contentView.alpha = enabled ? 1 : 0.4
            cell.accessoryType = enabled ? .disclosureIndicator : .none
        }
        return cell
    }

    override func onRowSelected(_ indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let item = tableData.item(for: indexPath)
        if item.key == Self.addFolderKey {
            let addFolderVC = OAAddTrackFolderViewController()
            addFolderVC.delegate = self
            present(UINavigationController(rootViewController: addFolderVC), animated: true)
        } else if item.key == Self.folderKey, item.bool(forKey: Self.enabledKey),
                  let subfolder = item.obj(forKey: Self.folderObjectKey) as? TrackFolder {
            let vc = MoveTracksViewController(folder: subfolder,
                                              isRoot: false,
                                              movedFolderPaths: movedFolderPaths,
                                              movedTracks: movedTracks,
                                              movedTracksCount: movedTracksCount,
                                              delegate: delegate)
            navigationController?.pushViewController(vc, animated: true)
        }
    }

    // MARK: - OAAddTrackFolderDelegate

    func onTrackFolderAdded(_ folderName: String) {
        let path = folder.relativePath.isEmpty ? folderName : folder.relativePath.appendingPathComponent(folderName)
        move(to: path, isNewFolder: true)
    }

    // MARK: - Moving

    private var currentPath: String {
        folder.relativePath
    }

    private func isMovedFolderOrInside(_ path: String) -> Bool {
        movedFolderPaths.contains { path == $0 || path.hasPrefix($0 + "/") }
    }

    private func canMoveHere() -> Bool {
        let trackDirs = movedTracks.map { $0.gpxFolderName }
        let folderDirs = movedFolderPaths.map { $0.deletingLastPathComponent() }
        return (trackDirs + folderDirs).contains { $0 != currentPath }
    }

    @objc private func onMoveButtonPressed() {
        move(to: currentPath, isNewFolder: false)
    }

    private func move(to path: String, isNewFolder: Bool) {
        let gpxPath = OsmAndApp.swiftInstance().gpxPath ?? ""
        let destinationDir = path.isEmpty ? gpxPath : gpxPath.appendingPathComponent(path)
        let nameTaken = movedFolderPaths.contains { movedPath in
            movedPath.deletingLastPathComponent() != path
                && FileManager.default.fileExists(atPath: destinationDir.appendingPathComponent(movedPath.lastPathComponent()))
        }
        if nameTaken {
            OAUtilities.showToast(localizedString("folder_already_exsists"), details: nil, duration: 4,
                                  verticalOffset: bottomContainer.frame.height + 40, in: view)
            return
        }
        let delegate = delegate
        // the old picker names the root by its title, the move code expects the same
        let destination = path.isEmpty ? localizedString("shared_string_gpx_tracks") : path
        dismissPicker {
            if isNewFolder {
                delegate?.onFolderAdded(destination)
            } else {
                delegate?.onFolderSelected(destination)
            }
            delegate?.onFolderSelectCancelled?()
        }
    }

    private func close() {
        let delegate = delegate
        dismissPicker {
            delegate?.onFolderSelectCancelled?()
        }
    }

    // closes the picker together with anything shown over it, such as the new folder screen
    private func dismissPicker(completion: @escaping () -> Void) {
        if let presenter = navigationController?.presentingViewController {
            presenter.dismiss(animated: true, completion: completion)
        } else {
            navigationController?.dismiss(animated: true, completion: completion)
        }
    }

    // MARK: - Bottom panel

    private func setupBottomContainer() {
        bottomContainer.backgroundColor = .groupBg
        bottomContainer.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(bottomContainer)

        let separator = UIView()
        separator.backgroundColor = .customSeparator
        separator.translatesAutoresizingMaskIntoConstraints = false
        bottomContainer.addSubview(separator)

        movedItemIcon.contentMode = .center
        movedItemIcon.translatesAutoresizingMaskIntoConstraints = false
        movedItemTitle.font = .preferredFont(forTextStyle: .body)
        movedItemTitle.textColor = .textColorPrimary
        movedItemTitle.adjustsFontForContentSizeCategory = true
        movedItemDescription.font = .preferredFont(forTextStyle: .subheadline)
        movedItemDescription.textColor = .textColorSecondary
        movedItemDescription.adjustsFontForContentSizeCategory = true
        let labels = UIStackView(arrangedSubviews: [movedItemTitle, movedItemDescription])
        labels.axis = .vertical
        labels.spacing = 2
        labels.translatesAutoresizingMaskIntoConstraints = false
        bottomContainer.addSubview(movedItemIcon)
        bottomContainer.addSubview(labels)

        moveButton.setTitle(localizedString("move_here"), for: .normal)
        moveButton.titleLabel?.font = .preferredFont(forTextStyle: .headline)
        moveButton.titleLabel?.adjustsFontForContentSizeCategory = true
        moveButton.layer.cornerRadius = 9
        moveButton.translatesAutoresizingMaskIntoConstraints = false
        moveButton.addTarget(self, action: #selector(onMoveButtonPressed), for: .touchUpInside)
        bottomContainer.addSubview(moveButton)

        let margin: CGFloat = 20
        NSLayoutConstraint.activate([
            bottomContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bottomContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            bottomContainer.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            separator.topAnchor.constraint(equalTo: bottomContainer.topAnchor),
            separator.leadingAnchor.constraint(equalTo: bottomContainer.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: bottomContainer.trailingAnchor),
            separator.heightAnchor.constraint(equalToConstant: 1 / UIScreen.main.scale),

            movedItemIcon.leadingAnchor.constraint(equalTo: bottomContainer.safeAreaLayoutGuide.leadingAnchor, constant: margin),
            movedItemIcon.centerYAnchor.constraint(equalTo: labels.centerYAnchor),
            movedItemIcon.widthAnchor.constraint(equalToConstant: 30),
            movedItemIcon.heightAnchor.constraint(equalToConstant: 30),

            labels.topAnchor.constraint(equalTo: separator.bottomAnchor, constant: 12),
            labels.leadingAnchor.constraint(equalTo: movedItemIcon.trailingAnchor, constant: 16),
            labels.trailingAnchor.constraint(equalTo: bottomContainer.safeAreaLayoutGuide.trailingAnchor, constant: -margin),

            moveButton.topAnchor.constraint(equalTo: labels.bottomAnchor, constant: 12),
            moveButton.leadingAnchor.constraint(equalTo: bottomContainer.safeAreaLayoutGuide.leadingAnchor, constant: margin),
            moveButton.trailingAnchor.constraint(equalTo: bottomContainer.safeAreaLayoutGuide.trailingAnchor, constant: -margin),
            moveButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            moveButton.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -12)
        ])

        updateMovedItem()
        updateMoveButton()
    }

    private func updateMovedItem() {
        if movedFolderPaths.count == 1 && movedTracks.isEmpty, let path = movedFolderPaths.first {
            movedItemIcon.image = UIImage.templateImageNamed("ic_custom_folder")
            movedItemIcon.tintColor = .iconColorSelected
            movedItemTitle.text = path.lastPathComponent()
            movedItemDescription.text = TracksSortModeHelper.formattedTracksCount(movedTracksCount)
        } else if movedTracks.count == 1 && movedFolderPaths.isEmpty, let track = movedTracks.first {
            movedItemIcon.image = UIImage.templateImageNamed("ic_custom_trip")
            movedItemIcon.tintColor = .iconColorDefault
            movedItemTitle.text = track.name
            movedItemDescription.text = TracksSortModeHelper.getTrackDescription(trackItem: track, sortMode: .nameAZ).string
        } else {
            movedItemIcon.image = UIImage.templateImageNamed("ic_custom_folder_move_outlined")
            movedItemIcon.tintColor = .iconColorDefault
            let itemsCount = movedFolderPaths.count + movedTracks.count
            movedItemTitle.text = String(format: localizedString("ltr_or_rtl_combine_via_colon"),
                                         localizedString("shared_string_selected"),
                                         NumberFormatter.localizedCount(itemsCount))
            movedItemDescription.text = TracksSortModeHelper.formattedTracksCount(movedTracksCount)
        }
    }

    private func updateMoveButton() {
        let enabled = canMoveHere()
        moveButton.isEnabled = enabled
        moveButton.backgroundColor = enabled ? .buttonBgColorPrimary : .buttonBgColorSecondary
        moveButton.setTitleColor(.buttonTextColorPrimary, for: .normal)
        moveButton.setTitleColor(.textColorSecondary, for: .disabled)
    }
}
