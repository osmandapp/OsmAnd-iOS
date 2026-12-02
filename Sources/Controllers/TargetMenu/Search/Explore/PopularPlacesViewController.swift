//
//  PopularPlacesViewController.swift
//  OsmAnd Maps
//
//  Copyright © 2026 OsmAnd. All rights reserved.
//

import UIKit

final class PopularPlacesViewController: OABaseNavbarViewController {
    private enum SortMode: String, CaseIterable {
        case nearest
        case relevance

        var title: String {
            switch self {
            case .nearest:
                return localizedString("shared_string_nearest")
            case .relevance:
                return localizedString("sort_by_relevance")
            }
        }

        var icon: UIImage {
            switch self {
            case .nearest:
                return .icCustomSortNear
            case .relevance:
                return .icCustomPopularPlaces
            }
        }
    }

    private enum Layout {
        static let chipIconSize: CGFloat = 20
        static let chipsTopInset: CGFloat = 8
        static let chipsSpacing: CGFloat = 8
        static let chipsBottomInset: CGFloat = 16
        static let showOnMapButtonHeight: CGFloat = 44
        static let showOnMapButtonSideInset: CGFloat = 12
        static let showOnMapButtonSafeAreaInset: CGFloat = 2
        static let showOnMapButtonMinBottomInset: CGFloat = 16
        static let showOnMapButtonListSpacing: CGFloat = 16
    }

    private static let sortGroupId = "sort"
    private static let distanceUpdateInterval: TimeInterval = 0.3

    var onSelectPlace: ((OAPOI) -> Void)?
    var onShowOnMap: (([OAPOI]) -> Void)?

    private let places: [PopularPlace]
    private let locationReference: SearchLocationReference
    private let detailsLoader = PopularPlaceDetailsLoader()
    private let placeTypeNames: [ObjectIdentifier: String]
    private let sortChipsHeaderView = UIView()
    private let chipsStackView = UIStackView()
    private let sortChipsView = StarMapSearchSortFilterChipsView()
    private let typeChipsView = StarMapSearchSortFilterChipsView()
    private let showOnMapButton = UIButton(type: .system)
    private let searchController = UISearchController(searchResultsController: nil)

    private var sortMode: SortMode = .relevance
    private var searchText = ""
    private var displayedPlaces: [PopularPlace] = []
    private var typeNames: [String] = []
    private var selectedTypeNames: Set<String> = []
    private var placesWithOutdatedCells: Set<ObjectIdentifier> = []
    private var placesByDisplayedCell: [ObjectIdentifier: PopularPlace] = [:]
    private var lastDistanceUpdate: TimeInterval = 0

    init(places: [PopularPlace], locationReference: SearchLocationReference) {
        self.places = places
        self.locationReference = locationReference
        var placeTypeNames: [ObjectIdentifier: String] = [:]
        for place in places {
            if let typeName = OAQuickSearchTableController.poiTypeName(forPoi: place.poi), !typeName.isEmpty {
                placeTypeNames[ObjectIdentifier(place)] = typeName
            }
        }
        self.placeTypeNames = placeTypeNames
        super.init(nibName: "OABaseNavbarViewController", bundle: nil)
        initTableData()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = PoiContentConfiguration.estimatedRowHeight
        tableView.sectionHeaderTopPadding = 0
        tableView.keyboardDismissMode = .onDrag
        tableView.prefetchDataSource = self
        setupSearchController()
        setupSortChips()
        if onShowOnMap != nil {
            setupShowOnMapButton()
        }
        detailsLoader.onDetailsLoaded = { [weak self] place in
            self?.reconfigureRow(for: place)
        }
        updateDisplayedPlaces()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        updateSortChipsHeaderSize()
        updateContentInsetForShowOnMapButton()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if isMovingFromParent {
            detailsLoader.cancelAll()
        }
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        guard isViewLoaded,
              previousTraitCollection?.preferredContentSizeCategory != traitCollection.preferredContentSizeCategory else { return }
        sortChipsView.reloadData()
        typeChipsView.reloadData()
        view.setNeedsLayout()
    }

    override func registerObservers() {
        let app: OsmAndAppProtocol = OsmAndApp.swiftInstance()
        let selector = #selector(onLocationServicesUpdate)
        addObserver(OAAutoObserverProxy(self, withHandler: selector, andObserve: app.locationServices.updateLocationObserver))
        addObserver(OAAutoObserverProxy(self, withHandler: selector, andObserve: app.locationServices.updateHeadingObserver))
    }

    override func registerCells() {
        tableView.register(PoiContentTableViewCell.self, forCellReuseIdentifier: PoiContentTableViewCell.reuseIdentifier)
        tableView.register(HorizontalEmptyCell.self, forCellReuseIdentifier: HorizontalEmptyCell.reuseIdentifier)
    }

    override func tableStyle() -> UITableView.Style {
        .insetGrouped
    }

    override func getTitle() -> String! {
        localizedString("popular_places")
    }

    override func useCustomTableViewHeader() -> Bool {
        true
    }

    override func hideFirstHeader() -> Bool {
        true
    }

    override func sectionsCount() -> Int {
        1
    }

    override func rowsCount(_ section: Int) -> Int {
        displayedPlaces.isEmpty ? 1 : displayedPlaces.count
    }

    override func getRow(_ indexPath: IndexPath!) -> UITableViewCell! {
        guard let place = place(at: indexPath) else {
            guard let cell = tableView.dequeueReusableCell(withIdentifier: HorizontalEmptyCell.reuseIdentifier, for: indexPath) as? HorizontalEmptyCell else { return UITableViewCell() }
            cell.configure(title: localizedString("nothing_found"),
                           description: "",
                           icon: .icCustomSearch,
                           iconTint: .iconColorDefault)
            return cell
        }

        placesWithOutdatedCells.remove(ObjectIdentifier(place))
        let cell = tableView.dequeueReusableCell(withIdentifier: PoiContentTableViewCell.reuseIdentifier, for: indexPath)
        cell.contentConfiguration = place.contentConfiguration(style: .detailed, secondaryContent: secondaryContent(for: place))
        PointContentConfiguration.applyHighlightableBackground(to: cell)
        return cell
    }

    override func onRowSelected(_ indexPath: IndexPath!) {
        guard let place = place(at: indexPath) else { return }
        onSelectPlace?(place.poi)
    }

    override func tableView(_ tableView: UITableView, willDisplay cell: UITableViewCell, forRowAt indexPath: IndexPath) {
        guard let place = place(at: indexPath) else { return }
        placesByDisplayedCell[ObjectIdentifier(cell)] = place
        detailsLoader.request(place)
        guard placesWithOutdatedCells.remove(ObjectIdentifier(place)) != nil else { return }
        DispatchQueue.main.async { [weak self] in
            self?.reconfigureRow(for: place)
        }
    }

    override func tableView(_ tableView: UITableView, didEndDisplaying cell: UITableViewCell, forRowAt indexPath: IndexPath) {
        guard let place = placesByDisplayedCell.removeValue(forKey: ObjectIdentifier(cell)),
              !placesByDisplayedCell.values.contains(where: { $0 === place }) else { return }
        detailsLoader.cancelRequest(for: place)
    }

    private func setupSearchController() {
        searchController.searchResultsUpdater = self
        searchController.obscuresBackgroundDuringPresentation = false
        searchController.searchBar.placeholder = localizedString("shared_string_search")
        navigationItem.searchController = searchController
        navigationItem.hidesSearchBarWhenScrolling = false
        if #available(iOS 26.0, *) {
            navigationItem.searchBarPlacementAllowsToolbarIntegration = false
            navigationItem.preferredSearchBarPlacement = .stacked
        }
        definesPresentationContext = true
    }

    private func setupSortChips() {
        sortChipsView.dataSource = self
        sortChipsView.delegate = self
        typeChipsView.dataSource = self
        typeChipsView.delegate = self
        typeChipsView.isHidden = true
        chipsStackView.axis = .vertical
        chipsStackView.spacing = Layout.chipsSpacing
        chipsStackView.translatesAutoresizingMaskIntoConstraints = false
        chipsStackView.addArrangedSubview(sortChipsView)
        chipsStackView.addArrangedSubview(typeChipsView)
        sortChipsHeaderView.preservesSuperviewLayoutMargins = true
        sortChipsHeaderView.addSubview(chipsStackView)
        NSLayoutConstraint.activate([
            chipsStackView.topAnchor.constraint(equalTo: sortChipsHeaderView.topAnchor, constant: Layout.chipsTopInset),
            chipsStackView.leadingAnchor.constraint(equalTo: sortChipsHeaderView.layoutMarginsGuide.leadingAnchor),
            chipsStackView.trailingAnchor.constraint(equalTo: sortChipsHeaderView.layoutMarginsGuide.trailingAnchor),
            chipsStackView.bottomAnchor.constraint(equalTo: sortChipsHeaderView.bottomAnchor, constant: -Layout.chipsBottomInset)
        ])
        sortChipsView.reloadData()
        tableView.tableHeaderView = sortChipsHeaderView
    }

    private func setupShowOnMapButton() {
        var configuration = UIButton.Configuration.filled()
        configuration.cornerStyle = .capsule
        configuration.baseBackgroundColor = .buttonAccentsBlue
        configuration.baseForegroundColor = .white
        configuration.title = localizedString("shared_string_show_on_map")
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: Layout.showOnMapButtonSideInset, bottom: 0, trailing: Layout.showOnMapButtonSideInset)
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var outgoing = incoming
            outgoing.font = .scaledSystemFont(ofSize: 17, weight: .regular, maximumSize: 22)
            return outgoing
        }
        showOnMapButton.configuration = configuration
        showOnMapButton.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            onShowOnMap?(displayedPlaces.map(\.poi))
        }, for: .touchUpInside)
        showOnMapButton.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(showOnMapButton)
        let safeAreaBottomConstraint = showOnMapButton.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -Layout.showOnMapButtonSafeAreaInset)
        safeAreaBottomConstraint.priority = .defaultHigh
        NSLayoutConstraint.activate([
            showOnMapButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            showOnMapButton.leadingAnchor.constraint(greaterThanOrEqualTo: view.layoutMarginsGuide.leadingAnchor),
            showOnMapButton.trailingAnchor.constraint(lessThanOrEqualTo: view.layoutMarginsGuide.trailingAnchor),
            showOnMapButton.heightAnchor.constraint(greaterThanOrEqualToConstant: Layout.showOnMapButtonHeight),
            showOnMapButton.bottomAnchor.constraint(lessThanOrEqualTo: view.bottomAnchor, constant: -Layout.showOnMapButtonMinBottomInset),
            safeAreaBottomConstraint
        ])
    }

    private func updateSortChipsHeaderSize() {
        let width = tableView.bounds.width
        guard width > 0 else { return }
        let height = sortChipsHeaderView.systemLayoutSizeFitting(CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
                                                                 withHorizontalFittingPriority: .required,
                                                                 verticalFittingPriority: .fittingSizeLevel).height
        guard sortChipsHeaderView.frame.width != width || abs(sortChipsHeaderView.frame.height - height) > 0.5 else { return }
        sortChipsHeaderView.frame = CGRect(x: 0, y: 0, width: width, height: height)
        tableView.tableHeaderView = sortChipsHeaderView
    }

    private func updateContentInsetForShowOnMapButton() {
        guard showOnMapButton.superview != nil else { return }
        let inset = max(0, view.safeAreaLayoutGuide.layoutFrame.maxY - showOnMapButton.frame.minY) + Layout.showOnMapButtonListSpacing
        guard abs(tableView.contentInset.bottom - inset) > 0.5 else { return }
        tableView.contentInset.bottom = inset
        tableView.verticalScrollIndicatorInsets.bottom = inset
    }

    private func place(at indexPath: IndexPath?) -> PopularPlace? {
        guard let indexPath, displayedPlaces.indices.contains(indexPath.row) else { return nil }
        return displayedPlaces[indexPath.row]
    }

    private func secondaryContent(for place: PopularPlace) -> PointSecondaryContent {
        locationReference.secondaryContent(latitude: place.poi.latitude,
                                           longitude: place.poi.longitude,
                                           trailingText: place.typeName)
    }

    private func updateDisplayedPlaces() {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let sortedPlaces = sorted(places)
        let matchingPlaces = query.isEmpty ? sortedPlaces : sortedPlaces.filter { $0.matches(query) }
        updateTypeNames(for: matchingPlaces)
        displayedPlaces = selectedTypeNames.isEmpty ? matchingPlaces : matchingPlaces.filter { place in
            placeTypeNames[ObjectIdentifier(place)].map(selectedTypeNames.contains) ?? false
        }
        typeChipsView.reloadData()
        typeChipsView.isHidden = typeNames.isEmpty
        view.setNeedsLayout()
        detailsLoader.cancelAll()
        tableView.reloadData()
        showOnMapButton.isHidden = displayedPlaces.isEmpty
    }

    private func updateTypeNames(for places: [PopularPlace]) {
        var names: [String] = []
        var counts: [String: Int] = [:]
        for place in places {
            guard let name = placeTypeNames[ObjectIdentifier(place)] else { continue }
            if counts[name] == nil {
                names.append(name)
            }
            counts[name, default: 0] += 1
        }
        typeNames = names.indices.sorted { lhs, rhs in
            let lhsCount = counts[names[lhs], default: 0]
            let rhsCount = counts[names[rhs], default: 0]
            return lhsCount != rhsCount ? lhsCount > rhsCount : lhs < rhs
        }.map { names[$0] }
        selectedTypeNames.formIntersection(typeNames)
    }

    private func sorted(_ places: [PopularPlace]) -> [PopularPlace] {
        guard sortMode == .nearest,
              let location = locationReference.location ?? OARootViewController.instance()?.mapPanel?.mapViewController.getMapLocation() else { return places }
        return places
            .map { ($0, location.distance(from: CLLocation(latitude: $0.poi.latitude, longitude: $0.poi.longitude))) }
            .sorted { $0.1 < $1.1 }
            .map(\.0)
    }

    private func reconfigureRow(for place: PopularPlace) {
        guard let row = displayedPlaces.firstIndex(where: { $0 === place }) else { return }
        let indexPath = IndexPath(row: row, section: 0)
        guard tableView.indexPathsForVisibleRows?.contains(indexPath) == true else {
            placesWithOutdatedCells.insert(ObjectIdentifier(place))
            return
        }
        tableView.reconfigureRows(at: [indexPath])
    }

    @objc private func onLocationServicesUpdate() {
        DispatchQueue.main.async { [weak self] in
            self?.updateDistanceAndDirection()
        }
    }

    private func updateDistanceAndDirection() {
        let now = Date().timeIntervalSince1970
        guard isViewLoaded,
              !locationReference.searchNearMapCenter,
              now - lastDistanceUpdate >= Self.distanceUpdateInterval,
              !tableView.isDragging,
              !tableView.isDecelerating else { return }
        lastDistanceUpdate = now
        if sortMode == .nearest, !tableView.visibleCells.contains(where: \.isHighlighted) {
            let sortedPlaces = sorted(displayedPlaces)
            if !sortedPlaces.elementsEqual(displayedPlaces, by: { $0 === $1 }) {
                displayedPlaces = sortedPlaces
                tableView.reloadData()
                return
            }
        }
        tableView.indexPathsForVisibleRows?.forEach { indexPath in
            guard let place = place(at: indexPath),
                  let cell = tableView.cellForRow(at: indexPath),
                  var configuration = cell.contentConfiguration as? PoiContentConfiguration else { return }
            configuration.secondaryContent = secondaryContent(for: place)
            cell.contentConfiguration = configuration
        }
    }
}

extension PopularPlacesViewController: UITableViewDataSourcePrefetching {
    func tableView(_ tableView: UITableView, prefetchRowsAt indexPaths: [IndexPath]) {
        indexPaths.compactMap { place(at: $0) }.forEach { detailsLoader.prefetch($0) }
    }

    func tableView(_ tableView: UITableView, cancelPrefetchingForRowsAt indexPaths: [IndexPath]) {
        indexPaths.compactMap { place(at: $0) }.forEach { detailsLoader.cancelPrefetch(for: $0) }
    }
}

extension PopularPlacesViewController: UISearchResultsUpdating {
    func updateSearchResults(for searchController: UISearchController) {
        let text = searchController.searchBar.text ?? ""
        guard text != searchText else { return }
        searchText = text
        updateDisplayedPlaces()
    }
}

extension PopularPlacesViewController: StarMapSearchSortFilterChipsDataSource, StarMapSearchSortFilterChipsDelegate {
    func chipGroups(for chipsView: StarMapSearchSortFilterChipsView) -> [SearchSortFilterChipGroup] {
        guard chipsView !== typeChipsView else {
            return typeNames.map { name in
                SearchSortFilterChipGroup(id: name,
                                          chipTitle: name,
                                          chipImage: nil,
                                          selectionMode: .toggle,
                                          isToggleOn: selectedTypeNames.contains(name))
            }
        }
        let options = SortMode.allCases.map { mode in
            StarMapSearchSortFilterChipOption(id: mode.rawValue,
                                              title: mode.title,
                                              image: mode.icon.resizedTemplateImage(with: Layout.chipIconSize),
                                              originalSizeImage: mode.icon.withRenderingMode(.alwaysTemplate),
                                              isSelected: mode == sortMode)
        }
        return [SearchSortFilterChipGroup(id: Self.sortGroupId,
                                          chipTitle: sortMode.title,
                                          chipImage: sortMode.icon.resizedTemplateImage(with: Layout.chipIconSize),
                                          selectionMode: .single,
                                          sections: [StarMapSearchSortFilterChipSection(options: options)])]
    }

    func chipsView(_ chipsView: StarMapSearchSortFilterChipsView, didSelectOption optionId: String, inGroup groupId: String) {
        guard groupId == Self.sortGroupId, let mode = SortMode(rawValue: optionId), mode != sortMode else { return }
        sortMode = mode
        chipsView.reloadData()
        updateDisplayedPlaces()
        tableView.setContentOffset(CGPoint(x: 0, y: -tableView.adjustedContentInset.top), animated: false)
    }

    func chipsView(_ chipsView: StarMapSearchSortFilterChipsView, didToggleGroup groupId: String, isOn: Bool) {
        guard chipsView === typeChipsView else { return }
        if isOn {
            selectedTypeNames.insert(groupId)
        } else {
            selectedTypeNames.remove(groupId)
        }
        updateDisplayedPlaces()
        tableView.setContentOffset(CGPoint(x: 0, y: -tableView.adjustedContentInset.top), animated: false)
    }
}
