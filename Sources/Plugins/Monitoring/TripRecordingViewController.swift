//
//  TripRecordingViewController.swift
//  OsmAnd Maps
//
//  Copyright © 2026 OsmAnd. All rights reserved.
//

import UIKit
import DGCharts

// Trip recording sheet (Android: TripRecordingBottomSheet + TripRecordingOptionsBottomSheet).
// Status, live statistics, elevation/speed chart, map visibility and appearance;
// Pause/Resume and Finish at the bottom, the rest in the Options menu.
@objc(OATripRecordingViewController)
final class TripRecordingViewController: UIViewController {

    private enum Section: Int, CaseIterable {
        case status
        case statistics
        case map
    }

    private enum MapRow: Int, CaseIterable {
        case showOnMap
        case appearance
    }

    private static let updateInterval: TimeInterval = 1
    private static let chartUpdateInterval: TimeInterval = 5
    private static let chartHeight: CGFloat = 170

    private let settings = OAAppSettings.sharedManager()
    private let savingHelper: OASavingTrackHelper = OASavingTrackHelper.sharedInstance()!
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private let pauseResumeButton = UIButton(type: .system)
    private let finishButton = UIButton(type: .system)

    private var snapshot: TrackRecordingSnapshot?
    // From the full analysis made for the chart; the quick snapshot has no speed.
    private var averageSpeed: Float = 0
    private var chartType: GPXDataSetType = .altitude
    private var chartView: ElevationChart?
    private var hasChartData = false
    private var availableChartTypes: [GPXDataSetType] = []
    private weak var chartTypeControl: UISegmentedControl?
    private var updateTimer: Timer?
    private var lastChartUpdate: Date = .distantPast

    private var plugin: OAMonitoringPlugin? {
        OAPluginsHelper.getPlugin(OAMonitoringPlugin.self) as? OAMonitoringPlugin
    }

    private var isRecording: Bool {
        settings.mapSettingTrackRecording
    }

    @objc static func present(from presenter: UIViewController?) {
        guard var host: UIViewController = presenter ?? OARootViewController.instance() else { return }
        while let presented = host.presentedViewController, !presented.isBeingDismissed {
            if presented is UINavigationController,
               (presented as? UINavigationController)?.viewControllers.first is TripRecordingViewController {
                return
            }
            host = presented
        }
        let navigationController = UINavigationController(rootViewController: TripRecordingViewController())
        navigationController.modalPresentationStyle = .pageSheet
        if let sheet = navigationController.sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            sheet.prefersGrabberVisible = true
            sheet.prefersScrollingExpandsWhenScrolledToEdge = true
            sheet.largestUndimmedDetentIdentifier = .medium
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
        setupNavigationBar()
        setupTableView()
        setupBottomButtons()
        updateButtons()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refresh(updateChart: true)
        updateTimer = Timer.scheduledTimer(withTimeInterval: Self.updateInterval, repeats: true) { [weak self] _ in
            self?.refresh(updateChart: false)
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        updateTimer?.invalidate()
        updateTimer = nil
    }

    // MARK: - Setup

    private func setupNavigationBar() {
        navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .close, target: self, action: #selector(onClosePressed))
        let options = UIBarButtonItem(image: UIImage(systemName: "ellipsis.circle"), menu: makeOptionsMenu())
        options.accessibilityLabel = localizedString("shared_string_options")
        navigationItem.rightBarButtonItem = options
    }

    private func makeOptionsMenu() -> UIMenu {
        let deferred = UIDeferredMenuElement.uncached { [weak self] completion in
            completion(self?.optionsMenuElements() ?? [])
        }
        return UIMenu(children: [deferred])
    }

    private func optionsMenuElements() -> [UIMenuElement] {
        let hasData = savingHelper.hasDataToSave()
        let save = UIAction(title: localizedString("trip_recording_save_and_continue"),
                            image: UIImage(systemName: "square.and.arrow.down"),
                            attributes: hasData ? [] : .disabled) { [weak self] _ in
            self?.saveAndContinue()
        }
        let segment = UIAction(title: localizedString("gpx_start_new_segment"),
                               image: UIImage(systemName: "point.topleft.down.to.point.bottomright.curvepath"),
                               attributes: isRecording ? [] : .disabled) { [weak self] _ in
            self?.savingHelper.startNewSegment()
            self?.refresh(updateChart: true)
        }
        let clear = UIAction(title: localizedString("clear_recorded_data"),
                             image: UIImage(systemName: "trash"),
                             attributes: hasData ? .destructive : [.destructive, .disabled]) { [weak self] _ in
            self?.confirmClearData()
        }
        let discard = UIAction(title: localizedString("track_recording_stop_without_saving"),
                               image: UIImage(systemName: "stop.circle"),
                               attributes: .destructive) { [weak self] _ in
            self?.confirmStopWithoutSaving()
        }
        let openSettings = UIAction(title: localizedString("shared_string_settings"),
                                    image: UIImage(systemName: "gearshape")) { [weak self] _ in
            self?.openSettings()
        }
        return [UIMenu(options: .displayInline, children: [save, segment]),
                UIMenu(options: .displayInline, children: [clear, discard]),
                openSettings]
    }

    private func setupTableView() {
        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "cell")
        tableView.contentInset.bottom = 8
        view.addSubview(tableView)
    }

    private func setupBottomButtons() {
        var pauseConfig = UIButton.Configuration.gray()
        pauseConfig.buttonSize = .large
        pauseConfig.cornerStyle = .capsule
        pauseConfig.imagePadding = 8
        pauseResumeButton.configuration = pauseConfig
        pauseResumeButton.addTarget(self, action: #selector(onPauseResumePressed), for: .touchUpInside)

        var finishConfig = UIButton.Configuration.filled()
        finishConfig.buttonSize = .large
        finishConfig.cornerStyle = .capsule
        finishConfig.imagePadding = 8
        finishConfig.title = localizedString("shared_string_finish")
        finishConfig.image = UIImage(systemName: "flag.checkered")
        finishButton.configuration = finishConfig
        finishButton.addTarget(self, action: #selector(onFinishPressed), for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [pauseResumeButton, finishButton])
        stack.axis = .horizontal
        stack.spacing = 12
        stack.distribution = .fillEqually
        stack.translatesAutoresizingMaskIntoConstraints = false

        let bar = UIView()
        bar.translatesAutoresizingMaskIntoConstraints = false
        bar.backgroundColor = .systemGroupedBackground
        bar.addSubview(stack)
        view.addSubview(bar)

        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: bar.topAnchor),

            bar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            bar.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            stack.topAnchor.constraint(equalTo: bar.topAnchor, constant: 8),
            stack.leadingAnchor.constraint(equalTo: bar.layoutMarginsGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: bar.layoutMarginsGuide.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -8)
        ])
    }

    // MARK: - Updates

    private func refresh(updateChart: Bool) {
        savingHelper.readTrackRecordingSnapshot { [weak self] snapshot in
            DispatchQueue.main.async {
                guard let self else { return }
                self.snapshot = snapshot
                self.updateButtons()
                self.reloadVisibleRows(in: [.status, .statistics])
                if updateChart || (self.isRecording && Date().timeIntervalSince(self.lastChartUpdate) >= Self.chartUpdateInterval) {
                    self.updateChartData()
                }
            }
        }
    }

    private func reloadVisibleRows(in sections: [Section]) {
        for indexPath in tableView.indexPathsForVisibleRows ?? [] {
            guard let section = Section(rawValue: indexPath.section), sections.contains(section),
                  indexPath.row == 0,
                  let cell = tableView.cellForRow(at: indexPath) else { continue }
            configure(cell, section: section, row: indexPath.row)
        }
    }

    private func updateButtons() {
        var config = pauseResumeButton.configuration
        config?.title = localizedString(isRecording ? "shared_string_pause" : "shared_string_resume")
        config?.image = UIImage(systemName: isRecording ? "pause.fill" : "record.circle")
        pauseResumeButton.configuration = config
        finishButton.isEnabled = savingHelper.hasDataToSave()
    }

    private func updateChartData() {
        lastChartUpdate = Date()
        // The quick recording analysis has no per-point data; charts need the full one.
        let helper = savingHelper
        DispatchQueue.global(qos: .utility).async { [weak self] in
            var analysis: GpxTrackAnalysis?
            helper.runSyncBlock {
                if let track = helper.currentTrack, !track.isEmpty() {
                    analysis = track.getAnalysis(fileTimestamp: 0,
                                                 fromDistance: nil,
                                                 toDistance: nil,
                                                 pointsAnalyzer: PlatformUtil.shared.getTrackPointsAnalyser())
                }
            }
            DispatchQueue.main.async {
                self?.applyChartAnalysis(analysis)
            }
        }
    }

    private func applyChartAnalysis(_ analysis: GpxTrackAnalysis?) {
        let chart = chartView ?? makeChart()
        averageSpeed = analysis?.avgSpeed ?? 0
        reloadVisibleRows(in: [.statistics])
        guard let analysis, analysis.points > 1 else {
            setChartVisible(false)
            return
        }
        // Simulated or indoor locations may have no elevation: show what the track has.
        var types: [GPXDataSetType] = []
        if analysis.hasElevationData() {
            types.append(.altitude)
        }
        if analysis.hasSpeedData() {
            types.append(.speed)
        }
        availableChartTypes = types
        guard let fallback = types.first else {
            setChartVisible(false)
            return
        }
        if !types.contains(chartType) {
            chartType = fallback
        }
        updateChartTypeControl()
        GpxUIHelper.refreshLineChart(chartView: chart,
                                     analysis: analysis,
                                     firstType: chartType,
                                     secondType: GPXDataSetType.none,
                                     axisType: .distance,
                                     // Pauses start new segments: match the recorded distance, not the gaps.
                                     calcWithoutGaps: true)
        setChartVisible(chart.data?.entryCount ?? 0 > 0)
    }

    private func updateChartTypeControl() {
        guard let control = chartTypeControl else { return }
        control.setEnabled(availableChartTypes.contains(.altitude), forSegmentAt: 0)
        control.setEnabled(availableChartTypes.contains(.speed), forSegmentAt: 1)
        control.selectedSegmentIndex = chartType == .altitude ? 0 : 1
    }

    private func setChartVisible(_ visible: Bool) {
        guard visible != hasChartData else { return }
        hasChartData = visible
        tableView.reloadSections(IndexSet(integer: Section.statistics.rawValue), with: .fade)
    }

    private func makeChart() -> ElevationChart {
        let chart = ElevationChart(frame: .zero)
        chart.translatesAutoresizingMaskIntoConstraints = false
        GpxUIHelper.setupElevationChart(chartView: chart,
                                        topOffset: 16,
                                        bottomOffset: 4,
                                        useGesturesAndScale: false,
                                        showXInMarker: false,
                                        startTime: 0,
                                        useHours: false)
        chartView = chart
        return chart
    }

    // MARK: - Actions

    @objc private func onClosePressed() {
        dismiss(animated: true)
    }

    @objc private func onPauseResumePressed() {
        plugin?.pauseOrResumeRecording()
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        refresh(updateChart: true)
    }

    @objc private func onFinishPressed() {
        guard let plugin, savingHelper.hasDataToSave() else { return }
        dismiss(animated: true) { [weak self] in
            self?.settings.mapSettingTrackRecording = false
            plugin.saveTrack()
        }
    }

    private func saveAndContinue() {
        guard let plugin, savingHelper.hasDataToSave() else { return }
        dismiss(animated: true) {
            plugin.saveTrack()
        }
    }

    private func confirmClearData() {
        let alert = UIAlertController(title: localizedString("clear_recorded_data_warning"),
                                      message: nil,
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: localizedString("shared_string_cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: localizedString("shared_string_delete"), style: .destructive) { [weak self] _ in
            self?.clearRecordedData()
        })
        present(alert, animated: true)
    }

    private func confirmStopWithoutSaving() {
        let alert = UIAlertController(title: localizedString("track_recording_stop_without_saving"),
                                      message: localizedString("track_recording_description"),
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: localizedString("shared_string_cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: localizedString("track_recording_stop_without_saving"), style: .destructive) { [weak self] _ in
            self?.settings.mapSettingTrackRecording = false
            self?.clearRecordedData()
            self?.dismiss(animated: true)
        })
        present(alert, animated: true)
    }

    private func clearRecordedData() {
        savingHelper.clearData()
        let mapViewController = OARootViewController.instance()?.mapPanel.mapViewController
        mapViewController?.hideContextPinMarker()
        mapViewController?.hideRecGpxTrack()
        hasChartData = true
        setChartVisible(false)
        refresh(updateChart: true)
    }

    private func openSettings() {
        let mode = settings.applicationMode.get()
        guard let controller = OATripRecordingSettingsViewController(settingsType: kTripRecordingSettingsScreenGeneral, applicationMode: mode) else { return }
        dismiss(animated: true) {
            OARootViewController.instance()?.navigationController?.pushViewController(controller, animated: true)
        }
    }

    private func openAppearance() {
        guard let gpxFile = savingHelper.currentTrack else { return }
        let trackItem = TrackItem(gpxFile: gpxFile)
        dismiss(animated: true) {
            let state = OATrackMenuViewControllerState()
            state.gpxFilePath = trackItem.gpxFilePath
            OARootViewController.instance()?.mapPanel.openTargetView(withGPX: trackItem, trackHudMode: .appearanceHudMode, state: state)
        }
    }

    @objc private func onShowOnMapChanged(_ toggle: UISwitch) {
        settings.mapSettingShowRecordingTrack.set(toggle.isOn)
        let mapViewController = OARootViewController.instance()?.mapPanel.mapViewController
        if toggle.isOn {
            mapViewController?.showRecGpxTrack(true)
        } else {
            mapViewController?.hideRecGpxTrack()
        }
    }

    @objc private func onChartTypeChanged(_ control: UISegmentedControl) {
        chartType = control.selectedSegmentIndex == 0 ? .altitude : .speed
        updateChartData()
    }

    // MARK: - Cells

    private func configure(_ cell: UITableViewCell, section: Section, row: Int) {
        switch section {
        case .status:
            var content = UIListContentConfiguration.subtitleCell()
            let searchingGps = OsmAndApp.swiftInstance()?.locationServices?.lastKnownLocation == nil
            if searchingGps {
                content.text = localizedString("searching_gps")
                content.image = UIImage(systemName: "location.slash")
                content.imageProperties.tintColor = .secondaryLabel
            } else if isRecording {
                content.text = localizedString("recording_default_name")
                content.image = UIImage(systemName: "record.circle")
                content.imageProperties.tintColor = .systemRed
            } else {
                content.text = localizedString("shared_string_paused")
                content.image = UIImage(systemName: "pause.circle")
                content.imageProperties.tintColor = .systemOrange
            }
            content.textProperties.font = .preferredFont(forTextStyle: .headline)
            cell.contentConfiguration = content
            cell.accessibilityTraits = .updatesFrequently
        case .statistics:
            cell.contentConfiguration = StatisticsContentConfiguration(items: statisticsItems())
        case .map:
            break
        }
    }

    private func statisticsItems() -> [StatisticsContentConfiguration.Item] {
        let snapshot = snapshot
        return [
            .init(title: localizedString("shared_string_distance"),
                  value: OAOsmAndFormatter.getFormattedDistance(snapshot?.distance ?? 0) ?? "—"),
            .init(title: localizedString("map_widget_trip_recording_duration"),
                  value: OAOsmAndFormatter.getFormattedDuration(snapshot?.duration ?? 0) ?? "—"),
            .init(title: localizedString("shared_string_uphill"),
                  value: OAOsmAndFormatter.getFormattedAlt(snapshot?.uphill ?? 0) ?? "—"),
            .init(title: localizedString("shared_string_downhill"),
                  value: OAOsmAndFormatter.getFormattedAlt(snapshot?.downhill ?? 0) ?? "—"),
            // Android: GpxBlockStatisticsBuilder short stats end with the average speed.
            .init(title: localizedString("average_speed"),
                  value: averageSpeed > 0 ? OAOsmAndFormatter.getFormattedSpeed(averageSpeed) ?? "—" : "—")
        ]
    }

    private func chartCell(_ cell: UITableViewCell) {
        let segmented = UISegmentedControl(items: [localizedString("altitude"), localizedString("shared_string_speed")])
        segmented.selectedSegmentIndex = chartType == .altitude ? 0 : 1
        segmented.addTarget(self, action: #selector(onChartTypeChanged(_:)), for: .valueChanged)
        segmented.translatesAutoresizingMaskIntoConstraints = false
        chartTypeControl = segmented
        updateChartTypeControl()
        let chart = chartView ?? makeChart()
        chart.removeFromSuperview()
        cell.contentView.addSubview(segmented)
        cell.contentView.addSubview(chart)
        let margins = cell.contentView.layoutMarginsGuide
        NSLayoutConstraint.activate([
            segmented.topAnchor.constraint(equalTo: margins.topAnchor),
            segmented.leadingAnchor.constraint(equalTo: margins.leadingAnchor),
            segmented.trailingAnchor.constraint(equalTo: margins.trailingAnchor),
            chart.topAnchor.constraint(equalTo: segmented.bottomAnchor, constant: 8),
            chart.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor),
            chart.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor),
            chart.bottomAnchor.constraint(equalTo: margins.bottomAnchor),
            chart.heightAnchor.constraint(equalToConstant: Self.chartHeight)
        ])
    }
}

// MARK: - UITableViewDataSource, UITableViewDelegate

extension TripRecordingViewController: UITableViewDataSource, UITableViewDelegate {

    func numberOfSections(in tableView: UITableView) -> Int {
        Section.allCases.count
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch Section(rawValue: section) {
        case .statistics:
            // Row 1: elevation/speed chart, once the track has data for it.
            return hasChartData ? 2 : 1
        case .map:
            return MapRow.allCases.count
        default:
            return 1
        }
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        cell.selectionStyle = .none
        guard let section = Section(rawValue: indexPath.section) else { return cell }
        switch section {
        case .status:
            configure(cell, section: section, row: indexPath.row)
        case .statistics:
            if indexPath.row == 0 {
                configure(cell, section: section, row: indexPath.row)
            } else {
                chartCell(cell)
            }
        case .map:
            var content = cell.defaultContentConfiguration()
            if MapRow(rawValue: indexPath.row) == .showOnMap {
                content.text = localizedString("shared_string_show_on_map")
                let toggle = UISwitch()
                toggle.isOn = settings.mapSettingShowRecordingTrack.get()
                toggle.addTarget(self, action: #selector(onShowOnMapChanged(_:)), for: .valueChanged)
                cell.accessoryView = toggle
            } else {
                content.text = localizedString("shared_string_appearance")
                cell.accessoryType = .disclosureIndicator
                cell.selectionStyle = .default
            }
            cell.contentConfiguration = content
        }
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if Section(rawValue: indexPath.section) == .map, MapRow(rawValue: indexPath.row) == .appearance {
            openAppearance()
        }
    }
}

// MARK: - Statistics cell

// Horizontally scrolling row of value/title pairs (Android: GpxBlockStatisticsBuilder).
// Fixed text size: long values push the row wider instead of shrinking.
private struct StatisticsContentConfiguration: UIContentConfiguration, Equatable {

    struct Item: Equatable {
        let title: String
        let value: String
    }

    let items: [Item]

    func makeContentView() -> UIView & UIContentView {
        StatisticsContentView(configuration: self)
    }

    func updated(for state: UIConfigurationState) -> StatisticsContentConfiguration {
        self
    }
}

private final class StatisticsContentView: UIView, UIContentView {

    private let scrollView = UIScrollView()
    private let stack = UIStackView()
    private var leadingConstraint: NSLayoutConstraint?
    private var trailingConstraint: NSLayoutConstraint?

    var configuration: UIContentConfiguration {
        didSet { apply() }
    }

    init(configuration: StatisticsContentConfiguration) {
        self.configuration = configuration
        super.init(frame: .zero)
        // Same insets as the other rows: a plain UIView has 8 pt margins, the cell's content view 20 pt.
        preservesSuperviewLayoutMargins = true
        directionalLayoutMargins = NSDirectionalEdgeInsets(top: 10, leading: 0, bottom: 10, trailing: 0)

        // The scroll view spans the whole cell, so values scroll out under the card edge;
        // the first value starts at the row margin.
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.alwaysBounceHorizontal = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scrollView)

        stack.axis = .horizontal
        stack.alignment = .top
        stack.spacing = 24
        stack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(stack)

        let content = scrollView.contentLayoutGuide
        let leading = stack.leadingAnchor.constraint(equalTo: content.leadingAnchor)
        let trailing = content.trailingAnchor.constraint(equalTo: stack.trailingAnchor)
        leadingConstraint = leading
        trailingConstraint = trailing
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: layoutMarginsGuide.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: layoutMarginsGuide.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),

            leading, trailing,
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            stack.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor)
        ])
        apply()
    }

    override func layoutSubviews() {
        // Effective margins include the cell's (preservesSuperviewLayoutMargins).
        let margins = layoutMarginsGuide.layoutFrame
        let leading = effectiveUserInterfaceLayoutDirection == .rightToLeft ? bounds.maxX - margins.maxX : margins.minX
        let trailing = effectiveUserInterfaceLayoutDirection == .rightToLeft ? margins.minX : bounds.maxX - margins.maxX
        if leadingConstraint?.constant != leading || trailingConstraint?.constant != trailing {
            leadingConstraint?.constant = leading
            trailingConstraint?.constant = trailing
        }
        super.layoutSubviews()
    }

    // Keep this view (and its scroll position) when the values are refreshed every second.
    func supports(_ configuration: UIContentConfiguration) -> Bool {
        configuration is StatisticsContentConfiguration
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func apply() {
        guard let configuration = configuration as? StatisticsContentConfiguration else { return }
        if stack.arrangedSubviews.count != configuration.items.count {
            stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
            for _ in configuration.items {
                stack.addArrangedSubview(makeItemView())
            }
        }
        for (view, item) in zip(stack.arrangedSubviews, configuration.items) {
            guard let itemStack = view as? UIStackView,
                  let valueLabel = itemStack.arrangedSubviews.first as? UILabel,
                  let titleLabel = itemStack.arrangedSubviews.last as? UILabel else { continue }
            valueLabel.text = item.value
            titleLabel.text = item.title
            itemStack.accessibilityLabel = "\(item.title), \(item.value)"
        }
    }

    private func makeItemView() -> UIStackView {
        let valueLabel = UILabel()
        valueLabel.font = UIFont.monospacedDigitSystemFont(ofSize: UIFont.preferredFont(forTextStyle: .title3).pointSize, weight: .semibold)
        let titleLabel = UILabel()
        titleLabel.font = .preferredFont(forTextStyle: .caption1)
        titleLabel.textColor = .secondaryLabel
        let itemStack = UIStackView(arrangedSubviews: [valueLabel, titleLabel])
        itemStack.axis = .vertical
        itemStack.spacing = 2
        itemStack.isAccessibilityElement = true
        return itemStack
    }
}
