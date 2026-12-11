//
//  StartTripRecordingViewController.swift
//  OsmAnd Maps
//
//  Copyright © 2026 OsmAnd. All rights reserved.
//

import UIKit

// Sheet shown before a new recording starts (Android: TripRecordingStartingBottomSheet).
// Logging interval, remember choice, show on map; Start recording at the bottom.
@objc(OAStartTripRecordingViewController)
final class StartTripRecordingViewController: UIViewController {

    private enum Row {
        case interval
        case rememberChoice
        case showOnMap
    }

    private static let sections: [[Row]] = [[.interval, .rememberChoice], [.showOnMap]]

    private let settings = OAAppSettings.sharedManager()
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private let startButton = UIButton(type: .system)
    private let onStarted: (() -> Void)?

    private lazy var interval: Int32 = settings.mapSettingSaveTrackIntervalGlobal.get()
    private lazy var rememberChoice: Bool = settings.mapSettingSaveTrackIntervalApproved.get()
    private lazy var showOnMap: Bool = settings.mapSettingShowRecordingTrack.get()

    private var plugin: OAMonitoringPlugin? {
        OAPluginsHelper.getPlugin(OAMonitoringPlugin.self) as? OAMonitoringPlugin
    }

    private init(onStarted: (() -> Void)?) {
        self.onStarted = onStarted
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // onStarted runs after the recording has started and this sheet is gone.
    @objc static func present(from presenter: UIViewController?, onStarted: (() -> Void)?) {
        guard var host: UIViewController = presenter ?? OARootViewController.instance() else { return }
        while let presented = host.presentedViewController, !presented.isBeingDismissed {
            host = presented
        }
        let navigationController = UINavigationController(rootViewController: StartTripRecordingViewController(onStarted: onStarted))
        navigationController.modalPresentationStyle = .pageSheet
        if let sheet = navigationController.sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            sheet.prefersGrabberVisible = true
            sheet.prefersEdgeAttachedInCompactHeight = true
            sheet.widthFollowsPreferredContentSizeWhenEdgeAttached = true
        }
        host.present(navigationController, animated: true)
    }

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        title = localizedString("record_plugin_name")
        view.backgroundColor = .systemGroupedBackground
        navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .close, target: self, action: #selector(onClosePressed))
        let settingsItem = UIBarButtonItem(image: UIImage(systemName: "gearshape"), style: .plain, target: self, action: #selector(onSettingsPressed))
        settingsItem.accessibilityLabel = localizedString("shared_string_settings")
        navigationItem.rightBarButtonItem = settingsItem
        setupTableView()
        setupStartButton()
    }

    private func setupTableView() {
        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "cell")
        view.addSubview(tableView)
    }

    private func setupStartButton() {
        var config = UIButton.Configuration.filled()
        config.buttonSize = .large
        config.cornerStyle = .capsule
        config.imagePadding = 8
        config.title = localizedString("start_recording")
        config.image = UIImage(systemName: "record.circle")
        startButton.configuration = config
        startButton.translatesAutoresizingMaskIntoConstraints = false
        startButton.addTarget(self, action: #selector(onStartPressed), for: .touchUpInside)

        let bar = UIView()
        bar.translatesAutoresizingMaskIntoConstraints = false
        bar.backgroundColor = .systemGroupedBackground
        bar.addSubview(startButton)
        view.addSubview(bar)

        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: bar.topAnchor),

            bar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            bar.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            startButton.topAnchor.constraint(equalTo: bar.topAnchor, constant: 8),
            startButton.leadingAnchor.constraint(equalTo: bar.layoutMarginsGuide.leadingAnchor),
            startButton.trailingAnchor.constraint(equalTo: bar.layoutMarginsGuide.trailingAnchor),
            startButton.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -8)
        ])
    }

    // MARK: - Interval

    private func makeIntervalButton() -> UIButton {
        var config = UIButton.Configuration.plain()
        if #available(iOS 16.0, *) {
            config.indicator = .popup
        }
        config.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 0)
        let button = UIButton(configuration: config)
        let values = settings.trackIntervalArray.compactMap { ($0 as? NSNumber)?.int32Value }
        let current = values.first { $0 >= interval } ?? values.last ?? interval
        interval = current
        button.menu = UIMenu(children: values.map { value in
            UIAction(title: settings.getFormattedTrackInterval(value), state: value == current ? .on : .off) { [weak self, weak button] _ in
                self?.interval = value
                // The accessory view keeps its frame: fit it to the new title once the button has updated it.
                DispatchQueue.main.async {
                    button?.sizeToFit()
                    button?.superview?.setNeedsLayout()
                }
            }
        })
        button.showsMenuAsPrimaryAction = true
        button.changesSelectionAsPrimaryAction = true
        button.sizeToFit()
        return button
    }

    private func makeSwitch(isOn: Bool, action: Selector) -> UISwitch {
        let toggle = UISwitch()
        toggle.isOn = isOn
        toggle.addTarget(self, action: action, for: .valueChanged)
        return toggle
    }

    // MARK: - Actions

    @objc private func onClosePressed() {
        dismiss(animated: true)
    }

    @objc private func onSettingsPressed() {
        let mode = settings.applicationMode.get()
        guard let controller = OATripRecordingSettingsViewController(settingsType: kTripRecordingSettingsScreenGeneral, applicationMode: mode) else { return }
        dismiss(animated: true) {
            OARootViewController.instance()?.navigationController?.pushViewController(controller, animated: true)
        }
    }

    @objc private func onRememberChoiceChanged(_ sender: UISwitch) {
        rememberChoice = sender.isOn
    }

    @objc private func onShowOnMapChanged(_ sender: UISwitch) {
        showOnMap = sender.isOn
    }

    @objc private func onStartPressed() {
        settings.mapSettingSaveTrackIntervalGlobal.set(interval)
        settings.mapSettingSaveTrackIntervalApproved.set(rememberChoice)
        settings.mapSettingShowRecordingTrack.set(showOnMap)
        plugin?.startRecording()
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        let onStarted = onStarted
        dismiss(animated: true) {
            onStarted?()
        }
    }
}

// MARK: - UITableViewDataSource, UITableViewDelegate

extension StartTripRecordingViewController: UITableViewDataSource, UITableViewDelegate {

    func numberOfSections(in tableView: UITableView) -> Int {
        Self.sections.count
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        Self.sections[section].count
    }

    func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        section == 0 ? localizedString("trip_recording_logging_interval_info") : nil
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
        cell.selectionStyle = .none
        var content = UIListContentConfiguration.cell()
        switch Self.sections[indexPath.section][indexPath.row] {
        case .interval:
            content.text = localizedString("save_track_interval_globally")
            content.image = UIImage(systemName: "timer")
            cell.accessoryView = makeIntervalButton()
        case .rememberChoice:
            content.text = localizedString("track_interval_remember")
            content.image = UIImage(systemName: "checkmark.circle")
            cell.accessoryView = makeSwitch(isOn: rememberChoice, action: #selector(onRememberChoiceChanged(_:)))
        case .showOnMap:
            content.text = localizedString("shared_string_show_on_map")
            content.image = UIImage(systemName: "map")
            cell.accessoryView = makeSwitch(isOn: showOnMap, action: #selector(onShowOnMapChanged(_:)))
        }
        cell.contentConfiguration = content
        return cell
    }
}
