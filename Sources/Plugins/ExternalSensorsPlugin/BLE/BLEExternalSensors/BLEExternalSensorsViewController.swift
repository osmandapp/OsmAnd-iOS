//
//  BLEExternalSensorsViewController.swift
//  OsmAnd Maps
//
//  Created by Oleksandr Panchenko on 13.10.2023.
//

import UIKit
import CoreBluetooth

final class BLEExternalSensorsViewController: OABaseNavbarViewController {
    
    private enum ExternalSensorsCellData: String {
        case title, learnMore
    }
    
    private enum ExternalSensorsConnectState: String {
        case connected, disconnected
    }
    
    @IBOutlet private weak var pairNewSensorButton: UIButton! {
        didSet {
            pairNewSensorButton.setTitle(localizedString("ant_plus_pair_new_sensor"), for: .normal)
        }
    }
    
    @objc var appMode: OAApplicationMode?

    private let headerEmptyView: UIView = UIView(frame: .zero)
    
    private var sectionsDevicesData = [ExternalSensorsConnectState: [Device]]()
    
    private lazy var bluetoothDisableViewHeader: BluetoothDisableView = .fromNib()
    
    required init?(coder: NSCoder) {
        super.init(coder: coder)
        initTableData()
    }

    // MARK: - Life Cycle
    
    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.delegate = self
        tableView.dataSource = self
        tableView.register(OATableViewCustomHeaderView.self,
                           forHeaderFooterViewReuseIdentifier: OATableViewCustomHeaderView.reuseIdentifier)
        view.backgroundColor = UIColor.systemGroupedBackground
        tableView.contentInset.bottom = 64
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        configureStartState()
        reloadData()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        configureStartState()
    }
    
    override func registerObservers() {
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(deviceDisconnected),
                                               name: .deviceDisconnected,
                                               object: nil)
        if UserDefaults.standard.bool(for: .wasAuthorizationRequestBluetooth) {
            detectBluetoothState()
        }
    }
    
    override func useCustomTableViewHeader() -> Bool {
        true
    }
    
    override func getTitle() -> String {
        localizedString("external_sensors_plugin_name")
    }
    
    override func getRightNavbarButtons() -> [UIBarButtonItem] {
        let add = UIBarButtonItem(barButtonSystemItem: .add,
                                  target: self,
                                  action: #selector(onRightNavbarButtonPressed))
        add.tintColor = .iconColorActive
        return [add]
    }
    
    override func onRightNavbarButtonPressed() {
        pairNewSensor()
    }
    
    override func generateData() {
        tableData.clearAllData()
        if DeviceHelper.shared.hasPairedDevices(excludingType: .OBD_VEHICLE_METRICS) {
            configurePairedDevices()
        } else {
            configureNoPairedDevices()
        }
    }
    
    override func getTitleForHeader(_ section: Int) -> String? {
        if DeviceHelper.shared.hasPairedDevices(excludingType: .OBD_VEHICLE_METRICS) {
            switch section {
            case 0:
                if let connected = sectionsDevicesData[.connected], !connected.isEmpty {
                    return localizedString("external_device_status_connected").uppercased()
                } else if let disconnected = sectionsDevicesData[.disconnected], !disconnected.isEmpty {
                    return localizedString("external_device_status_disconnected").uppercased()
                }
            case 1:
                if let disconnected = sectionsDevicesData[.disconnected], !disconnected.isEmpty {
                    return localizedString("external_device_status_disconnected").uppercased()
                }
            default: break
            }
        }
        return nil
    }

    override func getRow(_ indexPath: IndexPath) -> UITableViewCell? {
        let item = tableData.item(for: indexPath)
        var outCell: UITableViewCell?
        if item.cellType == OASimpleTableViewCell.getIdentifier() {
            var cell = tableView.dequeueReusableCell(withIdentifier: OASimpleTableViewCell.getIdentifier()) as? OASimpleTableViewCell
            if cell == nil {
                let nib = Bundle.main.loadNibNamed(OASimpleTableViewCell.getIdentifier(), owner: self, options: nil)
                cell = nib?.first as? OASimpleTableViewCell
                cell?.descriptionVisibility(false)
                cell?.leftIconVisibility(false)
            }
            if let cell {
                cell.setCustomLeftSeparatorInset(true)
                cell.separatorInset = .zero
                cell.titleLabel.text = item.title
                if let key = item.key, let item = ExternalSensorsCellData(rawValue: key) {
                    switch item {
                    case .title:
                        cell.titleLabel.textColor = .label
                        cell.selectionStyle = .none
                    case .learnMore:
                        cell.titleLabel.textColor = .textColorActive
                        cell.selectionStyle = .default
                    }
                }
            }
            outCell = cell
        } else if item.cellType == SearchDeviceTableViewCell.reuseIdentifier {
            let cell = tableView.dequeueReusableCell(withIdentifier: SearchDeviceTableViewCell.reuseIdentifier) as! SearchDeviceTableViewCell
            configureSeparator(cell: cell)

            if let key = item.key, let item = ExternalSensorsConnectState(rawValue: key) {
                if let items = sectionsDevicesData[item], items.count > indexPath.row {
                    cell.configure(item: items[indexPath.row])
                }
            }
            return cell
        }
        
        return outCell
    }
    
    override func getCustomHeight(forHeader section: Int) -> CGFloat {
        if DeviceHelper.shared.hasPairedDevices(excludingType: .OBD_VEHICLE_METRICS) {
            return 36
        }
        return .leastNonzeroMagnitude
    }

    override func getCustomView(forHeader section: Int) -> UIView? {
        guard let title = getTitleForHeader(section), !title.isEmpty else {
            return nil
        }

        let titleFont = UIFont.preferredFont(forTextStyle: .footnote)
        let headerFont = UIFontMetrics(forTextStyle: .footnote)
            .scaledFont(for: .systemFont(ofSize: titleFont.pointSize, weight: .semibold))
        let headerView = tableView.dequeueReusableHeaderFooterView(
            withIdentifier: OATableViewCustomHeaderView.reuseIdentifier
        ) as? OATableViewCustomHeaderView
        headerView?.label.attributedText = nil
        headerView?.contentView.backgroundColor = .systemGroupedBackground
        headerView?.label.text = title
        headerView?.label.font = headerFont
        headerView?.label.textColor = .secondaryLabel
        headerView?.setYOffset(8)
        return headerView
    }
    
    override func tableView(_ tableView: UITableView, heightForFooterInSection section: Int) -> CGFloat {
        .leastNonzeroMagnitude
    }
    
    override func onRowSelected(_ indexPath: IndexPath) {
        let item = tableData.item(for: indexPath)
        if let key = item.key {
            if let item = ExternalSensorsCellData(rawValue: key) {
                if case .learnMore = item {
                    guard let settingsURL = URL(string: docsExternalSensorsURL.localizedURLIfAvailable()) else {
                        return
                    }
                    let safariViewController = SFSafariViewController(url: settingsURL)
                    safariViewController.preferredControlTintColor = .iconColorActive
                    present(safariViewController, animated: true, completion: nil)
                }
            } else if let item = ExternalSensorsConnectState(rawValue: key) {
                if let items = sectionsDevicesData[item], items.count > indexPath.row {
                    let controller = BLEDescriptionViewController()
                    controller.device = items[indexPath.row]
                    controller.appMode = appMode
                    navigationController?.pushViewController(controller, animated: true)
                }
            }
        }
    }
    
    private func configureSeparator(cell: UITableViewCell) {
        // separators go edge to edge
        cell.separatorInset = .zero
        cell.layoutMargins = .zero
        cell.preservesSuperviewLayoutMargins = false
    }
    
    private func configureStartState() {
        let hasPairedDevicesExcludingOBD = DeviceHelper.shared.hasPairedDevices(excludingType: .OBD_VEHICLE_METRICS)
        pairNewSensorButton.isHidden = hasPairedDevicesExcludingOBD
        if !hasPairedDevicesExcludingOBD {
            tableView.sectionHeaderTopPadding = 0
            tableView.contentInset.top = 0
            tableView.contentInset.bottom = 64
            tableView.rowHeight = UITableView.automaticDimension
            configureEmptyHeader()
        } else {
            tableView.rowHeight = 72
            tableView.sectionHeaderTopPadding = 26
            tableView.contentInset.bottom = 0
            if BLEManager.shared.getBluetoothState() != .poweredOn {
                tableView.contentInset.top = 34
                configureBluetoothDisableViewHeader()
            } else {
                tableView.contentInset.top = 0
                tableView.tableHeaderView = nil
            }
        }
    }
    
    private func detectBluetoothState() {
        NotificationCenter.default.removeObserver(self, name: Central.CentralStateChange, object: Central.sharedInstance)
        NotificationCenter.default.addObserver(forName: Central.CentralStateChange,
                                               object: Central.sharedInstance,
                                               queue: nil) { [weak self] _ in
            guard let self else { return }
            UserDefaults.standard.set(true, for: .wasAuthorizationRequestBluetooth)

            guard DeviceHelper.shared.hasPairedDevices(excludingType: .OBD_VEHICLE_METRICS) else { return }

            configureStartState()
            reloadData()
        }
    }
    
    private func reloadData() {
        generateData()
        tableView.reloadData()
    }
    
    private func configureEmptyHeader() {
        view.layoutIfNeeded()
        headerEmptyView.subviews.forEach { $0.removeFromSuperview() }
        let imageView = UIImageView(image: .imgHelpSensorsDay)
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        
        headerEmptyView.addSubview(imageView)
        
        imageView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            imageView.leadingAnchor.constraint(equalTo: headerEmptyView.leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: headerEmptyView.trailingAnchor),
            imageView.topAnchor.constraint(equalTo: headerEmptyView.topAnchor),
            imageView.bottomAnchor.constraint(equalTo: headerEmptyView.bottomAnchor)
        ])
        
        headerEmptyView.frame.size.height = 201
        headerEmptyView.frame.size.width = view.frame.width
        headerEmptyView.backgroundColor = UIColor.secondarySystemGroupedBackground
        imageView.frame = headerEmptyView.frame
        tableView.tableHeaderView = headerEmptyView
    }
    
    private func configureBluetoothDisableViewHeader() {
        bluetoothDisableViewHeader.frame.size.height = 157
        bluetoothDisableViewHeader.frame.size.width = view.frame.width
        tableView.tableHeaderView = bluetoothDisableViewHeader
    }
    
    private func configureNoPairedDevices() {
        let section = tableData.createNewSection()
        let titleBLE = section.createNewRow()
        titleBLE.cellType = OASimpleTableViewCell.getIdentifier()
        titleBLE.key = ExternalSensorsCellData.title.rawValue
        titleBLE.title = localizedString("ant_plus_pair_bluetooth_prompt")
        
        let learnMoreBLE = section.createNewRow()
        learnMoreBLE.cellType = OASimpleTableViewCell.getIdentifier()
        learnMoreBLE.key = ExternalSensorsCellData.learnMore.rawValue
        learnMoreBLE.title = localizedString("learn_more_about_sensors_link")
    }
    
    private func configurePairedDevices() {
        sectionsDevicesData.removeAll()
        if let pairedDevices = DeviceHelper.shared.getSettingsForPairedDevices(excluding: .OBD_VEHICLE_METRICS) {
            let connectedDevices = DeviceHelper.shared.connectedDevices(excludingType: .OBD_VEHICLE_METRICS)
            
            if !connectedDevices.isEmpty {
                let connectedSection = tableData.createNewSection()
                connectedDevices.forEach { _ in
                    let row = connectedSection.createNewRow()
                    row.cellType = SearchDeviceTableViewCell.reuseIdentifier
                    row.key = ExternalSensorsConnectState.connected.rawValue
                }
                sectionsDevicesData[.connected] = connectedDevices
            }
            let disconnectedDevices = DeviceHelper.shared.getDisconnectedDevices(for: pairedDevices).filter { $0.deviceType != .OBD_VEHICLE_METRICS }
            if !disconnectedDevices.isEmpty {
                createDisconnectedDevicesSection(disconnectedDevices: disconnectedDevices)
            }
            tableView.reloadData()
        }
    }
    
    private func createDisconnectedDevicesSection(disconnectedDevices: [Device]) {
        let disconnectedSection = tableData.createNewSection()
        disconnectedDevices.forEach { _ in
            let row = disconnectedSection.createNewRow()
            row.cellType = SearchDeviceTableViewCell.reuseIdentifier
            row.key = ExternalSensorsConnectState.disconnected.rawValue
        }
        sectionsDevicesData[.disconnected] = disconnectedDevices
    }
    
    @objc private func pairNewSensor() {
        detectBluetoothState()
        let storyboard = UIStoryboard(name: "BLESearchViewController", bundle: nil)
        if let vc = storyboard.instantiateViewController(withIdentifier: "BLESearchViewController") as? BLESearchViewController {
            vc.appMode = appMode
            navigationController?.pushViewController(vc, animated: true)
        }
    }
    
    @objc private func deviceDisconnected() {
        guard view.window != nil else { return }
        reloadData()
    }
    
    // MARK: - IBAction
    @IBAction private func onPairNewSensorButtonPressed(_ sender: Any) {
        pairNewSensor()
    }
}

// MARK: - UIContextMenuConfiguration
extension BLEExternalSensorsViewController {

    override func tableView(_ tableView: UITableView, contextMenuConfigurationForRowAt indexPath: IndexPath, point: CGPoint) -> UIContextMenuConfiguration? {
        guard let device = getDeviceFor(indexPath: indexPath) else { return nil }
        
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            guard let self else { return nil }
            
            let info = UIAction(title: localizedString("info_button"), image: UIImage(systemName: "info.circle")?.resizedMenuImage()) { _ in
                self.showDescriptionViewController(device: device)
            }
            let rename = UIAction(title: localizedString("shared_string_rename"), image: UIImage(systemName: "square.and.pencil")?.resizedMenuImage()) { _ in
                self.showRenameViewController(device: device)
            }
            let forget = UIAction(title: localizedString("external_device_menu_forget"), image: UIImage(systemName: "xmark.circle")?.resizedMenuImage()) { _ in
                self.showForgetSensorActionSheet(device: device)
            }
            return UIMenu(title: "", options: .displayInline, children: [info, rename, forget])
        }
    }
    
    private func getDeviceFor(indexPath: IndexPath) -> Device? {
        let item = tableData.item(for: indexPath)
        if let key = item.key, let item = ExternalSensorsConnectState(rawValue: key) {
            if let items = sectionsDevicesData[item], items.count > indexPath.row {
                return items[indexPath.row]
            }
        }
        return nil
    }
    
    private func showForgetSensorActionSheet(device: Device) {
        let alert = UIAlertController(title: device.deviceName, message: localizedString("external_device_forget_sensor_description"), preferredStyle: .actionSheet)
        alert.addAction(UIAlertAction(title: localizedString("external_device_forget_sensor"), style: .destructive, handler: {  _ in
            DeviceHelper.shared.setDevicePaired(device: device, isPaired: false)
            self.configureStartState()
            self.reloadData()
        }))
        alert.addAction(UIAlertAction(title: localizedString("shared_string_cancel"), style: .cancel))
        alert.popoverPresentationController?.sourceView = view
        present(alert, animated: true)
    }
    
    private func showRenameViewController(device: Device) {
        let nameVC = BLEChangeDeviceNameViewController()
        nameVC.device = device
        nameVC.onSaveAction = { [weak self] in
            self?.reloadData()
        }
        navigationController?.present(UINavigationController(rootViewController: nameVC), animated: true)
    }
    
    private func showDescriptionViewController(device: Device) {
        let controller = BLEDescriptionViewController()
        controller.device = device
        controller.appMode = appMode
        navigationController?.pushViewController(controller, animated: true)
    }
}
