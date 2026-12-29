//
//  PoiOverlayViewController.swift
//  OsmAnd Maps
//
//  Copyright © 2026 OsmAnd. All rights reserved.
//

import UIKit

final class PoiOverlayViewController: UIViewController {
    private static let searchFilterIds: Set<String> = [CUSTOM_FILTER_ID, BY_NAME_FILTER_ID]

    private enum Section: Hashable {
        case selected
        case categories
        case actions
        case results
    }

    private enum Row: Hashable {
        case filter(String)
        case addFilter
        case rearrangeFilters
        case deleteFilters
    }

    private struct Item {
        let title: String
        let icon: UIImage?
    }

    @objc var onChange: (() -> Void)?

    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private let searchController = UISearchController(searchResultsController: nil)
    private let filtersHelper: OAPOIFiltersHelper = OAPOIFiltersHelper.sharedInstance()
    private var items: [String: Item] = [:]
    private var resultIds: [String] = []
    private var resultsQuery: String?
    private var searchRequest = 0
    private var filterToSave: OAPOIUIFilter?

    private lazy var dataSource = UITableViewDiffableDataSource<Section, Row>(tableView: tableView) { [weak self] tableView, indexPath, row in
        self?.cell(for: row, at: indexPath, in: tableView) ?? UITableViewCell()
    }

    private var searchText: String {
        (searchController.searchBar.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var availableFilters: [OAPOIUIFilter] {
        let topTypes = Set(OAPOIHelper.sharedInstance().getTopVisibleFilters().map(\.name))
        return filtersHelper.getSortedPoiFilters(false).filter { filter in
            guard !filter.isWikiFilter(), !filter.isDeleted else { return false }
            let usesSearchFilterId = Self.searchFilterIds.contains(filter.filterId)
            if filtersHelper.isPoiFilterSelected(filter) {
                return !usesSearchFilterId || filtersHelper.getFilterById(filter.filterId) === filter
            }
            guard filter.isActive, !usesSearchFilterId else { return false }
            guard filter.isStandardFilter, let type = filter.baseType else { return true }
            return topTypes.contains(type.name)
        }
    }

    @objc static func show(from viewController: OAMapSettingsViewController, onChange: @escaping () -> Void) {
        guard let presenter = viewController.parent,
              viewController.viewIfLoaded?.window != nil,
              presenter.presentedViewController == nil else { return }
        let overlayViewController = PoiOverlayViewController()
        overlayViewController.onChange = onChange
        let navigationController = PoiOverlayNavigationController(rootViewController: overlayViewController)
        // Configure map adds its navigation views directly to the map panel.
        navigationController.mapSettingsViews = [viewController.viewIfLoaded,
                                                 viewController.navbarView,
                                                 viewController.navbarGradientBackgroundView].compactMap { $0 }.filter { !$0.isHidden }
        navigationController.modalPresentationStyle = .pageSheet
        if let sheet = navigationController.sheetPresentationController {
            sheet.delegate = navigationController
            sheet.detents = [.medium(), .large()]
            sheet.prefersGrabberVisible = true
            sheet.prefersScrollingExpandsWhenScrolledToEdge = true
        }
        presenter.present(navigationController, animated: true)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = localizedString("poi_overlay")
        view.backgroundColor = .viewBg
        definesPresentationContext = true
        setupNavigationItem()
        setupTableView()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(false, animated: animated)
        reloadRows(animated: false)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard let filterToSave else { return }
        self.filterToSave = nil
        let dialog = createSaveFilterDialog(filterToSave, customSaveAction: false)
        present(dialog, animated: true)
    }

    private func setupNavigationItem() {
        navigationItem.backButtonDisplayMode = .minimal
        let closeButton = UIBarButtonItem(primaryAction: UIAction(image: UIImage(systemName: "xmark")) { [weak self] _ in
            (self?.navigationController as? PoiOverlayNavigationController)?.closeOverlay()
        })
        closeButton.accessibilityLabel = localizedString("shared_string_close")
        navigationItem.leftBarButtonItem = closeButton
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: localizedString("shared_string_clear_all"), primaryAction: UIAction { [weak self] _ in
            self?.clearSelection()
        })
        searchController.searchResultsUpdater = self
        searchController.searchBar.delegate = self
        searchController.obscuresBackgroundDuringPresentation = false
        searchController.searchBar.placeholder = localizedString("search_poi_category_hint")
        navigationItem.searchController = searchController
        navigationItem.hidesSearchBarWhenScrolling = false
        if #available(iOS 26.0, *) {
            navigationItem.preferredSearchBarPlacement = .stacked
        }
    }

    private func setupTableView() {
        tableView.backgroundColor = .viewBg
        tableView.delegate = self
        tableView.keyboardDismissMode = .onDrag
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 52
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
        dataSource.defaultRowAnimation = .fade
    }

    private func reloadRows(animated: Bool) {
        var snapshot = NSDiffableDataSourceSnapshot<Section, Row>()
        let filters = availableFilters
        for filter in filters {
            items[filter.filterId] = Item(title: filter.getName(), icon: filter.searchIcon)
        }
        let selected = filters.filter { filtersHelper.isPoiFilterSelected($0) }
        let text = searchText
        if text.isEmpty {
            if !selected.isEmpty {
                snapshot.appendSections([.selected])
                snapshot.appendItems(selected.map { .filter($0.filterId) })
            }
            snapshot.appendSections([.categories])
            snapshot.appendItems(filters.filter { !filtersHelper.isPoiFilterSelected($0) }.map { .filter($0.filterId) })
            snapshot.appendSections([.actions])
            snapshot.appendItems([.addFilter, .rearrangeFilters])
            if !filtersHelper.getUserDefinedPoiFilters(false).isEmpty {
                snapshot.appendItems([.deleteFilters])
            }
        } else {
            snapshot.appendSections([.results])
            if resultsQuery == text {
                snapshot.appendItems(resultIds.map { .filter($0) })
            }
        }
        let shown = Set(dataSource.snapshot().itemIdentifiers)
        snapshot.reconfigureItems(snapshot.itemIdentifiers.filter { shown.contains($0) })
        dataSource.apply(snapshot, animatingDifferences: animated)
        navigationItem.rightBarButtonItem?.isEnabled = filtersHelper.isShowingAnyGeneralPoi()
    }

    private func cell(for row: Row, at indexPath: IndexPath, in tableView: UITableView) -> UITableViewCell {
        switch row {
        case .filter(let id):
            guard let item = items[id],
                  let cell = tableView.dequeueReusableCell(withIdentifier: RouteTypeModeCell.reuseIdentifier, for: indexPath) as? RouteTypeModeCell else {
                return UITableViewCell()
            }
            cell.configure(title: item.title,
                           icon: item.icon,
                           tintColor: .iconColorSelected,
                           isSelected: filtersHelper.isPoiFilterSelected(byFilterId: id))
            return cell
        case .addFilter:
            return actionCell(title: localizedString("add_custom_category"), at: indexPath, in: tableView)
        case .rearrangeFilters:
            return actionCell(title: localizedString("rearrange_categories"), at: indexPath, in: tableView)
        case .deleteFilters:
            return actionCell(title: localizedString("delete_custom_categories"), at: indexPath, in: tableView)
        }
    }

    private func actionCell(title: String, at indexPath: IndexPath, in tableView: UITableView) -> UITableViewCell {
        guard let cell = tableView.dequeueReusableCell(withIdentifier: PlanRouteActionCell.reuseIdentifier, for: indexPath) as? PlanRouteActionCell else {
            return UITableViewCell()
        }
        cell.configure(title: title, isDestructive: false)
        return cell
    }

    private func headerTitle(for section: Int) -> String? {
        switch dataSource.sectionIdentifier(for: section) {
        case .selected:
            return localizedString("shared_string_visible_on_map")
        case .categories:
            return localizedString("search_categories")
        default:
            return nil
        }
    }

    private func toggleFilter(_ id: String) {
        guard let filter = filtersHelper.getFilterById(id) else { return }
        closeQuickSearch()
        if filtersHelper.isPoiFilterSelected(filter) {
            filtersHelper.removeSelectedPoiFilter(filter)
        } else {
            select(filter)
        }
        selectionDidChange()
    }

    private func select(_ filter: OAPOIUIFilter) {
        if filter.isStandardFilter {
            filter.removeUnsavedFilterByName()
        }
        filtersHelper.addSelectedPoiFilter(filter)
    }

    private func clearSelection() {
        closeQuickSearch()
        filtersHelper.clearGeneralSelectedPoiFilters()
        selectionDidChange()
    }

    private func closeQuickSearch() {
        OARootViewController.instance().mapPanel.closeQuickSearch()
    }

    private func selectionDidChange() {
        OARootViewController.instance().mapPanel.mapViewController.updatePoiLayer()
        reloadRows(animated: true)
        onChange?()
    }

    private func searchTypes() {
        searchRequest += 1
        let request = searchRequest
        let text = searchText
        resultIds = []
        resultsQuery = nil
        contentUnavailable(false)
        reloadRows(animated: false)
        guard !text.isEmpty else { return }
        OAQuickSearchHelper.instance().getCore().shallowSearchAsync(OASearchAmenityTypesAPI.self, text: text, matcher: nil) { [weak self] results in
            DispatchQueue.main.async {
                guard let self, request == self.searchRequest, text == self.searchText else { return }
                self.resultsQuery = text
                self.showResults(results?.getCurrentSearchResults() ?? [])
            }
        }
    }

    private func showResults(_ results: [OASearchResult]) {
        let poiHelper = OAPOIHelper.sharedInstance()
        var ids: [String] = []
        for result in results {
            let id: String
            if let type = result.object as? OAPOIBaseType {
                if type.isAdditional() {
                    // A grouped additional result cannot be restored by a single type ID.
                    let storedType = poiHelper.getAnyPoiType(byName: type.name) ?? poiHelper.getAnyPoiAdditionalType(byKey: type.name)
                    guard storedType === type else { continue }
                }
                id = STD_PREFIX + type.name
                items[id] = Item(title: result.localeName ?? type.name, icon: type.icon() ?? .icCustomSearch)
            } else if let filter = result.object as? OAPOIUIFilter, !filter.isWikiFilter() {
                id = filter.filterId
                items[id] = Item(title: filter.getName(), icon: filter.searchIcon)
            } else {
                continue
            }
            if id != filtersHelper.getTopWikiPoiFilter()?.filterId, !ids.contains(id) {
                ids.append(id)
            }
        }
        resultIds = ids
        reloadRows(animated: false)
        contentUnavailable(ids.isEmpty)
    }

    private func contentUnavailable(_ unavailable: Bool) {
        guard unavailable else {
            tableView.backgroundView = nil
            return
        }
        let label = UILabel()
        label.text = localizedString("nothing_found")
        label.font = .preferredFont(forTextStyle: .body)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = .textColorSecondary
        label.textAlignment = .center
        tableView.backgroundView = label
    }

    private func openCustomFilter() {
        guard let filter = filtersHelper.getCustomPOIFilter() else { return }
        filter.clear()
        let customPOIScreen = OACustomPOIViewController(filter: filter)
        customPOIScreen.delegate = self
        push(customPOIScreen)
    }

    private func openRearrangeFilters() {
        guard let rearrangeScreen = OARearrangeCustomFiltersViewController(filters: filtersHelper.getSortedPoiFilters(false)) else { return }
        push(rearrangeScreen)
    }

    private func openDeleteFilters() {
        let deleteScreen = OADeleteCustomFiltersViewController(filters: filtersHelper.getUserDefinedPoiFilters(false))
        deleteScreen.delegate = self
        push(deleteScreen)
    }

    private func push(_ viewController: UIViewController) {
        expandSheet()
        navigationController?.pushViewController(viewController, animated: true)
    }

    private func expandSheet() {
        guard let sheet = navigationController?.sheetPresentationController else { return }
        sheet.animateChanges {
            sheet.selectedDetentIdentifier = .large
        }
    }

    private func saveFilter(_ filter: OAPOIUIFilter, name: String?) {
        guard let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return }
        let acceptedTypes = filter.getAcceptedTypes()
        var savedFilter = OAPOIUIFilter(name: name, filterId: nil, acceptedTypes: acceptedTypes)
        if Self.searchFilterIds.contains(savedFilter.filterId) {
            savedFilter = OAPOIUIFilter(name: name, filterId: USER_PREFIX + UUID().uuidString.lowercased(), acceptedTypes: acceptedTypes)
        }
        guard filtersHelper.createPoiFilter(savedFilter) else { return }
        OAQuickSearchHelper.instance().refreshCustomPoiFilters()
        closeQuickSearch()
        select(savedFilter)
        selectionDidChange()
        tableView.scrollToRow(at: IndexPath(row: 0, section: 0), at: .bottom, animated: false)
    }
}

extension PoiOverlayViewController: UITableViewDelegate {
    func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        guard let title = headerTitle(for: section) else { return nil }
        let header = UITableViewHeaderFooterView()
        var config = header.defaultContentConfiguration()
        config.text = title
        config.textProperties.font = .scaledSystemFont(ofSize: 17, weight: .semibold)
        config.textProperties.color = .textColorSecondary
        header.contentConfiguration = config
        return header
    }

    func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        headerTitle(for: section) == nil ? 0 : UITableView.automaticDimension
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard let section = dataSource.sectionIdentifier(for: indexPath.section),
              let row = dataSource.itemIdentifier(for: indexPath) else { return }
        let text = searchText
        guard section == .results ? resultsQuery == text : text.isEmpty else { return }
        switch row {
        case .filter(let id):
            toggleFilter(id)
        case .addFilter:
            openCustomFilter()
        case .rearrangeFilters:
            openRearrangeFilters()
        case .deleteFilters:
            openDeleteFilters()
        }
    }
}

extension PoiOverlayViewController: UISearchResultsUpdating, UISearchBarDelegate {
    func updateSearchResults(for searchController: UISearchController) {
        searchTypes()
    }

    func searchBarTextDidBeginEditing(_ searchBar: UISearchBar) {
        expandSheet()
    }
}

extension PoiOverlayViewController: OAPOIFilterViewDelegate {
    func update(_ filter: OAPOIUIFilter, nameFilter: String) -> Bool {
        false
    }

    func remove(_ filter: OAPOIUIFilter) -> Bool {
        remove([filter])
    }

    func createSaveFilterDialog(_ filter: OAPOIUIFilter, customSaveAction: Bool) -> UIAlertController {
        let dialog = UIAlertController(title: localizedString("access_hint_enter_name"),
                                       message: localizedString("new_filter_desc"),
                                       preferredStyle: .alert)
        dialog.addTextField { $0.text = filter.name }
        dialog.addAction(UIAlertAction(title: localizedString("shared_string_cancel"), style: .cancel))
        if !customSaveAction {
            dialog.addAction(UIAlertAction(title: localizedString("shared_string_save"), style: .default) { [weak self, weak dialog] _ in
                self?.saveFilter(filter, name: dialog?.textFields?.first?.text)
            })
        }
        return dialog
    }

    func search(by filter: OAPOIUIFilter, newName: String?, willSaved: Bool) {
        if willSaved {
            saveFilter(filter, name: newName)
        } else {
            filterToSave = filter
        }
    }
}

extension PoiOverlayViewController: OAPOIFiltersRemoveDelegate {
    func remove(_ filters: [OAPOIUIFilter]) -> Bool {
        var allRemoved = true
        var anyRemoved = false
        for filter in filters {
            guard filtersHelper.removePoiFilter(filter) else {
                allRemoved = false
                continue
            }
            filtersHelper.removeSelectedPoiFilter(filter)
            anyRemoved = true
        }
        if anyRemoved {
            closeQuickSearch()
            OAQuickSearchHelper.instance().refreshCustomPoiFilters()
            selectionDidChange()
        }
        return allRemoved
    }
}

private final class PoiOverlayNavigationController: UINavigationController, UISheetPresentationControllerDelegate {
    var mapSettingsViews: [UIView] = []

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        guard isBeingPresented else { return }
        mapSettingsViews.forEach { $0.isHidden = true }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed {
            restoreMapSettingsViews()
        }
    }

    func closeOverlay() {
        presentingViewController?.dismiss(animated: true) {
            self.restoreMapSettingsViews()
        }
    }

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        restoreMapSettingsViews()
    }

    private func restoreMapSettingsViews() {
        mapSettingsViews.forEach { $0.isHidden = false }
        mapSettingsViews.removeAll()
    }
}
