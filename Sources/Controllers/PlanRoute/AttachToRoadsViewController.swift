//
//  AttachToRoadsViewController.swift
//  OsmAnd Maps
//
//  Copyright © 2026 OsmAnd. All rights reserved.
//

import UIKit

// Native sheet for "Attach to the roads" (Plan a route, Follow track > Attach to the roads).
// Android counterparts: SnapTrackWarningFragment (first step) and GpxApproximationFragment (second step).

private enum AttachToRoadsSheet {
    static let compactDetent = UISheetPresentationController.Detent.Identifier("attachToRoadsCompact")
    static let warningDetent = UISheetPresentationController.Detent.Identifier("attachToRoadsWarning")
    static let minDistance: Float = 0
    static let maxDistance: Float = 100
    static let defaultDistance: Float = 50
    static let distanceStep: Float = 5
}

// MARK: - Step 1: warning

@objc(OAAttachToRoadsWarningViewController)
final class AttachToRoadsWarningViewController: UIViewController {

    private enum Row {
        case attachToRoads
        case connectWithStraightLine
    }

    @objc weak var delegate: OAPlanningPopupDelegate?

    // Editing a saved track in Plan a route: offer "Connect with straight line" next to "Attach to the roads",
    // like Android SnapTrackWarningFragment in edit mode. Otherwise the sheet has Cancel / Continue.
    var offersStraightLine = false {
        didSet {
            guard isViewLoaded else { return }
            setupNavigationBar()
            tableView.reloadData()
        }
    }

    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private var continued = false

    private var rows: [Row] {
        offersStraightLine ? [.attachToRoads, .connectWithStraightLine] : []
    }

    private var descriptionText: String {
        localizedString(offersStraightLine ? "attach_roads_descr" : "route_between_points_warning_desc")
    }

    @objc init() {
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .viewBg
        tableView.backgroundColor = .viewBg
        tableView.dataSource = self
        tableView.delegate = self
        tableView.sectionHeaderTopPadding = 0
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "row")
        tableView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tableView)
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        setupNavigationBar()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        guard #available(iOS 16.0, *), let sheet = navigationController?.sheetPresentationController else { return }
        sheet.animateChanges {
            sheet.detents = [.custom(identifier: AttachToRoadsSheet.warningDetent) { [weak self] context in
                guard let self else { return nil }
                return min(fittingHeight(), context.maximumDetentValue)
            }]
            sheet.largestUndimmedDetentIdentifier = AttachToRoadsSheet.warningDetent
        }
    }

    override func isNavbarVisible() -> Bool {
        true
    }

    private func setupNavigationBar() {
        navigationItem.title = localizedString("attach_to_the_roads")
        let closeButton = UIBarButtonItem(image: UIImage(systemName: "xmark"), style: .plain, target: self, action: #selector(onCancel))
        closeButton.tintColor = .textColorPrimary
        closeButton.accessibilityLabel = localizedString("shared_string_cancel")
        navigationItem.leftBarButtonItem = closeButton
        navigationItem.rightBarButtonItem = offersStraightLine
            ? nil
            : UIBarButtonItem(title: localizedString("shared_string_continue"), style: .done, target: self, action: #selector(onContinue))
        navigationItem.backButtonDisplayMode = .minimal
    }

    private func fittingHeight() -> CGFloat {
        let width = max(view.bounds.width, 320) - 40
        let font = UIFont.preferredFont(forTextStyle: .subheadline)
        let textHeight = (descriptionText as NSString).boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                                                                    options: [.usesLineFragmentOrigin, .usesFontLeading],
                                                                    attributes: [.font: font], context: nil).height
        let navigationBarHeight: CGFloat = 56
        let rowsHeight = CGFloat(rows.count) * 52 + (rows.isEmpty ? 0 : 16)
        return navigationBarHeight + ceil(textHeight) + 32 + rowsHeight + 16
    }

    @objc private func onCancel() {
        delegate?.onCancelSnapApproximation(false)
        delegate?.onPopupDismissed()
    }

    @objc private func onContinue() {
        guard let delegate else { return }
        let mode = delegate.getApproximationInitialMode()
        let pointSegments = delegate.getApproximationPointSegments()
        guard !pointSegments.isEmpty else {
            onCancel()
            return
        }
        continued = true
        let approximationViewController = AttachToRoadsViewController(mode: mode, pointSegments: pointSegments)
        approximationViewController.delegate = delegate
        navigationController?.pushViewController(approximationViewController, animated: true)
        delegate.onContinueSnapApproximation(approximationViewController)
    }

    private func onConnectWithStraightLine() {
        delegate?.onConnectWithStraightLine()
        delegate?.onPopupDismissed()
    }

    // Swipe-down of the sheet while this step is on top.
    func handleInteractiveDismiss() {
        guard !continued else { return }
        delegate?.onCancelSnapApproximation(false)
        delegate?.onPopupDismissed()
    }
}

extension AttachToRoadsWarningViewController: UITableViewDataSource, UITableViewDelegate {

    func numberOfSections(in tableView: UITableView) -> Int { 1 }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        rows.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "row", for: indexPath)
        var config = cell.defaultContentConfiguration()
        switch rows[indexPath.row] {
        case .attachToRoads:
            config.text = localizedString("attach_to_the_roads")
            config.image = .icCustomAttachTrack
        case .connectWithStraightLine:
            config.text = localizedString("connect_with_straight_line")
            config.image = .icCustomStraightLine
        }
        config.textProperties.color = .textColorActive
        config.imageProperties.tintColor = .iconColorActive
        cell.contentConfiguration = config
        cell.backgroundColor = .groupBg
        cell.accessibilityTraits = .button
        return cell
    }

    func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        let header = UITableViewHeaderFooterView()
        var config = header.defaultContentConfiguration()
        config.text = descriptionText
        config.textProperties.font = .preferredFont(forTextStyle: .subheadline)
        config.textProperties.color = .textColorSecondary
        config.textProperties.numberOfLines = 0
        config.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 8, leading: 4, bottom: 16, trailing: 4)
        header.contentConfiguration = config
        return header
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        switch rows[indexPath.row] {
        case .attachToRoads:
            onContinue()
        case .connectWithStraightLine:
            onConnectWithStraightLine()
        }
    }
}

// MARK: - Step 2: threshold and profile

@objc(OAAttachToRoadsViewController)
final class AttachToRoadsViewController: UIViewController {

    private enum Section: Int, CaseIterable {
        case threshold
        case profiles
    }

    @objc weak var delegate: OAPlanningPopupDelegate?

    private let pointSegments: [[WptPt]]
    private let profiles: [OAApplicationMode]
    private var selectedMode: OAApplicationMode
    private var distanceThreshold = AttachToRoadsSheet.defaultDistance
    private var approximationHelper: OAGpxApproximationHelper?
    private var hasAppliedApproximationPreview = false
    private var applied = false

    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private let progressView = UIProgressView(progressViewStyle: .bar)
    private lazy var applyButton = UIBarButtonItem(title: localizedString("shared_string_apply"), style: .done, target: self, action: #selector(onApply))

    init(mode: OAApplicationMode?, pointSegments: [[WptPt]]) {
        self.pointSegments = pointSegments
        // Android ProfileCard: every routing profile except Browse map and public transport.
        let profiles = OAApplicationMode.values().filter {
            $0 != OAApplicationMode.default() && $0.getRoutingProfile() != "public_transport"
        }
        self.profiles = profiles
        // Android GpxApproximationParams falls back to Car.
        if let mode, profiles.contains(mode) {
            selectedMode = mode
        } else if profiles.contains(OAApplicationMode.car()) {
            selectedMode = OAApplicationMode.car()
        } else {
            selectedMode = profiles.first ?? OAApplicationMode.car()
        }
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .viewBg
        setupNavigationBar()
        setupTableView()
        setupProgressView()

        guard let helper = OAGpxApproximationHelper(pointSegments: pointSegments, initialAppMode: selectedMode, initialThreshold: distanceThreshold) else { return }
        helper.delegate = self
        approximationHelper = helper
        helper.calculateGpxApproximationAsync()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        guard let sheet = navigationController?.sheetPresentationController else { return }
        sheet.animateChanges {
            if #available(iOS 16.0, *) {
                // Compact: only the slider, the map with the preview stays visible (Android HEADER_ONLY).
                sheet.detents = [.custom(identifier: AttachToRoadsSheet.compactDetent) { _ in 190 }, .medium(), .large()]
            } else {
                sheet.detents = [.medium(), .large()]
            }
            sheet.selectedDetentIdentifier = .medium
            sheet.largestUndimmedDetentIdentifier = .medium
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        scrollToSelectedProfile()
    }

    override func isNavbarVisible() -> Bool {
        true
    }

    private func setupNavigationBar() {
        navigationItem.title = localizedString("attach_to_the_roads")
        navigationItem.hidesBackButton = true
        let closeButton = UIBarButtonItem(image: UIImage(systemName: "xmark"), style: .plain, target: self, action: #selector(onCancel))
        closeButton.tintColor = .textColorPrimary
        closeButton.accessibilityLabel = localizedString("shared_string_cancel")
        navigationItem.leftBarButtonItem = closeButton
        navigationItem.rightBarButtonItem = applyButton
        applyButton.isEnabled = false
    }

    private func setupTableView() {
        tableView.backgroundColor = .viewBg
        tableView.dataSource = self
        tableView.delegate = self
        tableView.sectionHeaderTopPadding = 0
        tableView.register(AttachToRoadsThresholdCell.self, forCellReuseIdentifier: AttachToRoadsThresholdCell.cellIdentifier)
        tableView.register(RouteTypeModeCell.self, forCellReuseIdentifier: RouteTypeModeCell.reuseIdentifier)
        tableView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tableView)
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    private func setupProgressView() {
        progressView.progressTintColor = .iconColorActive
        progressView.trackTintColor = .clear
        progressView.isHidden = true
        progressView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(progressView)
        NSLayoutConstraint.activate([
            progressView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            progressView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            progressView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
    }

    private func scrollToSelectedProfile() {
        guard let row = profiles.firstIndex(of: selectedMode) else { return }
        tableView.scrollToRow(at: IndexPath(row: row, section: Section.profiles.rawValue), at: .none, animated: false)
    }

    private func recalculate() {
        guard let approximationHelper else { return }
        approximationHelper.updateAppMode(selectedMode)
        approximationHelper.updateDistanceThreshold(distanceThreshold)
        approximationHelper.calculateGpxApproximationAsync()
    }

    @objc private func onApply() {
        applied = true
        applyButton.isEnabled = false
        delegate?.onApplyGpxApproximation()
    }

    @objc private func onCancel() {
        cancelApproximation()
        delegate?.onPopupDismissed()
    }

    private func cancelApproximation() {
        guard !applied else { return }
        approximationHelper?.cancelApproximation()
        delegate?.onCancelSnapApproximation(hasAppliedApproximationPreview)
        hasAppliedApproximationPreview = false
        applied = true
    }

    // Swipe-down of the sheet while this step is on top.
    func handleInteractiveDismiss() {
        cancelApproximation()
        delegate?.onPopupDismissed()
    }
}

extension AttachToRoadsViewController: OAGpxApproximationHelperDelegate {

    func didStartProgress() {
        progressView.setProgress(0, animated: false)
        progressView.isHidden = false
    }

    func didApproximationStarted() {
        applyButton.isEnabled = false
    }

    func didUpdateProgress(_ progress: Int) {
        progressView.isHidden = false
        let value = min(max(Float(progress) / 100, 0), 1)
        progressView.setProgress(max(progressView.progress, value), animated: true)
    }

    func didFinishAllApproximations(withResults approximations: [OAGpxRouteApproximation], points: [[WptPt]]) {
        progressView.isHidden = true
        guard !applied else { return }
        let hasResults = !approximations.isEmpty && approximations.count == points.count
        if hasResults {
            delegate?.onGpxApproximationDone(approximations, pointsList: points, mode: selectedMode)
            hasAppliedApproximationPreview = true
        }
        applyButton.isEnabled = hasResults
    }
}

extension AttachToRoadsViewController: UITableViewDataSource, UITableViewDelegate {

    func numberOfSections(in tableView: UITableView) -> Int {
        Section.allCases.count
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch Section(rawValue: section) {
        case .threshold: 1
        case .profiles: profiles.count
        case nil: 0
        }
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        switch Section(rawValue: indexPath.section) {
        case .threshold:
            guard let cell = tableView.dequeueReusableCell(withIdentifier: AttachToRoadsThresholdCell.cellIdentifier, for: indexPath) as? AttachToRoadsThresholdCell else {
                return UITableViewCell()
            }
            cell.configure(value: distanceThreshold,
                           onValueChanged: { [weak self] value in self?.distanceThreshold = value },
                           onValueCommitted: { [weak self] value in
                               self?.distanceThreshold = value
                               self?.recalculate()
                           })
            return cell
        case .profiles:
            guard let cell = tableView.dequeueReusableCell(withIdentifier: RouteTypeModeCell.reuseIdentifier, for: indexPath) as? RouteTypeModeCell else {
                return UITableViewCell()
            }
            let mode = profiles[indexPath.row]
            cell.configure(title: mode.toHumanString() ?? "",
                           icon: mode.getIcon(),
                           tintColor: mode.getProfileColor(),
                           isSelected: mode == selectedMode)
            return cell
        case nil:
            return UITableViewCell()
        }
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        Section(rawValue: section) == .profiles ? localizedString("select_profile") : nil
    }

    func tableView(_ tableView: UITableView, shouldHighlightRowAt indexPath: IndexPath) -> Bool {
        Section(rawValue: indexPath.section) == .profiles
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard Section(rawValue: indexPath.section) == .profiles else { return }
        let mode = profiles[indexPath.row]
        guard mode != selectedMode else { return }
        selectedMode = mode
        tableView.reloadSections(IndexSet(integer: Section.profiles.rawValue), with: .none)
        recalculate()
    }
}

// MARK: - Presentation

extension UINavigationController {

    // Wraps the first "Attach to the roads" step into a native sheet. The map stays visible and
    // undimmed below the medium detent so the approximation preview can be checked while choosing.
    static func makeAttachToRoadsSheet(root: UIViewController, dismissHandler: AttachToRoadsSheetDismissHandler) -> UINavigationController {
        let navigationController = UINavigationController(rootViewController: root)
        navigationController.modalPresentationStyle = .pageSheet
        navigationController.presentationController?.delegate = dismissHandler
        if let sheet = navigationController.sheetPresentationController {
            sheet.detents = [.medium()]
            sheet.largestUndimmedDetentIdentifier = .medium
            sheet.prefersGrabberVisible = true
            sheet.prefersScrollingExpandsWhenScrolledToEdge = false
            sheet.prefersEdgeAttachedInCompactHeight = true
        }
        return navigationController
    }
}

final class AttachToRoadsSheetDismissHandler: NSObject, UIAdaptivePresentationControllerDelegate {

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        let top = (presentationController.presentedViewController as? UINavigationController)?.topViewController
        if let approximation = top as? AttachToRoadsViewController {
            approximation.handleInteractiveDismiss()
        } else if let warning = top as? AttachToRoadsWarningViewController {
            warning.handleInteractiveDismiss()
        }
    }
}

// MARK: - Threshold cell

private final class AttachToRoadsThresholdCell: UITableViewCell {

    static let cellIdentifier = "AttachToRoadsThresholdCell"

    private let titleLabel = UILabel()
    private let valueLabel = UILabel()
    private let slider = UISlider()
    private var onValueChanged: ((Float) -> Void)?
    private var onValueCommitted: ((Float) -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        setupCell()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(value: Float, onValueChanged: @escaping (Float) -> Void, onValueCommitted: @escaping (Float) -> Void) {
        self.onValueChanged = onValueChanged
        self.onValueCommitted = onValueCommitted
        slider.value = value
        updateValueLabel(value)
    }

    private func setupCell() {
        backgroundColor = .groupBg
        selectionStyle = .none

        titleLabel.text = localizedString("threshold_distance")
        titleLabel.font = .preferredFont(forTextStyle: .body)
        titleLabel.textColor = .textColorPrimary
        titleLabel.adjustsFontForContentSizeCategory = true

        valueLabel.font = .preferredFont(forTextStyle: .body)
        valueLabel.textColor = .textColorSecondary
        valueLabel.adjustsFontForContentSizeCategory = true
        valueLabel.setContentHuggingPriority(.required, for: .horizontal)

        slider.minimumValue = AttachToRoadsSheet.minDistance
        slider.maximumValue = AttachToRoadsSheet.maxDistance
        slider.minimumTrackTintColor = .iconColorActive
        slider.addTarget(self, action: #selector(sliderChanged), for: .valueChanged)
        slider.addTarget(self, action: #selector(sliderReleased), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        slider.accessibilityLabel = localizedString("threshold_distance")

        let titleRow = UIStackView(arrangedSubviews: [titleLabel, valueLabel])
        titleRow.spacing = 8
        let stack = UIStackView(arrangedSubviews: [titleRow, slider])
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -12),
            stack.leadingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.trailingAnchor)
        ])
    }

    // Android SliderCard: step 5 m, the label follows the finger, recalculation starts on release.
    private var steppedValue: Float {
        (slider.value / AttachToRoadsSheet.distanceStep).rounded() * AttachToRoadsSheet.distanceStep
    }

    @objc private func sliderChanged() {
        let value = steppedValue
        updateValueLabel(value)
        onValueChanged?(value)
    }

    @objc private func sliderReleased() {
        let value = steppedValue
        slider.setValue(value, animated: true)
        updateValueLabel(value)
        onValueCommitted?(value)
    }

    private func updateValueLabel(_ value: Float) {
        valueLabel.text = OAOsmAndFormatter.getFormattedDistance(value)
        slider.accessibilityValue = valueLabel.text
    }
}
