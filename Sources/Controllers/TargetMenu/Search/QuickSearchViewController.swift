//
//  QuickSearchViewController.swift
//  OsmAnd Maps
//
//  Copyright © 2026 OsmAnd. All rights reserved.
//

import UIKit
import OsmAndShared

@objc enum QuickSearchBarAction: Int {
    case none
    case showOnMap
    case selectTarget

    static func available(searchText: String,
                          targetSearch: Bool,
                          lastSelectedWord: OASearchWord?,
                          hasShowOnMapContent: @autoclosure () -> Bool) -> QuickSearchBarAction {
        guard !searchText.isEmpty else { return .none }
        guard targetSearch else { return hasShowOnMapContent() ? .showOnMap : .none }
        guard let word = lastSelectedWord, word.result != nil else { return .none }
        let type = word.getType()
        return type == .poiType || type == .favoriteGroup ? .none : .selectTarget
    }
}

protocol QuickSearchPageContent: AnyObject {
    var pageScrollView: UIScrollView { get }
}

final class QuickSearchViewController: OASuperViewController {
    private enum Tab: Int, CaseIterable {
        case explore
        case categories
        case address

        var title: String {
            switch self {
            case .explore:
                localizedString("shared_string_explore")
            case .categories:
                localizedString("search_categories")
            case .address:
                localizedString("shared_string_address")
            }
        }
    }

    private struct SpatialSearchScope {
        let name: String
        let location: CLLocation
    }

    private struct ToolbarState: Equatable {
        let barActionTitle: String?
        let showsSave: Bool
    }

    private static let tabsVerticalInset: CGFloat = 4
    private static let chipsTopInset: CGFloat = 4
    private static let chipsSpacing: CGFloat = 8
    private static let estimatedRowHeight: CGFloat = 48
    private static let collapsibleConstraintPriority = UILayoutPriority(999)
    private static let distanceUpdateInterval: TimeInterval = 0.3
    private static let nearestCitiesLimit = 15
    private static let searchAroundDistanceThreshold: CLLocationDistance = 70000
    private static let myLocationThreshold: CLLocationDistance = 50
    private static let targetSearchTypes: [OAQuickSearchType] = [.START_POINT, .DESTINATION, .INTERMEDIATE, .HOME, .WORK]
    private static let routeTargetSearchTypes: [OAQuickSearchType] = [.START_POINT, .DESTINATION, .INTERMEDIATE]
    private static let spatialSearchRadiusStep: Float = 50

    @objc var searchNearMapCenter = false {
        didSet { applySearchNearMapCenter() }
    }
    @objc var distanceFromMyLocation: Double = 0
    @objc var searchLocation = CLLocationCoordinate2D() {
        didSet { applySearchLocation() }
    }
    @objc var searchType: OAQuickSearchType = .REGULAR {
        didSet { applySearchType() }
    }
    @objc var tabIndex = 0 {
        didSet {
            if isViewLoaded {
                applyTabIndex()
            }
        }
    }
    @objc var searchQuery = ""
    @objc var fromNavigation = false
    @objc var onCloseCallback: (() -> Void)?

    private var lastUpdate: TimeInterval = 0
    private var mapsWithoutSpatialSearchChanged = false
    private var runSearchFirstTime = true
    private var poiFilterApplied = false
    private var currentCategoryFilterParams: String?
    private var addressSearch = false
    private var needsFreshAddressResults = false
    private var citiesLoaded = false
    private var modalInput = false
    private var citySearchedRect: QuadRect?
    private var storedOriginalLocation: CLLocation?
    private var spatialSearchScope: SpatialSearchScope?
    private var useSpatialSearchLocation = false
    private var openedNearMapCenter = false

    private let chipsModel = QuickSearchChipsModel()
    private let mapPresenter = QuickSearchMapPresenter()
    private let resultsPreparer = QuickSearchResultsPreparer()
    private let searchRunner = QuickSearchRunner()

    private let searchController = UISearchController(searchResultsController: nil)
    private let headerStackView = UIStackView()
    private let tabsContainerView = UIView()
    private let tabsControl = UISegmentedControl(items: Tab.allCases.map(\.title))
    private let chipsContainerView = UIView()
    private let chipsStackView = UIStackView()
    private let chipsView = SortFilterChipsView()
    private let poiTypeChipsView = SortFilterChipsView()
    private let contentView = UIView()
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private let clearButton = UIButton(type: .system)
    private let activityIndicatorView = UIActivityIndicatorView(style: .medium)
    private let searchTransitioning = QuickSearchTransitioningDelegate()
    private var searchIconView: UIView?
    private var processedSearchText = ""
    private var pendingPresentation: (() -> Void)?
    private var toolbarState: ToolbarState?

    private var tblMove: UIPanGestureRecognizer?
    private var dismissEditingTap: UITapGestureRecognizer?

    @objc private var tableController: QuickSearchResultsTableController?
    private var pageController: UIPageViewController?
    private var addressViewController: AddressViewController?
    private var categoriesViewController: CategoriesViewController?
    private var exploreViewController: ExploreViewController?

    private var barActionType: QuickSearchBarAction = .none
    private var bottomViewVisible = false

    private var searchHelper: OAQuickSearchHelper? {
        searchRunner.searchHelper
    }

    private var searchUICore: OASearchUICore? {
        searchRunner.searchUICore
    }

    private var searchText: String {
        searchController.searchBar.text ?? ""
    }

    private var isTargetSearchType: Bool {
        Self.targetSearchTypes.contains(searchType)
    }

    private var selectedTab: Tab? {
        Tab(rawValue: tabsControl.selectedSegmentIndex)
    }

    private var tabsVisible: Bool {
        pageController?.parent != nil
    }

    private var showsChips: Bool {
        !tabsVisible && !modalInput
    }

    private var lastSelectedWord: OASearchWord? {
        searchUICore?.getPhrase()?.getLastSelectedWord()
    }

    private var showsFiltersChip: Bool {
        barActionType == .showOnMap && lastSelectedWord?.getType() == .poiType
    }

    private var selectedSearchAroundOption: QuickSearchChipsModel.SearchAroundOption {
        if useSpatialSearchLocation, spatialSearchScope != nil {
            return .spatialLocation
        }
        return searchNearMapCenter ? .mapCenter : .myLocation
    }

    private var isMapCenterSearchAroundAvailable: Bool {
        guard let distance = QuickSearchChipsModel.mapCenterDistanceFromMyLocation else { return false }
        return openedNearMapCenter || distance >= Self.searchAroundDistanceThreshold
    }

    private var showsSearchAroundChip: Bool {
        spatialSearchScope != nil || isMapCenterSearchAroundAvailable
    }

    private var isNearestPoiSearch: Bool {
        QuickSearchChipsModel.isNearestPoiSearch(lastSelectedWord)
    }

    override var preferredStatusBarStyle: UIStatusBarStyle {
        .default
    }

    @objc init() {
        super.init(nibName: nil, bundle: nil)
        mapPresenter.delegate = self
        searchTransitioning.onOutsideTouch = { [weak self] in
            self?.dismissSearch(animated: false)
        }
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    @objc static func isMapCenterAtMyLocation(_ mapCenter: CLLocation) -> Bool {
        guard let myLocation = OsmAndApp.swiftInstance().locationServices?.lastKnownLocation else { return false }
        if OAMapViewTrackingUtilities.instance()?.isMapLinkedToLocation() == true {
            return true
        }
        return myLocation.distance(from: mapCenter) < myLocationThreshold
    }

    private static func setLocation(_ location: CLLocation, of result: OASearchResult?) {
        guard let result else { return }
        result.location = location
        result.sharedResult?.location = KLatLon(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude)
    }

    private static func isShownOnMap(_ result: OASearchResult) -> Bool {
        result.object is OAPOI || result.object is OAAddress
    }

    private static func objectTypes(_ types: [EOAObjectType]) -> [OAObjectType] {
        types.map { OAObjectType.withType($0) }
    }

    private static func roundedSpatialSearchRadius(_ radius: Int32) -> Float {
        let metricSystem: EOAMetricsConstant = OAAppSettings.sharedManager().metricSystem.get()
        if metricSystem == .KILOMETERS_AND_METERS {
            return Float(radius)
        }
        let nauticalMiles = metricSystem == .NAUTICAL_MILES_AND_METERS || metricSystem == .NAUTICAL_MILES_AND_FEET
        let mainUnitInMeters = Float(nauticalMiles ? METERS_IN_ONE_NAUTICALMILE : METERS_IN_ONE_MILE)
        let mainUnits = (Float(radius) / mainUnitInMeters / spatialSearchRadiusStep).rounded() * spatialSearchRadiusStep
        return max(spatialSearchRadiusStep, mainUnits) * mainUnitInMeters
    }

    override func loadView() {
        view = UIView()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .viewBg
        setupNavigationItem()
        setupSearchController()
        setupHeader()
        setupContent()
        setupGestureRecognizers()
        setupTableController()
        setupPageController()
        applyTabIndex()
        setupSearch()
        updateHint()

        showSearchIcon()
        showTabs()
    }

    override func viewWillAppear(_ animated: Bool) {
        searchRunner.paused = false
        setupView()
        registerForKeyboardNotifications()
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(false, animated: animated)
        restoreSearchResults()
        chipsModel.resetChipsState()
        toolbarState = nil
        updateHeader()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        updatePageSafeAreaInsets()
        updateChipsHeaderSize()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        showSearchIcon()
        focusSearchField()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        searchRunner.paused = true
        searchRunner.interruptedSearch = resultsPreparer.searching
        resultsPreparer.searching = false
        resultsPreparer.cancel()
        unregisterKeyboardNotifications()
        if let navigationController, let topViewController = navigationController.topViewController, topViewController !== self {
            navigationController.setToolbarHidden(true, animated: animated)
            if !topViewController.isNavbarVisible() {
                navigationController.setNavigationBarHidden(true, animated: animated)
            }
        }
        OARootViewController.instance().keyCommandUpdateObserver.handleObservedEvent(from: nil, withKey: kCommandSearchScreenClose)
    }

    override func registerObservers() {
        let locationServices = OsmAndApp.swiftInstance().locationServices
        _ = addObserver(OAAutoObserverProxy(self, withHandler: #selector(updateDistanceAndDirection), andObserve: locationServices?.updateLocationObserver))
        _ = addObserver(OAAutoObserverProxy(self, withHandler: #selector(updateDistanceAndDirection), andObserve: locationServices?.updateHeadingObserver))
        _ = addObserver(OAAutoObserverProxy(self, withHandler: #selector(onMapsWithoutSpatialSearchChanged), andObserve: OAQuickSearchHelper.instance().mapsWithoutSpatialSearchChangedObservable))
    }

    @objc private func onMapsWithoutSpatialSearchChanged() {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isViewLoaded else { return }
            if self.searchRunner.paused {
                self.mapsWithoutSpatialSearchChanged = true
            } else {
                self.rerunSearchForUpdatedMaps()
            }
        }
    }

    private func rerunSearchForUpdatedMaps() {
        mapsWithoutSpatialSearchChanged = false
        guard !searchQuery.isEmpty else { return }
        if searchHelper?.updateSearchEngine(searchUICore?.getSearchSettings()?.getOriginalLocation()) == true {
            searchRunner.resetRadiusLevel(searchUICore?.getSearchSettings())
        }
        runCoreSearch(searchQuery, updateResult: true, searchMore: false, preserveSelectedPoiTypeNames: true)
    }

    override func isNavbarVisible() -> Bool {
        true
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        view.layoutIfNeeded()
    }

    @objc func makeNavigationController() -> UINavigationController {
        openedNearMapCenter = searchNearMapCenter
        let navigationController = UINavigationController(rootViewController: self)
        let viewControllersToRestore = mapPresenter.takeViewControllersToRestore()
        if !viewControllersToRestore.isEmpty {
            navigationController.setViewControllers([self] + viewControllersToRestore, animated: false)
        }
        navigationController.modalPresentationStyle = .custom
        navigationController.transitioningDelegate = searchTransitioning
        navigationController.modalPresentationCapturesStatusBarAppearance = true
        return navigationController
    }

    @objc(dismissSearchAnimated:completion:) func dismissSearch(animated: Bool, completion: (() -> Void)? = nil) {
        guard let presentingViewController = (navigationController ?? self).presentingViewController else {
            completion?()
            return
        }
        presentingViewController.dismiss(animated: animated, completion: completion)
    }

    @objc func setupBarActionView(_ type: QuickSearchBarAction) {
        barActionType = type
        updateHeader()
    }

    @objc func showToolbar() {
        showToolbar(nil)
    }

    @objc func showToolbar(_ filter: OAPOIUIFilter?) {
        showToolbar(filter, clearsPoiFiltersOnClose: false)
    }

    @objc func showToolbar(_ filter: OAPOIUIFilter?, clearsPoiFiltersOnClose: Bool) {
        mapPresenter.showToolbar(filter, restoresSearch: false, clearsPoiFiltersOnClose: clearsPoiFiltersOnClose)
    }

    @objc func closeQuickSearch() {
        resetSearch()
    }

    private func setupGestureRecognizers() {
        let dismissEditingTap = UITapGestureRecognizer(target: self, action: #selector(dismissTextEditing))
        dismissEditingTap.cancelsTouchesInView = false
        dismissEditingTap.delegate = self
        view.addGestureRecognizer(dismissEditingTap)
        self.dismissEditingTap = dismissEditingTap

        let tblMove = UIPanGestureRecognizer(target: self, action: #selector(moveGestureDetected))
        tblMove.delegate = self
        self.tblMove = tblMove
    }

    private func setupTableController() {
        let tableController = QuickSearchResultsTableController(tableView: tableView)
        tableController.delegate = self
        tableController.searchType = searchType
        if searchNearMapCenter {
            tableController.setMapCenter(searchLocation)
        } else {
            tableController.resetMapCenterSearch()
        }
        self.tableController = tableController
    }

    private func setupPageController() {
        let addressViewController = AddressViewController()
        addressViewController.delegate = self
        addressViewController.searchLocation = searchLocation
        addressViewController.searchNearMapCenter = searchNearMapCenter
        self.addressViewController = addressViewController

        let categoriesViewController = CategoriesViewController()
        categoriesViewController.delegate = self
        self.categoriesViewController = categoriesViewController

        let exploreViewController = ExploreViewController()
        exploreViewController.delegate = self
        exploreViewController.searchLocation = searchLocation
        exploreViewController.searchNearMapCenter = searchNearMapCenter
        self.exploreViewController = exploreViewController

        let pageController = UIPageViewController(transitionStyle: .scroll, navigationOrientation: .horizontal)
        pageController.dataSource = self
        pageController.delegate = self
        self.pageController = pageController
        pageController.setViewControllers([exploreViewController], direction: .forward, animated: false)
    }

    private func restoreSearchResults() {
        if let resultCollection = searchRunner.currentResultCollection() {
            updateSearchResult(resultCollection, append: false)
            if !searchRunner.interruptedSearch && !tabsVisible && isResultEmpty() {
                addEmptyResult()
            } else if searchRunner.interruptedSearch || isSearchMoreAvailable(searchUICore?.getPhrase()) {
                addMoreButton()
            }
        }
        if !searchQuery.isEmpty {
            updateTextField(searchQuery)
        }
        if mapsWithoutSpatialSearchChanged {
            rerunSearchForUpdatedMaps()
        }
    }

    private func setupNavigationItem() {
        navigationItem.title = localizedString("shared_string_search")
        navigationItem.largeTitleDisplayMode = .never
        let backButton: UIBarButtonItem
        if #available(iOS 26.0, *) {
            backButton = UIBarButtonItem(image: UIImage(systemName: "chevron.backward"),
                                         style: .plain,
                                         target: self,
                                         action: #selector(onBackButtonPressed))
        } else {
            backButton = UIBarButtonItem(image: UIImage.icNavbarChevron.imageFlippedForRightToLeftLayoutDirection(),
                                         style: .plain,
                                         target: self,
                                         action: #selector(onBackButtonPressed))
            backButton.tintColor = .iconColorActive
        }
        backButton.accessibilityLabel = localizedString("shared_string_back")
        navigationItem.leftBarButtonItem = backButton

        let appearance = UINavigationBarAppearance()
        if #unavailable(iOS 26) {
            appearance.configureWithOpaqueBackground()
            appearance.backgroundColor = .viewBg
        }
        appearance.shadowColor = nil
        appearance.titleTextAttributes = [.foregroundColor: UIColor.textColorPrimary]
        navigationItem.standardAppearance = appearance
        navigationItem.scrollEdgeAppearance = appearance
        navigationItem.compactAppearance = appearance
        navigationItem.compactScrollEdgeAppearance = appearance
    }

    private func setupSearchController() {
        searchController.delegate = self
        searchController.searchResultsUpdater = self
        searchController.obscuresBackgroundDuringPresentation = false
        searchController.hidesNavigationBarDuringPresentation = true

        let searchBar = searchController.searchBar
        searchBar.delegate = self
        searchBar.autocorrectionType = .no
        searchBar.spellCheckingType = .no
        searchBar.tintColor = .iconColorActive

        var clearConfiguration = UIButton.Configuration.plain()
        clearConfiguration.image = UIImage(systemName: "xmark.circle.fill")
        clearConfiguration.baseForegroundColor = .iconColorSecondary
        clearConfiguration.contentInsets = .zero
        clearButton.configuration = clearConfiguration
        clearButton.sizeToFit()
        clearButton.accessibilityLabel = localizedString("shared_string_clear")
        clearButton.addTarget(self, action: #selector(onClearButtonPressed), for: .touchUpInside)

        let searchTextField = searchBar.searchTextField
        searchTextField.clearButtonMode = .never
        searchTextField.rightView = clearButton
        searchTextField.rightViewMode = .never

        navigationItem.searchController = searchController
        navigationItem.hidesSearchBarWhenScrolling = false
        if #available(iOS 26.0, *) {
            navigationItem.searchBarPlacementAllowsToolbarIntegration = false
            navigationItem.preferredSearchBarPlacement = .stacked
        }
        definesPresentationContext = true
    }

    private func setupHeader() {
        tabsControl.setTitleTextAttributes([.font: UIFont.scaledSystemFont(ofSize: 14)], for: .normal)
        tabsControl.setTitleTextAttributes([.font: UIFont.scaledSystemFont(ofSize: 14)], for: .selected)
        tabsControl.addTarget(self, action: #selector(tabChanged(_:)), for: .valueChanged)
        tabsControl.translatesAutoresizingMaskIntoConstraints = false
        tabsContainerView.preservesSuperviewLayoutMargins = true
        if #unavailable(iOS 26) {
            tabsContainerView.backgroundColor = .viewBg
        }
        tabsContainerView.addSubview(tabsControl)

        chipsModel.delegate = self
        chipsModel.attach(chipsView: chipsView, poiTypeChipsView: poiTypeChipsView)
        poiTypeChipsView.isHidden = true
        chipsStackView.axis = .vertical
        chipsStackView.spacing = Self.chipsSpacing
        chipsStackView.translatesAutoresizingMaskIntoConstraints = false
        chipsStackView.addArrangedSubview(chipsView)
        chipsStackView.addArrangedSubview(poiTypeChipsView)
        chipsContainerView.preservesSuperviewLayoutMargins = true
        chipsContainerView.addSubview(chipsStackView)

        headerStackView.axis = .vertical
        headerStackView.preservesSuperviewLayoutMargins = true
        headerStackView.translatesAutoresizingMaskIntoConstraints = false
        headerStackView.addArrangedSubview(tabsContainerView)
        view.addSubview(headerStackView)

        let tabsBottom = tabsControl.bottomAnchor.constraint(equalTo: tabsContainerView.bottomAnchor, constant: -Self.tabsVerticalInset)
        tabsBottom.priority = Self.collapsibleConstraintPriority
        NSLayoutConstraint.activate([
            headerStackView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            headerStackView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            headerStackView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tabsControl.topAnchor.constraint(equalTo: tabsContainerView.topAnchor, constant: Self.tabsVerticalInset),
            tabsControl.leadingAnchor.constraint(equalTo: tabsContainerView.layoutMarginsGuide.leadingAnchor),
            tabsControl.trailingAnchor.constraint(equalTo: tabsContainerView.layoutMarginsGuide.trailingAnchor),
            tabsBottom,
            chipsStackView.topAnchor.constraint(equalTo: chipsContainerView.topAnchor, constant: Self.chipsTopInset),
            chipsStackView.leadingAnchor.constraint(equalTo: chipsContainerView.layoutMarginsGuide.leadingAnchor),
            chipsStackView.trailingAnchor.constraint(equalTo: chipsContainerView.layoutMarginsGuide.trailingAnchor),
            chipsStackView.bottomAnchor.constraint(equalTo: chipsContainerView.bottomAnchor)
        ])
    }

    private func setupContent() {
        contentView.translatesAutoresizingMaskIntoConstraints = false
        view.insertSubview(contentView, belowSubview: headerStackView)
        NSLayoutConstraint.activate([
            contentView.topAnchor.constraint(equalTo: view.topAnchor),
            contentView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            contentView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            contentView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        tableView.backgroundColor = .viewBg
        tableView.separatorColor = SeparatorAppearance.color
        tableView.tintColor = .iconColorActive
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = Self.estimatedRowHeight
        tableView.sectionHeaderTopPadding = 0
        tableView.estimatedSectionHeaderHeight = 0
        tableView.estimatedSectionFooterHeight = 0
        tableView.alwaysBounceVertical = true
        tableView.isHidden = true
        tableView.frame = contentView.bounds
        tableView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        contentView.addSubview(tableView)
    }

    private func setupSearch() {
        let appSettings = OAAppSettings.sharedManager()
        let locale = appSettings.settingPrefMapLanguage.get()
        let transliterate = appSettings.settingMapLanguageTranslit.get()
        searchRunner.delegate = self
        searchRunner.attach(OAQuickSearchHelper.instance())

        stopAddressSearch()
        searchRunner.setResultCollection(nil)
        if searchQuery.isEmpty {
            searchUICore?.resetPhrase()
        }

        let settings = searchUICore?.getSearchSettings()?
            .setOriginalLocation(CLLocation(latitude: searchLocation.latitude, longitude: searchLocation.longitude))?
            .setLang(locale, transliterateIfMissing: transliterate)?
            .setSortType(chipsModel.selectedSortOption.sortType)
        searchUICore?.update(settings)
        searchRunner.observeSearchCore()
    }

    private func setupView() {
        let appSettings = OAAppSettings.sharedManager()
        let locale = appSettings.settingPrefMapLanguage.get()
        let transliterate = appSettings.settingMapLanguageTranslit.get()
        let settings = searchUICore?.getSearchSettings()?.setLang(locale, transliterateIfMissing: transliterate)
        searchUICore?.update(settings)
    }

    private func applySearchNearMapCenter() {
        guard isViewLoaded else { return }
        if searchNearMapCenter {
            exploreViewController?.searchLocation = searchLocation
            exploreViewController?.searchNearMapCenter = true
            addressViewController?.searchLocation = searchLocation
            addressViewController?.searchNearMapCenter = true
        } else {
            exploreViewController?.searchNearMapCenter = false
            addressViewController?.searchNearMapCenter = false
        }
        updateResultsMapCenter(searchRunner.currentResultCollection())
        updateChips()
    }

    private func updateResultsMapCenter(_ resultCollection: OASearchResultCollection?) {
        guard !useSpatialSearchLocation, let tableController else { return }
        let useMapCenter = searchNearMapCenter && isFoundFromSearchLocation(resultCollection)
        let changed = tableController.searchNearMapCenter != useMapCenter
        if useMapCenter {
            tableController.setMapCenter(searchLocation)
        } else {
            tableController.resetMapCenterSearch()
        }
        if changed {
            tableController.updateDistanceAndDirection()
        }
    }

    private func isFoundFromSearchLocation(_ resultCollection: OASearchResultCollection?) -> Bool {
        guard let phrase = resultCollection?.phrase else { return true }
        let foundFrom = phrase.getSettings()?.getOriginalLocation()?.coordinate
        let current = searchUICore?.getSearchSettings()?.getOriginalLocation()?.coordinate
        return foundFrom?.latitude == current?.latitude && foundFrom?.longitude == current?.longitude
    }

    private func applySearchLocation() {
        exploreViewController?.searchLocation = searchLocation
        let settings = searchUICore?.getSearchSettings()?
            .setOriginalLocation(CLLocation(latitude: searchLocation.latitude, longitude: searchLocation.longitude))
        searchUICore?.update(settings)
    }

    private func applySearchType() {
        tableController?.searchType = searchType
        updateBarActionView()
    }

    private func applyTabIndex() {
        tabsControl.selectedSegmentIndex = tabIndex
        tabChanged(nil)
    }

    private func updateTabsVisibility(_ show: Bool) {
        if show && !tabsVisible {
            showTabs()
        } else if !show && tabsVisible {
            hideTabs()
        }
        updateBarActionView()
    }

    private func showTabs() {
        guard let pageController else { return }
        addChild(pageController)
        pageController.view.frame = contentView.bounds
        pageController.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        contentView.addSubview(pageController.view)
        tableView.isHidden = true
        pageController.didMove(toParent: self)
        updateHeader()
        updateContentScrollView()
    }

    private func hideTabs() {
        tableView.isHidden = false
        pageController?.willMove(toParent: nil)
        pageController?.view.removeFromSuperview()
        pageController?.removeFromParent()
        updateHeader()
        updateContentScrollView()
    }

    private func updatePageSafeAreaInsets() {
        guard let pageController else { return }
        let topInset = headerStackView.bounds.height
        guard pageController.additionalSafeAreaInsets.top != topInset else { return }
        pageController.additionalSafeAreaInsets.top = topInset
    }

    private func updateContentScrollView() {
        let scrollView: UIScrollView
        if tabsVisible {
            guard let page = pageController?.viewControllers?.first as? QuickSearchPageContent else { return }
            scrollView = page.pageScrollView
        } else {
            scrollView = tableView
        }
        setContentScrollView(scrollView, for: .top)
        if #available(iOS 26.0, *) {
            let interaction = tabsContainerView.interactions.compactMap { $0 as? UIScrollEdgeElementContainerInteraction }.first ?? UIScrollEdgeElementContainerInteraction()
            interaction.scrollView = scrollView
            interaction.edge = .top
            if interaction.view == nil {
                tabsContainerView.addInteraction(interaction)
            }
        }
    }

    @objc private func tabChanged(_ sender: Any?) {
        moveGestureDetected()
        if let pageController, let exploreViewController, let categoriesViewController, let addressViewController {
            let completion: (Bool) -> Void = { [weak self] _ in
                self?.updateContentScrollView()
            }
            switch selectedTab {
            case .explore:
                pageController.setViewControllers([exploreViewController], direction: .reverse, animated: true, completion: completion)
            case .categories:
                searchHelper?.refreshCustomPoiFilters()
                let direction: UIPageViewController.NavigationDirection = pageController.viewControllers?.first === exploreViewController ? .forward : .reverse
                pageController.setViewControllers([categoriesViewController], direction: direction, animated: true, completion: completion)
            case .address:
                pageController.setViewControllers([addressViewController], direction: .forward, animated: true, completion: completion)
            case nil:
                break
            }
        }
        processTabChange()
    }

    private func processTabChange() {
        addressSearch = selectedTab == .address
        updateHint()
        if !(addressSearch && !citiesLoaded) {
            restoreSearch()
        }
    }

    @objc private func onBackButtonPressed() {
        if addressSearch && !tabsVisible && !searchText.isEmpty {
            clearLastWord()
            return
        }
        guard modalInput else {
            dismissSearch(animated: true, completion: onCloseCallback)
            return
        }
        restoreInputLayout()
        resetSearch()
        if addressSearch && tabsVisible {
            reloadCities()
        }
    }

    @objc private func onClearButtonPressed() {
        clearLastWord()
    }

    @objc private func onBarActionButtonPressed() {
        guard barActionType == .selectTarget || barActionType == .showOnMap,
              let searchPhrase = searchUICore?.getPhrase() else { return }

        if searchPhrase.isNoSelectedType() || searchPhrase.isLastWord(.poiType) {
            var filter: OAPOIUIFilter?
            let lastSelectedObject = searchPhrase.getLastSelectedWord()?.result?.object
            if searchPhrase.isNoSelectedType() {
                if let unselectedPoiType = searchUICore?.getUnselectedPoiType() {
                    filter = OAPOIUIFilter(basePoiType: unselectedPoiType, idSuffix: "")
                    if let customName = searchUICore?.getCustomNameFilter(), !customName.isEmpty {
                        filter?.filterByName = customName
                    }
                } else {
                    filter = OAPOIFiltersHelper.sharedInstance().getSearchByNamePOIFilter()
                    if let searchWord = searchPhrase.getUnknownWordToSearch(), !searchWord.isEmpty {
                        filter?.filterByName = searchWord
                        filter?.clearCurrentResults()
                    }
                }
            } else if let abstractPoiType = lastSelectedObject as? OAPOIBaseType {
                filter = OAPOIUIFilter(basePoiType: abstractPoiType, idSuffix: "")
                if let unknownWord = searchPhrase.getFirstUnknownSearchWord(), !unknownWord.isEmpty {
                    filter?.filterByName = unknownWord
                }
            } else if let topIndexFilter = lastSelectedObject as? OATopIndexFilter {
                guard let topIndexPoiFilter = createPOIUIFilter(with: topIndexFilter) else { return }
                topIndexPoiFilter.filterByName = topIndexFilter.getValue()
                topIndexPoiFilter.filterByKey = topIndexFilter.getTag()
                filter = topIndexPoiFilter
            } else {
                filter = lastSelectedObject as? OAPOIUIFilter
            }
            mapPresenter.showOnMap(filter: filter, spatialResults: spatialResultsOnMap())
            moveMapToSearchLocation()
        } else if searchPhrase.isLastWord(.favoriteGroup) {
            guard let group = searchPhrase.getLastSelectedWord()?.result?.object as? OAFavoriteGroup else { return }
            let points = OAFavoritesHelperBridge.shared().favoritePoints(forGroupName: group.name)
            guard !points.isEmpty else { return }
            mapPresenter.dismissSearchAndDisplayArea(points.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) },
                                                     maxZoom: Float(PREFERRED_FAVORITE_ZOOM))
        } else if let word = searchPhrase.getLastSelectedWord(), word.getLocation() != nil {
            tableController?.show(onMap: word.result, searchType: searchType, delegate: self)
        }
    }

    private func openFilters() {
        guard barActionType == .showOnMap,
              let searchPhrase = searchUICore?.getPhrase(),
              searchPhrase.isLastWord(.poiType) else { return }

        let filterByName = searchPhrase.getUnknownSearchPhrase()?.trimmingCharacters(in: .whitespacesAndNewlines)
        let object = searchPhrase.getLastSelectedWord()?.result?.object
        if let model = object as? OAPOIUIFilter {
            if !model.savedFilterByName.isEmpty {
                model.filterByName = model.savedFilterByName
            }
            showFilterScreen(model, filterByName: filterByName)
        } else if let abstractPoiType = object as? OAPOIBaseType {
            guard let custom = OAPOIFiltersHelper.sharedInstance().getFilterById(STD_PREFIX + abstractPoiType.name) else { return }
            custom.clear()
            custom.updateTypes(toAccept: abstractPoiType)
            showFilterScreen(custom, filterByName: filterByName)
        } else if let topIndexFilter = object as? OATopIndexFilter {
            guard let custom = createPOIUIFilter(with: topIndexFilter) else { return }
            custom.filterByKey = ""
            custom.filterByName = ""
            showFilterScreen(custom, filterByName: filterByName)
        }
    }

    private func clearFilters() {
        guard let filter = lastSelectedWord?.result?.object as? OAPOIUIFilter else { return }
        filter.removeUnsavedFilterByName()
        setBottomViewVisible(false)
        replaceQuery(with: filter, nameFilter: "")
    }

    @objc private func onSaveFilterButtonPressed() {
        guard let customFilter = OAPOIFiltersHelper.sharedInstance().getCustomPOIFilter() else { return }
        presentOverSearch(createSaveFilterDialog(customFilter, customSaveAction: false))
    }

    private func searchNearMyLocation() {
        guard let myLocation = OsmAndApp.swiftInstance().locationServices?.lastKnownLocation else { return }
        useSpatialSearchLocation = false
        searchLocation = myLocation.coordinate
        distanceFromMyLocation = 0
        searchNearMapCenter = false
        searchAroundLocationChanged(myLocation)
    }

    private func searchNearMapCenterLocation() {
        guard let mapCenter = OARootViewController.instance()?.mapPanel?.mapViewController.getMapLocation() else { return }
        if let myLocation = OsmAndApp.swiftInstance().locationServices?.lastKnownLocation {
            distanceFromMyLocation = myLocation.distance(from: mapCenter)
        }
        useSpatialSearchLocation = false
        searchLocation = mapCenter.coordinate
        searchNearMapCenter = true
        searchAroundLocationChanged(mapCenter)
    }

    private func searchNearSpatialLocation() {
        guard selectedSearchAroundOption != .spatialLocation, let spatialSearchScope else { return }
        useSpatialSearchLocation = true
        applySpatialSearchLocation(spatialSearchScope.location)
        searchAroundLocationChanged(spatialSearchScope.location)
    }

    private func searchAroundLocationChanged(_ location: CLLocation) {
        if let word = lastSelectedWord, word.getType() == .poiType {
            Self.setLocation(location, of: word.result)
        }
        if addressSearch && tabsVisible {
            reloadCities()
        }
        if !searchQuery.isEmpty {
            runSearch()
        }
    }

    private func applySpatialSearchLocation(_ location: CLLocation) {
        tableController?.setMapCenter(location.coordinate)
        searchUICore?.update(searchUICore?.getSearchSettings()?.setOriginalLocation(location)?.setSearchBBox31(nil))
        updateChips()
    }

    private func resetSpatialSearchScope() {
        let wasUsingSpatialSearchLocation = useSpatialSearchLocation
        spatialSearchScope = nil
        useSpatialSearchLocation = false
        guard wasUsingSpatialSearchLocation else { return }
        restoreDefaultSearchLocation()
    }

    private func restoreDefaultSearchLocation() {
        if let mapCenter = OARootViewController.instance()?.mapPanel?.mapViewController.getMapLocation(),
           !Self.isMapCenterAtMyLocation(mapCenter) {
            updateSearchAroundLocation(mapCenter, nearMapCenter: true)
        } else if let myLocation = OsmAndApp.swiftInstance().locationServices?.lastKnownLocation {
            updateSearchAroundLocation(myLocation, nearMapCenter: false)
        } else {
            updateSearchAroundLocation(CLLocation(latitude: searchLocation.latitude, longitude: searchLocation.longitude), nearMapCenter: searchNearMapCenter)
        }
    }

    private func updateSearchAroundLocationAfterMapReturn() {
        guard !useSpatialSearchLocation,
              let mapCenter = OARootViewController.instance()?.mapPanel?.mapViewController.getMapLocation() else { return }
        let nearMapCenter = !Self.isMapCenterAtMyLocation(mapCenter)
        guard let location = nearMapCenter ? mapCenter : OsmAndApp.swiftInstance().locationServices?.lastKnownLocation else { return }
        updateSearchAroundLocation(location, nearMapCenter: nearMapCenter)
    }

    private func updateSearchAroundLocation(_ location: CLLocation, nearMapCenter: Bool) {
        searchLocation = location.coordinate
        searchNearMapCenter = nearMapCenter
        if let word = lastSelectedWord, word.getType() == .poiType {
            Self.setLocation(location, of: word.result)
        }
    }

    private func completeSpatialCategoryQuery(with searchResult: OASearchResult) {
        if let reference = searchResult.spatialCategoryReference,
           let referenceName = searchResult.spatialCategoryReferenceName,
           let latLon = reference.getLocation() {
            let location = CLLocation(latitude: latLon.latitude, longitude: latLon.longitude)
            spatialSearchScope = SpatialSearchScope(name: referenceName, location: location)
            useSpatialSearchLocation = true
            Self.setLocation(location, of: searchResult)
            applySpatialSearchLocation(location)
        }
        completeQuery(with: searchResult)
    }

    private func appliedFiltersCount() -> Int {
        guard let filter = lastSelectedWord?.result?.object as? OAPOIUIFilter else { return 0 }
        var params = filter.filterByName.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !params.isEmpty else { return 0 }
        for savedParam in filter.savedFilterByName.split(whereSeparator: \.isWhitespace) {
            if let index = params.firstIndex(of: String(savedParam)) {
                params.remove(at: index)
            }
        }
        let openingHoursParams = ["shared_string_is_open", "shared_string_is_open_24_7"].map {
            localizedString($0).replacingOccurrences(of: " ", with: "_").lowercased()
        }
        var count = 0
        var hasNameFilter = false
        for param in params {
            let key = param.replacingOccurrences(of: "_", with: ":").lowercased()
            if filter.hasPoiAdditional(param) || filter.hasPoiAdditional(key) || openingHoursParams.contains(param) {
                count += 1
            } else {
                hasNameFilter = true
            }
        }
        return hasNameFilter ? count + 1 : count
    }

    private func searchTextChanged() {
        let newQueryText = searchText
        processedSearchText = newQueryText
        hidePoi()
        hideToolbar()
        updateHint()

        let textEmpty = newQueryText.isEmpty
        searchController.searchBar.searchTextField.rightViewMode = textEmpty ? .never : .always
        if textEmpty {
            bottomViewVisible = false
        }
        showSearchIcon()
        if textEmpty && addressSearch {
            startAddressSearch()
        }
        if textEmpty && poiFilterApplied {
            poiFilterApplied = false
            reloadCategories()
        }
        if searchQuery.localizedCaseInsensitiveCompare(newQueryText) != .orderedSame {
            if addressSearch, let selectedAddress = searchUICore?.getPhrase()?.getText(false),
               !newQueryText.utf16.starts(with: selectedAddress.utf16) {
                needsFreshAddressResults = true
            }
            resetSpatialSearchScope()
            resetAppliedPoiFilter()
            currentCategoryFilterParams = nil
            resultsPreparer.cancel()
            searchQuery = newQueryText
            if searchQuery.isEmpty {
                if addressSearch && needsFreshAddressResults {
                    searchRunner.invalidateRequest()
                    searchRunner.setResultCollection(nil)
                    updateData([], append: false)
                }
                restoreInputLayout()
                resetResultPoiTypes()
                searchUICore?.resetPhrase()
                searchUICore?.cancelSearch(false)
            } else {
                runSearch()
            }
        } else if runSearchFirstTime {
            runSearchFirstTime = false
            runSearch()
        }

        updateTabsVisibility(textEmpty)
    }

    private func resetAppliedPoiFilter() {
        guard let params = currentCategoryFilterParams,
              !params.trimmingCharacters(in: .whitespaces).isEmpty,
              let filter = lastSelectedWord?.result?.object as? OAPOIUIFilter else { return }
        filter.removeUnsavedFilterByName()
    }

    private func showFilterScreen(_ filter: OAPOIUIFilter, filterByName: String?) {
        guard let filterViewController = OAPOIFilterViewController(filter: filter, filterByName: filterByName) else { return }
        filterViewController.delegate = self
        if (navigationController?.presentationController as? QuickSearchPresentationController)?.isSidePanel == true {
            navigationController?.pushViewController(filterViewController, animated: true)
            return
        }
        let navigationController = UINavigationController(rootViewController: filterViewController)
        navigationController.modalPresentationStyle = .pageSheet
        navigationController.presentationController?.delegate = filterViewController
        presentOverSearch(navigationController)
    }

    private func spatialResultsOnMap() -> [OASearchResult]? {
        guard let resultCollection = searchRunner.currentResultCollection(), resultCollection.isSkipSorting() else { return nil }
        let results = resultsPreparer.preparingResults
            ? resultsPreparer.visibleResults(resultCollection.getVisibleSpatialSearchResults() ?? [])
            : resultsPreparer.visibleResults()
        return results.filter(Self.isShownOnMap)
    }

    private func hasShowOnMapContent() -> Bool {
        guard let phrase = searchUICore?.getPhrase(), phrase.isNoSelectedType() || phrase.isLastWord(.poiType) else { return true }
        return resultsPreparer.visibleResults().contains(where: Self.isShownOnMap)
    }

    private func moveMapToSearchLocation() {
        let location: CLLocationCoordinate2D
        if useSpatialSearchLocation, let spatialSearchScope {
            location = spatialSearchScope.location.coordinate
        } else if !searchNearMapCenter, let myLocation = OsmAndApp.swiftInstance().locationServices?.lastKnownLocation {
            location = myLocation.coordinate
        } else {
            return
        }
        let position = Point31(x: KMapUtils.shared.get31TileNumberX(longitude: location.longitude),
                               y: KMapUtils.shared.get31TileNumberY(latitude: location.latitude))
        OARootViewController.instance().mapPanel.mapViewController.go(toPosition: position, animated: true)
    }

    @objc func hideToolbar() {
        mapPresenter.hideToolbar()
    }

    private func resetSearch() {
        updateTextField("")
    }

    private func updateBarActionView() {
        setupBarActionView(.available(searchText: searchText,
                                      targetSearch: isTargetSearchType,
                                      lastSelectedWord: lastSelectedWord,
                                      hasShowOnMapContent: hasShowOnMapContent()))
    }

    private func setBottomViewVisible(_ visible: Bool) {
        bottomViewVisible = visible
        updateHeader()
    }

    private func updateHeader() {
        guard isViewLoaded else { return }
        let tabsHidden = !tabsVisible
        if tabsContainerView.isHidden != tabsHidden {
            tabsContainerView.isHidden = tabsHidden
        }
        updateChips()
        updateBottomToolbar(animated: view.window != nil)
    }

    private func updateChips() {
        guard isViewLoaded else { return }
        guard showsChips else {
            if tableView.tableHeaderView != nil {
                tableView.tableHeaderView = nil
            }
            return
        }
        let showsFilters = showsFiltersChip
        let filtersCount = showsFilters ? appliedFiltersCount() : 0
        let state = QuickSearchChipsModel.ChipsState(sortOption: chipsModel.selectedSortOption,
                                                     nearestSortOnly: isNearestPoiSearch,
                                                     searchAroundOption: selectedSearchAroundOption,
                                                     showsSearchAround: showsSearchAroundChip,
                                                     showsMapCenterOption: isMapCenterSearchAroundAvailable,
                                                     spatialScopeName: spatialSearchScope?.name,
                                                     showsFilters: showsFilters,
                                                     appliedFiltersCount: filtersCount,
                                                     filtersApplied: showsFilters && (filtersCount > 0 || bottomViewVisible))
        chipsModel.update(state)
        updatePoiTypeChips()
        updateChipsHeaderSize()
    }

    private func updateChipsHeaderSize() {
        guard showsChips else { return }
        let width = tableView.bounds.width
        guard width > 0 else { return }
        let height = chipsContainerView.systemLayoutSizeFitting(CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
                                                                withHorizontalFittingPriority: .required,
                                                                verticalFittingPriority: .fittingSizeLevel).height
        guard tableView.tableHeaderView !== chipsContainerView
                || chipsContainerView.frame.width != width
                || abs(chipsContainerView.frame.height - height) > 0.5 else { return }
        chipsContainerView.frame = CGRect(x: 0, y: 0, width: width, height: height)
        tableView.tableHeaderView = chipsContainerView
    }

    private func updatePoiTypeChips() {
        let state = QuickSearchChipsModel.PoiTypeChipsState(names: resultsPreparer.resultPoiTypeNames,
                                                            selectedNames: resultsPreparer.selectedPoiTypeNames,
                                                            isEnabled: !resultsPreparer.searching)
        let poiTypeChipsHidden = state.names.isEmpty
        if poiTypeChipsView.isHidden != poiTypeChipsHidden {
            poiTypeChipsView.isHidden = poiTypeChipsHidden
        }
        chipsModel.update(state)
    }

    private func updateBottomToolbar(animated: Bool) {
        guard let navigationController, navigationController.topViewController === self else { return }
        let showsBarAction = barActionType != .none && (!modalInput || lastSelectedWord?.getLocation() != nil)
        let state = ToolbarState(barActionTitle: showsBarAction ? barActionTitle() : nil,
                                 showsSave: bottomViewVisible && !tabsVisible)
        guard state != toolbarState else { return }
        toolbarState = state

        var items: [UIBarButtonItem] = []
        if let barActionTitle = state.barActionTitle {
            let barActionItem = UIBarButtonItem(title: barActionTitle, style: .plain, target: self, action: #selector(onBarActionButtonPressed))
            barActionItem.tintColor = .iconColorActive
            if !state.showsSave {
                if #available(iOS 26.0, *) {
                    barActionItem.style = .prominent
                    barActionItem.tintColor = .buttonAccentsBlue
                } else {
                    barActionItem.style = .done
                }
            }
            items.append(barActionItem)
        }
        if state.showsSave {
            let saveItem = UIBarButtonItem(title: localizedString("shared_string_save"), style: .plain, target: self, action: #selector(onSaveFilterButtonPressed))
            saveItem.tintColor = .iconColorActive
            items.append(saveItem)
        }

        switch items.count {
        case 2:
            toolbarItems = [items[0], .flexibleSpace(), items[1]]
        case 1:
            toolbarItems = state.barActionTitle != nil ? [.flexibleSpace(), items[0], .flexibleSpace()] : [.flexibleSpace(), items[0]]
        default:
            toolbarItems = nil
        }
        navigationController.setToolbarHidden(items.isEmpty, animated: animated)
    }

    private func barActionTitle() -> String {
        guard barActionType == .selectTarget else { return localizedString("shared_string_show_on_map") }
        let select = localizedString("shared_string_select")
        guard !searchText.isEmpty, let localeName = lastSelectedWord?.result?.localeName else { return select }
        return "\(select) \(localeName)"
    }

    private func presentOverSearch(_ controller: UIViewController) {
        let presenter: UIViewController = searchController.isActive ? searchController : self
        presenter.present(controller, animated: true)
    }

    private func presentAfterDeactivatingSearch(_ presentation: @escaping () -> Void) {
        guard searchController.isActive else {
            presentation()
            return
        }
        pendingPresentation = presentation
        searchController.isActive = false
    }

    private func focusSearchField() {
        searchController.searchBar.becomeFirstResponder()
    }

    private func showWaitingIndicator() {
        DispatchQueue.main.async {
            let searchTextField = self.searchController.searchBar.searchTextField
            guard searchTextField.leftView !== self.activityIndicatorView else { return }
            self.searchIconView = searchTextField.leftView
            self.activityIndicatorView.startAnimating()
            searchTextField.leftView = self.activityIndicatorView
        }
    }

    private func showSearchIcon() {
        DispatchQueue.main.async {
            let searchTextField = self.searchController.searchBar.searchTextField
            guard searchTextField.leftView === self.activityIndicatorView else { return }
            self.activityIndicatorView.stopAnimating()
            searchTextField.leftView = self.searchIconView
        }
    }

    @objc private func moveGestureDetected() {
        searchController.searchBar.resignFirstResponder()
    }

    @objc private func dismissTextEditing() {
        searchController.searchBar.resignFirstResponder()
    }

    private func registerForKeyboardNotifications() {
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardWillShow), name: UIResponder.keyboardWillShowNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardWillBeHidden), name: UIResponder.keyboardWillHideNotification, object: nil)
    }

    private func unregisterKeyboardNotifications() {
        NotificationCenter.default.removeObserver(self, name: UIResponder.keyboardWillShowNotification, object: nil)
        NotificationCenter.default.removeObserver(self, name: UIResponder.keyboardWillHideNotification, object: nil)
    }

    @objc private func keyboardWillShow(_ notification: Notification) {
        guard let tblMove else { return }
        view.addGestureRecognizer(tblMove)
    }

    @objc private func keyboardWillBeHidden(_ notification: Notification) {
        guard let tblMove else { return }
        view.removeGestureRecognizer(tblMove)
    }

    @objc private func updateDistanceAndDirection() {
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.searchRunner.paused, !self.searchRunner.cancelPrev else { return }
            let now = Date().timeIntervalSince1970
            guard now - self.lastUpdate >= Self.distanceUpdateInterval else { return }
            self.lastUpdate = now
            if self.tableController?.searchNearMapCenter == false {
                self.tableController?.updateDistanceAndDirection()
            }
            guard !self.searchNearMapCenter && !self.useSpatialSearchLocation else { return }
            self.exploreViewController?.updateDistanceAndDirection()
            self.addressViewController?.updateDistanceAndDirection()
        }
    }

    private func updateHint() {
        searchController.searchBar.placeholder = localizedString(addressSearch ? "type_address" : "search_poi_category_hint")
    }

    private func enterModalInputLayout() {
        modalInput = true
        updateHeader()
    }

    private func restoreInputLayout() {
        modalInput = false
        updateHeader()
    }

    private func restoreSearch() {
        if addressSearch {
            startAddressSearch()
        } else {
            stopAddressSearch()
        }
        if let storedOriginalLocation {
            searchUICore?.update(searchUICore?.getSearchSettings()?.setOriginalLocation(storedOriginalLocation))
            self.storedOriginalLocation = nil
        }
        restoreInputLayout()
    }

    private func startAddressSearch() {
        let searchTypes = Self.objectTypes([.city, .village, .postcode, .house, .streetIntersection, .street, .location, .partialLocation])
        let settings = searchUICore?.getSearchSettings()?
            .setEmptyQueryAllowed(true)?
            .setAddressSearch(true)?
            .setSortByName(false)?
            .setSearch(searchTypes)?
            .setRadiusLevel(1)
        searchUICore?.update(settings)
    }

    private func startCitySearch() {
        let settings = searchUICore?.getSearchSettings()?
            .setEmptyQueryAllowed(true)?
            .setAddressSearch(true)?
            .setSortByName(true)?
            .setSearch(Self.objectTypes([.city, .village]))?
            .setRadiusLevel(1)
        searchUICore?.update(settings)
        enterModalInputLayout()
    }

    private func startNearestCitySearch() {
        let settings = searchUICore?.getSearchSettings()?
            .setEmptyQueryAllowed(true)?
            .setAddressSearch(true)?
            .setSortByName(false)?
            .setSearch(Self.objectTypes([.city]))?
            .setRadiusLevel(1)
        searchUICore?.update(settings)
    }

    private func startLastCitySearch(_ latLon: CLLocation) {
        let settings = searchUICore?.getSearchSettings()
        storedOriginalLocation = settings?.getOriginalLocation()
        let citySettings = settings?
            .setEmptyQueryAllowed(true)?
            .setAddressSearch(true)?
            .setSortByName(false)?
            .setSearch(Self.objectTypes([.city]))?
            .setOriginalLocation(latLon)?
            .setRadiusLevel(1)
        searchUICore?.update(citySettings)
    }

    private func startPostcodeSearch() {
        let settings = searchUICore?.getSearchSettings()?
            .setSearch(Self.objectTypes([.postcode]))?
            .setEmptyQueryAllowed(false)?
            .setAddressSearch(true)?
            .setSortByName(true)?
            .setRadiusLevel(1)
        searchUICore?.update(settings)
        enterModalInputLayout()
    }

    private func stopAddressSearch() {
        let settings = searchUICore?.getSearchSettings()?
            .resetSearchTypes()?
            .setEmptyQueryAllowed(false)?
            .setSortByName(false)?
            .setAddressSearch(false)?
            .setRadiusLevel(1)
        searchUICore?.update(settings)
    }

    private func reloadCities() {
        if let citySearchedRect, let location = searchUICore?.getSearchSettings()?.getOriginalLocation() {
            let x = Double(KMapUtils.shared.get31TileNumberX(longitude: location.coordinate.longitude))
            let y = Double(KMapUtils.shared.get31TileNumberY(latitude: location.coordinate.latitude))
            if citySearchedRect.contains(x, top: y, right: x, bottom: y) {
                return
            }
        }
        startNearestCitySearch()
        searchRunner.search("", updateResult: false, searchMore: false, onSearchStarted: nil, onPublish: nil) { [weak self] phrase in
            guard let self else { return true }
            let resultCollection = self.searchRunner.currentResultCollection()
            let appSettings = OAAppSettings.sharedManager()
            self.citySearchedRect = phrase?.getRadiusBBox31(toSearch: 1000)

            var lastCity: OASearchResult?
            if let resultCollection {
                let results = resultCollection.getCurrentSearchResults() ?? []
                self.citiesLoaded = !results.isEmpty
                let lastCityId = appSettings.lastSearchedCity
                lastCity = results.first { $0.objectType == .city && ($0.object as? OAAddress)?.addrId == lastCityId }
            }

            let lastCityName = lastCity == nil ? appSettings.lastSearchedCityName : lastCity?.localeName
            let nearestCities = resultCollection?.getCurrentSearchResults() ?? []
            self.addressViewController?.setData(lastCity: lastCity, lastCityName: lastCityName, nearestCities: Array(nearestCities.prefix(Self.nearestCitiesLimit)))
            return true
        }
        restoreSearch()
    }

    private func selectStreets(lastCity: OASearchResult?, lastCityName: String) {
        if let lastCity {
            completeQuery(with: lastCity)
        } else {
            let appSettings = OAAppSettings.sharedManager()
            let lastCityId = appSettings.lastSearchedCity
            if lastCityId != UInt64.max, let lastCityPoint = appSettings.lastSearchedPoint as CLLocation? {
                startLastCitySearch(lastCityPoint)
                var cityFound = false
                searchRunner.search("", updateResult: false, searchMore: false, onSearchStarted: { _ in }, onPublish: { [weak self] resultCollection, _ in
                    guard let result = resultCollection?.getCurrentSearchResults()?.first(where: {
                        $0.objectType == .city && ($0.object as? OAAddress)?.addrId == lastCityId
                    }) else { return }
                    cityFound = true
                    self?.completeQuery(with: result)
                }, onSearchFinished: { [weak self] _ in
                    if !cityFound {
                        self?.replaceQuery(withText: lastCityName + " ")
                    }
                    return false
                })
                restoreSearch()
            } else {
                replaceQuery(withText: lastCityName + " ")
            }
        }
        focusSearchField()
    }

    private func reloadCategories() {
        categoriesViewController?.reloadData()
    }

    private func hidePoi() {
        OAPOIFiltersHelper.sharedInstance().hidePoiFilters()
        OARootViewController.instance().mapPanel.mapViewController.updatePoiLayer()
    }

    private func updateData(_ rows: [OAQuickSearchListItem], append: Bool) {
        tableController?.updateData([rows], append: append)
    }

    private func updateTextField(_ text: String?) {
        let text = text ?? ""
        processedSearchText = text
        searchController.searchBar.text = text
        searchTextChanged()
    }

    private func addHistoryItem(_ searchResult: OASearchResult) {
        guard OAAppSettings.sharedManager().searchHistory.get(), !fromNavigation else { return }
        var item: OAHistoryItem?
        if searchResult.objectType == .gpxTrack {
            item = OAQuickSearchListItem.trackHistoryItem(searchResult)
        } else if searchResult.location != nil {
            item = OAQuickSearchListItem.historyItem(searchResult)
        }
        if let item {
            OAHistoryHelper.sharedInstance().addPoint(item)
        }
    }

    private func addSelectedHistoryItem(_ item: OAHistoryItem) {
        guard OAAppSettings.sharedManager().searchHistory.get(), !fromNavigation else { return }
        let historyItem = OAHistoryItem()
        historyItem.name = item.name
        historyItem.latitude = item.latitude
        historyItem.longitude = item.longitude
        historyItem.hType = item.hType
        historyItem.iconName = item.iconName
        historyItem.date = Date()
        historyItem.fillMissingMetadata(from: item)
        OAHistoryHelper.sharedInstance().addPoint(historyItem)
    }

    private func addCategoryHistoryItem(_ searchResult: OASearchResult) {
        guard OAAppSettings.sharedManager().searchHistory.get(),
              let item = OAQuickSearchListItem.categoryHistoryItem(searchResult) else { return }
        OAHistoryHelper.sharedInstance().addPoint(item)
    }

    private func createPOIUIFilter(with topIndexFilter: OATopIndexFilter) -> OAPOIUIFilter? {
        let filtersHelper: OAPOIFiltersHelper = .sharedInstance()
        if let filter = filtersHelper.getFilterById(topIndexFilter.getId()) {
            return filter
        }
        guard let resultCollection = searchHelper?.getResultCollection() else { return nil }
        let acceptedTypes = NSMapTable<OAPOICategory, NSMutableSet>.strongToStrongObjects()
        for result in resultCollection.getCurrentSearchResults() ?? [] {
            guard let poi = result.object as? OAPOI, let poiCategory = poi.type?.category else { continue }
            let subtypes: NSMutableSet
            if let existingSubtypes = acceptedTypes.object(forKey: poiCategory) {
                subtypes = existingSubtypes
            } else {
                subtypes = NSMutableSet()
                acceptedTypes.setObject(subtypes, forKey: poiCategory)
            }
            if let subType = poi.subType {
                subtypes.add(subType)
            }
        }
        return filtersHelper.getFilter(topIndexFilter, acceptedTypes: acceptedTypes)
    }

    private func runSearch() {
        runSearch(searchQuery)
    }

    private func runSearch(_ text: String, preserveSelectedPoiTypeNames: Bool = false) {
        showWaitingIndicator()
        searchRunner.resetRadiusLevel(searchUICore?.getSearchSettings())
        runCoreSearch(text, updateResult: true, searchMore: false, preserveSelectedPoiTypeNames: preserveSelectedPoiTypeNames)
    }

    private func runCoreSearch(_ text: String, updateResult: Bool, searchMore: Bool, preserveSelectedPoiTypeNames: Bool = false) {
        showWaitingIndicator()
        searchRunner.search(text,
                            updateResult: updateResult && !(addressSearch && needsFreshAddressResults),
                            searchMore: searchMore,
                            preserveSelectedPoiTypeNames: preserveSelectedPoiTypeNames,
                            onSearchStarted: nil,
                            onPublish: { [weak self] resultCollection, append in
            self?.updateSearchResult(resultCollection, append: append)
        }, onSearchFinished: { [weak self] _ in
            guard let self else { return true }
            if let tableController = self.tableController,
               tableController.isShowResult(),
               self.isResultEmpty(),
               let lastSelectedWord = self.searchUICore?.getPhrase()?.getLastSelectedWord() {
                tableController.show(onMap: lastSelectedWord.result, searchType: tableController.searchType, delegate: tableController.delegate)
            }
            return true
        })
    }

    @objc private func showApiResults(_ apiResults: [OASearchResult],
                                      phrase: OASearchPhrase?,
                                      api: NSObject?,
                                      hasRegionCollection: Bool,
                                      onPublish: QuickSearchRunner.PublishCallback?) {
        searchRunner.showApiResults(apiResults,
                                    phrase: phrase,
                                    api: api,
                                    hasRegionCollection: hasRegionCollection,
                                    requestNumber: searchRunner.searchRequestNumber,
                                    onPublish: onPublish)
    }

    private func completeQuery(with searchResult: OASearchResult) {
        var result = searchResult
        if result.object is OAPOIBaseType || result.object is OAPOIUIFilter {
            currentCategoryFilterParams = nil
        }
        addCategoryHistoryItem(result)
        if let additional = result.object as? OAPOIType,
           additional.isAdditional(),
           let parent = additional.parentType,
           let custom = OAPOIFiltersHelper.sharedInstance().getFilterById(STD_PREFIX + parent.name) {
            custom.clear()
            custom.updateTypes(toAccept: parent)
            custom.filterByName = additional.name.replacingOccurrences(of: "_", with: ":").lowercased(with: .current)

            result = OASearchResult(phrase: searchUICore?.getPhrase())
            result.localeName = custom.name
            result.object = custom
            result.priority = Double(SEARCH_AMENITY_TYPE_PRIORITY)
            result.priorityDistance = 0
            result.objectType = .poiType
        }
        searchUICore?.select(result)
        if addressSearch {
            startAddressSearch()
            if result.objectType == .city, let city = result.object as? OAAddress {
                let appSettings = OAAppSettings.sharedManager()
                appSettings.lastSearchedCity = city.addrId
                appSettings.lastSearchedCityName = result.localeName
                appSettings.lastSearchedPoint = CLLocation(latitude: city.latitude, longitude: city.longitude)
                addressViewController?.updateLastCity(result)
            }
        }
        let text = searchUICore?.getPhrase()?.getText(true) ?? ""
        searchQuery = text
        updateTextField(text)
        searchRunner.resetRadiusLevel(searchUICore?.getSearchSettings())
        runCoreSearch(text, updateResult: false, searchMore: false)
    }

    private func replaceQuery(withText text: String) {
        searchQuery = text
        updateTextField(text)
        searchRunner.resetRadiusLevel(searchUICore?.getSearchSettings())
        runCoreSearch(text, updateResult: false, searchMore: false)
    }

    private func replaceQuery(with filter: OAPOIUIFilter, nameFilter: String?) {
        guard let searchPhrase = searchUICore?.getPhrase(),
              searchPhrase.isLastWord(.poiType),
              let result = searchPhrase.getLastSelectedWord()?.result else { return }
        poiFilterApplied = true
        currentCategoryFilterParams = filter.filterByName
        result.object = filter
        result.localeName = filter.getName()
        searchPhrase.syncWordsWithResults()
        var text = filter.getName() + " "
        if let nameFilter, !nameFilter.isEmpty, filter.isStandardFilter {
            text += nameFilter
        }
        searchQuery = text
        updateTextField(text)
        runCoreSearch(text, updateResult: false, searchMore: false)
    }

    private func clearLastWord() {
        guard !searchText.isEmpty else { return }
        updateTextField(searchUICore?.getPhrase()?.getTextWithoutLastWord())
    }

    @objc private func isSearchMoreAvailable(_ phrase: OASearchPhrase?) -> Bool {
        searchRunner.isSearchMoreAvailable(phrase)
    }

    private func showMoreSpatialSearchResults() -> Bool {
        guard let collection = searchRunner.currentResultCollection(), collection.showMoreSpatialSearchResults() else { return false }
        updateSearchResult(collection, append: false)
        if isSearchMoreAvailable(collection.phrase) {
            addMoreButton()
        }
        return true
    }

    @objc private func increaseSearchRadius() {
        if showMoreSpatialSearchResults() {
            return
        }
        if !searchRunner.interruptedSearch, let settings = searchUICore?.getSearchSettings() {
            searchUICore?.update(settings.setRadiusLevel(settings.getRadiusLevel() + 1))
        }
        let spatialResults = searchRunner.currentResultCollection()?.isSkipSorting() == true
        runCoreSearch(searchQuery, updateResult: false, searchMore: !spatialResults, preserveSelectedPoiTypeNames: spatialResults)
    }

    @objc private func addMoreButton() {
        if resultsPreparer.deferMoreButtonIfPreparing() {
            return
        }
        guard searchRunner.interruptedSearch || !isResultEmpty() else { return }
        let name = searchRunner.currentResultCollection()?.hasMoreSpatialSearchResults() == true ? localizedString("show_more") : increaseSearchButtonTitle()
        let moreListItem = OAQuickSearchMoreListItem(name: name) { [weak self] _ in
            self?.increaseSearchRadius()
        }
        if !searchRunner.paused && !searchRunner.cancelPrev, let moreListItem {
            tableController?.appendItem(moreListItem)
            tableController?.reloadData()
            searchRunner.interruptedSearch = false
        }
    }

    private func addEmptyResult() {
        if resultsPreparer.deferEmptyResultIfPreparing() {
            return
        }
        let phrase = searchUICore?.getPhrase()
        let minimalSearchRadius = searchUICore?.getMinimalSearchRadius(phrase) ?? 0
        var radius: String?
        if searchUICore?.isSearchMoreAvailable(phrase) == true && minimalSearchRadius != Int32.max {
            radius = formattedSearchRadius(minimalSearchRadius, phrase: phrase)
        }
        let item = QuickSearchEmptyStateListItem(query: searchText.trimmingCharacters(in: .whitespacesAndNewlines),
                                                 radius: radius,
                                                 onIncreaseRadius: isSearchMoreAvailable(phrase) ? { [weak self] in self?.increaseSearchRadius() } : nil,
                                                 onClearFilters: showsFiltersChip && appliedFiltersCount() > 0 ? { [weak self] in self?.clearFilters() } : nil)
        if !searchRunner.paused && !searchRunner.cancelPrev {
            tableController?.appendItem(item)
            tableController?.reloadData()
        }
    }

    private func increaseSearchButtonTitle() -> String {
        let phrase = searchUICore?.getPhrase()
        guard phrase?.getLastSelectedWord()?.getType() == .poiType,
              let radius = searchUICore?.getNextSearchRadius(phrase), radius != Int32.max,
              let formattedRadius = formattedSearchRadius(radius, phrase: phrase) else {
            return localizedString("increase_search_radius")
        }
        return String(format: localizedString("increase_search_radius_to"), formattedRadius)
    }

    private func formattedSearchRadius(_ radius: Int32, phrase: OASearchPhrase?) -> String? {
        if searchUICore?.isSpatialSearchRadius(phrase) == true {
            let params = OsmAndFormatterParams()
            params.updateForcePreciseValue(true)
            params.updateExtraDecimalPrecision(0)
            return OAOsmAndFormatter.getFormattedDistance(Self.roundedSpatialSearchRadius(radius), with: params)
        }
        let roundedDistance = OAOsmAndFormatter.calculateRoundedDist(Double(radius))
        return OAOsmAndFormatter.getFormattedDistance(Float(roundedDistance), with: OsmAndFormatterParams.noTrailingZeros)
    }

    private func displayPreparedResults(_ results: [OASearchResult], append: Bool) {
        resultsPreparer.setResults(results)
        renderResults(append: append)
        updateBarActionView()
    }

    private func renderResults(append: Bool) {
        var groups: [[OAQuickSearchListItem]] = [resultsPreparer.visibleResults().map { OAQuickSearchListItem(searchResult: $0) }]
        if let updateMapsItem = updateMapsForNewSearchItem() {
            groups.insert([updateMapsItem], at: 0)
        }
        tableController?.updateData(groups, append: append && resultsPreparer.selectedPoiTypeNames.isEmpty)
    }

    private func updateMapsForNewSearchItem() -> OAQuickSearchButtonListItem? {
        let maps = searchHelper?.mapsWithoutSpatialSearch().count ?? 0
        guard maps > 0, !searchText.isEmpty else { return nil }
        let title = String(format: localizedString("update_maps_to_use_new_search"), "\(maps)")
        return OAQuickSearchButtonListItem(icon: .icCustomUpdate, text: title) { [weak self] _ in
            guard let controller = OADeepLinkBridge.mapsAndResourcesUpdatesViewController() else { return }
            self?.navigationController?.pushViewController(controller, animated: true)
        }
    }

    private func finishResultPoiTypes() {
        if resultsPreparer.finishSearch() {
            renderResults(append: false)
        }
        updateBarActionView()
    }

    private func resetResultPoiTypes() {
        resultsPreparer.reset()
        updateBarActionView()
    }

    private func toggleResultPoiType(_ name: String) {
        resultsPreparer.togglePoiType(name)
        renderResults(append: false)
        updateBarActionView()
        if isSearchMoreAvailable(searchRunner.currentResultCollection()?.phrase) {
            addMoreButton()
        }
    }

    private func applySelectedSortSetting() {
        if isNearestPoiSearch {
            chipsModel.selectedSortOption = .nearest
        }
        guard let settings = searchUICore?.getSearchSettings(), settings.getSortType() != chipsModel.selectedSortOption.sortType else { return }
        searchUICore?.update(settings.setSortType(chipsModel.selectedSortOption.sortType))
    }

    private func selectSortOption(_ option: QuickSearchChipsModel.SortOption) {
        guard chipsModel.selectSortOption(option, nearestSortOnly: isNearestPoiSearch) else { return }
        updateChips()
        if !searchQuery.isEmpty {
            runSearch(searchQuery, preserveSelectedPoiTypeNames: true)
        }
    }

    @objc private func updateSearchResult(_ resultCollection: OASearchResultCollection?, append: Bool) {
        resultsPreparer.cancel()
        guard !searchRunner.paused else { return }
        updateResultsMapCenter(resultCollection)
        guard let sharedCollection = resultCollection as? OASharedSearchResultCollection else {
            displayPreparedResults(resultCollection?.getVisibleSpatialSearchResults() ?? [], append: append)
            return
        }
        resultsPreparer.prepare(sharedCollection, canDeliver: { [weak self] in
            guard let self else { return false }
            return !self.searchRunner.paused && !self.searchRunner.cancelPrev
        }, deliver: { [weak self] results, addsEmptyResult, addsMoreButton in
            guard let self else { return }
            self.displayPreparedResults(results, append: append)
            if addsEmptyResult {
                self.addEmptyResult()
            }
            if addsMoreButton {
                self.addMoreButton()
            }
        })
    }

    private func createAndRefreshCustomFilter(_ newFilter: OAPOIUIFilter, newName: String?) {
        guard let newName, !newName.isEmpty else { return }
        let filterToSave = OAPOIUIFilter(name: newName, filterId: nil, acceptedTypes: newFilter.getAcceptedTypes())
        if let topIndexFilter = newFilter.additionalFilter {
            filterToSave.setTopIndexFilterWithTag(topIndexFilter.getTag(), value: topIndexFilter.getValue())
        }
        if !newFilter.filterByName.isEmpty {
            filterToSave.savedFilterByName = newFilter.filterByName
        }
        guard OAPOIFiltersHelper.sharedInstance().createPoiFilter(filterToSave) else { return }
        searchHelper?.refreshCustomPoiFilters()
        replaceQuery(with: filterToSave, nameFilter: "")
        reloadCategories()
        navigationController?.popToRootViewController(animated: true)
    }

    @objc private func isResultEmpty() -> Bool {
        (searchRunner.currentResultCollection()?.getVisibleSpatialSearchResults() ?? []).isEmpty
    }
}

extension QuickSearchViewController: UISearchControllerDelegate, UISearchResultsUpdating, UISearchBarDelegate {
    func updateSearchResults(for searchController: UISearchController) {
        guard searchText != processedSearchText else { return }
        searchTextChanged()
    }

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        searchBar.resignFirstResponder()
    }

    func didDismissSearchController(_ searchController: UISearchController) {
        guard let presentation = pendingPresentation else { return }
        pendingPresentation = nil
        presentation()
    }
}

extension QuickSearchViewController: UIPageViewControllerDataSource, UIPageViewControllerDelegate {
    func pageViewController(_ pageViewController: UIPageViewController, viewControllerBefore viewController: UIViewController) -> UIViewController? {
        if viewController === exploreViewController {
            return nil
        }
        if viewController === addressViewController {
            return categoriesViewController
        }
        return exploreViewController
    }

    func pageViewController(_ pageViewController: UIPageViewController, viewControllerAfter viewController: UIViewController) -> UIViewController? {
        if viewController === addressViewController {
            return nil
        }
        if viewController === categoriesViewController {
            return addressViewController
        }
        return categoriesViewController
    }

    func pageViewController(_ pageViewController: UIPageViewController,
                            didFinishAnimating finished: Bool,
                            previousViewControllers: [UIViewController],
                            transitionCompleted completed: Bool) {
        let previousTab = selectedTab
        let currentViewController = pageViewController.viewControllers?.first
        let tab: Tab
        if currentViewController === exploreViewController {
            tab = .explore
        } else if currentViewController === categoriesViewController {
            tab = .categories
        } else {
            tab = .address
        }
        tabsControl.selectedSegmentIndex = tab.rawValue
        if previousTab != tab {
            processTabChange()
        }
        if completed {
            updateContentScrollView()
        }
    }
}

extension QuickSearchViewController: OAQuickSearchTableDelegate {
    func didSelect(_ result: OASearchResult) {
        if result.objectType == .suggestion {
            let query = result.localeName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            replaceQuery(withText: query + " ")
        } else if result.spatialCategoryReference != nil {
            completeSpatialCategoryQuery(with: result)
        } else if isCityResultWithMenu(result) {
            tableController?.show(onMap: result, searchType: searchType, delegate: self)
        } else {
            completeQuery(with: result)
        }
    }

    private func isCityResultWithMenu(_ result: OASearchResult) -> Bool {
        [.city, .village, .boundary].contains(result.objectType) && result.location != nil && !addressSearch
    }

    func didShow(onMap result: OASearchResult) {
        hideToolbar()
        addHistoryItem(result)
        guard isTargetSearchType, result.objectType == .gpxTrack, let dataItem = result.relatedObject as? GpxDataItem else {
            dismissSearch(animated: true)
            return
        }
        let trackItem = TrackItem(file: dataItem.file)
        trackItem.dataItem = dataItem
        dismissSearch(animated: true) {
            OARootViewController.instance().mapPanel.selectRouteTrack(trackItem)
        }
    }

    func closeSearch() {
        hideToolbar()
        dismissSearch(animated: true)
    }
}

extension QuickSearchViewController: AddressViewControllerDelegate {
    func addressDidRequestReload() {
        reloadCities()
    }

    func addressDidRequestStreetSearch(lastCity: OASearchResult?, cityName: String) {
        selectStreets(lastCity: lastCity, lastCityName: cityName)
    }

    func addressDidRequestCitySearch() {
        searchController.searchBar.placeholder = localizedString("type_city_town")
        startCitySearch()
        updateTabsVisibility(false)
        runCoreSearch("", updateResult: false, searchMore: false)
        focusSearchField()
    }

    func addressDidRequestPostcodeSearch() {
        searchController.searchBar.placeholder = localizedString("type_postcode")
        startPostcodeSearch()
        searchRunner.invalidateRequest()
        searchUICore?.cancelSearch(false)
        resultsPreparer.cancel()
        searchRunner.setResultCollection(nil)
        updateData([], append: false)
        updateTabsVisibility(false)
        focusSearchField()
    }

    func addressDidRequestCoordinatesSearch() {
        let latLon = searchUICore?.getSearchSettings()?.getOriginalLocation()
        guard let coordinatesViewController = OAQuickSearchCoordinatesViewController(lat: latLon?.coordinate.latitude ?? 0, lon: latLon?.coordinate.longitude ?? 0) else { return }
        let navigationController = UINavigationController(rootViewController: coordinatesViewController)
        navigationController.modalPresentationStyle = .overFullScreen
        presentAfterDeactivatingSearch { [weak self] in
            self?.present(navigationController, animated: true)
        }
    }

    func addressDidSelectCity(_ city: OASearchResult) {
        didSelect(city)
    }
}

extension QuickSearchViewController: CategoriesViewControllerDelegate {
    func categoriesDidSelectResult(_ result: OASearchResult) {
        didSelect(result)
    }

    func categoriesDidRequestAddFilter() {
        guard let filter = OAPOIFiltersHelper.sharedInstance().getCustomPOIFilter() else { return }
        filter.clear()
        let customPOIScreen = OACustomPOIViewController(filter: filter)
        customPOIScreen.delegate = self
        navigationController?.pushViewController(customPOIScreen, animated: true)
    }

    func categoriesDidRequestRearrangeFilters(_ filters: [OAPOIUIFilter]) {
        guard let rearrangeCategoriesScreen = OARearrangeCustomFiltersViewController(filters: filters) else { return }
        navigationController?.pushViewController(rearrangeCategoriesScreen, animated: true)
    }

    func categoriesDidRequestDeleteFilters(_ filters: [OAPOIUIFilter]) {
        let removeFiltersScreen = OADeleteCustomFiltersViewController(filters: filters)
        removeFiltersScreen.delegate = self
        navigationController?.pushViewController(removeFiltersScreen, animated: true)
    }
}

extension QuickSearchViewController: ExploreViewControllerDelegate {
    func exploreDidSelectHistoryItem(_ item: OAHistoryItem) {
        if item.hType == .poiType || item.hType == .poiFilter {
            if let searchResult = OASearchHistoryAPI.searchResult(for: item) {
                navigationController?.popToViewController(self, animated: true)
                completeQuery(with: searchResult)
            }
            return
        }
        if item.hType == .gpxFile {
            if let searchResult = OASearchHistoryAPI.searchResult(for: item) {
                tableController?.show(onMap: searchResult, searchType: searchType, delegate: self)
            }
            return
        }
        if searchType == .REGULAR {
            addSelectedHistoryItem(item)
            let appSettings = OAAppSettings.sharedManager()
            OAQuickSearchTableController.showHistoryItem(onMap: item,
                                                         lang: appSettings.settingPrefMapLanguage.get(),
                                                         transliterate: appSettings.settingMapLanguageTranslit.get(),
                                                         preferredZoom: item.preferredZoom())
        } else if isTargetSearchType {
            let pointDescription = OAPointDescription(type: POINT_TYPE_LOCATION, typeName: item.typeName, name: item.name)
            let location = CLLocation(latitude: item.latitude, longitude: item.longitude)
            if Self.routeTargetSearchTypes.contains(searchType) {
                OARootViewController.instance().mapPanel.setRouteTargetPoint(searchType == .DESTINATION,
                                                                             intermediate: searchType == .INTERMEDIATE,
                                                                             latitude: item.latitude,
                                                                             longitude: item.longitude,
                                                                             pointDescription: pointDescription)
            } else if searchType == .HOME {
                OATargetPointsHelper.sharedInstance().setHomePoint(location, description: pointDescription)
            } else if searchType == .WORK {
                OATargetPointsHelper.sharedInstance().setWorkPoint(location, description: pointDescription)
            }
        }
        dismissSearch(animated: true)
    }

    func exploreDidSelectPopularPlace(_ poi: OAPOI) {
        tableController?.show(onMap: popularPlaceSearchResult(poi), searchType: searchType, delegate: self)
    }

    func exploreDidRequestShowPopularPlacesOnMap(_ pois: [OAPOI]) {
        guard !pois.isEmpty, let filter = OAPOIFiltersHelper.sharedInstance().getTopWikiPoiFilter() else { return }
        let results = pois.map(popularPlaceSearchResult)
        var viewControllersToRestore: [UIViewController]?
        if let viewControllers = navigationController?.viewControllers, let index = viewControllers.firstIndex(of: self) {
            viewControllersToRestore = Array(viewControllers[(index + 1)...])
        }
        mapPresenter.showPopularPlaces(results,
                                       filter: filter,
                                       coordinates: pois.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) },
                                       viewControllersToRestore: viewControllersToRestore)
    }

    private func popularPlaceSearchResult(_ poi: OAPOI) -> OASearchResult {
        let searchResult: OASearchResult = OASearchResult(phrase: searchUICore?.getPhrase())
        searchResult.object = poi
        searchResult.objectType = .poi
        searchResult.localeName = poi.nameLocalized?.isEmpty == false ? poi.nameLocalized : poi.name
        searchResult.location = poi.getLocation()
        searchResult.preferredZoom = PREFERRED_POI_ZOOM
        searchResult.cityName = poi.cityName
        return searchResult
    }
}

extension QuickSearchViewController: UIGestureRecognizerDelegate {
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        true
    }
}

extension QuickSearchViewController: OAPOIFilterViewDelegate {
    func update(_ filter: OAPOIUIFilter, nameFilter: String) -> Bool {
        searchHelper?.refreshCustomPoiFilters()
        replaceQuery(with: filter, nameFilter: nameFilter)
        return true
    }

    func remove(_ filter: OAPOIUIFilter) -> Bool {
        guard OAPOIFiltersHelper.sharedInstance().removePoiFilter(filter) else { return false }
        searchHelper?.refreshCustomPoiFilters()
        reloadCategories()
        clearLastWord()
        return true
    }

    func createSaveFilterDialog(_ filter: OAPOIUIFilter, customSaveAction: Bool) -> UIAlertController {
        let saveDialog = UIAlertController(title: localizedString("access_hint_enter_name"),
                                           message: localizedString("new_filter_desc"),
                                           preferredStyle: .alert)
        saveDialog.addAction(UIAlertAction(title: localizedString("shared_string_cancel"), style: .cancel))
        if !customSaveAction {
            saveDialog.addAction(UIAlertAction(title: localizedString("shared_string_save"), style: .default) { [weak self, weak saveDialog] _ in
                self?.search(by: filter, newName: saveDialog?.textFields?.first?.text, willSaved: true)
            })
        }
        saveDialog.addTextField { textField in
            textField.text = filter.name
        }
        return saveDialog
    }

    func search(by filter: OAPOIUIFilter, newName: String?, willSaved: Bool) {
        currentCategoryFilterParams = nil
        let result: OASearchResult = OASearchResult(phrase: searchUICore?.getPhrase())
        result.localeName = filter.getName()
        result.object = filter
        result.priority = 0
        result.objectType = .poiType
        searchUICore?.select(result)
        setBottomViewVisible(!willSaved)

        let text = filter.getName() + " "
        searchQuery = text
        updateTextField(text)
        searchRunner.resetRadiusLevel(searchUICore?.getPhrase()?.getSettings())
        runCoreSearch(text, updateResult: false, searchMore: false)

        if willSaved {
            createAndRefreshCustomFilter(filter, newName: newName)
        }
    }
}

extension QuickSearchViewController: QuickSearchChipsModelDelegate {
    func chipsModel(_ chipsModel: QuickSearchChipsModel, didSelectSortOption option: QuickSearchChipsModel.SortOption) {
        selectSortOption(option)
    }

    func chipsModel(_ chipsModel: QuickSearchChipsModel, didSelectSearchAroundOption option: QuickSearchChipsModel.SearchAroundOption) {
        switch option {
        case .myLocation:
            searchNearMyLocation()
        case .mapCenter:
            searchNearMapCenterLocation()
        case .spatialLocation:
            searchNearSpatialLocation()
        }
    }

    func chipsModel(_ chipsModel: QuickSearchChipsModel, didTogglePoiType name: String) {
        toggleResultPoiType(name)
    }

    func chipsModelDidRequestFilters(_ chipsModel: QuickSearchChipsModel) {
        openFilters()
    }
}

extension QuickSearchViewController: QuickSearchMapPresenterDelegate {
    var mapPresenterSearchText: String {
        searchText
    }

    func mapPresenterDismissSearch(completion: (() -> Void)?) {
        dismissSearch(animated: true, completion: completion)
    }

    func mapPresenterWillReturnToSearch() {
        hidePoi()
        updateSearchAroundLocationAfterMapReturn()
    }

    func mapPresenterOpenSearch(with filter: OAPOIUIFilter) {
        let mapPanel = OARootViewController.instance().mapPanel
        mapPanel?.openSearch(filter,
                             location: CLLocation(latitude: searchLocation.latitude, longitude: searchLocation.longitude),
                             searchQuery: searchQuery)
    }

    func mapPresenterResetSearch() {
        resetSearch()
    }
}

extension QuickSearchViewController: QuickSearchRunnerDelegate {
    func searchRunnerWillStartSearch(_ runner: QuickSearchRunner, clearsSelectedPoiTypeNames: Bool) {
        resultsPreparer.cancel()
        resultsPreparer.startSearch(clearsSelectedPoiTypeNames: clearsSelectedPoiTypeNames)
        chipsModel.updateDefaultSortOption(for: lastSelectedWord)
        applySelectedSortSetting()
        updateBarActionView()
        updateChips()
    }

    func searchRunner(_ runner: QuickSearchRunner, didUpdateResults resultCollection: OASearchResultCollection?) {
        updateSearchResult(resultCollection, append: false)
    }

    func searchRunnerWillFinishSearch(_ runner: QuickSearchRunner) {
        needsFreshAddressResults = false
        finishResultPoiTypes()
    }

    func searchRunner(_ runner: QuickSearchRunner, didFinishSearch phrase: OASearchPhrase?, onPublish: QuickSearchRunner.PublishCallback?) {
        showSearchIcon()
        if isResultEmpty() {
            addEmptyResult()
        }
        if isSearchMoreAvailable(phrase) {
            addMoreButton()
        } else if let onPublish, isResultEmpty() {
            onPublish(searchRunner.currentResultCollection(), false)
            addEmptyResult()
        }
    }

    func searchRunnerDidCompleteResults(_ runner: QuickSearchRunner) {
        if searchUICore?.isSearchMoreAvailable(searchUICore?.getPhrase()) == true {
            addMoreButton()
        }
        updateBarActionView()
        showSearchIcon()
    }
}

extension QuickSearchViewController: OAPOIFiltersRemoveDelegate {
    func remove(_ filters: [OAPOIUIFilter]) -> Bool {
        let filtersHelper: OAPOIFiltersHelper = .sharedInstance()
        var removed = true
        for filter in filters where !filtersHelper.removePoiFilter(filter) {
            removed = false
        }
        searchHelper?.refreshCustomPoiFilters()
        reloadCategories()
        return removed
    }
}
