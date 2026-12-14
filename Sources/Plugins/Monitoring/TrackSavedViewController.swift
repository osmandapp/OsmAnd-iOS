//
//  TrackSavedViewController.swift
//  OsmAnd Maps
//
//  Copyright © 2026 OsmAnd. All rights reserved.
//

import UIKit

// Shown after the recorded track is saved (Android: SaveGPXBottomSheet).
// Saving keeps the track's map visibility; here the user can rename the file,
// change the visibility or open the track. Changes apply on Done or on swipe down.
@objc(OATrackSavedViewController)
final class TrackSavedViewController: UITableViewController {

    private enum Section: Int, CaseIterable {
        case name
        case visibility
        case actions
    }

    private let savedFilePath: String
    private let initialName: String
    private let openTrackHandler: ((TrackItem) -> Void)?
    private let onDismiss: (() -> Void)?

    private var name: String
    private var showOnMap: Bool
    private var nameError: String?
    private var openTrackRequested = false
    private var applied = false
    private var trackItem: TrackItem

    private weak var nameField: UITextField?
    private lazy var doneButton = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(onDonePressed))

    // filePath: absolute path of the saved GPX file.
    // showOnMap: current visibility of the saved file on the map.
    @objc static func present(filePath: String,
                              showOnMap: Bool,
                              from presenter: UIViewController?,
                              openTrackHandler: ((TrackItem) -> Void)?,
                              onDismiss: (() -> Void)?) {
        guard var host: UIViewController = presenter ?? OARootViewController.instance() else {
            onDismiss?()
            return
        }
        while let presented = host.presentedViewController, !presented.isBeingDismissed {
            host = presented
        }
        let controller = TrackSavedViewController(filePath: filePath,
                                                  showOnMap: showOnMap,
                                                  openTrackHandler: openTrackHandler,
                                                  onDismiss: onDismiss)
        let navigationController = UINavigationController(rootViewController: controller)
        navigationController.modalPresentationStyle = .pageSheet
        if let sheet = navigationController.sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            sheet.prefersGrabberVisible = true
            sheet.prefersEdgeAttachedInCompactHeight = true
            sheet.widthFollowsPreferredContentSizeWhenEdgeAttached = true
        }
        navigationController.presentationController?.delegate = controller
        host.present(navigationController, animated: true)
    }

    private init(filePath: String,
                 showOnMap: Bool,
                 openTrackHandler: ((TrackItem) -> Void)?,
                 onDismiss: (() -> Void)?) {
        savedFilePath = filePath
        initialName = ((filePath as NSString).lastPathComponent as NSString).deletingPathExtension
        name = initialName
        self.showOnMap = showOnMap
        self.openTrackHandler = openTrackHandler
        self.onDismiss = onDismiss
        trackItem = TrackItem(file: KFile(filePath: filePath))
        super.init(style: .insetGrouped)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = localizedString("track_saved")
        navigationItem.rightBarButtonItem = doneButton
        tableView.keyboardDismissMode = .onDrag
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "cell")
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    // MARK: - Table

    override func numberOfSections(in tableView: UITableView) -> Int {
        Section.allCases.count
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        1
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        Section(rawValue: section) == .name ? localizedString("shared_string_name") : nil
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        Section(rawValue: section) == .name ? nameError : nil
    }

    override func tableView(_ tableView: UITableView, willDisplayFooterView view: UIView, forSection section: Int) {
        guard Section(rawValue: section) == .name, let footer = view as? UITableViewHeaderFooterView else { return }
        footer.textLabel?.textColor = .systemRed
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
        cell.accessoryView = nil
        cell.selectionStyle = .none
        cell.contentView.subviews.filter { $0 is UITextField }.forEach { $0.removeFromSuperview() }
        cell.contentConfiguration = nil

        switch Section(rawValue: indexPath.section) {
        case .name:
            configureNameCell(cell)
        case .visibility:
            var content = cell.defaultContentConfiguration()
            content.text = localizedString("shared_string_show_on_map")
            cell.contentConfiguration = content
            let toggle = UISwitch()
            toggle.isOn = showOnMap
            toggle.addTarget(self, action: #selector(onShowOnMapChanged(_:)), for: .valueChanged)
            cell.accessoryView = toggle
        case .actions:
            var content = cell.defaultContentConfiguration()
            content.text = localizedString("shared_string_open_track")
            content.textProperties.color = .tintColor
            cell.contentConfiguration = content
            cell.selectionStyle = .default
            cell.accessibilityTraits = .button
        case .none:
            break
        }
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if Section(rawValue: indexPath.section) == .actions {
            openTrackRequested = true
            finish()
        }
    }

    private func configureNameCell(_ cell: UITableViewCell) {
        let field = UITextField()
        field.translatesAutoresizingMaskIntoConstraints = false
        field.text = name
        field.placeholder = localizedString("shared_string_name")
        field.clearButtonMode = .whileEditing
        field.autocorrectionType = .no
        field.spellCheckingType = .no
        field.returnKeyType = .done
        field.enablesReturnKeyAutomatically = true
        field.font = .preferredFont(forTextStyle: .body)
        field.adjustsFontForContentSizeCategory = true
        field.accessibilityLabel = localizedString("shared_string_name")
        field.delegate = self
        field.addTarget(self, action: #selector(onNameChanged(_:)), for: .editingChanged)
        cell.contentView.addSubview(field)
        let margins = cell.contentView.layoutMarginsGuide
        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: margins.leadingAnchor),
            field.trailingAnchor.constraint(equalTo: margins.trailingAnchor),
            field.topAnchor.constraint(equalTo: margins.topAnchor),
            field.bottomAnchor.constraint(equalTo: margins.bottomAnchor),
            field.heightAnchor.constraint(greaterThanOrEqualToConstant: 28)
        ])
        nameField = field
    }

    // MARK: - Actions

    @objc private func onNameChanged(_ field: UITextField) {
        name = field.text ?? ""
        let error = validationError(for: name)
        let changed = error != nameError
        nameError = error
        doneButton.isEnabled = error == nil
        isModalInPresentation = error != nil
        if changed {
            UIView.performWithoutAnimation {
                tableView.beginUpdates()
                if let footer = tableView.footerView(forSection: Section.name.rawValue) {
                    footer.textLabel?.text = error
                    footer.textLabel?.textColor = .systemRed
                    footer.sizeToFit()
                }
                tableView.endUpdates()
            }
        }
    }

    @objc private func onShowOnMapChanged(_ toggle: UISwitch) {
        showOnMap = toggle.isOn
    }

    @objc private func onDonePressed() {
        finish()
    }

    private func finish() {
        guard applyChanges() else { return }
        dismiss(animated: true) { [weak self] in
            self?.completeFlow()
        }
    }

    // MARK: - Applying

    private func validationError(for value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return localizedString("empty_filename")
        }
        if !OAUtilities.isValidFileName(trimmed) {
            return localizedString("incorrect_symbols")
        }
        if trimmed.caseInsensitiveCompare(initialName) != .orderedSame {
            let folder = (savedFilePath as NSString).deletingLastPathComponent as NSString
            let target = folder.appendingPathComponent(trimmed + ".gpx")
            if FileManager.default.fileExists(atPath: target) {
                return localizedString("gpx_already_exsists")
            }
        }
        return nil
    }

    private func applyChanges() -> Bool {
        if applied {
            return true
        }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let error = validationError(for: trimmed) {
            nameError = error
            tableView.reloadSections(IndexSet(integer: Section.name.rawValue), with: .none)
            return false
        }
        applied = true
        view.endEditing(true)

        if trimmed != initialName {
            let gpxDir = OsmAndApp.swiftInstance().gpxPath ?? ""
            let folderPath = (savedFilePath as NSString).deletingLastPathComponent
            var folder = folderPath.hasPrefix(gpxDir) ? String(folderPath.dropFirst(gpxDir.count)) : ""
            if folder.hasPrefix("/") {
                folder.removeFirst()
            }
            // Renames the file, its database entry and its visible-track entry.
            OAGPXUIHelper().copyGPX(toNewFolder: folder,
                                    renameToNewName: trimmed + ".gpx",
                                    deleteOriginalFile: true,
                                    openTrack: false,
                                    trackItem: trackItem) { [weak self] updated in
                self?.trackItem = updated
            }
        }

        let settings = OAAppSettings.sharedManager()
        let path = trackItem.gpxFilePath
        if showOnMap != settings.isGpxVisible(path) {
            if showOnMap {
                settings.showGpx([path], update: true)
            } else {
                settings.hideGpx([path], update: true)
            }
        }
        return true
    }

    private func completeFlow() {
        if openTrackRequested {
            if let openTrackHandler {
                openTrackHandler(trackItem)
            } else {
                OARootViewController.instance()?.mapPanel.openTargetView(withGPX: trackItem)
            }
        }
        onDismiss?()
    }
}

// MARK: - UITextFieldDelegate

extension TrackSavedViewController: UITextFieldDelegate {
    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        finish()
        return false
    }
}

// MARK: - UIAdaptivePresentationControllerDelegate

extension TrackSavedViewController: UIAdaptivePresentationControllerDelegate {
    func presentationControllerShouldDismiss(_ presentationController: UIPresentationController) -> Bool {
        validationError(for: name) == nil
    }

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        _ = applyChanges()
        completeFlow()
    }
}
