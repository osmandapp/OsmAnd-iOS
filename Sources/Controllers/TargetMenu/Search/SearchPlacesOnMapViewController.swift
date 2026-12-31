//
//  SearchPlacesOnMapViewController.swift
//  OsmAnd Maps
//
//  Copyright © 2026 OsmAnd. All rights reserved.
//

import UIKit

final class SearchPlacesOnMapViewController: OABaseScrollableHudViewController {
    private final class SearchToken {
        private let lock = NSLock()
        private var cancelled = false

        var isCancelled: Bool {
            lock.lock()
            defer { lock.unlock() }
            return cancelled
        }

        func cancel() {
            lock.lock()
            cancelled = true
            lock.unlock()
        }
    }

    private static let peekHeight: CGFloat = 300
    private static let estimatedRowHeight: CGFloat = 48
    private static let emptyPeekHeight: CGFloat = 72
    private static let headerHeight: CGFloat = 4
    private static let emptyRowHeight: CGFloat = 56
    private static let contentPadding: CGFloat = 16
    private static let sectionHorizontalInset: CGFloat = 16
    private static let minZoom: Int32 = 5
    private static let updateDelay: TimeInterval = 1
    private static let distanceUpdateInterval: TimeInterval = 1
    private static let searchQueue = DispatchQueue(label: "net.osmand.searchPlacesOnMap", qos: .userInitiated)

    private let filter: OAPOIUIFilter?
    private let searchResults: [OASearchResult]?
    private weak var toolbar: OAToolbarViewController?
    private let mapPanel: OAMapPanelViewController = OARootViewController.instance().mapPanel

    private var tableController: QuickSearchResultsTableController?
    private var emptyView: UIView?
    private var observers: [OAAutoObserverProxy] = []
    private var pendingUpdate: DispatchWorkItem?
    private var searchToken: SearchToken?
    private var lastDistanceUpdate: TimeInterval = 0
    private var hasItems = true

    var isListVisible: Bool {
        viewIfLoaded?.superview != nil
    }

    private var updatesFromMap: Bool {
        filter != nil && searchResults == nil
    }

    private var topOffset: CGFloat {
        toolbar?.viewIfLoaded?.frame.maxY ?? OAUtilities.getStatusBarHeight()
    }

    override var initialMenuHeight: CGFloat {
        (hasItems ? Self.peekHeight : Self.emptyPeekHeight) + OAUtilities.getBottomMargin()
    }

    override var expandedMenuHeight: CGFloat {
        OAUtilities.calculateScreenHeight() - topOffset
    }

    override var supportsFullScreen: Bool {
        false
    }

    // MARK: - Init

    init(filter: OAPOIUIFilter?, searchResults: [OASearchResult]?, toolbar: OAToolbarViewController?) {
        self.filter = filter
        self.searchResults = searchResults
        self.toolbar = toolbar
        super.init(nibName: "OABaseScrollableHudViewController", bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - Life Cycle

    override func viewDidLoad() {
        super.viewDidLoad()
        topHeaderContainerView.isHidden = true
        topHeaderContainerView.frame.size.height = Self.headerHeight
        replaceTableView()
        let emptyView = makeEmptyView()
        tableView.backgroundView = emptyView
        self.emptyView = emptyView
        let tableController = QuickSearchResultsTableController(tableView: tableView, usesMapColors: true)
        tableController.delegate = self
        self.tableController = tableController
        if let searchResults {
            showItems(searchResults.map { OAQuickSearchListItem(searchResult: $0) })
        } else {
            emptyView.isHidden = true
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        attachObservers()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if updatesFromMap {
            updatePlaces()
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        pendingUpdate?.cancel()
        pendingUpdate = nil
        searchToken?.cancel()
        detachObservers()
    }

    // MARK: - Layout

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        coordinator.animate(alongsideTransition: { _ in
            self.toolbar?.updateFrame(false)
        })
        super.viewWillTransition(to: size, with: coordinator)
    }

    override func getToolbarHeight() -> CGFloat {
        0
    }

    override func getNavbarHeight() -> CGFloat {
        topOffset
    }

    override func additionalLandscapeOffset() -> CGFloat {
        topOffset
    }

    override func doAdditionalLayout() {
        super.doAdditionalLayout()
        mapPanel.hudViewController?.updateBottomContolMarginsForHeight()
    }

    // MARK: - Setup

    private func replaceTableView() {
        let nibTableView: UITableView = tableView
        let table = UITableView(frame: nibTableView.frame, style: .insetGrouped)
        table.autoresizingMask = nibTableView.autoresizingMask
        table.backgroundColor = .viewBg
        table.separatorColor = SeparatorAppearance.mapOverlaySeparatorColor
        table.tintColor = .iconColorActive
        table.rowHeight = UITableView.automaticDimension
        table.estimatedRowHeight = Self.estimatedRowHeight
        table.sectionHeaderTopPadding = 0
        table.estimatedSectionHeaderHeight = 0
        table.estimatedSectionFooterHeight = 0
        table.alwaysBounceVertical = true
        table.preservesSuperviewLayoutMargins = false
        table.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 0,
                                                                 leading: Self.sectionHorizontalInset,
                                                                 bottom: 0,
                                                                 trailing: Self.sectionHorizontalInset)
        nibTableView.superview?.insertSubview(table, aboveSubview: nibTableView)
        nibTableView.removeFromSuperview()
        tableView = table
    }

    private func makeEmptyView() -> UIView {
        let container = UIView()
        let iconView = UIImageView(image: UIImage(resource: .icCustomDesert).withRenderingMode(.alwaysTemplate))
        iconView.tintColor = .iconColorDefault
        iconView.contentMode = .center
        iconView.setContentHuggingPriority(.required, for: .horizontal)
        let label = UILabel()
        label.text = localizedString("no_places_available")
        label.textColor = .textColorPrimary
        label.font = .preferredFont(forTextStyle: .body)
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        let stackView = UIStackView(arrangedSubviews: [iconView, label])
        stackView.axis = .horizontal
        stackView.alignment = .center
        stackView.spacing = Self.contentPadding
        stackView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(stackView)
        NSLayoutConstraint.activate([
            stackView.topAnchor.constraint(equalTo: container.topAnchor),
            stackView.leadingAnchor.constraint(equalTo: container.safeAreaLayoutGuide.leadingAnchor, constant: Self.contentPadding),
            stackView.trailingAnchor.constraint(equalTo: container.safeAreaLayoutGuide.trailingAnchor, constant: -Self.contentPadding),
            stackView.heightAnchor.constraint(greaterThanOrEqualToConstant: Self.emptyRowHeight)
        ])
        return container
    }

    // MARK: - Data

    private func showItems(_ items: [OAQuickSearchListItem]) {
        let hadItems = hasItems
        hasItems = !items.isEmpty
        emptyView?.isHidden = hasItems
        tableController?.updateData([items], append: false)
        if hadItems != hasItems && isListVisible && currentState == .initial {
            updateView(true)
        }
    }

    private func scheduleUpdate() {
        guard pendingUpdate == nil else { return }
        let workItem = DispatchWorkItem { [weak self] in
            self?.pendingUpdate = nil
            self?.updatePlaces()
        }
        pendingUpdate = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.updateDelay, execute: workItem)
    }

    private func updatePlaces() {
        guard updatesFromMap, let filter, isListVisible else { return }
        searchToken?.cancel()
        let mapViewController = mapPanel.mapViewController
        let zoom = Int32(mapViewController.getMapZoom())
        guard zoom >= Self.minZoom else {
            searchToken = nil
            showItems([])
            return
        }
        let bbox = mapViewController.visibleLatLonBBox()
        let token = SearchToken()
        searchToken = token
        let location = OsmAndApp.swiftInstance().locationServices?.lastKnownLocation
        let sortsByDistance = !filter.isTopImagesFilter()
        let phrase = OASearchPhrase.empty(OAQuickSearchHelper.instance().getCore().getSearchSettings())
        let matcher = OAResultMatcher<OAPOI>(publishFunc: { _ in true }, cancelledFunc: { token.isCancelled })
        Self.searchQueue.async { [weak self] in
            var pois: [OAPOI] = filter.searchAmenities(bbox.top, left: bbox.left, bottom: bbox.bottom, right: bbox.right, zoom: zoom, matcher: matcher, filterUnique: true)
            if sortsByDistance, let location {
                pois = pois
                    .map { ($0, location.distance(from: CLLocation(latitude: $0.latitude, longitude: $0.longitude))) }
                    .sorted { $0.1 < $1.1 }
                    .map(\.0)
            }
            var items: [OAQuickSearchListItem] = []
            for poi in pois {
                guard !token.isCancelled else { return }
                items.append(OAQuickSearchListItem(searchResult: OASearchResultCollection.searchResult(with: poi, phrase: phrase)))
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.searchToken === token, !token.isCancelled else { return }
                self.searchToken = nil
                self.showItems(items)
            }
        }
    }

    private func updateDistanceAndDirection() {
        let now = Date().timeIntervalSince1970
        guard isListVisible, hasItems, now - lastDistanceUpdate >= Self.distanceUpdateInterval,
              !tableView.isDragging, !tableView.isDecelerating else { return }
        lastDistanceUpdate = now
        tableController?.updateDistanceAndDirection()
    }

    // MARK: - Observers

    private func attachObservers() {
        guard observers.isEmpty else { return }
        let app: OsmAndAppProtocol = OsmAndApp.swiftInstance()
        let distanceSelector = #selector(onLocationServicesUpdate)
        observers.append(OAAutoObserverProxy(self, withHandler: distanceSelector, andObserve: app.locationServices.updateLocationObserver))
        observers.append(OAAutoObserverProxy(self, withHandler: distanceSelector, andObserve: app.locationServices.updateHeadingObserver))
        guard updatesFromMap else { return }
        let mapViewController = mapPanel.mapViewController
        let mapSelector = #selector(onMapChanged)
        observers.append(OAAutoObserverProxy(self, withHandler: mapSelector, andObserve: mapViewController.mapObservable))
        observers.append(OAAutoObserverProxy(self, withHandler: mapSelector, andObserve: mapViewController.zoomObservable))
        observers.append(OAAutoObserverProxy(self, withHandler: mapSelector, andObserve: mapViewController.azimuthObservable))
        observers.append(OAAutoObserverProxy(self, withHandler: mapSelector, andObserve: mapViewController.elevationAngleObservable))
    }

    private func detachObservers() {
        observers.forEach { $0.detach() }
        observers.removeAll()
    }

    @objc private func onLocationServicesUpdate() {
        DispatchQueue.main.async { [weak self] in
            self?.updateDistanceAndDirection()
        }
    }

    @objc private func onMapChanged() {
        DispatchQueue.main.async { [weak self] in
            self?.scheduleUpdate()
        }
    }

    // MARK: - Deinit

    deinit {
        pendingUpdate?.cancel()
        searchToken?.cancel()
        detachObservers()
    }
}

// MARK: - OAQuickSearchTableDelegate

extension SearchPlacesOnMapViewController: OAQuickSearchTableDelegate {
    func didSelect(_ result: OASearchResult) {
        tableController?.show(onMap: result, searchType: .REGULAR, delegate: self)
    }

    func didShow(onMap result: OASearchResult) {
    }

    func closeSearch() {
    }
}
