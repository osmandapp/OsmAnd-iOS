//
//  MapSettingsRenderingClassScreen.swift
//  OsmAnd Maps
//
//  Copyright © 2026 OsmAnd. All rights reserved.
//

// A route network group and its individual levels.
@objcMembers
final class MapSettingsRenderingClassScreen: NSObject, OAMapSettingsScreen {
    var settingsScreen: EMapSettingsScreen = .renderingClass
    weak var vwController: OADashboardViewController?
    weak var tblView: UITableView?
    var title: String?
    var isOnlineMapSource = false
    var tableData: [Any]?

    private let parentClassName: String
    private var styleSettings: OAMapStyleSettings?
    private var group: OAMapStyleRenderingClass?
    private var renderingClasses: [OAMapStyleRenderingClass] = []

    convenience init(table tableView: UITableView, viewController: OADashboardViewController) {
        self.init(table: tableView, viewController: viewController, param: "")
    }

    init(table tableView: UITableView, viewController: OADashboardViewController, param: Any) {
        parentClassName = param as? String ?? ""
        super.init()
        tblView = tableView
        vwController = viewController
    }

    func setupView() {
        tblView?.register(UINib(nibName: OASwitchTableViewCell.reuseIdentifier, bundle: nil), forCellReuseIdentifier: OASwitchTableViewCell.reuseIdentifier)
        initData()
    }

    func initData() {
        styleSettings = OAMapStyleSettings.sharedInstance()
        group = styleSettings?.getRenderingClass(parentClassName)
        title = group?.title
        renderingClasses = group == nil ? [] : (styleSettings?.getRenderingClassChildren(parentClassName) ?? [])
        tblView?.reloadData()
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        guard let group else { return 0 }
        return styleSettings?.isRenderingClassEnabled(group) == true ? renderingClasses.count + 1 : 1
    }

    private func item(at index: Int) -> OAMapStyleRenderingClass? {
        if index == 0 { return group }
        guard index > 0, index <= renderingClasses.count else { return nil }
        return renderingClasses[index - 1]
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        guard let renderingClass = item(at: indexPath.row) else { return UITableViewCell() }
        let cell = tableView.dequeueReusableCell(withIdentifier: OASwitchTableViewCell.reuseIdentifier) as! OASwitchTableViewCell
        cell.descriptionVisibility(false)
        cell.leftIconVisibility(false)
        cell.titleLabel.text = renderingClass.title
        cell.switchView.setOn(styleSettings?.isRenderingClassEnabled(renderingClass) ?? true, animated: false)
        cell.switchView.tag = indexPath.row
        cell.switchView.removeTarget(nil, action: nil, for: .allEvents)
        cell.switchView.addTarget(self, action: #selector(onSwitchChanged(_:)), for: .valueChanged)
        return cell
    }

    func tableView(_ tableView: UITableView, willSelectRowAt indexPath: IndexPath) -> IndexPath? {
        nil
    }

    @objc private func onSwitchChanged(_ sender: UISwitch) {
        guard let renderingClass = item(at: sender.tag) else { return }
        styleSettings?.setRenderingClass(renderingClass, enabled: sender.isOn)
        if sender.tag == 0 {
            tblView?.reloadData()
        }
    }
}
