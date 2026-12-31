//
//  MapSettingsSunPositionParametersViewController.swift
//  OsmAnd Maps
//
//  Created by Dmitry Svetlichny on 23.12.2026.
//  Copyright © 2026 OsmAnd. All rights reserved.
//

import UIKit

private enum RowKey: String {
    case azimuth
    case altitude
    case date
    case time
}

final class MapSettingsSunPositionParametersViewController: OABaseScrollableHudViewController {
    private static let minimumDate = Date(timeIntervalSince1970: 24 * 60 * 60)

    @IBOutlet private weak var cancelButtonContainerView: UIView!
    @IBOutlet private weak var cancelButton: UIButton!
    @IBOutlet private weak var resetButtonContainerView: UIView!
    @IBOutlet private weak var resetButton: UIButton!
    @IBOutlet private var cancelButtonLeadingConstraint: NSLayoutConstraint!
    @IBOutlet private var cancelButtonTopConstraint: NSLayoutConstraint!
    @IBOutlet private var resetButtonTrailingConstraint: NSLayoutConstraint!
    @IBOutlet private var resetButtonTopConstraint: NSLayoutConstraint!

    override var initialMenuHeight: CGFloat {
        OAUtilities.calculateScreenHeight() / 2.5 + OAUtilities.getBottomMargin()
    }

    override var supportsFullScreen: Bool {
        false
    }

    override var useGestureRecognizer: Bool {
        false
    }

    private let modes: [String] = [sunLightModeLive, sunLightModeDate, sunLightModeManual]
    private let mapPanel: OAMapPanelViewController = OARootViewController.instance().mapPanel
    private let applyButton = UIButton(type: .system)
    private let data = OATableDataModel()
    private let plugin: OASRTMPlugin
    private let baseMode: String
    private let baseAzimuth: Int32
    private let baseAltitude: Int32
    private let baseTime: Int
    private var mapStateObserver: OAAutoObserverProxy?
    private var landscapeCancelButtonTopConstraint: NSLayoutConstraint?
    private var landscapeResetButtonTopConstraint: NSLayoutConstraint?

    private var isValueChanged: Bool {
        guard plugin.sunLightModePref.get() == baseMode else { return true }
        switch baseMode {
        case sunLightModeLive:
            return false
        case sunLightModeDate:
            return plugin.sunLightTimePref.get() != baseTime
        default:
            return plugin.hillshadeSunAzimuthPref.get() != baseAzimuth || plugin.hillshadeSunAnglePref.get() != baseAltitude
        }
    }

    private var selectedDate: Date {
        Date(timeIntervalSince1970: TimeInterval(plugin.sunTime()) / 1000.0)
    }

    @objc init(plugin: OASRTMPlugin) {
        self.plugin = plugin
        baseMode = plugin.sunLightModePref.get()
        baseAzimuth = plugin.hillshadeSunAzimuthPref.get()
        baseAltitude = plugin.hillshadeSunAnglePref.get()
        baseTime = plugin.sunLightTimePref.get()
        super.init(nibName: "MapSettingsSunPositionParametersViewController", bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        cancelButton.setTitle(localizedString("shared_string_cancel"), for: .normal)
        resetButton.setImage(UIImage.templateImageNamed("ic_navbar_reset"), for: .normal)
        updateButtonsBlur()
        registerCells()
        generateData()
        tableView.delegate = self
        tableView.dataSource = self
        setupBottomButton()
        mapStateObserver = OAAutoObserverProxy(self, withHandler: #selector(onMapStateChanged), andObserve: mapPanel.mapViewController.stateObservable)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)

        let statusBarStyle: UIStatusBarStyle = OAAppSettings.sharedManager().isAppMapNightMode ? .lightContent : .default
        mapPanel.targetUpdateControlsLayout(true, customStatusBarStyle: statusBarStyle)
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)

        coordinator.animate(alongsideTransition: { [weak self] _ in
            guard let self, !self.isLandscape() else { return }
            self.goMinimized(false)
        })
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)

        guard let previousTraitCollection, traitCollection.hasDifferentColorAppearance(comparedTo: previousTraitCollection) else { return }
        updateButtonsBlur()
    }

    override func getToolbarHeight() -> CGFloat {
        50.0
    }

    override func doAdditionalLayout() {
        let isRTL = cancelButtonContainerView.isDirectionRTL()
        let landscape = isLandscape()
        let landscapeWidthAdjusted = getLandscapeViewWidth() + 10.0
        let commonMargin = OAUtilities.getLeftMargin() + 10.0
        let cornerPadding: CGFloat = 40
        cancelButtonLeadingConstraint.constant = landscape ? (isRTL ? cornerPadding : landscapeWidthAdjusted) : commonMargin
        resetButtonTrailingConstraint.constant = landscape ? (isRTL ? landscapeWidthAdjusted : cornerPadding) : commonMargin
        let useMapTop = landscape && !OAUtilities.isIPad()
        if useMapTop && landscapeCancelButtonTopConstraint == nil {
            landscapeCancelButtonTopConstraint = cancelButtonContainerView.topAnchor.constraint(equalTo: view.topAnchor, constant: 16)
            landscapeResetButtonTopConstraint = resetButtonContainerView.topAnchor.constraint(equalTo: view.topAnchor, constant: 16)
        }

        cancelButtonTopConstraint.isActive = !useMapTop
        resetButtonTopConstraint.isActive = !useMapTop
        landscapeCancelButtonTopConstraint?.isActive = useMapTop
        landscapeResetButtonTopConstraint?.isActive = useMapTop
    }

    override func hide() {
        plugin.sunLightModePref.set(baseMode)
        plugin.hillshadeSunAzimuthPref.set(baseAzimuth)
        plugin.hillshadeSunAnglePref.set(baseAltitude)
        plugin.sunLightTimePref.set(baseTime)
        closeScreen()
    }

    private func closeScreen() {
        hide(true, duration: 0.2) { [weak self] in
            self?.mapPanel.mapSettingsButtonClick("")
        }
    }

    private func registerCells() {
        tableView.register(UINib(nibName: OAValueTableViewCell.reuseIdentifier, bundle: nil), forCellReuseIdentifier: OAValueTableViewCell.reuseIdentifier)
        tableView.register(UINib(nibName: OADatePickerTableViewCell.reuseIdentifier, bundle: nil), forCellReuseIdentifier: OADatePickerTableViewCell.reuseIdentifier)
        tableView.register(UINib(nibName: OATitleSliderTableViewCell.reuseIdentifier, bundle: nil), forCellReuseIdentifier: OATitleSliderTableViewCell.reuseIdentifier)
    }

    private func generateData() {
        data.clearAllData()
        data.createNewSection().headerText = localizedString("map_widget_sun_position")
        let parametersSection = data.createNewSection()
        switch plugin.sunLightModePref.get() {
        case sunLightModeLive:
            addRow(.azimuth, titleKey: "shared_string_azimuth", cellType: OAValueTableViewCell.reuseIdentifier, to: parametersSection)
            addRow(.altitude, titleKey: "altitude", cellType: OAValueTableViewCell.reuseIdentifier, to: parametersSection)
        case sunLightModeDate:
            addRow(.date, titleKey: "shared_string_date", cellType: OADatePickerTableViewCell.reuseIdentifier, to: parametersSection)
            addRow(.time, titleKey: "shared_string_time", cellType: OADatePickerTableViewCell.reuseIdentifier, to: parametersSection)
        default:
            addRow(.azimuth, titleKey: "shared_string_azimuth", cellType: OATitleSliderTableViewCell.reuseIdentifier, to: parametersSection)
            addRow(.altitude, titleKey: "altitude", cellType: OATitleSliderTableViewCell.reuseIdentifier, to: parametersSection)
        }
    }

    private func addRow(_ key: RowKey, titleKey: String, cellType: String, to section: OATableSectionData) {
        let row = section.createNewRow()
        row.key = key.rawValue
        row.title = localizedString(titleKey)
        row.cellType = cellType
    }

    private func setupBottomButton() {
        applyButton.setTitle(localizedString("shared_string_apply"), for: .normal)
        applyButton.titleLabel?.font = .systemFont(ofSize: 15.0, weight: .semibold)
        applyButton.layer.cornerRadius = 10.0
        applyButton.translatesAutoresizingMaskIntoConstraints = false
        applyButton.addTarget(self, action: #selector(onApplyButtonPressed), for: .touchUpInside)
        updateApplyButton()
        toolBarView.addSubview(applyButton)
        NSLayoutConstraint.activate([
            applyButton.topAnchor.constraint(equalTo: toolBarView.topAnchor),
            applyButton.leadingAnchor.constraint(equalTo: toolBarView.safeAreaLayoutGuide.leadingAnchor, constant: 20.0),
            applyButton.trailingAnchor.constraint(equalTo: toolBarView.safeAreaLayoutGuide.trailingAnchor, constant: -20.0),
            applyButton.heightAnchor.constraint(equalToConstant: 44.0)
        ])
    }

    private func updateApplyButton() {
        let isEnabled = isValueChanged
        applyButton.backgroundColor = isEnabled ? .buttonBgColorPrimary : .buttonBgColorSecondary
        applyButton.setTitleColor(isEnabled ? .buttonTextColorPrimary : .lightGray, for: .normal)
        applyButton.isUserInteractionEnabled = isEnabled
    }

    private func updateButtonsBlur() {
        let isLightTheme = ThemeManager.shared.isLightTheme()
        cancelButton.addBlurEffect(isLightTheme, cornerRadius: 12.0, padding: 0.0)
        resetButton.addBlurEffect(isLightTheme, cornerRadius: 12.0, padding: 0.0)
    }

    private func sliderValueChanged(_ value: Float, isAzimuth: Bool, cell: OATitleSliderTableViewCell?) {
        let pref: OACommonInteger = isAzimuth ? plugin.hillshadeSunAzimuthPref : plugin.hillshadeSunAnglePref
        let angle = Int32(value.rounded())
        guard angle != pref.get() else { return }
        pref.set(angle)
        cell?.valueLabel?.text = angleText(angle, isAzimuth: isAzimuth)
        updateApplyButton()
    }

    private func angleText(_ angle: Int32, isAzimuth: Bool) -> String {
        isAzimuth ? "\(angle)°, " + OAOsmAndFormatter.getLocalizedCardinalDirection(Double(angle)) : "\(angle)°"
    }

    private func liveAngleText(isAzimuth: Bool) -> String? {
        guard let map = mapPanel.mapViewController.mapRendererView else { return nil }
        let angle = isAzimuth ? map.sunAzimuth : map.sunAngle
        return angleText(Int32(angle.rounded()) % 360, isAzimuth: isAzimuth)
    }

    private func updateLiveRows() {
        for indexPath in tableView.indexPathsForVisibleRows ?? [] {
            guard let cell = tableView.cellForRow(at: indexPath) as? OAValueTableViewCell else { continue }
            cell.valueLabel.text = liveAngleText(isAzimuth: data.item(for: indexPath).key == RowKey.azimuth.rawValue)
        }
    }

    @objc private func onMapStateChanged() {
        DispatchQueue.main.async { [weak self] in
            self?.updateLiveRows()
        }
    }

    @objc private func modeChanged(_ segmentedControl: UISegmentedControl) {
        let mode = modes[segmentedControl.selectedSegmentIndex]
        plugin.sunLightModePref.set(mode)
        if mode == sunLightModeDate {
            plugin.sunLightTimePref.set(plugin.sunTime())
        }

        updateApplyButton()
        generateData()
        tableView.reloadSections(IndexSet(integer: 1), with: .fade)
    }

    @objc private func datePickerValueChanged(_ picker: UIDatePicker) {
        let calendar = Calendar.current
        let isDay = picker.datePickerMode == .date
        let day = isDay ? picker.date : selectedDate
        let time = isDay ? selectedDate : picker.date
        var components = calendar.dateComponents([.era, .year, .month, .day], from: day)
        components.hour = calendar.component(.hour, from: time)
        components.minute = calendar.component(.minute, from: time)
        guard let date = calendar.date(from: components) else { return }
        plugin.sunLightTimePref.set(Int(date.timeIntervalSince1970 * 1000))
        updateApplyButton()
        if isDay {
            tableView.reconfigureRows(at: [IndexPath(row: 1, section: 1)])
        }
    }

    @objc private func onApplyButtonPressed() {
        closeScreen()
    }

    @IBAction private func cancelButtonPressed(_: UIButton) {
        hide()
    }

    @IBAction private func resetButtonPressed(_: UIButton) {
        plugin.sunLightModePref.resetToDefault()
        plugin.hillshadeSunAzimuthPref.resetToDefault()
        plugin.hillshadeSunAnglePref.resetToDefault()
        updateApplyButton()
        generateData()
        tableView.reloadData()
    }
}

extension MapSettingsSunPositionParametersViewController: UITableViewDataSource {
    func numberOfSections(in tableView: UITableView) -> Int {
        Int(data.sectionCount())
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        Int(data.rowCount(UInt(section)))
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        data.sectionData(for: UInt(section)).headerText
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let item = data.item(for: indexPath)
        if item.cellType == OAValueTableViewCell.reuseIdentifier, let cell = tableView.dequeueReusableCell(withIdentifier: OAValueTableViewCell.reuseIdentifier, for: indexPath) as? OAValueTableViewCell {
            cell.selectionStyle = .none
            cell.leftIconVisibility(false)
            cell.descriptionVisibility(false)
            cell.titleLabel.text = item.title
            cell.valueLabel.text = liveAngleText(isAzimuth: item.key == RowKey.azimuth.rawValue)
            return cell
        }
        if item.cellType == OADatePickerTableViewCell.reuseIdentifier, let cell = tableView.dequeueReusableCell(withIdentifier: OADatePickerTableViewCell.reuseIdentifier, for: indexPath) as? OADatePickerTableViewCell {
            cell.selectionStyle = .none
            cell.leftIconVisibility(false)
            cell.descriptionVisibility(false)
            cell.titleLabel.text = item.title
            cell.datePicker.preferredDatePickerStyle = .compact
            cell.datePicker.datePickerMode = item.key == RowKey.date.rawValue ? .date : .time
            cell.datePicker.minimumDate = Self.minimumDate
            cell.datePicker.date = selectedDate
            cell.datePicker.removeTarget(nil, action: nil, for: .allEvents)
            cell.datePicker.addTarget(self, action: #selector(datePickerValueChanged(_:)), for: .valueChanged)
            return cell
        }
        if item.cellType == OATitleSliderTableViewCell.reuseIdentifier, let cell = tableView.dequeueReusableCell(withIdentifier: OATitleSliderTableViewCell.reuseIdentifier, for: indexPath) as? OATitleSliderTableViewCell {
            let isAzimuth = item.key == RowKey.azimuth.rawValue
            let angle = isAzimuth ? plugin.hillshadeSunAzimuthPref.get() : plugin.hillshadeSunAnglePref.get()
            cell.selectionStyle = .none
            cell.titleLabel?.text = item.title
            cell.valueLabel?.text = angleText(angle, isAzimuth: isAzimuth)
            cell.sliderView?.minimumTrackTintColor = .iconColorActive
            cell.sliderView?.minimumValue = 0.0
            cell.sliderView?.maximumValue = isAzimuth ? 360.0 : 90.0
            cell.sliderView?.value = Float(angle)
            cell.updateValueCallback = { [weak self, weak cell] value in
                self?.sliderValueChanged(value, isAzimuth: isAzimuth, cell: cell)
            }
            return cell
        }

        return UITableViewCell()
    }
}

extension MapSettingsSunPositionParametersViewController: UITableViewDelegate {
    func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        section == 0 ? UITableView.automaticDimension : .leastNormalMagnitude
    }

    func tableView(_ tableView: UITableView, viewForFooterInSection section: Int) -> UIView? {
        guard section == 0 else { return nil }
        let footer = UITableViewHeaderFooterView()
        let segmentedControl = UISegmentedControl(items: [localizedString("sun_light_live"), localizedString("shared_string_date"), localizedString("sun_light_manual")])
        segmentedControl.selectedSegmentIndex = modes.firstIndex(of: plugin.sunLightModePref.get()) ?? modes.count - 1
        segmentedControl.addTarget(self, action: #selector(modeChanged(_:)), for: .valueChanged)
        segmentedControl.translatesAutoresizingMaskIntoConstraints = false
        footer.contentView.addSubview(segmentedControl)
        NSLayoutConstraint.activate([
            segmentedControl.topAnchor.constraint(equalTo: footer.contentView.topAnchor),
            segmentedControl.leadingAnchor.constraint(equalTo: footer.contentView.layoutMarginsGuide.leadingAnchor),
            segmentedControl.trailingAnchor.constraint(equalTo: footer.contentView.layoutMarginsGuide.trailingAnchor),
            segmentedControl.bottomAnchor.constraint(equalTo: footer.contentView.bottomAnchor, constant: -16.0)
        ])

        return footer
    }
}
