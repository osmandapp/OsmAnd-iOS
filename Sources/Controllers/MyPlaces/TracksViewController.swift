//
//  TracksViewController.swift
//  OsmAnd Maps
//
//  Created by Max Kojin on 11/01/24.
//  Copyright © 2024 OsmAnd. All rights reserved.
//

import OsmAndShared

private final class IndexingProgressRingView: UIView {
    private let trackLayer = CAShapeLayer()
    private let progressLayer = CAShapeLayer()

    var progress: CGFloat = 0 {
        didSet { progressLayer.strokeEnd = min(max(progress, 0), 1) }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        for shape in [trackLayer, progressLayer] {
            shape.fillColor = nil
            shape.lineWidth = 3
            shape.lineCap = .round
            layer.addSublayer(shape)
        }
        progressLayer.strokeEnd = 0
        applyColors()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let inset = trackLayer.lineWidth / 2
        let radius = min(bounds.width, bounds.height) / 2 - inset
        // Starts at twelve o'clock and fills clockwise, so strokeEnd maps straight to progress.
        let path = UIBezierPath(arcCenter: CGPoint(x: bounds.midX, y: bounds.midY),
                                radius: max(radius, 0),
                                startAngle: -.pi / 2,
                                endAngle: 1.5 * .pi,
                                clockwise: true).cgPath
        for shape in [trackLayer, progressLayer] {
            shape.frame = bounds
            shape.path = path
        }
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        // CGColor does not follow a dynamic colour on its own.
        applyColors()
    }

    private func applyColors() {
        trackLayer.strokeColor = UIColor.iconColorDisabled.cgColor
        progressLayer.strokeColor = UIColor.iconColorActive.cgColor
    }
}

private protocol TrackListUpdatableDelegate: AnyObject {
    func updateHostVCWith(rootFolder: TrackFolder, visibleTracksFolder: TrackFolder)
}

private enum ButtonActionNumberTag: Int {
    case startRecording
    case pause = 1
    case save = 2
}

final class TracksViewController: UITableViewController, OATrackSavingHelperUpdatableDelegate, TrackListUpdatableDelegate, OASelectTrackFolderDelegate, MapSettingsGpxViewControllerDelegate, MyPlacesSearchable, MyPlacesScrollResettable, UISearchResultsUpdating, UISearchBarDelegate, FilterChangedListener, OrganizeTracksByDelegate, OrganizeByStepSizeDelegate {
    
    fileprivate var shouldReload = false
    
    fileprivate var rootFolder: TrackFolder!
    fileprivate var visibleTracksFolder: TrackFolder!
    fileprivate var currentFolder: TrackFolder!
    fileprivate var smartFolder: SmartFolder!
    
    fileprivate var isRootFolder = true
    fileprivate var isVisibleOnMapFolder = false
    fileprivate var isSmartFolder = false
    fileprivate var currentFolderPath = ""
    private var organizedGroup: OrganizedTracksGroup?   // in format: "rec/new folder"
    
    fileprivate weak var hostVCDelegate: TrackListUpdatableDelegate?
    
    weak var myPlacesDelegate: MyPlacesDelegate?
    
    // TODO: Keys to enums
    private let visibleTracksKey = "visibleTracksKey"
    private let tracksFolderKey = "tracksFolderKey"
    private let tracksSmartFolderKey = "tracksSmartFolderKey"
    private let organizedGroupKey = "organizedGroupKey"
    private let emptyFilterFolderKey = "emptyFilterFolderKey"
    private let emptySmartFolderKey = "emptySmartFolderKey"
    private let trackKey = "trackKey"
    private let recordingTrackKey = "recordingTrackKey"
    private let tracksCountKey = "tracksCountKey"
    private let pathKey = "pathKey"
    private let trackObjectKey = "trackObjectKey"
    private let fileNameKey = "filenameKey"
    private let colorKey = "colorKey"
    private let buttonTitleKey = "buttonTitleKey"
    private let buttonIconKey = "buttonIconKey"
    private let buttonActionNumberTagKey = "buttonActionNumberTagKey"
    private let secondButtonIconKey = "secondButtonIconKey"
    private let secondButtonActionNumberTagKey = "button2ActionNumberTagKey"
    private let isVisibleKey = "isVisibleKey"
    private let isFullWidthSeparatorKey = "isFullWidthSeparatorKey"
    private let trackSortDescrKey = "trackSortDescrKey"
    private let calculatingStatsKey = "calculatingStatsKey"

    private var tableData = OATableDataModel()
    private var asyncLoader: TrackFolderLoaderTask?
    private var loaderRootFolder: TrackFolder?
    private var hasReceivedFirstBatch = false
    private var isLoadingInProgress = false {
        didSet {
            indexingTracker.setLoading(isLoadingInProgress, by: self)
        }
    }
    private weak var indexingRing: IndexingProgressRingView?
    private var indexingProgressTimer: Timer?
    private var loaderRefreshTimer: Timer?
    private var lastLoaderRefreshTime: TimeInterval = 0
    private static let loaderRefreshInterval: TimeInterval = 0.5
    fileprivate var indexingTracker = TracksIndexingTracker()
    private var isIndexingRowShown = false

    private var recCell: OATwoButtonsTableViewCell?
    private var baseFilters: TracksSearchFilter?
    private var baseFiltersResult: FilterResults?
    private var sortMode: TracksSortMode = .lastModified
    private var sortModeForSearch: TracksSortMode = .lastModified
    private var searchController = UISearchController()
    private var lastUpdate: TimeInterval?
    private var isSearchActive = false
    private var isNameFiltered = false
    private var isFiltersInitialized = false
    private var isSearchTextFilterChanged = false
    private var isSelectionModeInSearch = false
    private var isEditFilterActive = false
    private var shouldReloadTableView = false
    private var isContextMenuVisible = false
    private var shouldUpdateAllFolders = false
    
    private var selectedTrack: TrackItem?
    private var selectedFolderPath: String?
    private var selectedTracks: [GpxDataItem] = []
    private var selectedFolders: [String] = []
    
    private var folderPathToOpenAfterLoad: String?
    
    private var app: OsmAndAppProtocol
    private var settings: OAAppSettings
    private var savingHelper: OASavingTrackHelper
    private var gpxHelper: OAGPXUIHelper
    private var iapHelper: OAIAPHelper
    private var routingHelper: OARoutingHelper
    private var gpxDB: OAGPXDatabase
    private var rootVC: OARootViewController
    private var smartFolderHelper: SmartFolderHelper
    private var observers: [OAAutoObserverProxy] = []
    
    private lazy var importHelper: OAGPXImportUIHelper = OAGPXImportUIHelper(hostViewController: self)

    private lazy var filterButton: UIButton = {
        var config = UIButton.Configuration.plain()
        config.imagePadding = 16
        config.imagePlacement = .trailing
        config.baseForegroundColor = .iconColorActive
        config.title = localizedString("filter_current_poiButton")
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var outgoing = incoming
            outgoing.font = .preferredFont(forTextStyle: .subheadline)
            return outgoing
        }
        let button = UIButton(configuration: config, primaryAction: nil)
        button.setImage(.icCustomFilter.resizedMenuImage(), for: .normal)
        button.addTarget(self, action: #selector(filterButtonTapped), for: .touchUpInside)
        return button
    }()
    
    private lazy var sortButton: UIButton = {
        var config = UIButton.Configuration.plain()
        config.imagePadding = 7
        config.imagePlacement = .leading
        config.baseForegroundColor = .iconColorActive
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var outgoing = incoming
            outgoing.font = .preferredFont(forTextStyle: .subheadline)
            return outgoing
        }
        let button = UIButton(configuration: config, primaryAction: nil)
        button.setImage(sortMode.image?.resizedMenuImage(), for: .normal)
        button.menu = createSortMenu(isSortingSubfolders: false)
        button.showsMenuAsPrimaryAction = true
        button.changesSelectionAsPrimaryAction = true
        button.contentHorizontalAlignment = .left
        return button
    }()
    
    required init?(coder: NSCoder) {
        app = OsmAndApp.swiftInstance()
        settings = OAAppSettings.sharedManager()
        savingHelper = OASavingTrackHelper.sharedInstance()
        gpxHelper = OAGPXUIHelper()
        iapHelper = OAIAPHelper.sharedInstance()
        rootVC = OARootViewController.instance()
        routingHelper = OARoutingHelper.sharedInstance()
        gpxDB = OAGPXDatabase.sharedDb()
        smartFolderHelper = SharedLibSmartFolderHelper.shared
        super.init(coder: coder)
    }
    
    init(isRootFolder: Bool, isSmartFolder: Bool = false) {
        app = OsmAndApp.swiftInstance()
        settings = OAAppSettings.sharedManager()
        savingHelper = OASavingTrackHelper.sharedInstance()
        gpxHelper = OAGPXUIHelper()
        iapHelper = OAIAPHelper.sharedInstance()
        rootVC = OARootViewController.instance()
        routingHelper = OARoutingHelper.sharedInstance()
        gpxDB = OAGPXDatabase.sharedDb()
        smartFolderHelper = SharedLibSmartFolderHelper.shared
        super.init(style: .insetGrouped)
        self.isRootFolder = isRootFolder
        self.isSmartFolder = isSmartFolder
    }
    
    convenience init(frame: CGRect, isRootFolder: Bool) {
        self.init(isRootFolder: isRootFolder)
        view.frame = frame
    }
    
    private func onLoadFinished(folder: TrackFolder, endRefresh: Bool = true, openSubfolder: Bool = false) {
        rootFolder = folder
        currentFolder = getTrackFolderByPath(currentFolderPath) ?? rootFolder
        if let groupId = organizedGroup?.getId() {
            organizedGroup = smartFolder?.getSubgroupById(subgroupId: groupId) as? OrganizedTracksGroup
        }
        if endRefresh {
            onRefreshEnd()
        }
        updateNavigationBarTitle()
        updateSearchResultsWithFilteredTracks()
        updateData()
        if openSubfolder {
            openSubfolderIfNeeded()
        }
    }
    
    private func isIndexingInProgress() -> Bool {
        indexingTracker.isInProgress
    }

    private func shouldShowIndexingRow(isEditing: Bool) -> Bool {
        !isEditing && isIndexingInProgress()
    }

    private func isIndexerBusy() -> Bool {
        let helper = GpxDbHelper.shared
        return helper.isReading() || helper.isFilesystemReconciliationRunning()
    }

    private func refreshIndexingState() {
        indexingTracker.refresh(rootFolder: rootFolder)
    }

    private func updateIndexingRingProgress() {
        indexingRing?.progress = indexingTracker.progress
    }

    private func addCalculatingStatsSectionIfNeeded(isEditing: Bool) {
        isIndexingRowShown = shouldShowIndexingRow(isEditing: isEditing)
        guard isIndexingRowShown else { return }
        let section = OATableSectionData()
        section.key = calculatingStatsKey
        let row = section.createNewRow()
        row.cellType = OASimpleTableViewCell.reuseIdentifier
        row.key = calculatingStatsKey
        row.title = localizedString("tracks_stats_are_being_calculated")
        tableData.addSection(section, at: 0)
    }

    private func addBackupPromoSectionIfNeeded(isEditing: Bool) {
        guard isRootFolder, !isEditing, !isSearchActive, !isSelectionModeInSearch, !isEditFilterActive,
              !OAIAPHelper.isBackupAvailable(),
              !UserDefaults.standard.bool(for: .tracksBackupPromoDismissed),
              !rootFolder.getFlattenedTrackItems().isEmpty else { return }
        let section = OATableSectionData()
        section.createNewRow().cellType = FreeBackupBannerCell.reuseIdentifier
        tableData.addSection(section, at: 0)
    }

    private func startIndexingProgressTimerIfNeeded() {
        guard indexingProgressTimer == nil,
              view.window != nil,
              isIndexingRowShown || isIndexingInProgress() || isIndexerBusy() else {
            return
        }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            self?.onIndexingProgressTimerTick()
        }
        RunLoop.main.add(timer, forMode: .common)
        indexingProgressTimer = timer
    }

    private func onIndexingProgressTimerTick() {
        refreshIndexingState()
        if isIndexingRowShown != shouldShowIndexingRow(isEditing: tableView.isEditing) {
            guard !isContextMenuVisible else {
                shouldReloadTableView = true
                return
            }
            updateData()
        } else {
            updateIndexingRingProgress()
        }
        if !isIndexingRowShown && !isIndexingInProgress() && !isIndexerBusy() {
            stopIndexingProgressTimer()
        }
    }

    private func stopIndexingProgressTimer() {
        indexingProgressTimer?.invalidate()
        indexingProgressTimer = nil
    }

    private func refreshTracksListFromLoader() {
        guard view.window != nil,
              !isSearchActive,
              !isSelectionModeInSearch,
              !isEditFilterActive,
              !tableView.isEditing else {
            return
        }
        updateData()
    }
    
    // MARK: - Base UI settings
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refreshIndexingState()
        setupNavbar()
        updateNavigationBarTitle()
        tableView.tableHeaderView = setupHeaderView()
        tableView.backgroundColor = .viewBg
        filterButton.isHidden = true
        if shouldReload {
            updateAllFoldersVCData(forceLoad: true)
            shouldReload = false
        }
        if isRootFolder {
            myPlacesDelegate?.updateContentScrollView(tableView)
        }
        if !isRootFolder {
            updateData()
        } else if !hasReceivedFirstBatch {
            if !isLoadingInProgress {
                reloadTracks()
            }
        } else if isIndexingInProgress() || isIndexingRowShown {
            updateData()
        }
    }

    private func canRenderFromInheritedTree() -> Bool {
        guard !isRootFolder, rootFolder != nil else { return false }
        return isSmartFolder || getTrackFolderByPath(currentFolderPath) != nil
    }

    // The loader reports a batch every few files and each refresh rebuilds the whole table
    // model, so progress updates are coalesced. The final callbacks force one through.
    private func propagateLoaderRefresh(force: Bool = false) {
        if force {
            loaderRefreshTimer?.invalidate()
            loaderRefreshTimer = nil
            performLoaderRefresh()
            return
        }

        guard loaderRefreshTimer == nil else { return }

        let elapsed = ProcessInfo.processInfo.systemUptime - lastLoaderRefreshTime
        if elapsed >= Self.loaderRefreshInterval {
            performLoaderRefresh()
            return
        }

        let timer = Timer(timeInterval: Self.loaderRefreshInterval - elapsed, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.loaderRefreshTimer = nil
            self.performLoaderRefresh()
        }
        RunLoop.main.add(timer, forMode: .common)
        loaderRefreshTimer = timer
    }

    private func performLoaderRefresh() {
        lastLoaderRefreshTime = ProcessInfo.processInfo.systemUptime
        refreshTracksListFromLoader()
        guard let top = navigationController?.viewControllers.last as? TracksViewController,
              top !== self else {
            return
        }
        top.rootFolder = rootFolder
        top.currentFolder = top.getTrackFolderByPath(top.currentFolderPath) ?? rootFolder
        top.refreshTracksListFromLoader()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.keyboardDismissMode = .onDrag
        tableView.tintColor = .iconColorActive
        tableView.allowsMultipleSelectionDuringEditing = true
        addRefreshControl()
        if canRenderFromInheritedTree() {
            hasReceivedFirstBatch = true
            isLoadingInProgress = false
        } else {
            reloadTracks(forceLoad: true)
        }

        if isRootFolder && rootFolder.getTrackItems().isEmpty && rootFolder.getSubFolders().isEmpty {
            configureFolders()
        }
        if !isRootFolder {
            view.backgroundColor = tableView.backgroundColor
        }
        
        sortMode = getTracksSortMode()
        sortModeForSearch = getSearchTracksSortMode()
        tableView.register(UINib(nibName: OAButtonTableViewCell.reuseIdentifier, bundle: nil), forCellReuseIdentifier: OAButtonTableViewCell.reuseIdentifier)
        tableView.register(UINib(nibName: OATwoButtonsTableViewCell.reuseIdentifier, bundle: nil), forCellReuseIdentifier: OATwoButtonsTableViewCell.reuseIdentifier)
        tableView.register(UINib(nibName: OASimpleTableViewCell.reuseIdentifier, bundle: nil), forCellReuseIdentifier: OASimpleTableViewCell.reuseIdentifier)
        tableView.register(UINib(nibName: OALargeImageTitleDescrTableViewCell.reuseIdentifier, bundle: nil), forCellReuseIdentifier: OALargeImageTitleDescrTableViewCell.reuseIdentifier)
        tableView.register(FreeBackupBannerCell.self, forCellReuseIdentifier: FreeBackupBannerCell.reuseIdentifier)
        
        registerObservers()
    }
    
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        navigationItem.searchController = nil
        definesPresentationContext = true
        reloadTableViewOnAppearIfNeeded()
        startIndexingProgressTimerIfNeeded()
    }
    
    override func viewWillDisappear(_ animated: Bool) {
        stopIndexingProgressTimer()
        loaderRefreshTimer?.invalidate()
        loaderRefreshTimer = nil
        if !isRootFolder {
            navigationItem.searchController = nil
        }
        definesPresentationContext = false
        super.viewWillDisappear(animated)
    }

    deinit {
        if isLoadingInProgress {
            asyncLoader?.cancel()
        }
        indexingProgressTimer?.invalidate()
        loaderRefreshTimer?.invalidate()
        unregisterNotificationsAndObservers()
    }
    
    func setFolderToOpenAfterLoad(_ selectedFolderPath: String) {
        folderPathToOpenAfterLoad = selectedFolderPath
    }

    func resetScrollPosition() {
        if let tableHeaderView = tableView.tableHeaderView {
            tableView.scrollRectToVisible(tableHeaderView.frame, animated: false)
            return
        }

        let indexPath = IndexPath(row: 0, section: 0)
        guard tableView.numberOfSections > indexPath.section,
              tableView.numberOfRows(inSection: indexPath.section) > indexPath.row else {
            return
        }

        tableView.scrollToRow(at: indexPath, at: .top, animated: false)
    }
    
    func navigateToSubfolder(_ absolutePath: String?) {
        let gpxPath = app.gpxPath ?? ""

        if absolutePath == nil || absolutePath?.isEmpty == true || absolutePath == gpxPath {
            folderPathToOpenAfterLoad = nil
            updateAllFoldersVCData(forceLoad: true)
            return
        }
        
        folderPathToOpenAfterLoad = absolutePath
        
        guard rootFolder.getFlattenedSubFolders().contains(where: {
            $0.getDirFile().path() == absolutePath
        }) else { return }
        
        openSubfolderIfNeeded()
    }
    
    private func registerObservers() {
        addObserver(OAAutoObserverProxy(self, withHandler: #selector(onObservedRecordedTrackChanged), andObserve: app.trackRecordingObservable))
        addObserver(OAAutoObserverProxy(self, withHandler: #selector(onObservedRecordedTrackChanged), andObserve: app.trackStartStopRecObservable))
        NotificationCenter.default.addObserver(self, selector: #selector(didFinishImport), name: NSNotification.Name.OAGPXImportUIHelperDidFinishImport, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(onBackupPurchasesChanged), name: .OAIAPProductPurchased, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(onBackupPurchasesChanged), name: .OAIAPProductsRestored, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(onBackupPurchasesChanged), name: .OADiscountInfoUpdated, object: nil)
        let updateDistanceAndDirectionSelector = #selector(updateDistanceAndDirection as () -> Void)
        addObserver(OAAutoObserverProxy(self, withHandler: updateDistanceAndDirectionSelector, andObserve: app.locationServices.updateLocationObserver))
        addObserver(OAAutoObserverProxy(self, withHandler: updateDistanceAndDirectionSelector, andObserve: app.locationServices.updateHeadingObserver))
    }
    
    private func addObserver(_ observer: OAAutoObserverProxy) {
        observers.append(observer)
    }
    
    private func unregisterNotificationsAndObservers() {
        observers.forEach { $0.detach() }
        NotificationCenter.default.removeObserver(self, name: .OAIAPProductPurchased, object: nil)
        NotificationCenter.default.removeObserver(self, name: .OAIAPProductsRestored, object: nil)
        NotificationCenter.default.removeObserver(self, name: .OADiscountInfoUpdated, object: nil)
    }
    
    private func reloadTableViewOnAppearIfNeeded() {
        guard shouldReloadTableView else { return }
        generateData()
        tableView.reloadData()
        shouldReloadTableView = false
    }
    
    private func reloadTracks(forceLoad: Bool = false) {
        if isLoadingInProgress {
            asyncLoader?.cancel()
        }
        isLoadingInProgress = false

        if !(tableView.refreshControl?.isRefreshing ?? false) {
            hasReceivedFirstBatch = false
        }
        let file = KFile(filePath: OsmAndApp.swiftInstance().gpxPath)
        rootFolder = OsmAndShared.TrackFolder(dirFile: file, parentFolder: nil)
        loaderRootFolder = rootFolder
        
        let kotlinEmptyArray: KotlinArray<KotlinUnit> = [].toKotlinArray()
        
        asyncLoader = TrackFolderLoaderTask(folder: rootFolder, listener: self, forceLoad: forceLoad)
        asyncLoader?.execute(params: kotlinEmptyArray)
        isLoadingInProgress = true
    }
    
    private func updateData(isEditing: Bool? = nil) {
        generateData(isEditing: isEditing)
        tableView.reloadData()
        setupTableFooter(isEditing: isEditing)
        updateIndexingRingProgress()
        startIndexingProgressTimerIfNeeded()
    }
    
    private func updateAllFoldersVCData(forceLoad: Bool = false) {
        (smartFolderHelper.getSmartFolders() as? [SmartFolder])?.forEach { smartFolderHelper.refreshSmartFolder(smartFolder: $0) }
        reloadTracks(forceLoad: forceLoad)

        if let hostVCDelegate {
            hostVCDelegate.updateHostVCWith(rootFolder: rootFolder, visibleTracksFolder: visibleTracksFolder)
        }
    }
    
    private func updateSearchResultsWithFilteredTracks() {
        guard isSearchActive else { return }
        baseFilters?.updateFilteredTracks(newTracks: rootFolder.getFlattenedTrackItems())
        baseFiltersResult = baseFilters?.performFiltering()
    }
    
    private func generateData(isEditing: Bool? = nil) {
        let isEditing = isEditing ?? tableView.isEditing
        tableData.clearAllData()
        var recordingTracksSection: OATableSectionData?
        let mainSection = tableData.createNewSection()
        if isSearchActive || isSelectionModeInSearch || isEditFilterActive {
            if let allTracks = baseFiltersResult?.values ?? (isSmartFolder ? smartFolder?.getTrackItems() : nil) {
                if allTracks.isEmpty {
                    let emptyFilterBannerRow = mainSection.createNewRow()
                    emptyFilterBannerRow.cellType = OALargeImageTitleDescrTableViewCell.reuseIdentifier
                    emptyFilterBannerRow.key = emptyFilterFolderKey
                    emptyFilterBannerRow.title = localizedString("no_matched_tracks")
                    emptyFilterBannerRow.descr = localizedString("no_matched_tracks_descr")
                    emptyFilterBannerRow.iconName = "ic_custom_search"
                    emptyFilterBannerRow.iconTintColor = .iconColorSecondary
                } else {
                    let sortedTracks = TracksSortModeHelper.sortTracksWithMode(allTracks, mode: isEditFilterActive ? sortMode : sortModeForSearch)
                    sortedTracks.forEach { createRowFor(trackItem: $0, section: mainSection) }
                }
            }
        } else {
            if !isEditing {
                if isRootFolder && iapHelper.trackRecording.isActive() {
                    tableData.addSection(OATableSectionData(), at: 0)
                    recordingTracksSection = tableData.sectionData(for: 0)
                    
                    if let recordingTracksSection {
                        if settings.mapSettingTrackRecording {
                            let currentRecordingTrackRow = recordingTracksSection.createNewRow()
                            currentRecordingTrackRow.cellType = OATwoButtonsTableViewCell.reuseIdentifier
                            currentRecordingTrackRow.key = recordingTrackKey
                            currentRecordingTrackRow.title = localizedString("recorded_track")
                            currentRecordingTrackRow.descr = OAGPXUIHelper.getGPXStatisticString(for: nil,
                                                                                                 totalDistance: savingHelper.distance,
                                                                                                 timeSpan: Int(savingHelper.currentTrack.getAnalysis(fileTimestamp: 0).timeSpan),
                                                                                                 wptPoints: savingHelper.points)
                            let isVisible = settings.mapSettingShowRecordingTrack.get()
                            currentRecordingTrackRow.setObj(isVisible, forKey: isVisibleKey)
                            currentRecordingTrackRow.iconName = "ic_custom_track_recordable"
                            currentRecordingTrackRow.iconTintColor = isVisible ? .iconColorActive : .iconColorDefault
                            currentRecordingTrackRow.setObj(localizedString("ic_custom_stop"), forKey: buttonIconKey)
                            currentRecordingTrackRow.setObj(ButtonActionNumberTag.pause.rawValue, forKey: buttonActionNumberTagKey)
                            currentRecordingTrackRow.setObj(localizedString("ic_custom_download"), forKey: secondButtonIconKey)
                            currentRecordingTrackRow.setObj(ButtonActionNumberTag.save.rawValue, forKey: secondButtonActionNumberTagKey)
                        } else {
                            if savingHelper.hasData() {
                                let currentPausedTrackRow = recordingTracksSection.createNewRow()
                                currentPausedTrackRow.cellType = OATwoButtonsTableViewCell.reuseIdentifier
                                currentPausedTrackRow.key = recordingTrackKey
                                currentPausedTrackRow.title = localizedString("recorded_track")
                                currentPausedTrackRow.descr = OAGPXUIHelper.getGPXStatisticString(for: nil,
                                                                                                  totalDistance: savingHelper.distance,
                                                                                                  timeSpan: Int(savingHelper.currentTrack.getAnalysis(fileTimestamp: 0).timeSpan), wptPoints: savingHelper.points)
                                let isVisible = settings.mapSettingShowRecordingTrack.get()
                                currentPausedTrackRow.setObj(isVisible, forKey: isVisibleKey)
                                currentPausedTrackRow.iconName = "ic_custom_track_recordable"
                                currentPausedTrackRow.iconTintColor = isVisible ? .iconColorActive : .iconColorDefault
                                currentPausedTrackRow.setObj(localizedString("ic_custom_play"), forKey: buttonIconKey)
                                currentPausedTrackRow.setObj(ButtonActionNumberTag.startRecording.rawValue, forKey: buttonActionNumberTagKey)
                                currentPausedTrackRow.setObj(localizedString("ic_custom_download"), forKey: secondButtonIconKey)
                                currentPausedTrackRow.setObj(ButtonActionNumberTag.save.rawValue, forKey: secondButtonActionNumberTagKey)
                            } else {
                                let recordNewTrackRow = recordingTracksSection.createNewRow()
                                recordNewTrackRow.cellType = OAButtonTableViewCell.reuseIdentifier
                                recordNewTrackRow.key = recordingTrackKey
                                recordNewTrackRow.title = localizedString("new_track")
                                recordNewTrackRow.descr = localizedString("not_recorded")
                                recordNewTrackRow.iconName = "ic_custom_trip"
                                recordNewTrackRow.iconTintColor = .iconColorDefault
                                recordNewTrackRow.setObj(localizedString("start_recording"), forKey: buttonTitleKey)
                                recordNewTrackRow.setObj(localizedString("ic_custom_play"), forKey: buttonIconKey)
                                recordNewTrackRow.setObj(ButtonActionNumberTag.startRecording.rawValue, forKey: buttonActionNumberTagKey)
                                let isVisible = settings.mapSettingShowRecordingTrack.get()
                                recordNewTrackRow.setObj(isVisible, forKey: isVisibleKey)
                                recordNewTrackRow.setObj(isVisible ? .iconColorActive : UIColor.iconColorDefault, forKey: colorKey)
                            }
                        }
                    }
                }
            }
            
            if let currentTrackFolder = (isVisibleOnMapFolder ? visibleTracksFolder : getTrackFolderByPath(currentFolderPath)) {
                if currentTrackFolder.getSubFolders().isEmpty && currentTrackFolder.getTrackItems().isEmpty && !isEditing {
                let emptyFolderBannerRow = mainSection.createNewRow()
                emptyFolderBannerRow.cellType = OALargeImageTitleDescrTableViewCell.reuseIdentifier
                emptyFolderBannerRow.title = localizedString(isRootFolder ? "my_places_no_tracks_title_root" : "my_places_no_tracks_title")
                emptyFolderBannerRow.descr = localizedString(isRootFolder ? "my_places_no_tracks_descr_root" : "my_places_no_tracks_descr_root")
                emptyFolderBannerRow.iconName = "ic_custom_folder_open"
                emptyFolderBannerRow.iconTintColor = .iconColorSecondary
                emptyFolderBannerRow.setObj(localizedString("shared_string_import"), forKey: buttonTitleKey)
            } else {
                if isRootFolder && !isEditing {
                    if recordingTracksSection == nil {
                        tableData.addSection(OATableSectionData(), at: 0)
                        recordingTracksSection = tableData.sectionData(for: 0)
                    }
                    if let recordingTracksSection {
                        let visibleTracksFolderRow = recordingTracksSection.createNewRow()
                        visibleTracksFolderRow.cellType = OASimpleTableViewCell.reuseIdentifier
                        visibleTracksFolderRow.key = visibleTracksKey
                        visibleTracksFolderRow.title = localizedString("tracks_on_map")
                        visibleTracksFolderRow.iconName = "ic_custom_map_pin"
                        visibleTracksFolderRow.setObj(UIColor.iconColorActive, forKey: colorKey)
                        visibleTracksFolderRow.descr = TracksSortModeHelper.formattedTracksCount(settings.mapSettingVisibleGpx.get().count)
                    }
                }
                
                if !isSmartFolder {
                    let trackFolders: [TrackFolder] = currentTrackFolder.getSubFolders()
                    let smartFolders: [SmartFolder] = isRootFolder ? (smartFolderHelper.getSmartFolders() as! [SmartFolder]) : []
                    let allFolders: [SortableFolder] = trackFolders + smartFolders
                    let sortedFolders = TracksSortModeHelper.sortFoldersWithMode(allFolders, mode: sortMode)
                    for folder in sortedFolders {
                        createRowFor(folder: folder, section: mainSection)
                    }
                }
                
                if isSmartFolder {
                    if let group = organizedGroup {
                        let sortedTracks = TracksSortModeHelper.sortTracksWithMode(group.getTrackItems(), mode: sortMode)
                        for trackItem in sortedTracks {
                            createRowFor(trackItem: trackItem, section: mainSection)
                        }
                    } else if !isEditFilterActive && smartFolder.organizeByParams != nil {
                        let groups = smartFolder.getOrganizedTrackItems()
                        if groups.isEmpty {
                            let smartTrackItems = smartFolder.getTrackItems()
                            if smartTrackItems.isEmpty && !isIndexingInProgress() {
                                let emptySmartFolderBannerRow = mainSection.createNewRow()
                                emptySmartFolderBannerRow.cellType = OALargeImageTitleDescrTableViewCell.reuseIdentifier
                                emptySmartFolderBannerRow.key = emptySmartFolderKey
                                emptySmartFolderBannerRow.title = localizedString("empty_smart_folder_title")
                                emptySmartFolderBannerRow.descr = localizedString("empty_smart_folder_descr")
                                emptySmartFolderBannerRow.iconName = "ic_custom_folder_open"
                                emptySmartFolderBannerRow.iconTintColor = .iconColorSecondary
                                emptySmartFolderBannerRow.setObj(localizedString("edit_filter"), forKey: buttonTitleKey)
                            } else {
                                TracksSortModeHelper.sortTracksWithMode(smartTrackItems, mode: sortMode).forEach { createRowFor(trackItem: $0, section: mainSection) }
                            }
                        } else {
                            let sortedGroups = sortOrganizedGroups(groups)
                            for group in sortedGroups {
                                createRowFor(organizedGroup: group, section: mainSection)
                            }
                        }
                    } else {
                        let smartTrackItems = smartFolder.getTrackItems()
                        if !isEditFilterActive && smartTrackItems.isEmpty && !isIndexingInProgress() {
                            let emptySmartFolderBannerRow = mainSection.createNewRow()
                            emptySmartFolderBannerRow.cellType = OALargeImageTitleDescrTableViewCell.reuseIdentifier
                            emptySmartFolderBannerRow.key = emptySmartFolderKey
                            emptySmartFolderBannerRow.title = localizedString("empty_smart_folder_title")
                            emptySmartFolderBannerRow.descr = localizedString("empty_smart_folder_descr")
                            emptySmartFolderBannerRow.iconName = "ic_custom_folder_open"
                            emptySmartFolderBannerRow.iconTintColor = .iconColorSecondary
                            emptySmartFolderBannerRow.setObj(localizedString("edit_filter"), forKey: buttonTitleKey)
                        } else {
                            TracksSortModeHelper.sortTracksWithMode(smartTrackItems, mode: sortMode).forEach { createRowFor(trackItem: $0, section: mainSection) }
                        }
                    }
                } else {
                    let sortedTracks = TracksSortModeHelper.sortTracksWithMode(currentTrackFolder.getTrackItems(), mode: sortMode)
                    for trackItem in sortedTracks {
                        createRowFor(trackItem: trackItem, section: mainSection)
                    }
                }
            }
            }
        }

        addCalculatingStatsSectionIfNeeded(isEditing: isEditing)
        addBackupPromoSectionIfNeeded(isEditing: isEditing)

        let lastNonEmptySection = mainSection.rowCount() > 0 ? mainSection : recordingTracksSection
        if let lastNonEmptySection, lastNonEmptySection.rowCount() > 0 {
            let lastRow = lastNonEmptySection.getRow(lastNonEmptySection.rowCount() - 1)
            lastRow.setObj(true, forKey: isFullWidthSeparatorKey)
        }
    }
    
    fileprivate func createRowFor(folder: SortableFolder, section: OATableSectionData) {
        let folderRow = section.createNewRow()
        let folderName = folder.getDirName(includingSubdirs: false)
        folderRow.cellType = OASimpleTableViewCell.reuseIdentifier
        folderRow.title = folderName
        if let trackFolder = folder as? TrackFolder {
            folderRow.setObj(UIColor.iconColorSelected, forKey: colorKey)
            folderRow.key = tracksFolderKey
            folderRow.setObj(trackFolder.relativePath, forKey: pathKey)
            folderRow.iconName = "ic_custom_folder"
            let tracksCount = trackFolder.totalTracksCount
            folderRow.setObj(tracksCount, forKey: tracksCountKey)
            folderRow.descr = TracksSortModeHelper.descriptionForFolder(folder: trackFolder, currentFolderPath: currentFolderPath)
        } else if let smartFolder = folder as? SmartFolder {
            folderRow.setObj(UIColor.iconColorActive, forKey: colorKey)
            folderRow.key = tracksSmartFolderKey
            folderRow.iconName = "ic_custom_folder_smart"
            let tracksCount = smartFolder.getTrackItems().count
            folderRow.setObj(tracksCount, forKey: tracksCountKey)
            folderRow.descr = TracksSortModeHelper.formattedTracksCount(tracksCount)
        }
    }
    
    private func organizedGroupTitle(_ group: OrganizedTracksGroup) -> String {
        guard let rangeParams = smartFolder?.organizeByParams as? OrganizeByRangeParams else {
            return group.getName()
        }
        let type = group.getType()
        let units = type.getDisplayUnits()
        let startBase = group.getComparisonValue()
        let endBase = startBase + rangeParams.stepSize
        let from = Int(units.fromBase(value: startBase).rounded())
        let to = Int(units.fromBase(value: endBase).rounded())
        let symbol = units.getSymbol()
        return "\(from)–\(to) \(symbol)"
    }

    private func createRowFor(organizedGroup: OrganizedTracksGroup, section: OATableSectionData) {
        let row = section.createNewRow()
        row.cellType = OASimpleTableViewCell.reuseIdentifier
        row.key = organizedGroupKey
        row.title = organizedGroupTitle(organizedGroup)
        row.descr = TracksSortModeHelper.formattedTracksCount(organizedGroup.getTrackItems().count)
        if organizedGroup.getType() == .activity {
            row.icon = UIImage.routeActivityIcon(organizedGroup.getIconName(), fallback: .templateImageNamed("ic_custom_activity"))
        } else {
            row.iconName = organizedGroup.getType().iconName
        }
        row.setObj(UIColor.iconColorActive, forKey: colorKey)
        row.setObj(organizedGroup, forKey: organizedGroupKey)
    }

    fileprivate func createRowFor(trackItem: TrackItem, section: OATableSectionData) {
        let trackRow = section.createNewRow()
        let shouldShowFolderInfo = isSmartFolder || isSearchActive || isSelectionModeInSearch
        let relativePath = trackItem.gpxFilePath

        trackRow.cellType = OASimpleTableViewCell.reuseIdentifier
        trackRow.key = trackKey
        trackRow.title = trackItem.name
        trackRow.setObj(trackItem, forKey: trackObjectKey)
        trackRow.setObj(relativePath as Any, forKey: pathKey)
        trackRow.setObj(trackItem.gpxFileName, forKey: fileNameKey)
        trackRow.iconName = "ic_custom_trip"
        let isVisible = !relativePath.isEmpty && settings.isGpxVisible(relativePath)
        trackRow.setObj(isVisible, forKey: isVisibleKey)
        trackRow.setObj(trackIconColor(for: trackItem, isVisible: isVisible), forKey: colorKey)
        trackRow.setObj(TracksSortModeHelper.getTrackDescription(trackItem: trackItem, sortMode: isSearchActive || isSelectionModeInSearch ? sortModeForSearch : sortMode, includeFolderInfo: shouldShowFolderInfo), forKey: trackSortDescrKey)
    }

    private func trackIconColor(for trackItem: TrackItem, isVisible: Bool) -> UIColor {
        if tableView.isEditing, let dataItem = trackItem.dataItem,
           selectedTracks.contains(where: { $0.gpxFilePath == dataItem.gpxFilePath }) {
            return .iconColorActive
        } else {
            return isVisible ? .iconColorActive : .iconColorDefault
        }
    }

    private func updateTrackRowIconColor(at indexPath: IndexPath) {
        let item = tableData.item(for: indexPath)
        guard item.key == trackKey, let track = item.obj(forKey: trackObjectKey) as? TrackItem else {
            return
        }

        let color = trackIconColor(for: track, isVisible: item.bool(forKey: isVisibleKey))
        item.setObj(color, forKey: colorKey)
        (tableView.cellForRow(at: indexPath) as? OASimpleTableViewCell)?.leftIconView.tintColor = color
    }

    private func setupNavbar() {
        navigationController?.setDefaultNavigationBarAppearance()
        if tableView.isEditing {
            hideBackButton(true)
            let cancelBarButton = OABaseNavbarViewController.createRightNavbarButton(localizedString("shared_string_cancel"), icon: nil, color: .label, action: #selector(onNavbarCancelButtonClicked), target: self, menu: nil)
            cancelBarButton?.accessibilityLabel = localizedString("shared_string_cancel")
            navigationController?.navigationBar.topItem?.leftBarButtonItem = cancelBarButton
            navigationItem.leftBarButtonItem = cancelBarButton
        } else if isEditFilterActive {
            hideBackButton(true)
            let editFilterCancelBarButton = OABaseNavbarViewController.createRightNavbarButton(localizedString("shared_string_cancel"), icon: nil, color: .label, action: #selector(onNavbarEditFilterCancelButtonClicked), target: self, menu: nil)
            navigationController?.navigationBar.topItem?.leftBarButtonItem = editFilterCancelBarButton
            navigationItem.leftBarButtonItem = editFilterCancelBarButton
            let doneBarButton = OABaseNavbarViewController.createRightNavbarButton(localizedString("shared_string_done"), icon: nil, color: .label, action: #selector(onNavbarDoneButtonClicked), target: self, menu: nil)
            navigationController?.navigationBar.topItem?.rightBarButtonItem = doneBarButton
            navigationItem.rightBarButtonItem = doneBarButton
        } else {
            hideBackButton(false)
            navigationController?.navigationBar.topItem?.leftBarButtonItem = nil
            navigationItem.leftBarButtonItem = nil
        }
        
        if !isRootFolder {
            navigationController?.setNavigationBarHidden(false, animated: false)
            navigationItem.searchController = nil
        }
        if !isEditFilterActive {
            setupNavBarMenuButton()
        }
    }
    
    private func hideBackButton(_ hide: Bool) {
        if !isRootFolder {
            navigationItem.hidesBackButton = hide
        } else {
            myPlacesDelegate?.showBackButton(!hide)
        }
    }
    
    private func setupSearchControllerIfChildFolder() {
        guard !isRootFolder else { return }
        setupSearchController()
    }
    
    private func updateNavigationBarTitle() {
        var title: String = currentFolder?.getDirName(includingSubdirs: false) ?? localizedString("shared_string_gpx_tracks")
        if tableView.isEditing {
            let totalSelectedTracks = selectedTracks.count
            let totalSelectedFolders = selectedFolders.count
            let totalSelectedItems = totalSelectedTracks + totalSelectedFolders
            if totalSelectedItems == 0 {
                title = localizedString("select_items")
            } else {
                let tracksInSelectedFolders = selectedFolders.reduce(0) { result, folderName -> Int in
                    if let folder = currentFolder.getFlattenedSubFolders().first(where: { $0.getDirName(includingSubdirs: false) == folderName }) {
                        return result + Int(folder.totalTracksCount)
                    }
                    return result
                }
                
                let totalTracks = totalSelectedTracks + tracksInSelectedFolders
                title = String.localizedStringWithFormat(NSLocalizedString("selected_items_count", comment: ""), totalSelectedItems, NumberFormatter.localizedCount(totalSelectedItems)).lowercased()
                if totalTracks > 0 {
                    title = String(format: localizedString("ltr_or_rtl_combine_with_brackets"), title, TracksSortModeHelper.formattedTracksCount(totalTracks))
                }
            }
        } else if isRootFolder {
            title = localizedString("shared_string_gpx_tracks")
        } else if isVisibleOnMapFolder {
            title = localizedString("tracks_on_map")
        } else if isSmartFolder {
            if let organizedGroup {
                title = organizedGroupTitle(organizedGroup)
            } else {
                title = isEditFilterActive ? localizedString("edit_filter") : smartFolder.getDirName(includingSubdirs: false)
            }
        }
        
        if !isRootFolder {
            navigationItem.title = title
        } else {
            myPlacesDelegate?.updateTitle(title, hideSubtitle: !isRootFolder || tableView.isEditing)
        }
    }
    
    private func setupNavBarMenuButton() {
        var menuActions: [UIMenuElement] = []
        if !tableView.isEditing {
            let selectAction = UIAction(title: localizedString("shared_string_select"), image: .icCustomSelectOutlined) { [weak self] _ in
                self?.onNavbarSelectButtonClicked()
            }
            let selectActionWithDivider = UIMenu(title: "", options: .displayInline, children: [selectAction])
            menuActions.append(selectActionWithDivider)
            if isSmartFolder {
                let isGeneralView = organizedGroup == nil
                let refreshSmartFolderAction = UIAction(title: localizedString("shared_string_refresh"), image: .icCustomUpdate) { [weak self] _ in
                    self?.onNavbarRefreshSmartFolderButtonClicked()
                }
                let refreshSmartFolderActionWithDivider = UIMenu(title: "", options: .displayInline, children: [refreshSmartFolderAction])
                menuActions.append(refreshSmartFolderActionWithDivider)
                if isGeneralView {
                    let editFilterSmartFolderAction = UIAction(title: localizedString("edit_filter"), image: .icCustomParameters) { [weak self] _ in
                        self?.onNavbarEditFilterSmartFolderButtonClicked()
                    }
                    let organizeByAction = UIAction(title: localizedString("organize_by"), image: .icCustomTracksOrganize) { [weak self] _ in
                        self?.onNavbarOrganizeBySmartFolderButtonClicked()
                    }
                    let editFilterSmartFolderActionWithDivider = UIMenu(title: "", options: .displayInline, children: [editFilterSmartFolderAction])
                    let organizeByActionWithDivider = UIMenu(title: "", options: .displayInline, children: [organizeByAction])
                    menuActions.append(contentsOf: [editFilterSmartFolderActionWithDivider, organizeByActionWithDivider])
                }
            } else {
                let addFolderAction = UIAction(title: localizedString("add_folder"), image: .icCustomFolderAddOutlined) { [weak self] _ in
                    self?.onNavbarAddFolderButtonClicked()
                }
                var addSmartFolderAction: UIAction?
                if isRootFolder {
                    addSmartFolderAction = UIAction(title: localizedString("add_smart_folder"), image: .icCustomFolderSmartOutlined) { [weak self] _ in
                        self?.onNavbarAddSmartFolderButtonClicked()
                    }
                }
                var folderActions: [UIAction] = [addFolderAction]
                if let smartAction = addSmartFolderAction {
                    folderActions.append(smartAction)
                }
                let importAction = UIAction(title: localizedString("shared_string_import"), image: .icCustomImportOutlined) { [weak self] _ in
                    self?.onNavbarImportButtonClicked()
                }
                let sortSubfoldersActions = createSortMenu(isSortingSubfolders: true)
                
                let addFolderActionWithDivider = UIMenu(title: "", options: .displayInline, children: folderActions)
                let importActionWithDivider = UIMenu(title: "", options: .displayInline, children: [importAction])
                let sortSubfoldersActionWithDivider = UIMenu(title: "", options: .displayInline, children: [sortSubfoldersActions])
                menuActions.append(contentsOf: [addFolderActionWithDivider, importActionWithDivider, sortSubfoldersActionWithDivider])
            }
        } else {
            return
        }
        
        let menu = UIMenu(title: "", image: nil, children: menuActions)
        if !isSearchActive, !tableView.isEditing {
            let searchIcon = UIImage(systemName: "magnifyingglass",
                                     withConfiguration: UIImage.SymbolConfiguration(hierarchicalColor: .textColorPrimary))
            let searchBarButton = UIBarButtonItem(image: searchIcon,
                                                  style: .plain,
                                                  target: self,
                                                  action: #selector(onSearchButtonClicked))
            if #available(iOS 26.0, *) {
                searchBarButton.style = .prominent
                searchBarButton.tintColor = .clear
            }
            let actionsBarButton = UIBarButtonItem(image: .init(systemName: "ellipsis.circle"), menu: menu)
            actionsBarButton.tintColor = .textColorPrimary
            navigationController?.navigationBar.topItem?.setRightBarButtonItems([actionsBarButton, searchBarButton], animated: false)
            navigationItem.setRightBarButtonItems([actionsBarButton, searchBarButton], animated: false)
        } else {
            let actionsBarButton = UIBarButtonItem(image: .init(systemName: "ellipsis.circle"), menu: menu)
            actionsBarButton.tintColor = .textColorPrimary
            navigationController?.navigationBar.topItem?.setRightBarButtonItems([actionsBarButton], animated: false)
            navigationItem.setRightBarButtonItems([actionsBarButton], animated: false)
        }
    }
    
    private func setupHeaderView() -> UIView? {
        let headerView = UIView(frame: .init(x: 0, y: 0, width: tableView.frame.width, height: 44))
        headerView.backgroundColor = .clear

        let sortFilterRow = UIView()
        sortFilterRow.addSubview(filterButton)
        sortFilterRow.addSubview(sortButton)
        filterButton.translatesAutoresizingMaskIntoConstraints = false
        sortButton.translatesAutoresizingMaskIntoConstraints = false
        sortFilterRow.translatesAutoresizingMaskIntoConstraints = false
        headerView.addSubview(sortFilterRow)

        NSLayoutConstraint.activate([
            sortFilterRow.topAnchor.constraint(equalTo: headerView.topAnchor),
            sortFilterRow.bottomAnchor.constraint(equalTo: headerView.bottomAnchor),
            sortFilterRow.leadingAnchor.constraint(equalTo: headerView.layoutMarginsGuide.leadingAnchor),
            sortFilterRow.trailingAnchor.constraint(equalTo: headerView.layoutMarginsGuide.trailingAnchor),

            sortFilterRow.heightAnchor.constraint(equalToConstant: 44),
            filterButton.trailingAnchor.constraint(equalTo: sortFilterRow.trailingAnchor),
            filterButton.topAnchor.constraint(equalTo: sortFilterRow.topAnchor),
            filterButton.bottomAnchor.constraint(equalTo: sortFilterRow.bottomAnchor),
            sortButton.leadingAnchor.constraint(equalTo: sortFilterRow.leadingAnchor),
            sortButton.topAnchor.constraint(equalTo: sortFilterRow.topAnchor),
            sortButton.bottomAnchor.constraint(equalTo: sortFilterRow.bottomAnchor),
            sortButton.trailingAnchor.constraint(lessThanOrEqualTo: filterButton.leadingAnchor)
        ])

        return headerView
    }
    
    private func updateFilterButtonVisibility(filterIsActive: Bool) {
        filterButton.isHidden = !filterIsActive
    }
    
    private func updateFilterButton() {
        var baseTitle = localizedString("filter_current_poiButton")
        var baseIcon: UIImage = .icCustomFilter
        if let count = isEditFilterActive ? smartFolder.filters?.count : baseFilters?.getAppliedFiltersCount(), count > 0 {
            baseTitle = String(format: localizedString("ltr_or_rtl_combine_with_brackets"), baseTitle, NumberFormatter.localizedCount(count))
            baseIcon = .icCustomFilterFilled
        }
        
        var currentConfig = filterButton.configuration ?? UIButton.Configuration.plain()
        currentConfig.title = baseTitle
        filterButton.setImage(baseIcon.resizedMenuImage(), for: .normal)
        filterButton.configuration = currentConfig
    }
    
    private func setTracksSortMode(_ sortMode: TracksSortMode, isSortingSubfolders: Bool) {
        var sortModes = settings.getTracksSortModes()
        if isSmartFolder, let smartFolder = smartFolder {
            sortModes[smartFolder.getId()] = sortMode.value
        } else if let folder = currentFolder {
            if !isSortingSubfolders {
                sortModes[folder.relativePath] = sortMode.value
            } else {
                let subFolders = folder.getFlattenedSubFolders()
                for subFolder in subFolders {
                    sortModes[subFolder.relativePath] = sortMode.value
                }
            }
        }
        
        settings.saveTracksSortModes(sortModes)
    }
    
    private func setSearchTracksSortMode(_ sortMode: TracksSortMode) {
        settings.searchTracksSortModes.set(sortMode.value)
    }
    
    private func getTracksSortMode() -> TracksSortMode {
        let sortModes = settings.getTracksSortModes()
        if isSmartFolder, let smartFolder {
            if let sortModeValue = sortModes[smartFolder.getId()] {
                return TracksSortMode.getByValue(sortModeValue)
            }
        } else if let folderName = currentFolder?.relativePath, let sortModeValue = sortModes[folderName] {
            return TracksSortMode.getByValue(sortModeValue)
        }
        
        return TracksSortModeHelper.defaultSortMode(for: currentFolder.getId())
    }
    
    private func getSearchTracksSortMode() -> TracksSortMode {
        let searchSortModeValue = settings.searchTracksSortModes.get()
        return TracksSortMode.getByValue(searchSortModeValue)
    }
    
    private func setupTableFooter(isEditing: Bool? = nil) {
        let isEditing = isEditing ?? tableView.isEditing
        guard !currentFolder.getFlattenedTrackItems().isEmpty, !isSearchActive, !isEditing, !isEditFilterActive, !(isSmartFolder && smartFolder.getTrackItems().isEmpty) else {
            tableView.tableFooterView = nil
            return
        }
        
        let footer = OAUtilities.setupTableHeaderView(withText: getTotalTracksStatistics(), font: .preferredFont(forTextStyle: .footnote), textColor: .textColorSecondary, isBigTitle: false, parentViewWidth: view.frame.width)
        footer.backgroundColor = .clear
        for subview in footer.subviews {
            if let label = subview as? UILabel {
                label.textAlignment = .center
                label.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            }
        }
        
        tableView.tableFooterView = footer
    }
    
    @objc private func filterButtonTapped() {
        if isEditFilterActive {
            baseFilters = TracksSearchFilter(trackItems: Array(smartFolderHelper.getAllAvailableTrackItems()).compactMap { $0 as? TrackItem }, initialFilters: smartFolder.filters ?? [])
            TracksSearchFilter.setRootFolder(rootFolder)
            baseFilters?.addFiltersChangedListener(self)
            baseFiltersResult = baseFilters?.performFiltering()
            isFiltersInitialized = true
        }
        
        guard let baseFilters, let baseFiltersResult else { return }
        let navigationController = UINavigationController(rootViewController: TracksFiltersViewController(baseFilters: baseFilters, baseFiltersResult: baseFiltersResult, smartFolder: isEditFilterActive ? smartFolder : nil))
        navigationController.modalPresentationStyle = .custom
        present(navigationController, animated: true, completion: nil)
    }
    
    private func getTotalTracksStatistics() -> String {
        let folderAnalysis: TrackFolderAnalysis
        if isSmartFolder {
            if let organizedGroup {
                folderAnalysis = organizedGroup.getFolderAnalysis()
            } else {
                guard let smartFolder = smartFolder else { return "" }
                folderAnalysis = smartFolder.getFolderAnalysis()
            }
        } else {
            guard let analysis = getTrackFolderByPath(currentFolderPath)?.getFolderAnalysis() else { return "" }
            folderAnalysis = analysis
        }
        
        let totalDistance = folderAnalysis.totalDistance
        let totalUphill = folderAnalysis.diffElevationUp
        let totalDownhill = folderAnalysis.diffElevationDown
        let totalTime = folderAnalysis.timeSpan
        let totalSizeBytes = folderAnalysis.fileSize
        
        var statistics = "\(localizedString("shared_string_gpx_tracks")) – \(NumberFormatter.localizedCount(folderAnalysis.tracksCount))"
        if let distance = OAOsmAndFormatter.getFormattedDistance(totalDistance) {
            statistics += ", \(localizedString("shared_string_distance").lowercased()) – \(distance)"
        }
        if let uphill = OAOsmAndFormatter.getFormattedAlt(totalUphill) {
            statistics += ", \(localizedString("map_widget_trip_recording_uphill").lowercased()) – \(uphill)"
        }
        if let downhill = OAOsmAndFormatter.getFormattedAlt(totalDownhill) {
            statistics += ", \(localizedString("map_widget_trip_recording_downhill").lowercased()) – \(downhill)"
        }
        if let duration = OAOsmAndFormatter.getFormattedTimeInterval(TimeInterval(totalTime), shortFormat: true) {
            statistics += ", \(localizedString("map_widget_trip_recording_duration").lowercased()) – \(duration)."
        }
        let size = ByteCountFormatter.string(fromByteCount: totalSizeBytes, countStyle: .file)
        statistics += "\n\n\(localizedString("shared_string_total_size")) – \(size)"
        return statistics
    }
    
    private func configureToolbar() {
        if tableView.isEditing {
            configureSelectionNavigationButton()
            configureSelectionToolbar()
            return
        }

        let title = localizedString(isSearchActive ? "shared_string_select" : (areAllItemsSelected() ? "shared_string_deselect_all" : "shared_string_select_all"))
        let action = isSearchActive ? #selector(onSelectToolbarButtonClicked) : #selector(onSelectDeselectAllButtonClicked)
        configureToolbar(withTitle: title, action: action)
    }

    private func shouldHideSearchToolbar() -> Bool {
        !tableView.isEditing && (!isSearchActive || (baseFiltersResult?.count ?? 0) == 0)
    }

    private func updateSearchToolbarVisibility() {
        guard !isEditFilterActive else { return }
        configureToolbar()
        navigationController?.setToolbarHidden(shouldHideSearchToolbar(), animated: true)
    }

    private func configureSelectionNavigationButton() {
        let title = localizedString(areAllItemsSelected() ? "shared_string_deselect_all" : "shared_string_select_all")
        let selectAllButton = UIBarButtonItem(title: title, style: .plain, target: self, action: #selector(onSelectDeselectAllButtonClicked))
        selectAllButton.accessibilityLabel = title
        if isRootFolder {
            myPlacesDelegate?.updateRightBarButtonItems([selectAllButton])
        } else {
            navigationItem.rightBarButtonItems = [selectAllButton]
        }
    }

    private func configureSelectionToolbar() {
        let isSelected = hasSelectedItems()
        let fixedSpacer = UIBarButtonItem(barButtonSystemItem: .fixedSpace, target: nil, action: nil)
        let actionsFixedSpacer = UIBarButtonItem(barButtonSystemItem: .fixedSpace, target: nil, action: nil)
        let flexibleSpacer = UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil)
        let exportButton = UIBarButtonItem(image: .icCustomExportOutlined, style: .plain, target: self, action: #selector(onNavbarExportButtonClicked))
        let moveButton = UIBarButtonItem(image: .icCustomFolderMoveOutlined, style: .plain, target: self, action: #selector(onNavbarMoveButtonClicked))
        let actionsButton = UIBarButtonItem(image: .icCustomOverflowMenuStroke, menu: makeSelectionToolbarMenu())
        let deleteButton = UIBarButtonItem(image: .icCustomTrashOutlined, style: .plain, target: self, action: #selector(onNavbarDeleteButtonClicked))
        deleteButton.tintColor = .iconColorDisruptive
        let items = [exportButton, fixedSpacer, moveButton, actionsFixedSpacer, actionsButton, flexibleSpacer, deleteButton]
        [exportButton, moveButton, actionsButton, deleteButton].forEach { $0.isEnabled = isSelected }
        if isRootFolder {
            myPlacesDelegate?.updateToolbar(with: items)
        } else {
            toolbarItems = items
        }
    }

    private func makeSelectionToolbarMenu() -> UIMenu {
        let showOnMapAction = UIAction(title: localizedString("shared_string_show_on_map"), image: .icCustomMapPinOutlined) { [weak self] _ in
            self?.onNavbarShowOnMapButtonClicked()
        }
        let uploadToOsmAction = UIAction(title: localizedString("upload_to_osm_short"), image: .icCustomUploadToOpenstreetmapOutlined) { [weak self] _ in
            self?.onNavbarUploadToOsmButtonClicked()
        }
        let changeAppearanceAction = UIAction(title: localizedString("change_appearance"), image: .icCustomAppearanceOutlined) { [weak self] _ in
            self?.onNavbarChangeAppearanceButtonClicked()
        }
        let changeActivityAction = UIAction(title: localizedString("change_activity"), image: .icCustomActivityOutlined) { [weak self] _ in
            self?.onNavbarChangeActivityButtonClicked()
        }

        return UIMenu.composedMenu(from: [[changeActivityAction, changeAppearanceAction], [uploadToOsmAction, showOnMapAction]])
    }
    
    private func configureToolbarForeSmartFolders() {
        let title = localizedString("shared_string_reset_all")
        let action = #selector(onResetToolbarButtonClicked)
        configureToolbar(withTitle: title, action: action)
    }
    
    private func configureToolbar(withTitle title: String, action: Selector) {
        let selectDeselectButton = UIBarButtonItem(title: title, style: .plain, target: self, action: action)
        let items = [selectDeselectButton]
        if !isRootFolder {
            toolbarItems = items
        } else {
            myPlacesDelegate?.updateToolbar(with: items)
        }
    }
    
    private func updateDistanceAndDirection(_ forceUpdate: Bool) {
        if isContextMenuVisible {
            shouldReloadTableView = true
            return
        }

        let currentSortMode = isSearchActive || isSelectionModeInSearch ? sortModeForSearch : sortMode
        guard currentSortMode.isCurrentLocationDistanceOriented, forceUpdate || Date.now.timeIntervalSince1970 - (lastUpdate ?? 0) >= 0.5 else {
            return
        }
        
        lastUpdate = Date.now.timeIntervalSince1970
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            guard !self.tableView.isEditing && view.window != nil else {
                shouldReloadTableView = true
                return
            }
            updateData()
        }
    }
    
    private func showErrorAlert(_ text: String) {
        let alert = UIAlertController(title: text, message: nil, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: localizedString("shared_string_ok"), style: .cancel))
        present(alert, animated: true)
    }
    
    private func onRefreshEnd() {
        DispatchQueue.main.async { [weak self] in
            self?.tableView.refreshControl?.endRefreshing()
        }
    }
    
    private func setupSearchController() {
        searchController = UISearchController(searchResultsController: nil)
        searchController.searchResultsUpdater = self
        searchController.searchBar.delegate = self
        searchController.obscuresBackgroundDuringPresentation = false
        searchController.delegate = self
        if #available(iOS 26.0, *) {
            navigationItem.preferredSearchBarPlacement = .stacked
        }
        navigationItem.searchController = searchController
        searchController.isActive = true
        updateSearchController()
    }
    
    private func updateSearchController() {
        guard !isRootFolder || isSmartFolder else { return }
        searchController.searchBar.searchTextField.placeholder = localizedString("search_activity")
    }
    
    private func show(_ viewController: UIViewController) {
        navigationController?.pushViewController(viewController, animated: true)
    }
    
    @objc private func onRefresh() {
        reloadTracks(forceLoad: true)
    }
    
    @objc private func updateDistanceAndDirection() {
        updateDistanceAndDirection(false)
    }
    
    private func openSubfolderIfNeeded() {
        guard let absolutePath = folderPathToOpenAfterLoad else { return }
        folderPathToOpenAfterLoad = nil
        
        let gpxPath = app.gpxPath ?? ""
        if absolutePath.isEmpty || absolutePath == gpxPath { return }
        
        guard let subfolder = rootFolder.getFlattenedSubFolders().first(where: {
            $0.getDirFile().path() == absolutePath
        }) else { return }
        
        let vc = TracksViewController(isRootFolder: false)
        vc.currentFolder = subfolder
        vc.currentFolderPath = subfolder.relativePath
        vc.rootFolder = rootFolder
        vc.indexingTracker = indexingTracker
        vc.visibleTracksFolder = visibleTracksFolder
        vc.hostVCDelegate = self
        navigationController?.pushViewController(vc, animated: true)
    }
    
    // MARK: - Data
    
    private func configureFolders() {
        visibleTracksFolder = TrackFolder(trackFolder: rootFolder)
        currentFolder = getTrackFolderByPath(currentFolderPath) ?? rootFolder
    }
    
    private func getTrackFolderByPath(_ path: String) -> TrackFolder? {
        guard !path.isEmpty else {
            return rootFolder
        }
        return rootFolder.getFlattenedSubFolders().first(where: { $0.getDirFile().path().hasSuffix(path) })
    }
    
    func onOrganizeByParamsApplied() {
        reloadAfterOrganizeByChange()
    }

    func onOrganizeByRangeParamsApplied(type: OrganizeByType, originalParams: OrganizeByParams?) {
        reloadAfterOrganizeByChange()
        let vc = OrganizeByStepSizeViewController(smartFolder: smartFolder, type: type, originalParams: originalParams)
        vc.stepDelegate = self
        showMediumSheetViewController(viewController: vc, isLargeAvailable: true)
    }

    func onStepSizeChanged() {
        reloadAfterOrganizeByChange()
    }

    // MARK: - Navbar Toolbar Actions

    private func showTracksViewControllerForOrganizedGroup(_ group: OrganizedTracksGroup) {
        let vc = TracksViewController(isRootFolder: false, isSmartFolder: true)
        vc.smartFolder = smartFolder
        vc.organizedGroup = group
        vc.rootFolder = rootFolder
        vc.indexingTracker = indexingTracker
        vc.currentFolder = currentFolder
        vc.visibleTracksFolder = visibleTracksFolder
        vc.hostVCDelegate = self
        show(vc)
    }

    private func onNavbarRefreshSmartFolderButtonClicked() {
        smartFolderHelper.refreshSmartFolder(smartFolder: smartFolder)
        reloadTracks(forceLoad: true)
    }

    private func onNavbarOrganizeBySmartFolderButtonClicked() {
        let vc = OrganizeTracksByViewController(smartFolder: smartFolder)
        vc.delegate = self
        let nav = UINavigationController(rootViewController: vc)
        nav.modalPresentationStyle = .fullScreen
        present(nav, animated: true)
    }

    private func reloadAfterOrganizeByChange() {
        if let name = smartFolder?.getName(), let refreshed = smartFolderHelper.getSmartFolder(name: name) {
            smartFolder = refreshed
        }
        resetSortModeForOrganizeByChange()
        smartFolderHelper.refreshSmartFolder(smartFolder: smartFolder)
        updateData()
    }

    private func resetSortModeForOrganizeByChange() {
        let newMode: TracksSortMode
        if smartFolder.organizeByParams != nil {
            let isNumeric = smartFolder?.getOrganizeByType()?.getTrackSortScope() == TracksSortScope.organizedByValue
            newMode = isNumeric ? .shortestDistanceFirst : .nameAZ
        } else {
            newMode = TracksSortModeHelper.defaultSortMode(for: smartFolder.getId())
        }
        setTracksSortMode(newMode, isSortingSubfolders: false)
        sortMode = newMode
        updateSortButtonAndMenu()
    }
    
    @objc private func onNavbarEditFilterSmartFolderButtonClicked() {
        isEditFilterActive = true
        setupNavbar()
        updateNavigationBarTitle()
        updateFilterButtonVisibility(filterIsActive: true)
        updateFilterButton()
        updateData()
        navigationController?.setToolbarHidden(false, animated: true)
        configureToolbarForeSmartFolders()
        setupTableFooter()
    }
    
    @objc private func onNavbarSelectButtonClicked() {
        setEdit(true)
    }
    
    private func onNavbarAddFolderButtonClicked() {
        let alert = UIAlertController(title: localizedString("add_folder"), message: localizedString("access_hint_enter_name"), preferredStyle: .alert)
        alert.addTextField()
        alert.addAction(UIAlertAction(title: localizedString("shared_string_add"), style: .default) { [weak self] _ in
            guard let self else { return }
            if let folderName = alert.textFields?.first?.text {
                if OAUtilities.isValidFileName(folderName) {
                    self.addFolder(folderName)
                } else {
                    self.showErrorAlert(localizedString("incorrect_symbols"))
                }
            }
        })
        alert.addAction(UIAlertAction(title: localizedString("shared_string_cancel"), style: .cancel))
        present(alert, animated: true)
    }
    
    private func onNavbarAddSmartFolderButtonClicked() {
        let alert = UIAlertController(title: localizedString("add_smart_folder"), message: localizedString("access_hint_enter_name"), preferredStyle: .alert)
        alert.addTextField()
        alert.addAction(UIAlertAction(title: localizedString("shared_string_add"), style: .default) { [weak self] _ in
            guard let self else { return }
            if let folderName = alert.textFields?.first?.text {
                if folderName.isEmpty {
                    OAUtilities.showToast(localizedString("empty_name"), details: nil, duration: 4, verticalOffset: 120, in: self.view)
                } else if smartFolderHelper.isSmartFolderPresent(name: folderName) {
                    OAUtilities.showToast(localizedString("smart_folder_name_present"), details: nil, duration: 4, verticalOffset: 120, in: self.view)
                } else {
                    smartFolderHelper.saveNewSmartFolder(name: folderName, filters: nil)
                    updateAllFoldersVCData(forceLoad: true)
                    shouldReload = true
                    showTracksViewControllerForSmartFolder(withName: folderName)
                }
            }
        })
        alert.addAction(UIAlertAction(title: localizedString("shared_string_cancel"), style: .cancel))
        present(alert, animated: true)
    }
    
    private func setEdit(_ edit: Bool) {
        let shouldHideSearch = edit && (isSearchActive || isSelectionModeInSearch)
        if shouldHideSearch {
            isSearchActive = false
            isSelectionModeInSearch = true
        }

        if edit {
            removeRefreshControl()
        } else {
            selectedTracks.removeAll()
            selectedFolders.removeAll()
            isSelectionModeInSearch = false
            addRefreshControl()
            updateSortButtonAndMenu()
        }

        if !edit || !isSelectionModeInSearch {
            updateData(isEditing: edit)
            tableView.layoutIfNeeded()
        }

        tableView.setEditing(edit, animated: true)
        updateVisibleCellsEditingAppearance(edit)
        if shouldHideSearch {
            hideSearch()
        }

        configureToolbar()
        navigationController?.setToolbarHidden(!edit, animated: true)
        myPlacesDelegate?.updateEditMode(edit)
        setupNavbar()
        updateNavigationBarTitle()
    }
    
    @objc private func onNavbarImportButtonClicked() {
        importHelper.onImportClicked(withDestinationFolderPath: currentFolderPath)
    }
    
    @objc private func onNavbarShowOnMapButtonClicked() {
        if hasSelectedItems() {
            var tracksToShow: [String] = []
            tracksToShow.append(contentsOf: selectedTracks.compactMap {
                settings.isGpxVisible($0.gpxFilePath) ? nil : $0.gpxFilePath
            })
            
            for folderName in selectedFolders {
                if let folder = currentFolder.getSubFolders().first(where: { $0.getName() == folderName }) {
                    let folderTracksToShow = folder.getFlattenedTrackItems().compactMap { settings.isGpxVisible($0.gpxFilePath) ? nil : $0.gpxFilePath }
                    tracksToShow.append(contentsOf: folderTracksToShow)
                } else if let smartFolder = smartFolderHelper.getSmartFolder(name: folderName) {
                    let folderTracksToShow = smartFolder.getTrackItems().compactMap { settings.isGpxVisible($0.gpxFilePath) ? nil : $0.gpxFilePath }
                    tracksToShow.append(contentsOf: folderTracksToShow)
                }
            }
            
            if !tracksToShow.isEmpty {
                settings.showGpx(tracksToShow, update: true)
            }
            
            updateAllFoldersVCData(forceLoad: true)
            onNavbarCancelButtonClicked()
        }
    }
    
    @objc private func onNavbarExportButtonClicked() {
        if hasSelectedItems() {
            var allExportFilePaths: [String] = []
            for folderName in selectedFolders {
                if let folder = currentFolder.getSubFolders().first(where: { $0.getDirName(includingSubdirs: false) == folderName }) {
                    let allTracksFilePaths = folder.getFlattenedTrackItems().compactMap({ $0.gpxFilePath }).map { OsmAndApp.swiftInstance().gpxPath.appendingPathComponent($0) }
                    allExportFilePaths.append(contentsOf: allTracksFilePaths)
                } else if let smartFolder = smartFolderHelper.getSmartFolder(name: folderName) {
                    let allTracksFilePaths = smartFolder.getTrackItems().compactMap { $0.gpxFilePath }.map { OsmAndApp.swiftInstance().gpxPath.appendingPathComponent($0) }
                    allExportFilePaths.append(contentsOf: allTracksFilePaths)
                }
            }
            
            allExportFilePaths.append(contentsOf: selectedTracks.map { OsmAndApp.swiftInstance().gpxPath.appendingPathComponent($0.gpxFilePath) })
            let state = OATrackMenuViewControllerState()
            state.openedFromTracksList = true
            onNavbarCancelButtonClicked()
            let exportVC = OAExportItemsViewController(tracks: allExportFilePaths)
            navigationController?.pushViewController(exportVC, animated: true)
        }
    }
    
    @objc private func onNavbarUploadToOsmButtonClicked() {
        if hasSelectedItems() {
            var allTracks: [GpxDataItem] = []
            allTracks.append(contentsOf: selectedTracks)
            for folderName in selectedFolders {
                if let folder = currentFolder.getSubFolders().first(where: { $0.getDirName(includingSubdirs: false) == folderName }) {
                    let tracks = folder.getFlattenedTrackItems().compactMap({ $0.dataItem })
                    allTracks.append(contentsOf: tracks)
                } else if let smartFolder = smartFolderHelper.getSmartFolder(name: folderName) {
                    let tracks = smartFolder.getTrackItems().compactMap { $0.dataItem }
                    allTracks.append(contentsOf: tracks)
                }
            }
            
            onNavbarCancelButtonClicked()
            if !allTracks.isEmpty {
                let trackItems = allTracks.toTrackItems()
                show(OAOsmUploadGPXViewConroller(gpxItems: trackItems))
            }
        }
    }
    
    @objc private func onNavbarMoveButtonClicked() {
        guard !selectedTracks.isEmpty || !selectedFolders.isEmpty else { return }
        let validFolders = selectedFolders.filter { smartFolderHelper.getSmartFolder(name: $0) == nil }
        let fullFolderPaths = validFolders.map { folderName -> String in
            var trimmedPath = currentFolderPath.hasPrefix("/") ? String(currentFolderPath.dropFirst()) : currentFolderPath
            trimmedPath = trimmedPath.appendingPathComponent(folderName)
            return trimmedPath
        }
        
        if let viewController = OASelectTrackFolderViewController(selectedFolderName: currentFolderPath, excludedSubfolderPaths: fullFolderPaths) {
            viewController.delegate = self
            present(UINavigationController(rootViewController: viewController), animated: true)
        }
    }
    
    @objc private func onNavbarChangeAppearanceButtonClicked() {
        let allTracks: [GpxDataItem] = selectedTracks + selectedFolders.flatMap { folderName in
            if let folder = currentFolder.getSubFolders().first(where: { $0.getDirName(includingSubdirs: false) == folderName }) {
                return folder.getFlattenedTrackItems().compactMap { $0.dataItem }
            } else if let smartFolder = smartFolderHelper.getSmartFolder(name: folderName) {
                return smartFolder.getTrackItems().compactMap { $0.dataItem }
            }
            return []
        }
        
        let trackItems = Set(allTracks.toTrackItems())
        guard !trackItems.isEmpty else { return }
        let vc = TracksChangeAppearanceViewController(mode: .tracks(trackItems))
        let navigationController = UINavigationController(rootViewController: vc)
        navigationController.modalPresentationStyle = .custom
        present(navigationController, animated: true) { [weak self] in
            guard let self else { return }
            self.onNavbarCancelButtonClicked()
        }
    }
    
    @objc private func onNavbarChangeActivityButtonClicked() {
        let allTracks: [GpxDataItem] = selectedTracks + selectedFolders.flatMap { folderName in
            if let folder = currentFolder.getSubFolders().first(where: { $0.getDirName(includingSubdirs: false) == folderName }) {
                return folder.getFlattenedTrackItems().compactMap { $0.dataItem }
            } else if let smartFolder = smartFolderHelper.getSmartFolder(name: folderName) {
                return smartFolder.getTrackItems().compactMap { $0.dataItem }
            }
            return []
        }
        
        guard !allTracks.toTrackItems().isEmpty else { return }
        let vc = SelectRouteActivityViewController(tracks: Set(allTracks.toTrackItems()))
        let navigationController = UINavigationController(rootViewController: vc)
        navigationController.modalPresentationStyle = .custom
        present(navigationController, animated: true) { [weak self] in
            self?.onNavbarCancelButtonClicked()
        }
    }
    
    @objc private func onNavbarDeleteButtonClicked() {
        if hasSelectedItems() {
            let tracksInSelectedFolders = selectedFolders.reduce(0) { (result, folderName) -> Int in
                if let folder = currentFolder.getFlattenedSubFolders().first(where: { $0.getDirName(includingSubdirs: false) == folderName }) {
                    return result + Int(folder.totalTracksCount)
                }
                return result
            }
            
            let totalTracksToDelete = selectedTracks.count + tracksInSelectedFolders
            let tracksMessagePart = TracksSortModeHelper.formattedTracksCount(totalTracksToDelete)
            let message = localizedString("delete_tracks_bottom_sheet_description_regular_part") + tracksMessagePart + "?"
            let alert = UIAlertController(title: localizedString("delete_tracks_bottom_sheet_title"), message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: localizedString("shared_string_delete"), style: .destructive) { [weak self] _ in
                guard let self else { return }
                for folderName in self.selectedFolders {
                    self.deleteFolder(folderName)
                }
                
                for track in self.selectedTracks {
                    let isVisible = self.settings.isGpxVisible(track.gpxFilePath)
                    if isVisible {
                        self.settings.hideGpx([track.gpxFilePath])
                    }
                    self.gpxDB.removeGpxItem(track, withLocalRemove: true)
                    handleDeletedGpxFile(gpxFile: track.file)
                }
                
                updateAllFoldersVCData(forceLoad: true)
                onNavbarCancelButtonClicked()
            })
            alert.addAction(UIAlertAction(title: localizedString("shared_string_cancel"), style: .cancel))
            present(alert, animated: true)
        }
    }
    
    @objc private func onNavbarCancelButtonClicked() {
        setEdit(false)
    }
    
    @objc private func onNavbarEditFilterCancelButtonClicked() {
        if let appliedCount = baseFilters?.getAppliedFiltersCount(), let smartFiltersCount = smartFolder.filters?.count, appliedCount != smartFiltersCount {
            let alertController = UIAlertController(title: localizedString("unsaved_changes"), message: localizedString("unsaved_changes_will_be_lost_discard"), preferredStyle: .alert)
            let cancelAction = UIAlertAction(title: localizedString("shared_string_cancel"), style: .cancel, handler: nil)
            let resetAction = UIAlertAction(title: localizedString("shared_string_discard"), style: .destructive) { _ in
                self.exitEditFilterMode()
            }
            alertController.addAction(cancelAction)
            alertController.addAction(resetAction)
            present(alertController, animated: true)
        } else {
            exitEditFilterMode()
        }
    }
    
    @objc private func onSelectDeselectAllButtonClicked() {
        if isSelectionModeInSearch {
            if areAllItemsSelected() {
                selectedTracks.removeAll()
                for row in 0..<tableView.numberOfRows(inSection: 0) {
                    tableView.deselectRow(at: IndexPath(row: row, section: 0), animated: true)
                }
            } else {
                if let allTracks = baseFiltersResult?.values {
                    selectedTracks = allTracks.compactMap { $0.dataItem }
                    for row in 0..<tableView.numberOfRows(inSection: 0) {
                        tableView.selectRow(at: IndexPath(row: row, section: 0), animated: true, scrollPosition: .none)
                    }
                }
            }
        } else {
            if isSmartFolder {
                let allSmartTracks = smartFolder.getTrackItems().compactMap { $0.dataItem }
                if allSmartTracks.allSatisfy({ selectedTracks.contains($0) }) {
                    selectedTracks.removeAll()
                    for row in 0..<tableView.numberOfRows(inSection: 0) {
                        tableView.deselectRow(at: IndexPath(row: row, section: 0), animated: true)
                    }
                } else {
                    selectedTracks = allSmartTracks
                    for row in 0..<tableView.numberOfRows(inSection: 0) {
                        tableView.selectRow(at: IndexPath(row: row, section: 0), animated: true, scrollPosition: .none)
                    }
                }
            } else {
                if areAllItemsSelected() {
                    selectedTracks.removeAll()
                    selectedFolders.removeAll()
                    for row in 0..<tableView.numberOfRows(inSection: 0) {
                        tableView.deselectRow(at: IndexPath(row: row, section: 0), animated: true)
                    }
                } else {
                    guard let currentFolder = getTrackFolderByPath(currentFolderPath) else { return }
                    let allFolders = currentFolder.getSubFolders()
                    selectedFolders = allFolders.map { $0.getDirName(includingSubdirs: false) }
                    selectedTracks = currentFolder.getTrackItems().compactMap({ $0.dataItem }).filter { track in
                        !isTrack(track, insideSelectedFolderOf: currentFolder)
                    }

                    for row in 0..<tableView.numberOfRows(inSection: 0) {
                        tableView.selectRow(at: IndexPath(row: row, section: 0), animated: true, scrollPosition: .none)
                    }
                }
            }
        }
        
        tableView.indexPathsForVisibleRows?.forEach { updateTrackRowIconColor(at: $0) }
        updateNavigationBarTitle()
        configureToolbar()
    }
    
    @objc private func onNavbarDoneButtonClicked() {
        if let filters = baseFilters?.getCurrentFilters() {
            smartFolderHelper.saveSmartFolder(smartFolder: smartFolder, filters: NSMutableArray(array: filters))
        }
        
        exitEditFilterMode()
    }
    
    @objc private func onSelectToolbarButtonClicked() {
        isSelectionModeInSearch = true
        onNavbarSelectButtonClicked()
    }
    
    @objc private func onResetToolbarButtonClicked() {
        baseFilters = nil
        baseFiltersResult = nil
        isFiltersInitialized = false
        updateData()
    }
    
    @objc private func onSearchButtonClicked() {
        if isRootFolder {
            myPlacesDelegate?.updateSearchEnabling(true)
        } else {
            setupSearchControllerIfChildFolder()
        }
        isSearchActive = true
        setupNavBarMenuButton()
    }

    // MARK: - Folders Actions
    
    private func onFolderDetailsButtonClicked() {
        OAUtilities.showToast("Folder Details", details: "This function is not implemented yet", duration: 4, in: self.view)
    }
    
    private func onFolderRenameButtonClicked(_ oldFolderName: String) {
        let alert = UIAlertController(title: localizedString("shared_string_rename"), message: localizedString("enter_new_name"), preferredStyle: .alert)
        alert.addTextField { textField in
            textField.text = oldFolderName
        }
        alert.addAction(UIAlertAction(title: localizedString("shared_string_apply"), style: .default) { [weak self] _ in
            guard let self else { return }
            if let newFolderName = alert.textFields?.first?.text {
                if OAUtilities.isValidFileName(newFolderName) {
                    renameFolder(newName: newFolderName, oldName: oldFolderName)
                } else {
                    showErrorAlert(localizedString("incorrect_symbols"))
                }
            }
        })
        alert.addAction(UIAlertAction(title: localizedString("shared_string_cancel"), style: .cancel))
        present(alert, animated: true)
    }
    
    private func onFolderDefaultAppearanceButtonClicked(_ selectedFolderName: String) {
        guard let selectedFolder = currentFolder.getSubFolders().first(where: { $0.getDirName(includingSubdirs: false) == selectedFolderName }) else { return }
        let vc = TracksChangeAppearanceViewController(mode: .folder(selectedFolder))
        let navigationController = UINavigationController(rootViewController: vc)
        navigationController.modalPresentationStyle = .custom
        present(navigationController, animated: true)
    }
    
    private func onFolderExportButtonClicked(_ selectedFolderName: String) {
        if let selectedFolder = currentFolder.getSubFolders().first(where: { $0.getDirName(includingSubdirs: false) == selectedFolderName }) {
            let exportFilePaths = selectedFolder.getTrackItems().compactMap({ $0.path })
            let state = OATrackMenuViewControllerState()
            state.openedFromTracksList = true
            let vc = OAExportItemsViewController(tracks: exportFilePaths)
            navigationController?.pushViewController(vc, animated: true)
        } else if let smartFolder = smartFolderHelper.getSmartFolder(name: selectedFolderName) {
            let exportFilePaths = smartFolder.getTrackItems().compactMap { $0.path }
            let state = OATrackMenuViewControllerState()
            state.openedFromTracksList = true
            let vc = OAExportItemsViewController(tracks: exportFilePaths)
            navigationController?.pushViewController(vc, animated: true)
        }
    }
    
    private func onFolderMoveButtonClicked(_ destinationFolderName: String) {
        guard smartFolderHelper.getSmartFolder(name: destinationFolderName) == nil else { return }
        var trimmedPath = currentFolderPath.hasPrefix("/") ? currentFolderPath.substring(from: 1) : currentFolderPath
        trimmedPath = trimmedPath.appendingPathComponent(destinationFolderName)
        selectedFolderPath = trimmedPath
        let selectedFolderName = trimmedPath.deletingLastPathComponent()
        if let vc = OASelectTrackFolderViewController(selectedFolderName: selectedFolderName, excludedSubfolderPath: trimmedPath) {
            vc.delegate = self
            let navController = UINavigationController(rootViewController: vc)
            present(navController, animated: true)
        }
    }
    
    private func onFolderDeleteButtonClicked(folderName: String, tracksCount: Int) {
        let message = String(format: localizedString("remove_folder_with_files_descr"), arguments: [folderName, NumberFormatter.localizedCount(tracksCount)])
        let alert = UIAlertController(title: localizedString("delete_folder"), message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: localizedString("shared_string_delete"), style: .destructive) { [weak self] _ in
            self?.deleteFolder(folderName)
        })
        alert.addAction(UIAlertAction(title: localizedString("shared_string_cancel"), style: .cancel))
        present(alert, animated: true)
    }
    
    // MARK: - Tracks Actions
    
    private func onTrackShowOnMapClicked(trackPath: String, isVisible: Bool, isCurrentTrack: Bool) {
        if isCurrentTrack {
            if isVisible {
                settings.mapSettingShowRecordingTrack.set(false)
                rootVC.mapPanel.mapViewController.hideRecGpxTrack()
            } else {
                settings.mapSettingShowRecordingTrack.set(true)
                rootVC.mapPanel.mapViewController.showRecGpxTrack(true)
            }
        } else {
            if isVisible {
                settings.hideGpx([trackPath], update: true)
            } else {
                settings.showGpx([trackPath], update: true)
            }
        }
        shouldUpdateAllFolders = true
    }
    
    private func onTrackAppearenceClicked(track: TrackItem?, isCurrentTrack: Bool) {
        var trackItem = track
        if trackItem == nil, let gpxFile = savingHelper.currentTrack {
            trackItem = TrackItem(gpxFile: gpxFile)
        }
        guard let trackItem else { return }
        
        if let newCurrentHistory = navigationController?.saveCurrentStateForScrollableHud(), !newCurrentHistory.isEmpty {
            let state = OATrackMenuViewControllerState()
            state.openedFromTracksList = true
            state.gpxFilePath = trackItem.gpxFilePath
            state.navControllerHistory = newCurrentHistory
            rootVC.mapPanel.openTargetView(withGPX: trackItem, trackHudMode: .appearanceHudMode, state: state)
            shouldReload = true
        }
    }
    
    private func onTrackNavigationClicked(_ track: TrackItem?, isCurrentTrack: Bool) {
        var trackItem = track
        if trackItem == nil, let gpxFile = savingHelper.currentTrack {
            trackItem = TrackItem(gpxFile: gpxFile)
        }
        guard let trackItem else { return }
        
        var totalTracks = 0
        if trackItem.isShowCurrentTrack {
            let analysis = savingHelper.currentTrack.getAnalysis(fileTimestamp: 0)
            totalTracks = Int(analysis.totalTracks)
        } else if let dataItem = trackItem.dataItem {
            totalTracks = dataItem.totalTracks
        } else if let file = trackItem.getFile() {
            totalTracks = Int(GpxUtilities.shared.loadGpxFile(file: file).getNonEmptySegmentsCount())
        }
        if totalTracks > 1 {
            let absolutePath = getAbsolutePath(trackItem.gpxFilePath)
            if let vc = OATrackSegmentsViewController(filepath: absolutePath, isCurrentTrack: isCurrentTrack) {
                vc.startNavigationOnSelect = true
                navigationController?.setNavigationBarHidden(true, animated: false)
                navigationController?.popToRootViewController(animated: true)
                rootVC.present(vc, animated: true)
            }
        } else {
            if routingHelper.isFollowingMode() {
                rootVC.mapPanel.mapActions.stopNavigationActionConfirm()
            }
            navigationController?.setNavigationBarHidden(true, animated: false)
            navigationController?.popToRootViewController(animated: true)
            rootVC.mapPanel.mapActions.enterRoutePlanningMode(givenGpx: trackItem, useIntermediatePointsByDefault: true, showDialog: true)
        }
        shouldReload = true
    }
    
    private func onTrackAnalyzeClicked(_ track: TrackItem?, isCurrentTrack: Bool) {
        var trackItem = track
        if trackItem == nil, let gpxFile = savingHelper.currentTrack {
            trackItem = TrackItem(gpxFile: gpxFile)
        }
        guard let trackItem else { return }
        
        if let newCurrentHistory = navigationController?.saveCurrentStateForScrollableHud(), !newCurrentHistory.isEmpty {
            let state = OATrackMenuViewControllerState()
            state.navControllerHistory = newCurrentHistory
            state.openedFromTracksList = true
            state.selectedStatisticsTab = .overviewTab
            navigationController?.setNavigationBarHidden(true, animated: true)
            rootVC.mapPanel.openNewTargetViewFromTracksList(withRouteDetailsGraph: trackItem, state: state)
        }
    }
    
    private func onTrackShareClicked(_ track: TrackItem?, isCurrentTrack: Bool, touchPointArea: CGRect) {
        var trackItem = track
        if trackItem == nil, let gpxFile = savingHelper.currentTrack {
            trackItem = TrackItem(gpxFile: gpxFile)
        }
        guard let trackItem else { return }
        let gpxDoc: GpxFile?
        let dataItem: GpxDataItem?
        if isCurrentTrack {
            gpxDoc = nil
            dataItem = nil
        } else {
            guard let file = trackItem.getFile() else { return }
            gpxDoc = GpxUtilities.shared.loadGpxFile(file: file)

            dataItem = trackItem.dataItem
                ?? OAGPXDatabase.sharedDb().getGPXItem(trackItem.path)
                ?? GpxDataItem(file: file)
        }

        gpxHelper.openExport(forTrack: dataItem, gpxDoc: gpxDoc, isCurrentTrack: isCurrentTrack, in: self, hostViewControllerDelegate: self, touchPointArea: touchPointArea)
    }
    
    private func onTrackUploadToOsmClicked(_ track: TrackItem?) {
        var trackItem = track
        if trackItem == nil, let gpxFile = savingHelper.currentTrack {
            trackItem = TrackItem(gpxFile: gpxFile)
        }
        guard let trackItem else { return }
        
        show(OAOsmUploadGPXViewConroller(gpxItems: [trackItem]))
    }
    
    private func onTrackEditClicked(_ track: TrackItem?) {
        guard let track,
              let newCurrentHistory = navigationController?.saveCurrentStateForScrollableHud(),
              !newCurrentHistory.isEmpty else { return }

        PlanRouteScrollableViewController.openExistingTrack(filePath: track.gpxFilePath, navControllerHistory: newCurrentHistory)
    }
    
    private func onTrackDuplicateClicked(track: TrackItem?) {
        guard let track else { return }
        gpxHelper.copyGPX(toNewFolder: isSearchActive ? track.gpxFolderName : currentFolderPath,
                          renameToNewName: track.gpxFileName,
                          deleteOriginalFile: false,
                          openTrack: false,
                          trackItem: track) { [weak self] _ in
            guard let self else { return }
            if isContextMenuVisible {
                shouldUpdateAllFolders = true
            } else {
                updateAllFoldersVCData(forceLoad: true)
            }
        }
        selectedTrack = nil
    }
    
    private func onTrackRenameClicked(_ track: TrackItem?) {
        var trackItem = track
        if trackItem == nil, let gpxFile = savingHelper.currentTrack {
            trackItem = TrackItem(gpxFile: gpxFile)
        }
        guard let trackItem else { return }
        let gpxFilename = trackItem.gpxFileName.lastPathComponent().deletingPathExtension()
        let message = localizedString("gpx_enter_new_name") + " " + gpxFilename
        let alert = UIAlertController(title: localizedString("rename_track"), message: message, preferredStyle: .alert)
        alert.addTextField { textField in
            textField.text = gpxFilename
        }
        alert.addAction(UIAlertAction(title: localizedString("shared_string_ok"), style: .default) { [weak self] _ in
            guard let self else { return }
            guard let text = alert.textFields?.first?.text else { return }
            let newName = text.trimmingCharacters(in: .whitespacesAndNewlines)

            if !newName.isEmpty {
                let fileExtension = ".gpx"
                let newNameToChange = newName.hasSuffix(fileExtension)
                ? String(newName.dropLast(fileExtension.count))
                : newName
                gpxHelper.renameTrackItem(trackItem, newName: newNameToChange, hostVC: self)
                self.updateAllFoldersVCData(forceLoad: true)
            } else {
                gpxHelper.renameTrack(nil, doc: nil, newName: nil, hostVC: self)
            }
        })
        alert.addAction(UIAlertAction(title: localizedString("shared_string_cancel"), style: .cancel))
        present(alert, animated: true)
    }
    
    private func onTrackMoveClicked(_ trackItem: TrackItem?, isCurrentTrack: Bool) {
        guard let trackItem else { return }

        selectedTrack = trackItem
        if let vc = OASelectTrackFolderViewController(selectedFolderName: trackItem.gpxFolderName) {
            vc.delegate = self
            let navController = UINavigationController(rootViewController: vc)
            present(navController, animated: true)
        }
    }
    
    private func onTrackDeleteClicked(trackItem: TrackItem?) {
        guard let trackItem else { return }
        let message = localizedString(trackItem.isShowCurrentTrack ? "track_clear_q" : "tracks_delete_confirmation_message")
        let alert = UIAlertController(title: String(format: localizedString("delete_track_confirmation_title"), trackItem.gpxFileName.lastPathComponent().deletingPathExtension()), message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: localizedString("shared_string_delete"), style: .destructive) { [weak self] _ in
            guard let self else { return }
            if trackItem.isShowCurrentTrack {
                settings.mapSettingTrackRecording = false
                savingHelper.clearData()
                DispatchQueue.main.async { [weak self] in
                    self?.rootVC.mapPanel.mapViewController.hideRecGpxTrack()
                }
                updateData()
            } else {
                let isVisible = settings.isGpxVisible(trackItem.gpxFilePath)
                if isVisible {
                    settings.hideGpx([trackItem.gpxFilePath])
                }
                if let dataItem = trackItem.dataItem {
                    gpxDB.removeGpxItem(dataItem, withLocalRemove: true)
                } else {
                    if let file = trackItem.getFile() {
                        _ = GpxDbHelper.shared.remove(file: file)
                    }
                    try? FileManager.default.removeItem(atPath: trackItem.path)
                }
                if let file = trackItem.getFile() {
                    handleDeletedGpxFile(gpxFile: file)
                }

                updateAllFoldersVCData(forceLoad: true)
            }
        })
        alert.addAction(UIAlertAction(title: localizedString("shared_string_cancel"), style: .cancel))
        present(alert, animated: true)
    }
    
    // MARK: - Recording track Actions
    
    @objc private func onCurrentTrackButtonClicked(_ sender: UIButton) {
        guard !tableView.isEditing else { return }
        if sender.tag == ButtonActionNumberTag.startRecording.rawValue {
            startRecordingClicked()
        } else if sender.tag == ButtonActionNumberTag.pause.rawValue {
            stopRecordingClicked()
        } else if sender.tag == ButtonActionNumberTag.save.rawValue {
            saveRecordingClicked()
        }
    }
    
    private func startRecordingClicked() {
        if !settings.mapSettingSaveTrackIntervalApproved.get() && !savingHelper.hasData() {
            let bottomSheet = OARecordSettingsBottomSheetViewController { [weak self] _, rememberChoice, showOnMap in
                if let interval = self?.settings.trackIntervalArray[0] as? Int32 {
                    self?.settings.mapSettingSaveTrackIntervalGlobal.set(interval)
                }
                if rememberChoice {
                    self?.settings.mapSettingSaveTrackIntervalApproved.set(true)
                }
                self?.settings.mapSettingShowRecordingTrack.set(showOnMap)
                self?.settings.mapSettingTrackRecording = true
                self?.updateData()
            }
            bottomSheet?.present(in: rootVC)
        } else {
            settings.mapSettingTrackRecording = true
            updateData()
        }
    }
    
    private func stopRecordingClicked() {
        settings.mapSettingTrackRecording = false
        updateData()
    }
    
    private func saveRecordingClicked() {
        if savingHelper.hasDataToSave() && savingHelper.distance < 10 {
            OAAlertBottomSheetViewController.showAlert(withTitle: nil,
                                                       titleIcon: nil,
                                                       message: localizedString("track_save_short_q"),
                                                       cancelTitle: localizedString("shared_string_no"),
                                                       doneTitle: localizedString("shared_string_yes")) { [weak self] in
                self?.doSaveTrack()
            }
        } else {
            doSaveTrack()
        }
    }
    
    private func doSaveTrack() {
        let wasRecording = settings.mapSettingTrackRecording
        settings.mapSettingTrackRecording = false
        if savingHelper.hasDataToSave() {
            savingHelper.saveDataToGpx()
        }
        updateData()
        
        if wasRecording {
            OAAlertBottomSheetViewController.showAlert(withTitle: nil,
                                                       titleIcon: nil,
                                                       message: localizedString("track_continue_rec_q"),
                                                       cancelTitle: localizedString("shared_string_no"),
                                                       doneTitle: localizedString("shared_string_yes")) { [weak self] in
                self?.settings.mapSettingTrackRecording = true
                self?.updateData()
            }
        }
    }
    
    @objc private func onObservedRecordedTrackChanged() {
         guard isRootFolder else { return }
         DispatchQueue.main.async { [weak self] in
             guard let self else { return }
             if self.isContextMenuVisible {
                 self.shouldReloadTableView = true
                 return
             }

             guard view.window != nil else {
                 shouldReloadTableView = true
                 return
             }
             let wasIndexingRowShown = isIndexingRowShown
             generateData()
             guard wasIndexingRowShown == isIndexingRowShown else {
                 tableView.reloadData()
                 return
             }
             
             let section = 0
             guard tableView.numberOfSections > section else {
                 return
             }
             
             let numberOfRows = tableView.numberOfRows(inSection: section)
             if numberOfRows > 0 {
                 let indexPath = IndexPath(row: 0, section: section)
                 
                 if tableView.indexPathsForVisibleRows?.contains(indexPath) == true {
                     tableView.reloadRows(at: [indexPath], with: .none)
                 } else {
                     tableView.reloadData()
                 }
             } else {
                 tableView.reloadData()
             }
         }
     }
    
    @objc private func didFinishImport() {
        guard view.window != nil else {
            shouldReload = true
            return
        }
        updateAllFoldersVCData(forceLoad: true)
    }
    
    // MARK: - Files operations
    
    private func getAbsolutePath(_ relativeFilepath: String) -> String {
        app.gpxPath.appendingPathComponent(relativeFilepath)
    }
    
    private func currentFolderAbsolutePath() -> String {
        var path = app.gpxPath ?? ""
        if !currentFolderPath.isEmpty {
            path = path.appendingPathComponent(currentFolderPath)
        }
        return path
    }
    
    private func addFolder(_ name: String) {
        let newFolderPath = currentFolderAbsolutePath().appendingPathComponent(name)
        if !FileManager.default.fileExists(atPath: newFolderPath) {
            do {
                try FileManager.default.createDirectory(atPath: newFolderPath, withIntermediateDirectories: true)
                updateAllFoldersVCData(forceLoad: true)
            } catch let error {
                debugPrint(error)
            }
        } else {
            showErrorAlert(localizedString("folder_already_exsists"))
        }
    }
    
    private func updateMovedGpxFiles(files: [KFile], srcDir: KFile, destDir: KFile) {
        for srcFile in files {
            let path = srcFile.absolutePath()
            let newPath = path.replacingOccurrences(of: srcDir.absolutePath(), with: destDir.absolutePath())
            
            let destFile = KFile(filePath: newPath)
            if destFile.exists() {
                updateRenamedGpx(src: srcFile, dest: destFile)
            }
        }
    }
    
    private func updateRenamedGpx(src: KFile, dest: KFile) {
        guard gpxDB.renameCurrentFile(src, newFile: dest) else {
            NSLog("updateRenamedGpx -> renameCurrentFile failed")
            return
        }

        handleDeletedGpxFile(gpxFile: src)
        let trackItem = TrackItem(file: dest)
        trackItem.dataItem = OAGPXDatabase.sharedDb().getGPXItem(dest.path())
        smartFolderHelper.addTrackItemToSmartFolder(item: trackItem)
    }
    
    private func renameFolder(newName: String, oldName: String) {
        let normalizedNewName = newName.decomposedStringWithCanonicalMapping
        if let smartFolder = smartFolderHelper.getSmartFolder(name: oldName) {
            let oldSmartFolderId = smartFolder.getId()
            smartFolderHelper.renameSmartFolder(smartFolder: smartFolder, newName: normalizedNewName)
            renameSortModeKey(from: oldSmartFolderId, to: smartFolder.getId())
            updateData()
        }
        
        guard let trackFolder = getTrackFolderByPath(oldName) else { return }
        let oldFolderPath = currentFolderAbsolutePath().appendingPathComponent(oldName)
        let newFolderPath = currentFolderAbsolutePath().appendingPathComponent(normalizedNewName)
        
        if !FileManager.default.fileExists(atPath: newFolderPath) {
            let oldDir = KFile(filePath: oldFolderPath)
            if let parentFile = oldDir.getParentFile() {
                let newDir = KFile(file: parentFile, fileName: normalizedNewName)
                if oldDir.renameTo(toFile: newDir) {
                    trackFolder.setDirFile(dirFile: newDir)
                    trackFolder.resetCachedData()
                    var files = [KFile]()

                    for trackItem in trackFolder.getFlattenedTrackItems() {
                        if let file = trackItem.getFile() {
                            files.append(file)
                        }
                    }
                    if !files.isEmpty {
                        updateMovedGpxFiles(files: files, srcDir: oldDir, destDir: newDir)
                        if let gpxPath = OsmAndApp.swiftInstance().gpxPath {
                            let gpxPathRemovePrefix = gpxPath + "/"
                            let oldPath = oldFolderPath.removePrefix(gpxPathRemovePrefix)
                            let newPath = newFolderPath.removePrefix(gpxPathRemovePrefix)
                            renameVisibleTracks(oldPath: oldPath, newPath: newPath)
                            renameSortModeKey(from: oldPath, to: newPath)
                        }
                    }
                    updateAllFoldersVCData(forceLoad: true)
                }
            } else {
                NSLog("renameFolder -> parentFile is empty")
            }
        } else {
            showErrorAlert(localizedString("folder_already_exsists"))
        }
    }
    
    private func deleteFolder(_ folderName: String) {
        if let smartFolder = smartFolderHelper.getSmartFolder(name: folderName) {
            smartFolderHelper.deleteSmartFolder(smartFolder: smartFolder)
            removeSortMode(forFolderPath: smartFolder.getId())
            updateData()
            return
        }
        
        let folderPath = currentFolderAbsolutePath().appendingPathComponent(folderName)
        do {
            if let folderForDelete = currentFolder.getSubFolders().first(where: { $0.getDirName(includingSubdirs: false) == folderName }) {
                let tracksItems: [GpxDataItem] = folderForDelete.getFlattenedTrackItems().compactMap({ $0.dataItem })
                if !tracksItems.isEmpty {
                    tracksItems.forEach({
                        gpxDB.removeGpxItem($0, withLocalRemove: false)
                        handleDeletedGpxFile(gpxFile: $0.file)
                        let gpxFilePath = $0.gpxFilePath
                        let isVisible = settings.isGpxVisible(gpxFilePath)
                        if isVisible {
                            settings.hideGpx([gpxFilePath])
                        }
                    })
                }
                removeSortMode(forFolderPath: folderForDelete.relativePath)
            }

            // remove folders with tracks
            try FileManager.default.removeItem(atPath: folderPath)
            updateAllFoldersVCData(forceLoad: true)
        } catch let error {
            debugPrint(error)
        }
    }
    
    private func performMove(toFolder destinationFolder: String, tracks: [GpxDataItem]? = nil, folders: [String]? = nil) {
        tracks?.forEach { moveTrack($0, toFolder: destinationFolder) }
        folders?.forEach { moveFolder($0, toFolder: destinationFolder) }
    }
    
    private func moveTrack(_ track: GpxDataItem, toFolder folderName: String) {
        let trackItem = TrackItem(file: track.file)
        trackItem.dataItem = track
        gpxHelper.copyGPX(toNewFolder: folderName,
                          renameToNewName: nil,
                          deleteOriginalFile: true,
                          openTrack: false,
                          trackItem: trackItem,
                          completion: nil)
    }
    
    private func renameVisibleTracks(oldPath: String, newPath: String) {
        var visibleGpx = settings.mapSettingVisibleGpx.get()
        
        for i in 0..<visibleGpx.count where visibleGpx[i].hasPrefix(oldPath) {
            let newPathCount = oldPath.count
            let oldPathString = visibleGpx[i]
            let modifiedString = newPath + oldPathString.dropFirst(newPathCount)
            visibleGpx[i] = modifiedString.decomposedStringWithCanonicalMapping
        }
        settings.mapSettingVisibleGpx.set(visibleGpx)
    }
    
    private func moveFolder(_ folderName: String, toFolder destinationFolderName: String) {
        let sourceFolderPath = getAbsolutePath(folderName)
        let destinationShortFolderPath = (destinationFolderName == localizedString("shared_string_gpx_tracks") ? "" : destinationFolderName)
            .appendingPathComponent(sourceFolderPath.lastPathComponent())
        let destinationFolderPath = getAbsolutePath(destinationShortFolderPath)
        
        guard let trackFolder = getTrackFolderByPath(folderName) else { return }
        
        let src: KFile = KFile(filePath: sourceFolderPath)
        let dest: KFile = KFile(filePath: destinationFolderPath)
    
        if src.renameTo(toFilePath: dest.absolutePath()) {
            try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: destinationFolderPath)
            let tracksItems = trackFolder.getFlattenedTrackItems()
            let files = tracksItems.compactMap { $0.getFile() }

            if !files.isEmpty {
                updateMovedGpxFiles(files: files, srcDir: src, destDir: dest)
                
                if let gpxPath = OsmAndApp.swiftInstance().gpxPath {
                    let gpxPathRemovePrefix = gpxPath + "/"
                    let oldPath = src.absolutePath().removePrefix(gpxPathRemovePrefix)
                    let newPath = dest.absolutePath().removePrefix(gpxPathRemovePrefix)
                    renameVisibleTracks(oldPath: oldPath, newPath: newPath)
                }
            }
        }
    
        renameSortModeKey(from: folderName, to: destinationShortFolderPath)
    }
    
    private func renameSortModeKey(from oldBasePath: String, to newBasePath: String) {
        let sortModes = settings.getTracksSortModes()
        var updatedSortModes = [String: String]()
        for (key, value) in sortModes {
            if key.hasPrefix(oldBasePath) {
                let newPathCount = oldBasePath.count
                let modifiedKey = newBasePath + key.dropFirst(newPathCount)
                updatedSortModes[modifiedKey] = value
            } else {
                updatedSortModes[key] = value
            }
        }
        
        settings.saveTracksSortModes(updatedSortModes)
    }
    
    private func removeSortMode(forFolderPath folderPath: String) {
        let sortModes = settings.getTracksSortModes()
        var updatedSortModes = [String: String]()
        for (key, value) in sortModes where !key.hasPrefix(folderPath) {
            updatedSortModes[key] = value
        }
        
        settings.saveTracksSortModes(updatedSortModes)
    }
   
    // Whole path components only: a plain substring test also matched folder names occurring
    // inside a track's own file name, which left those tracks out of "Select all"
    private func isTrack(_ track: GpxDataItem, insideSelectedFolderOf currentFolder: TrackFolder) -> Bool {
        let trackPath = track.gpxFilePath.deletingLastPathComponent()
        return selectedFolders.contains { folderName in
            let folderPath = currentFolder.relativePath.appendingPathComponent(folderName)
            return trackPath == folderPath || trackPath.hasPrefix(folderPath + "/")
        }
    }

    private func areAllItemsSelected() -> Bool {
        if isSelectionModeInSearch {
            if let allTracks = baseFiltersResult?.values {
                return allTracks.compactMap { $0.dataItem }.allSatisfy { selectedTracks.contains($0) }
            }
            return false
        } else if isSmartFolder {
            let allSmartTracks = smartFolder.getTrackItems().compactMap { $0.dataItem }
            return allSmartTracks.allSatisfy { selectedTracks.contains($0) }
        } else {
            guard let currentFolder = getTrackFolderByPath(currentFolderPath) else { return false }
            let allDisplayedTracks = currentFolder.getTrackItems().compactMap { $0.dataItem }
            let allDisplayedFolders = currentFolder.getSubFolders()
            let allTracksSelected = allDisplayedTracks.allSatisfy { track in
                selectedTracks.contains(track) || isTrack(track, insideSelectedFolderOf: currentFolder)
            }
            
            let allFoldersSelected = allDisplayedFolders.allSatisfy { folder in
                selectedFolders.contains(folder.relativePath.lastPathComponent())
            }
            
            return allTracksSelected && allFoldersSelected
        }
    }
    
    private func hasSelectedItems() -> Bool {
        !selectedFolders.isEmpty || !selectedTracks.isEmpty
    }
    
    private func showTracksViewControllerForSmartFolder(withName name: String) {
        let smartFolder = smartFolderHelper.getSmartFolder(name: name)
        let vc = TracksViewController(isRootFolder: false, isSmartFolder: true)
        vc.smartFolder = smartFolder
        vc.rootFolder = rootFolder
        vc.indexingTracker = indexingTracker
        vc.currentFolder = currentFolder
        vc.visibleTracksFolder = visibleTracksFolder
        vc.hostVCDelegate = self
        show(vc)
    }
    
    private func exitEditFilterMode() {
        baseFilters = nil
        baseFiltersResult = nil
        isFiltersInitialized = false
        isEditFilterActive = false
        setupNavbar()
        updateNavigationBarTitle()
        hideSearch()
        updateFilterButtonVisibility(filterIsActive: false)
        updateAllFoldersVCData(forceLoad: true)
        setupTableFooter()
        navigationController?.setToolbarHidden(true, animated: true)
    }
    
    private func handleDeletedGpxFile(gpxFile: KFile) {
        smartFolderHelper.onGpxFileDeleted(gpxFile: gpxFile)
    }
    
    private func hideSearch() {
        if isRootFolder {
            myPlacesDelegate?.updateSearchEnabling(false)
        } else {
            searchController.isActive = false
            navigationItem.searchController = nil
        }
    }
    
    // MARK: - TableView
    
    override func numberOfSections(in tableView: UITableView) -> Int {
        Int(tableData.sectionCount())
    }
    
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        Int(tableData.rowCount(UInt(section)))
    }
    
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let item = tableData.item(for: indexPath)
        var outCell: UITableViewCell?
        
        if item.cellType == FreeBackupBannerCell.reuseIdentifier {
            guard let cell = tableView.dequeueReusableCell(withIdentifier: FreeBackupBannerCell.reuseIdentifier) as? FreeBackupBannerCell,
                  let banner = Bundle.main.loadNibNamed(FreeBackupBanner.reuseIdentifier, owner: nil)?.first as? FreeBackupBanner else {
                return UITableViewCell()
            }
            cell.contentView.subviews.forEach { $0.removeFromSuperview() }
            cell.selectionStyle = .none
            banner.configure(bannerType: .tracks)
            banner.didCloseButtonAction = { [weak self] in
                UserDefaults.standard.set(true, for: .tracksBackupPromoDismissed)
                self?.updateData()
            }
            banner.didOsmAndCloudButtonAction = { [weak self] in
                guard let navigationController = self?.navigationController else { return }
                OAChoosePlanHelper.showChoosePlanScreen(with: OAFeature.osmand_CLOUD(), navController: navigationController)
            }
            banner.translatesAutoresizingMaskIntoConstraints = false
            cell.contentView.addSubview(banner)
            NSLayoutConstraint.activate([
                banner.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor),
                banner.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor),
                banner.topAnchor.constraint(equalTo: cell.contentView.topAnchor),
                banner.bottomAnchor.constraint(equalTo: cell.contentView.bottomAnchor)
            ])
            return cell
        } else if item.cellType == OAButtonTableViewCell.reuseIdentifier {
            let cell = tableView.dequeueReusableCell(withIdentifier: OAButtonTableViewCell.reuseIdentifier) as? OAButtonTableViewCell
            if let cell {
                cell.leftIconView.contentMode = .center
                cell.setCustomLeftSeparatorInset(true)
                cell.separatorInset = UIEdgeInsets(top: 0, left: 62, bottom: 0, right: 16)
                
                cell.titleLabel.text = item.title
                cell.descriptionLabel.text = item.descr
                cell.descriptionLabel.font = .preferredFont(forTextStyle: .subheadline)
                if let iconName = item.iconName {
                    cell.leftIconView.image = UIImage(named: iconName)
                    cell.leftIconView.tintColor = .iconColorDefault
                }
                
                cell.button.layer.cornerRadius = 9
                cell.button.configuration = getRecButtonConfig()
                cell.button.backgroundColor = .buttonBgColorTertiary
                if let buttonTitle = item.string(forKey: buttonTitleKey) {
                    cell.button.setTitle(buttonTitle, for: .normal)
                }
                if let buttonIconName = item.string(forKey: buttonIconKey) {
                    cell.button.setImage(UIImage.templateImageNamed(buttonIconName), for: .normal)
                    cell.button.tintColor = .iconColorActive
                }
                cell.button.removeTarget(nil, action: nil, for: .allEvents)
                cell.button.addTarget(self, action: #selector(onCurrentTrackButtonClicked(_:)), for: .touchUpInside)
                cell.button.tag = item.integer(forKey: buttonActionNumberTagKey)
                outCell = cell
            }
        } else if item.cellType == OATwoButtonsTableViewCell.reuseIdentifier {
            let cell = tableView.dequeueReusableCell(withIdentifier: OATwoButtonsTableViewCell.reuseIdentifier) as? OATwoButtonsTableViewCell
            if let cell {
                cell.leftIconView.contentMode = .center
                cell.leftButton.configuration = getRecButtonConfig()
                cell.rightButton.configuration = getRecButtonConfig()
                cell.leftButton.layer.cornerRadius = 9
                cell.rightButton.layer.cornerRadius = 9
                cell.setCustomLeftSeparatorInset(true)
                cell.separatorInset = UIEdgeInsets(top: 0, left: 62, bottom: 0, right: 16)
                
                cell.titleLabel.text = item.title
                cell.descriptionLabel.text = item.descr
                cell.descriptionLabel.font = .preferredFont(forTextStyle: .subheadline)
                if let iconName = item.iconName {
                    cell.leftIconView.image = UIImage(named: iconName)
                }
                if let tintColor = item.iconTintColor {
                    cell.leftIconView.tintColor = tintColor
                }
                
                cell.leftButton.setTitle("", for: .normal)
                cell.leftButton.backgroundColor = .buttonBgColorTertiary
                if let buttonIconName = item.string(forKey: buttonIconKey) {
                    cell.leftButton.setImage(UIImage.templateImageNamed(buttonIconName), for: .normal)
                    cell.leftButton.tintColor = .iconColorActive
                }
                cell.leftButton.removeTarget(nil, action: nil, for: .allEvents)
                cell.leftButton.addTarget(self, action: #selector(onCurrentTrackButtonClicked(_:)), for: .touchUpInside)
                cell.leftButton.tag = item.integer(forKey: buttonActionNumberTagKey)
                
                cell.rightButton.setTitle("", for: .normal)
                cell.rightButton.backgroundColor = .buttonBgColorTertiary
                if let buttonIconName = item.string(forKey: secondButtonIconKey) {
                    cell.rightButton.setImage(UIImage.templateImageNamed(buttonIconName), for: .normal)
                    cell.rightButton.tintColor = .iconColorActive
                }
                cell.rightButton.removeTarget(nil, action: nil, for: .allEvents)
                cell.rightButton.addTarget(self, action: #selector(onCurrentTrackButtonClicked(_:)), for: .touchUpInside)
                cell.rightButton.tag = item.integer(forKey: secondButtonActionNumberTagKey)
                
                recCell = cell
                outCell = cell
            }
        } else if item.cellType == OASimpleTableViewCell.reuseIdentifier {
            let cell = tableView.dequeueReusableCell(withIdentifier: OASimpleTableViewCell.reuseIdentifier) as? OASimpleTableViewCell
            if let cell {
                updateEditingAppearance(cell, item: item, isEditing: tableView.isEditing)
                cell.backgroundView = UIView()
                cell.backgroundView?.backgroundColor = .groupBg
                cell.selectedBackgroundView = UIView()
                cell.selectedBackgroundView?.backgroundColor = .groupBg
                cell.titleLabel.textColor = .textColorPrimary
                cell.descriptionLabel.textColor = .textColorSecondary
                cell.titleLabel.text = item.title
                if item.key == trackKey {
                    cell.descriptionLabel.text = nil
                    cell.descriptionLabel.numberOfLines = 1
                    cell.descriptionLabel.attributedText = item.obj(forKey: trackSortDescrKey) as? NSAttributedString
                } else {
                    cell.descriptionLabel.attributedText = nil
                    cell.descriptionLabel.numberOfLines = 0
                    cell.descriptionLabel.text = item.descr
                }
                cell.descriptionLabel.font = .preferredFont(forTextStyle: .subheadline)
                if item.key == calculatingStatsKey {
                    cell.descriptionVisibility(false)
                    cell.leftIconVisibility(false)
                    cell.accessoryType = .none
                    cell.selectionStyle = .none
                    let ring = (cell.accessoryView as? IndexingProgressRingView)
                        ?? IndexingProgressRingView(frame: CGRect(x: 0, y: 0, width: 24, height: 24))
                    cell.accessoryView = ring
                    indexingRing = ring
                    updateIndexingRingProgress()
                    outCell = cell
                    return outCell ?? UITableViewCell()
                }
                cell.descriptionVisibility(true)
                cell.leftIconVisibility(true)
                cell.accessoryView = nil
                if let icon = item.icon {
                    cell.leftIconView.image = icon
                } else if let iconName = item.iconName {
                    cell.leftIconView.image = UIImage.templateImageNamed(iconName)
                } else {
                    cell.leftIconView.image = nil
                }
                if let color = item.obj(forKey: colorKey) as? UIColor {
                    cell.leftIconView.tintColor = color
                }

                outCell = cell
            }
        } else if item.cellType == OALargeImageTitleDescrTableViewCell.reuseIdentifier {
            let cell = tableView.dequeueReusableCell(withIdentifier: OALargeImageTitleDescrTableViewCell.reuseIdentifier) as? OALargeImageTitleDescrTableViewCell
            if let cell = cell {
                cell.selectionStyle = .none
                cell.separatorInset = .zero
                cell.imageWidthConstraint.constant = 60
                cell.imageHeightConstraint.constant = 60
                cell.cellImageView?.contentMode = .scaleAspectFit
                cell.showButton(item.key != emptyFilterFolderKey)
                cell.titleLabel?.text = item.title
                cell.descriptionLabel?.text = item.descr
                if let iconName = item.iconName {
                    cell.cellImageView?.image = UIImage.templateImageNamed(iconName)
                } else {
                    cell.cellImageView?.image = nil
                }
                
                cell.cellImageView?.tintColor = item.iconTintColor
                cell.button?.setTitle(item.obj(forKey: buttonTitleKey) as? String, for: .normal)
                cell.button?.removeTarget(nil, action: nil, for: .allEvents)
                cell.button?.addTarget(self, action: item.key == emptySmartFolderKey ? #selector(onNavbarEditFilterSmartFolderButtonClicked) : #selector(onNavbarImportButtonClicked), for: .touchUpInside)
            }
            outCell = cell
            
            let update: Bool = outCell?.needsUpdateConstraints() ?? false
            if update {
                outCell?.setNeedsUpdateConstraints()
            }
        }
        
        return outCell ?? UITableViewCell()
    }

    private func updateVisibleCellsEditingAppearance(_ isEditing: Bool) {
        for indexPath in tableView.indexPathsForVisibleRows ?? [] {
            guard let cell = tableView.cellForRow(at: indexPath) as? OASimpleTableViewCell else { continue }
            updateEditingAppearance(cell, item: tableData.item(for: indexPath), isEditing: isEditing)
        }
    }

    private func updateEditingAppearance(_ cell: OASimpleTableViewCell, item: OATableRowData, isEditing: Bool) {
        if item.key == calculatingStatsKey {
            cell.selectionStyle = .none
            cell.accessoryType = .none
            return
        }
        cell.selectionStyle = isEditing ? .default : .none
        cell.accessoryType = isEditing ? .none : .disclosureIndicator
        let selectableKeys = [tracksFolderKey, tracksSmartFolderKey, trackKey, organizedGroupKey]
        let isFullWidthSeparator = item.bool(forKey: isFullWidthSeparatorKey)
        cell.setCustomLeftSeparatorInset(isFullWidthSeparator || (!isEditing && selectableKeys.contains(where: { $0 == item.key })))
        cell.separatorInset = isFullWidthSeparator ? .zero : UIEdgeInsets(top: 0, left: 62, bottom: 0, right: 16)
    }
    
    private func getRecButtonConfig() -> UIButton.Configuration {
        var buttonConfig = UIButton.Configuration.plain()
        buttonConfig.contentInsets = NSDirectionalEdgeInsets(top: 3, leading: 7, bottom: 3, trailing: 7)
        buttonConfig.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var outgoing = incoming
            outgoing.font = .preferredFont(forTextStyle: .footnote)
            return outgoing
        }
        return buttonConfig
    }
    
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        guard !isEditFilterActive else { return }
        let item = tableData.item(for: indexPath)
        if item.key == calculatingStatsKey {
            tableView.deselectRow(at: indexPath, animated: false)
            return
        }
        if tableView.isEditing {
            if item.key == trackKey {
                if let trackPath = item.obj(forKey: pathKey) as? String,
                   let track = rootFolder.getFlattenedTrackItems().compactMap({ $0.dataItem }).first(where: { $0.gpxFilePath == trackPath }) {
                    if !selectedTracks.contains(track) {
                        selectedTracks.append(track)
                    }
                }
            } else if item.key == tracksFolderKey || item.key == tracksSmartFolderKey {
                let folderName = item.title ?? ""
                if !selectedFolders.contains(folderName) {
                    selectedFolders.append(folderName)
                }
            }
            updateTrackRowIconColor(at: indexPath)
            updateNavigationBarTitle()
            configureToolbar()
        } else {
            if item.key == visibleTracksKey {
                if let vc = MapSettingsGpxViewController() {
                    vc.delegate = self
                    show(vc)
                    shouldReload = true
                }
            } else if item.key == tracksFolderKey {
                if let subfolderPath = item.obj(forKey: pathKey) as? String {
                    let vc = TracksViewController(isRootFolder: false)
                    if let subfolder = currentFolder.getSubFolders().first(where: {
                        $0.getDirFile().path().hasSuffix(subfolderPath)
                    }) {
                        vc.currentFolder = subfolder
                        vc.currentFolderPath = subfolderPath
                        vc.rootFolder = rootFolder
                        vc.indexingTracker = indexingTracker
                        vc.visibleTracksFolder = visibleTracksFolder
                        vc.hostVCDelegate = self
                        show(vc)
                    }
                }
            } else if item.key == tracksSmartFolderKey {
                guard let title = item.title else { return }
                showTracksViewControllerForSmartFolder(withName: title)
            } else if item.key == organizedGroupKey {
                if let group = item.obj(forKey: organizedGroupKey) as? OrganizedTracksGroup {
                    showTracksViewControllerForOrganizedGroup(group)
                }
            } else if item.key == trackKey {
                if let track = item.obj(forKey: trackObjectKey) as? TrackItem,
                   let newCurrentHistory = navigationController?.saveCurrentStateForScrollableHud(), !newCurrentHistory.isEmpty {
                    OARootViewController.instance().mapPanel.openTargetViewWithGPX(fromTracksList: track,
                                                                                   navControllerHistory: newCurrentHistory,
                                                                                   fromTrackMenu: false,
                                                                                   selectedTab: .overviewTab)
                    shouldReload = true
                }
            } else if item.key == recordingTrackKey {
                if savingHelper.hasData() {
                    rootVC.mapPanel.openRecordingTrackTargetView()
                    rootVC.navigationController?.popToRootViewController(animated: true)
                }
            }
            tableView.deselectRow(at: indexPath, animated: true)
        }
    }
    
    override func tableView(_ tableView: UITableView, didDeselectRowAt indexPath: IndexPath) {
        let item = tableData.item(for: indexPath)
        if tableView.isEditing {
            if item.key == trackKey {
                if let trackPath = item.obj(forKey: pathKey) as? String,
                   let track = rootFolder.getFlattenedTrackItems().compactMap({ $0.dataItem }).first(where: { $0.gpxFilePath == trackPath }),
                   let index = selectedTracks.firstIndex(of: track) {
                    selectedTracks.remove(at: index)
                }
            } else if item.key == tracksFolderKey || item.key == tracksSmartFolderKey {
                let folderName = item.title ?? ""
                if let index = selectedFolders.firstIndex(of: folderName) {
                    selectedFolders.remove(at: index)
                }
            }
            updateTrackRowIconColor(at: indexPath)
            updateNavigationBarTitle()
            configureToolbar()
        }
    }
    
    override func tableView(_ tableView: UITableView, shouldHighlightRowAt indexPath: IndexPath) -> Bool {
        tableData.item(for: indexPath).key != calculatingStatsKey
    }

    override func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool {
        tableData.item(for: indexPath).key != calculatingStatsKey
    }
    
    override func tableView(_ tableView: UITableView, editingStyleForRowAt indexPath: IndexPath) -> UITableViewCell.EditingStyle {
        .none
    }
    
    override func tableView(_ tableView: UITableView, previewForHighlightingContextMenuWithConfiguration configuration: UIContextMenuConfiguration) -> UITargetedPreview? {
        isContextMenuVisible = true
        return nil
    }
    
    override func tableView(_ tableView: UITableView, willEndContextMenuInteraction configuration: UIContextMenuConfiguration, animator: (any UIContextMenuInteractionAnimating)?) {
        let applyDeferredUpdates = { [weak self] in
            guard let self else { return }
            let shouldUpdateAllFolders = self.shouldUpdateAllFolders
            let shouldReloadTableView = self.shouldReloadTableView
            
            if shouldUpdateAllFolders {
                self.updateAllFoldersVCData(forceLoad: true)
            } else if shouldReloadTableView {
                self.updateData()
            }
            
            self.isContextMenuVisible = false
            self.shouldUpdateAllFolders = false
            self.shouldReloadTableView = false
        }
        // No animator on macOS ("Designed for iPad"): the menu is already closed
        if let animator {
            animator.addCompletion(applyDeferredUpdates)
        } else {
            applyDeferredUpdates()
        }
    }
    
    override func tableView(_ tableView: UITableView, contextMenuConfigurationForRowAt indexPath: IndexPath, point: CGPoint) -> UIContextMenuConfiguration? {
        let item = tableData.item(for: indexPath)
        if item.key == tracksFolderKey || item.key == tracksSmartFolderKey {
            let isTracksFolder = item.key == tracksFolderKey
            let selectedFolderName = item.title ?? ""
            let menuProvider: UIContextMenuActionProvider = { [weak self] _ in
                
                // TODO: implement Folder Details in next task   https://github.com/osmandapp/OsmAnd-Issues/issues/2348
                // let detailsAction = UIAction(title: localizedString("shared_string_details"), image: UIImage.icCustomInfoOutlined) { [weak self] _ in
                //     self?.onFolderDetailsButtonClicked()
                // }
                // let firstButtonsSection = UIMenu(title: "", options: .displayInline, children: [detailsAction])
                
                let renameAction = UIAction(title: localizedString("shared_string_rename"), image: .icCustomEdit) { _ in
                    self?.onFolderRenameButtonClicked(selectedFolderName)
                }
                let secondButtonsSection: UIMenu
                if isTracksFolder {
                    let defaultAppearanceAction = UIAction(title: localizedString("default_appearance"), image: .icCustomAppearanceOutlined) { _ in
                        self?.onFolderDefaultAppearanceButtonClicked(selectedFolderName)
                    }
                    secondButtonsSection = UIMenu(title: "", options: .displayInline, children: [renameAction, defaultAppearanceAction])
                } else {
                    secondButtonsSection = UIMenu(title: "", options: .displayInline, children: [renameAction])
                }
                
                let exportAction = UIAction(title: localizedString("shared_string_export"), image: .icCustomExportOutlined) { _ in
                    self?.onFolderExportButtonClicked(selectedFolderName)
                }
                let moveAction = UIAction(title: localizedString("shared_string_move"), image: .icCustomFolderMoveOutlined) { _ in
                    self?.onFolderMoveButtonClicked(selectedFolderName)
                }
                let thirdButtonsSection = UIMenu(title: "", options: .displayInline, children: [exportAction, moveAction])
                
                let deleteAction = UIAction(title: localizedString("shared_string_delete"), image: .icCustomTrashOutlined, attributes: .destructive) { _ in
                    guard let self else { return }
                    
                    let folderTracksCount = item.integer(forKey: self.tracksCountKey)
                    self.onFolderDeleteButtonClicked(folderName: selectedFolderName, tracksCount: folderTracksCount)
                }
                let lastButtonsSection = UIMenu(title: "", options: .displayInline, children: [deleteAction])
                return UIMenu(title: "", image: nil, children: [secondButtonsSection, thirdButtonsSection, lastButtonsSection])
            }
            return UIContextMenuConfiguration(identifier: nil, previewProvider: nil, actionProvider: menuProvider)
        } else if item.key == organizedGroupKey {
            guard let group = item.obj(forKey: organizedGroupKey) as? OrganizedTracksGroup else { return nil }
            let menuProvider: UIContextMenuActionProvider = { [weak self] _ in
                guard let self else { return nil }
                let showOnMapAction = UIAction(title: localizedString("show_all_tracks_on_the_map"), image: .icCustomMapPinOutlined) { [weak self] _ in
                    guard let self else { return }
                    let tracksToShow = group.getTrackItems().compactMap { $0.gpxFilePath }.filter { !self.settings.isGpxVisible($0) }
                    if !tracksToShow.isEmpty {
                        self.settings.showGpx(tracksToShow, update: true)
                    }
                    if let vc = MapSettingsGpxViewController() {
                        vc.delegate = self
                        show(vc)
                    }
                }
                let exportAction = UIAction(title: localizedString("shared_string_export"), image: .icCustomExportOutlined) { [weak self] _ in
                    guard let self else { return }
                    let exportFilePaths = group.getTrackItems().compactMap { $0.path }
                    let vc = OAExportItemsViewController(tracks: exportFilePaths)
                    self.navigationController?.pushViewController(vc, animated: true)
                }
                let mapSection = UIMenu(title: "", options: .displayInline, children: [showOnMapAction])
                let exportSection = UIMenu(title: "", options: .displayInline, children: [exportAction])
                let composedMenu = UIMenu(title: "", image: nil, children: [mapSection, exportSection])
                return composedMenu
            }
            return UIContextMenuConfiguration(identifier: nil, previewProvider: nil, actionProvider: menuProvider)
        } else if item.key == trackKey || item.key == recordingTrackKey {
            guard !isEditFilterActive else { return nil }
            let isCurrentTrack = item.key == recordingTrackKey
            if isCurrentTrack && !savingHelper.hasData() {
                return nil
            }
            let isTrackVisible = item.bool(forKey: isVisibleKey)
            let selectedTrackPath = item.string(forKey: self.pathKey) ?? ""
            let selectedTrackFilename = item.string(forKey: self.fileNameKey) ?? ""
            var track = item.obj(forKey: trackObjectKey) as? TrackItem
            if track == nil, !isCurrentTrack, !selectedTrackFilename.isEmpty {
                track = getTrackFolderByPath(currentFolderPath)?
                    .getTrackItems()
                    .first(where: { $0.gpxFileName == selectedTrackFilename })
            }
            
            let menuProvider: UIContextMenuActionProvider = { [weak self] _ in
                
                let showOnMapAction = UIAction(title: localizedString(isTrackVisible ? "shared_string_hide_from_map" : "shared_string_show_on_map"), image: .icCustomMapPinOutlined) { _ in
                    self?.onTrackShowOnMapClicked(trackPath: selectedTrackPath, isVisible: isTrackVisible, isCurrentTrack: isCurrentTrack)
                }
                let appearenceAction = UIAction(title: localizedString("shared_string_appearance"), image: .icCustomAppearanceOutlined) { _ in
                    self?.onTrackAppearenceClicked(track: track, isCurrentTrack: isCurrentTrack)
                }
                let navigationAction = UIAction(title: localizedString("shared_string_navigation"), image: .icCustomNavigationOutlined) { _ in
                    self?.onTrackNavigationClicked(track, isCurrentTrack: isCurrentTrack)
                }
                let firstButtonsSection = UIMenu(title: "", options: .displayInline, children: [showOnMapAction, appearenceAction, navigationAction])
                
                let analyzeAction = UIAction(title: localizedString("gpx_analyze"), image: .icCustomGraph) { _ in
                    self?.onTrackAnalyzeClicked(track, isCurrentTrack: isCurrentTrack)
                }
                let secondButtonsSection = UIMenu(title: "", options: .displayInline, children: [analyzeAction])
                
                let shareAction = UIAction(title: localizedString("shared_string_share"), image: .icCustomExportOutlined) { _ in
                    guard let self else { return }
                    let cellScreenArea = self.view.convert(self.tableView.rectForRow(at: indexPath), from: self.tableView)
                    self.onTrackShareClicked(track, isCurrentTrack: isCurrentTrack, touchPointArea: cellScreenArea)
                }
                let uploadToOsmAction = UIAction(title: localizedString("upload_to_osm_short"), image: .icCustomUploadToOpenstreetmapOutlined) { _ in
                    self?.onTrackUploadToOsmClicked(track)
                }
                let thirdButtonsSection = UIMenu(title: "", options: .displayInline, children: [shareAction, uploadToOsmAction])
                
                let editAction = UIAction(title: localizedString("shared_string_edit"), image: .icCustomTrackEdit, attributes: isCurrentTrack ? .disabled : []) { _ in
                    self?.onTrackEditClicked(track)
                }
                let duplicateAction = UIAction(title: localizedString("shared_string_duplicate"), image: .icCustomCopy, attributes: isCurrentTrack ? .disabled : []) { _ in
                    self?.onTrackDuplicateClicked(track: track)
                }
                let renameAction = UIAction(title: localizedString("shared_string_rename"), image: .icCustomEdit, attributes: isCurrentTrack ? .disabled : []) { _ in
                    self?.onTrackRenameClicked(track)
                }
                let moveAction = UIAction(title: localizedString("shared_string_move"), image: .icCustomFolderMoveOutlined, attributes: isCurrentTrack ? .disabled : []) { _ in
                    self?.onTrackMoveClicked(track, isCurrentTrack: isCurrentTrack)
                }
                let fourthButtonsSection = UIMenu(title: "", options: .displayInline, children: [editAction, duplicateAction, renameAction, moveAction])
                
                let deleteAction = UIAction(title: localizedString("shared_string_delete"), image: .icCustomTrashOutlined, attributes: .destructive) { _ in
                    self?.onTrackDeleteClicked(trackItem: track)
                }
                let lastButtonsSection = UIMenu(title: "", options: .displayInline, children: [deleteAction])
                return UIMenu(title: "", image: nil, children: [firstButtonsSection, secondButtonsSection, thirdButtonsSection, fourthButtonsSection, lastButtonsSection])
            }
            return UIContextMenuConfiguration(identifier: nil, previewProvider: nil, actionProvider: menuProvider)
        }
        return nil
    }
    
    // MARK: - TrackListUpdatableDelegate
    
    fileprivate func updateHostVCWith(rootFolder: TrackFolder, visibleTracksFolder: TrackFolder) {
        self.rootFolder = rootFolder
        loaderRootFolder = nil
        self.visibleTracksFolder = visibleTracksFolder
        shouldReload = true
        if let hostVCDelegate {
            hostVCDelegate.updateHostVCWith(rootFolder: rootFolder, visibleTracksFolder: visibleTracksFolder)
        }
    }
    
    // MARK: - OATrackSavingHelperUpdatableDelegate
    
    func onNeedUpdateHostData() {
        updateAllFoldersVCData(forceLoad: true)
    }
    
    // MARK: - OASelectTrackFolderDelegate
    
    func onFolderSelected(_ selectedFolderName: String?) {
        guard let selectedFolderName else { return }
        let validFolders = selectedFolders.filter { smartFolderHelper.getSmartFolder(name: $0) == nil }
        if !selectedTracks.isEmpty || !validFolders.isEmpty {
            let fullRelativeFolders = validFolders.map { folderName -> String in
                var trimmedPath = currentFolderPath.hasPrefix("/") ? String(currentFolderPath.dropFirst()) : currentFolderPath
                trimmedPath = trimmedPath.appendingPathComponent(folderName)
                return trimmedPath
            }
            performMove(toFolder: selectedFolderName, tracks: selectedTracks, folders: fullRelativeFolders)
        } else if let track = selectedTrack {
            gpxHelper.copyGPX(toNewFolder: selectedFolderName,
                              renameToNewName: nil,
                              deleteOriginalFile: true,
                              openTrack: false,
                              trackItem: track,
                              completion: nil)
        } else if let folderPath = selectedFolderPath {
            performMove(toFolder: selectedFolderName, tracks: nil, folders: [folderPath])
        }
        
        updateAllFoldersVCData(forceLoad: true)
    }
    
    func onFolderAdded(_ addedFolderName: String) {
        let newFolderPath = getAbsolutePath(addedFolderName)
        if !FileManager.default.fileExists(atPath: newFolderPath) {
            do {
                try FileManager.default.createDirectory(atPath: newFolderPath, withIntermediateDirectories: true)
                onFolderSelected(addedFolderName)
            } catch let error {
                debugPrint(error)
            }
        }
    }
    
    func onFolderSelectCancelled() {
        selectedFolderPath = nil
        selectedTrack = nil
        if tableView.isEditing {
            onNavbarCancelButtonClicked()
        }
    }
    
    // MARK: - FilterChangedListener
    
    func onFilterChanged() {
        DispatchQueue.main.async {
            if let baseFilters = self.baseFilters {
                self.baseFiltersResult?.values = baseFilters.getFilteredTrackItems()
                if let searchController = self.navigationItem.searchController {
                    let searchText = (baseFilters.getFilterByType(.name) as? TextTrackFilter)?.value ?? ""
                    if searchController.searchBar.text != searchText {
                        self.isSearchTextFilterChanged = true
                        searchController.searchBar.text = searchText
                    }
                    self.isNameFiltered = !(searchController.searchBar.text?.isEmpty ?? true)
                }
                self.generateData()
                self.tableView.reloadData()
                self.updateFilterButton()
                self.updateSearchToolbarVisibility()
            }
        }
    }
    
    // MARK: - MapSettingsGpxViewControllerDelegate
    
    func onVisibleTracksUpdate() {
        updateAllFoldersVCData(forceLoad: true)
    }
    
    // MARK: - UISearchResultsUpdating
    
    func updateSearchResults(for searchController: UISearchController) {
        searchResults(for: searchController)
    }
    
    // MARK: - MyPlacesSearchable
    
    func searchResults(for searchController: UISearchController) {
        if isSearchTextFilterChanged {
            isSearchTextFilterChanged = false
            let filterText = (baseFilters?.getFilterByType(.name) as? TextTrackFilter)?.value ?? ""
            if searchController.searchBar.searchTextField.text == filterText {
                return
            }
        }
        
        if searchController.isActive {
            if !isFiltersInitialized && (searchController.searchBar.searchTextField.text?.isEmpty ?? true) {
                isSearchActive = true
                isNameFiltered = false
                baseFilters = TracksSearchFilter(trackItems: rootFolder.getFlattenedTrackItems(), currentFolder: nil)
                baseFilters?.addFiltersChangedListener(self)
                TracksSearchFilter.setRootFolder(rootFolder)
                isFiltersInitialized = true
            } else if !(searchController.searchBar.searchTextField.text ?? "").isEmpty {
                isSearchActive = true
                isNameFiltered = true
            } else {
                isNameFiltered = false
            }
            (baseFilters?.getFilterByType(.name) as? TextTrackFilter)?.value = searchController.searchBar.searchTextField.text ?? ""
        } else {
            isSearchActive = false
            isNameFiltered = false
            isFiltersInitialized = false
        }
        
        updateFilterButtonVisibility(filterIsActive: isSearchActive)
        baseFiltersResult = baseFilters?.performFiltering()
        updateSortButtonAndMenu()
        if !isSelectionModeInSearch || !tableView.isEditing {
            updateData()
        }
        updateSearchToolbarVisibility()
    }
    
    func searchBarCancelButtonClicked(_ searchBar: UISearchBar) {
        isSearchActive = false
        isSelectionModeInSearch = false
        isNameFiltered = false
        baseFilters = nil
        baseFiltersResult = nil
        isFiltersInitialized = false
        setEdit(false)
        if isRootFolder {
            myPlacesDelegate?.updateSearchEnabling(false)
        } else {
            hideSearch()
        }
        updateFilterButtonVisibility(filterIsActive: isSearchActive)
    }
}

// MARK: - UIRefreshControl

extension TracksViewController {
    private func addRefreshControl() {
        tableView.refreshControl = UIRefreshControl()
        tableView.refreshControl?.addTarget(self, action: #selector(onRefresh), for: .valueChanged)
    }
    
    private func removeRefreshControl() {
        tableView.refreshControl = nil
    }
}

// MARK: - TrackFolderLoaderTaskLoadTracksListener

extension TracksViewController: TrackFolderLoaderTaskLoadTracksListener {
    func loadTracksProgress(items: KotlinArray<TrackItem>) {
        debugPrint("function: \(#function)")
        hasReceivedFirstBatch = true
        propagateLoaderRefresh()
    }

    func loadTracksStarted() {
        debugPrint("function: \(#function)")
    }

    func deferredLoadTracksFinished(folder: TrackFolder) {
        debugPrint("function: \(#function)")
        guard folder === loaderRootFolder else {
            propagateLoaderRefresh(force: true)
            return
        }
        hasReceivedFirstBatch = true
        isLoadingInProgress = false
        onLoadFinished(folder: folder, endRefresh: true)
        propagateLoaderRefresh(force: true)
    }

    func loadTracksFinished(folder: TrackFolder) {
        debugPrint("function: \(#function)")
        isLoadingInProgress = false
        guard folder === loaderRootFolder else {
            onRefreshEnd()
            return
        }
        hasReceivedFirstBatch = true
        onLoadFinished(folder: folder, endRefresh: true, openSubfolder: true)
        propagateLoaderRefresh(force: true)
    }

    func tracksLoaded(folder: TrackFolder) {
        debugPrint("function: \(#function)")
    }
}

extension TracksViewController {
    private func isShowingOrganizedGroups() -> Bool {
        isSmartFolder && organizedGroup == nil && smartFolder?.organizeByParams != nil
    }

    private func sortOrganizedGroups(_ groups: [OrganizedTracksGroup]) -> [OrganizedTracksGroup] {
        switch sortMode {
        case .nameAZ:
            return groups.sorted { $0.getName().localizedCaseInsensitiveCompare($1.getName()) == .orderedAscending }
        case .nameZA:
            return groups.sorted { $0.getName().localizedCaseInsensitiveCompare($1.getName()) == .orderedDescending }
        case .longestDistanceFirst:
            return groups.sorted { $0.getComparisonValue() > $1.getComparisonValue() }
        case .shortestDistanceFirst:
            return groups.sorted { $0.getComparisonValue() < $1.getComparisonValue() }
        default:
            return groups
        }
    }

    private func createOrganizedGroupsSortMenu() -> UIMenu {
        let isNumeric = smartFolder?.getOrganizeByType()?.getTrackSortScope() == TracksSortScope.organizedByValue

        if isNumeric {
            let highestAction = UIAction(
                title: localizedString("sort_highest_first"),
                image: .icCustomSortLongToShort,
                state: sortMode == .longestDistanceFirst ? .on : .off
            ) { [weak self] _ in
                self?.applySortModeForGroups(.longestDistanceFirst)
            }
            let lowestAction = UIAction(
                title: localizedString("sort_lowest_first"),
                image: .icCustomSortShortToLong,
                state: sortMode == .shortestDistanceFirst ? .on : .off
            ) { [weak self] _ in
                self?.applySortModeForGroups(.shortestDistanceFirst)
            }
            return UIMenu(title: "", children: [highestAction, lowestAction])
        } else {
            let nameAZAction = UIAction(
                title: localizedString("track_sort_az"),
                image: TracksSortMode.nameAZ.image,
                state: sortMode == .nameAZ ? .on : .off
            ) { [weak self] _ in
                self?.applySortModeForGroups(.nameAZ)
            }
            let nameZAAction = UIAction(
                title: localizedString("track_sort_za"),
                image: TracksSortMode.nameZA.image,
                state: sortMode == .nameZA ? .on : .off
            ) { [weak self] _ in
                self?.applySortModeForGroups(.nameZA)
            }
            return UIMenu(title: "", children: [nameAZAction, nameZAAction])
        }
    }

    private func applySortModeForGroups(_ mode: TracksSortMode) {
        setTracksSortMode(mode, isSortingSubfolders: false)
        sortMode = getTracksSortMode()
        updateSortButtonAndMenu()
        updateData()
    }

    private func createSortMenu(isSortingSubfolders: Bool) -> UIMenu {
        if !isSortingSubfolders && isShowingOrganizedGroups() {
            return createOrganizedGroupsSortMenu()
        }
        let lastModifiedOption = UIMenu(options: .displayInline, children: [
            createAction(for: .lastModified, isSortingSubfolders: isSortingSubfolders)
        ])
        let nearestOptions = UIMenu(options: .displayInline, children: [
            createAction(for: .nearestToCurrentLocation, isSortingSubfolders: isSortingSubfolders),
            createAction(for: .nearestToMapCenter, isSortingSubfolders: isSortingSubfolders)
        ])
        let alphabeticalOptions = UIMenu(options: .displayInline, children: [
            createAction(for: .nameAZ, isSortingSubfolders: isSortingSubfolders),
            createAction(for: .nameZA, isSortingSubfolders: isSortingSubfolders)
        ])
        let dateOptions = UIMenu(options: .displayInline, children: [
            createAction(for: .newestDateFirst, isSortingSubfolders: isSortingSubfolders),
            createAction(for: .oldestDateFirst, isSortingSubfolders: isSortingSubfolders)
        ])
        let distanceOptions = UIMenu(options: .displayInline, children: [
            createAction(for: .longestDistanceFirst, isSortingSubfolders: isSortingSubfolders),
            createAction(for: .shortestDistanceFirst, isSortingSubfolders: isSortingSubfolders)
        ])
        let durationOptions = UIMenu(options: .displayInline, children: [
            createAction(for: .longestDurationFirst, isSortingSubfolders: isSortingSubfolders),
            createAction(for: .shorterDurationFirst, isSortingSubfolders: isSortingSubfolders)
        ])
        
        let menuOptions = [lastModifiedOption, nearestOptions, alphabeticalOptions, dateOptions, distanceOptions, durationOptions]
        var mainMenuElements: [UIMenuElement]
        if isSortingSubfolders {
            mainMenuElements = [UIDeferredMenuElement.uncached { completion in
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    completion(menuOptions)
                }
            }]
        } else {
            mainMenuElements = menuOptions
        }
        return UIMenu(title: isSortingSubfolders ? localizedString("sort_subfolders_tracks") : "", image: isSortingSubfolders ? .icCustomSortSubfolder : nil, children: mainMenuElements)
    }
    
    private func createAction(for sortType: TracksSortMode, isSortingSubfolders: Bool) -> UIAction {
        let isCurrentSortType = isSearchActive || isSelectionModeInSearch ? sortType == sortModeForSearch : sortType == sortMode
        let actionState: UIMenuElement.State = isCurrentSortType ? .on : .off
        return UIAction(title: sortType.title, image: sortType.image, state: actionState) { [weak self] _ in
            guard let self else { return }
            if self.isSearchActive || self.isSelectionModeInSearch {
                self.setSearchTracksSortMode(sortType)
                self.sortModeForSearch = getSearchTracksSortMode()
            } else {
                self.setTracksSortMode(sortType, isSortingSubfolders: isSortingSubfolders)
                self.sortMode = getTracksSortMode()
            }
            updateSortButtonAndMenu()
            if !self.isEditFilterActive {
                self.setupNavBarMenuButton()
            }
            self.updateData()
            if isSortingSubfolders {
                let sortingFolderName = self.currentFolder.getDirName(includingSubdirs: false)
                let sortingOrderName = localizedString(sortType.title)
                let message = "\(localizedString("shared_string_subfolders_in")) “\(sortingFolderName)” \(localizedString("shared_string_sorted_by")) “\(sortingOrderName)”"
                OAUtilities.showToast("", details: message, duration: 4, verticalOffset: 120, in: self.view)
            }
        }
    }
    
    private func sortButtonImage() -> UIImage? {
        if isSearchActive || isSelectionModeInSearch { return sortModeForSearch.image }
        if isShowingOrganizedGroups() {
            switch sortMode {
            case .longestDistanceFirst: return .icCustomSortLongToShort
            case .shortestDistanceFirst: return .icCustomSortShortToLong
            case .nameZA: return TracksSortMode.nameZA.image
            default: return TracksSortMode.nameAZ.image
            }
        }
        return sortMode.image
    }

    private func updateSortButtonAndMenu() {
        sortButton.setImage(sortButtonImage()?.resizedMenuImage(), for: .normal)
        sortButton.menu = createSortMenu(isSortingSubfolders: false)
    }

    @objc private func onBackupPurchasesChanged() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            guard !isContextMenuVisible && !tableView.isEditing && view.window != nil else {
                shouldReloadTableView = true
                return
            }
            updateData()
        }
    }
}

extension TracksViewController: UISearchControllerDelegate {
    func presentSearchController(_ searchController: UISearchController) {
        // The delay is introduced to allow UISearchController to fully initialize and become ready for interaction.
        // Sometimes, immediate attempts to make the searchBar the first responder can fail due to ongoing animations or the controller's initialization process.
        let searchBarActivationDelay = 0.1
        DispatchQueue.main.asyncAfter(deadline: .now() + searchBarActivationDelay) {
            if !searchController.searchBar.isFirstResponder {
                searchController.searchBar.becomeFirstResponder()
            }
        }
    }
}
