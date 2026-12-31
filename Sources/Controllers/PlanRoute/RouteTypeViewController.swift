//
//  RouteTypeViewController.swift
//  OsmAnd Maps
//
//  Copyright © 2026 OsmAnd. All rights reserved.
//

import UIKit

final class RouteTypeViewController: UIViewController {

    private enum Row {
        case straightLine
        case mode(OAApplicationMode)
        case startNewSegment
        case continueRoute
    }

    private struct SectionModel {
        let rows: [Row]
        let footerTitle: String?
    }

    private let context: SegmentRouteContext
    private let availableModes: [OAApplicationMode]
    private let continuationMode: OAApplicationMode?
    private let canStartNewSegment: Bool
    private let onModeSelected: (OAApplicationMode?) -> Void
    private let onStartNewSegment: () -> Void
    private let onContinueRoute: (() -> Void)?
    private let showsRecalculationHint: Bool

    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private var selectedMode: OAApplicationMode?
    private var hasSelectedMode: Bool
    private var sections: [SectionModel] = []

    init(context: SegmentRouteContext,
         availableModes: [OAApplicationMode],
         selectedMode: OAApplicationMode?,
         continuationMode: OAApplicationMode? = nil,
         hasSelectedMode: Bool = true,
         canStartNewSegment: Bool,
         showsRecalculationHint: Bool = true,
         onContinueRoute: (() -> Void)? = nil,
         onModeSelected: @escaping (OAApplicationMode?) -> Void,
         onStartNewSegment: @escaping () -> Void) {
        self.context = context
        self.availableModes = availableModes
        self.selectedMode = selectedMode
        self.continuationMode = continuationMode
        self.hasSelectedMode = hasSelectedMode
        self.canStartNewSegment = canStartNewSegment
        self.showsRecalculationHint = showsRecalculationHint
        self.onContinueRoute = onContinueRoute
        self.onModeSelected = onModeSelected
        self.onStartNewSegment = onStartNewSegment
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        setupTableView()
        rebuildSections()
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        guard isViewLoaded,
              previousTraitCollection?.preferredContentSizeCategory != traitCollection.preferredContentSizeCategory else { return }
        tableView.reloadData()
    }

    private func setupTableView() {
        view.backgroundColor = .systemGroupedBackground
        tableView.backgroundColor = .systemGroupedBackground
        tableView.separatorColor = SeparatorAppearance.elevatedTableSeparatorColor
        tableView.dataSource = self
        tableView.delegate = self
        tableView.sectionHeaderTopPadding = 0
        tableView.register(RouteTypeModeCell.self, forCellReuseIdentifier: RouteTypeModeCell.reuseIdentifier)
        tableView.register(PlanRouteActionCell.self, forCellReuseIdentifier: PlanRouteActionCell.reuseIdentifier)
        tableView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tableView)
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    private func rebuildSections() {
        var result: [SectionModel] = []

        result.append(SectionModel(rows: [.straightLine], footerTitle: nil))

        let modeRows: [Row] = availableModes.map { .mode($0) }
        result.append(SectionModel(rows: modeRows, footerTitle: nil))

        var actions: [Row] = []
        var footerTitle: String?
        if onContinueRoute != nil {
            actions.append(.continueRoute)
        }
        if canStartNewSegment {
            actions.append(.startNewSegment)
            footerTitle = localizedString(onContinueRoute != nil
                                          ? "plan_route_continue_or_start_segment_hint"
                                          : "plan_route_new_segment_separate_hint")
        }
        if !actions.isEmpty {
            result.append(SectionModel(rows: actions, footerTitle: footerTitle))
        }

        sections = result
        tableView.reloadData()
    }

    private func isSelected(_ mode: OAApplicationMode?) -> Bool {
        hasSelectedMode && selectedMode?.stringKey == mode?.stringKey
    }
}

extension RouteTypeViewController: UITableViewDataSource {
    func numberOfSections(in tableView: UITableView) -> Int { sections.count }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        sections[section].rows.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let row = sections[indexPath.section].rows[indexPath.row]
        switch row {
        case .straightLine:
            guard let cell = tableView.dequeueReusableCell(withIdentifier: RouteTypeModeCell.reuseIdentifier, for: indexPath) as? RouteTypeModeCell else {
                return UITableViewCell()
            }
            cell.configure(title: localizedString("plan_route_straight_line"),
                           icon: .icCustomStraightLine,
                           tintColor: .iconColorActive,
                           isSelected: isSelected(nil))
            return cell
        case let .mode(mode):
            guard let cell = tableView.dequeueReusableCell(withIdentifier: RouteTypeModeCell.reuseIdentifier, for: indexPath) as? RouteTypeModeCell else {
                return UITableViewCell()
            }
            cell.configure(title: mode.toHumanString() ?? "",
                           icon: mode.getIcon(),
                           tintColor: .iconColorActive,
                           isSelected: isSelected(mode))
            return cell
        case .startNewSegment, .continueRoute:
            guard let cell = tableView.dequeueReusableCell(withIdentifier: PlanRouteActionCell.reuseIdentifier, for: indexPath) as? PlanRouteActionCell else {
                return UITableViewCell()
            }
            if case .continueRoute = row {
                cell.configureForContinuation(title: localizedString("plan_route_continue_with_different_route_type"), mode: continuationMode)
            } else {
                cell.configure(title: localizedString("gpx_start_new_segment"), isDestructive: false, showsDisclosure: true)
            }
            return cell
        }
    }
}

extension RouteTypeViewController: UITableViewDelegate {
    func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        guard section == 0, showsRecalculationHint else { return nil }
        let header = UITableViewHeaderFooterView()
        var config = header.defaultContentConfiguration()
        config.text = context.recalculateSubtitle
        config.textProperties.font = .scaledSystemFont(ofSize: 13)
        config.textProperties.color = .secondaryLabel
        config.textProperties.numberOfLines = 0
        header.contentConfiguration = config
        return header
    }

    func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        section == 0 && showsRecalculationHint ? UITableView.automaticDimension : 0
    }

    func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        sections[section].footerTitle
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let row = sections[indexPath.section].rows[indexPath.row]
        switch row {
        case .straightLine:
            selectedMode = nil
            hasSelectedMode = true
            onModeSelected(nil)
            tableView.reloadData()
        case let .mode(mode):
            selectedMode = mode
            hasSelectedMode = true
            onModeSelected(mode)
            tableView.reloadData()
        case .startNewSegment:
            onStartNewSegment()
        case .continueRoute:
            onContinueRoute?()
        }
    }
}
