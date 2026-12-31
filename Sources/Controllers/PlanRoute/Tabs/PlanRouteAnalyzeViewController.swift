//
//  PlanRouteAnalyzeViewController.swift
//  OsmAnd Maps
//
//  Created by OsmAnd on 15.06.2026.
//  Copyright © 2026 OsmAnd. All rights reserved.
//

import UIKit
import DGCharts
import OsmAndShared

private struct AnalyzeRenderState: Equatable {
    let state: AnalyzeState
    let hasOverviewData: Bool
    let statusSignature: String
    let graphSignature: String?
    let statsSignature: String?
    let roadAttributeSignatures: [String]

    var roadAttributesSectionStart: Int {
        hasOverviewData ? PlanRouteAnalyzeViewController.roadAttributesBase : 1
    }

    var sectionCount: Int {
        switch state {
        case .noData, .elevationCalculating, .routeCalculating:
            return 1
        case .hasData:
            return roadAttributesSectionStart + roadAttributeSignatures.count
        }
    }
}

private struct AnalyzeStatItem {
    let value: String
    let label: String
    let accessibilityValue: String
}

private final class AnalyzeDisplayedChartRegistration {
    let indexPath: IndexPath
    weak var cell: UITableViewCell?
    weak var chart: BarLineChartViewBase?

    init(cell: UITableViewCell, indexPath: IndexPath, chart: BarLineChartViewBase) {
        self.indexPath = indexPath
        self.cell = cell
        self.chart = chart
    }
}

private final class AnalyzeChartDelegateProxy: NSObject, ChartViewDelegate {
    var onNothingSelected: ((ChartViewBase) -> Void)?
    var onValueSelected: ((ChartViewBase, Highlight) -> Void)?
    var onTranslated: ((ChartViewBase) -> Void)?
    var onScaled: ((ChartViewBase) -> Void)?

    func chartValueNothingSelected(_ chartView: ChartViewBase) {
        onNothingSelected?(chartView)
    }

    func chartValueSelected(_ chartView: ChartViewBase, entry: ChartDataEntry, highlight: Highlight) {
        onValueSelected?(chartView, highlight)
    }

    func chartTranslated(_ chartView: ChartViewBase, dX: CGFloat, dY: CGFloat) {
        onTranslated?(chartView)
    }

    func chartScaled(_ chartView: ChartViewBase, scaleX: CGFloat, scaleY: CGFloat) {
        onScaled?(chartView)
    }
}

final class PlanRouteAnalyzeViewController: UIViewController, PlanRouteTabContent {
    private static let contentTopInset: CGFloat = 10
    private static let attributeHeaderInsets = NSDirectionalEdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 32)

    let planRouteTab: PlanRouteTab = .analyze
    var onAttachToRoadsRequested: (() -> Void)?

    private let tableView = CancelableTableView(frame: .zero, style: .plain)
    private let chartSynchronizer = RouteChartSynchronizer()

    private var selectedYAxisTypes: [NSNumber] = [
        NSNumber(value: GPXDataSetType.altitude.rawValue),
        NSNumber(value: GPXDataSetType.slope.rawValue)
    ]
    private var selectedXAxisType: GPXDataSetAxisType = .distance
    private var expandedStatIndexes: Set<Int> = []
    private var measuredRowHeights: [String: CGFloat] = [:]
    private var lastLayoutWidth: CGFloat = 0
    private var allowsTerrainFallbackSteepness = false
    private var wasCalculatingElevation = false
    private var hasCompletedElevationCalculation = false
    private var cachedState: AnalyzeState = .noData
    private var cachedHasOverviewData = false
    private var cachedHasElevationData = false
    private var cachedHasSpeedData = false
    private var cachedRoadAttributeStatistics: [OARouteStatistics] = []
    private var cachedSyntheticSteepness: OARouteStatistics?
    private var cachedSyntheticSteepnessSignature: Double = -1
    private var pendingSteepnessSignature: Double = -1
    private var lastRenderState: AnalyzeRenderState?
    private var currentChartDataSignature: String?
    private var trackChartFilePath: String?
    private var trackChartHelper: TrackChartHelper?
    private var displayedChartRegistrations = [AnalyzeDisplayedChartRegistration]()
    private lazy var chartDelegateProxy: AnalyzeChartDelegateProxy = {
        let proxy = AnalyzeChartDelegateProxy()
        proxy.onNothingSelected = { [weak self] chart in
            guard let self, let chartView, chart === chartView else { return }
            chartSynchronizer.clearSynchronizedHighlights()
        }
        proxy.onValueSelected = { [weak self] chart, highlight in
            guard let self, let chartView, chart === chartView else { return }
            chartSynchronizer.syncHighlight(highlight, sourceChart: chartView)
        }
        proxy.onTranslated = { [weak self] chart in
            self?.handleChartViewPortChanged(chart)
        }
        proxy.onScaled = { [weak self] chart in
            self?.handleChartViewPortChanged(chart)
        }
        return proxy
    }()
    private weak var dataSource: PlanRouteAnalyzeDataSource?
    private weak var chartView: ElevationChart?
    private weak var yAxisButton: UIButton?
    private weak var xAxisButton: UIButton?

    private var currentState: AnalyzeState {
        cachedState
    }

    private var effectiveYAxisTypes: [NSNumber] {
        let availableTypes = selectedYAxisTypes.filter { number in
            guard let type = GPXDataSetType(rawValue: number.intValue) else { return false }
            switch type {
            case .altitude, .slope:
                return cachedHasElevationData
            case .speed:
                return cachedHasSpeedData
            default:
                return true
            }
        }
        if !availableTypes.isEmpty {
            return availableTypes
        }
        if cachedHasSpeedData {
            return [NSNumber(value: GPXDataSetType.speed.rawValue)]
        }
        if cachedHasElevationData {
            return [NSNumber(value: GPXDataSetType.altitude.rawValue)]
        }
        return []
    }

    private var mapViewportBounds: CGRect? {
        (parent as? PlanRouteScrollableViewController)?.mapViewportBounds
    }

    init(dataSource: PlanRouteAnalyzeDataSource?) {
        self.dataSource = dataSource
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        chartSynchronizer.onChartStateChanged = { [weak self] state in
            guard let self else { return }
            if let state {
                refreshChartOnMap(state)
            } else {
                hideChartLocation()
            }
        }
        setupTableView()
        reloadData()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let width = tableView.bounds.width
        guard width > 0, width != lastLayoutWidth else { return }
        lastLayoutWidth = width
        guard !measuredRowHeights.isEmpty else { return }
        measuredRowHeights.removeAll()
        tableView.reloadData()
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        guard isViewLoaded, previousTraitCollection?.preferredContentSizeCategory != traitCollection.preferredContentSizeCategory else { return }
        measuredRowHeights.removeAll()
        DispatchQueue.main.async { [weak self] in
            self?.tableView.reloadData()
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        hideChartLocation()
    }

    func reloadData() {
        guard isViewLoaded else { return }
        trackChartHelper?.invalidateRouteChartData()
        let isElevationCalculating = dataSource?.isCalculatingElevation ?? false
        let isRouteCalculating = dataSource?.isCalculatingRoute ?? false
        if wasCalculatingElevation && !isElevationCalculating {
            hasCompletedElevationCalculation = true
        }
        wasCalculatingElevation = isElevationCalculating
        let analysisData = dataSource?.analysisData
        let nextChartDataSignature = chartDataSignature(for: analysisData)
        var chartsWereReset = false
        if currentChartDataSignature != nextChartDataSignature {
            chartSynchronizer.reset()
            chartsWereReset = true
            chartView = nil
            currentChartDataSignature = nextChartDataSignature
            hideChartLocation()
        }
        cachedHasElevationData = analysisData?.hasElevationData == true
        cachedHasSpeedData = analysisData?.hasSpeedData == true
        cachedHasOverviewData = cachedHasElevationData || cachedHasSpeedData
        scheduleSteepnessComputationIfNeeded(analysisData: analysisData)
        cachedRoadAttributeStatistics = buildRoadAttributeStatistics(from: analysisData)
        expandedStatIndexes = Set(expandedStatIndexes.filter { $0 < cachedRoadAttributeStatistics.count })
        cachedState = resolveState(isRouteCalculating: isRouteCalculating,
                                   isElevationCalculating: isElevationCalculating,
                                   hasOverviewData: cachedHasOverviewData,
                                   roadAttributeStatistics: cachedRoadAttributeStatistics)
        let renderState = makeRenderState(analysisData: analysisData)
        if renderState.graphSignature == nil {
            chartSynchronizer.reset()
            chartsWereReset = true
            chartView = nil
            hideChartLocation()
        }
        applyRenderState(renderState)
        if chartsWereReset {
            for case let cell as AnalyzeCardCell in tableView.visibleCells {
                if let barChart = cell.chartView as? HorizontalBarChartView {
                    chartSynchronizer.registerBarChart(barChart)
                }
            }
        }
    }

    private func setupTableView() {
        view.backgroundColor = .systemGroupedBackground
        tableView.backgroundColor = .systemGroupedBackground
        tableView.separatorStyle = .none
        tableView.canCancelContentTouches = true
        tableView.sectionHeaderTopPadding = 0
        tableView.estimatedRowHeight = Self.fallbackEstimatedRowHeight
        tableView.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: 72, right: 0)
        tableView.delegate = self
        tableView.dataSource = self
        tableView.register(CollapsibleSectionHeaderView.self, forHeaderFooterViewReuseIdentifier: CollapsibleSectionHeaderView.reuseIdentifier)
        tableView.register(HorizontalEmptyCell.self, forCellReuseIdentifier: HorizontalEmptyCell.reuseIdentifier)
        tableView.register(AnalyzeCardCell.self, forCellReuseIdentifier: AnalyzeCardCell.reuseIdentifier)
        tableView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tableView)
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    private func showGetElevationSheet() {
        let host = parent ?? self
        let sheet = GetElevationDataViewController(isTerrainMapsAvailable: dataSource?.isTerrainElevationAvailable ?? false)
        sheet.onSelectMethod = { [weak self] useNearbyRoads in
            guard let self else { return }
            if useNearbyRoads {
                onAttachToRoadsRequested?()
                return
            }
            allowsTerrainFallbackSteepness = true
            reloadData()
            dataSource?.startElevationCalculation(useNearbyRoads: false)
        }
        (host.navigationController ?? host).present(sheet, animated: true)
    }

    private func showAxisPicker(startingOnYAxis: Bool) {
        guard let analysis = dataSource?.analysisData?.gpxAnalysis else { return }
        let sheet = StatisticsSelectionBottomSheetViewController(
            types: effectiveYAxisTypes,
            selectedXAxisMode: selectedXAxisType,
            analysis: analysis,
            isYAxisMode: startingOnYAxis
        )
        sheet.delegate = self
        showMediumSheetViewController(viewController: sheet, isLargeAvailable: true)
    }

    private func refreshChart() {
        guard let analysis = dataSource?.analysisData?.gpxAnalysis,
              let chart = chartView else { return }
        let (firstType, secondType) = resolvedYAxisTypes()
        GpxUIHelper.refreshRouteLineChart(chartView: chart,
                                          analysis: analysis,
                                          firstType: firstType,
                                          secondType: secondType,
                                          axisType: selectedXAxisType)
        chartSynchronizer.setPrimaryChart(chart)
    }

    private func refreshChartOnMap(_ state: TrackChartState) {
        guard let data = dataSource?.analysisData,
              let analysis = data.gpxAnalysis,
              let gpxFile = data.gpxFile,
              let segment = chartSegment(for: analysis, gpxFile: gpxFile) else {
            return
        }
        let helper = trackChartHelper(for: gpxFile)
        let viewportBounds = mapViewportBounds
        if let viewportBounds {
            helper.screenBBox = viewportBounds
        }
        helper.refreshChart(state,
                            fitTrack: viewportBounds != nil,
                            forceFit: false,
                            analysis: analysis,
                            segment: segment)
    }

    private func bindChartDelegate(_ chart: BarLineChartViewBase) {
        chart.delegate = chartDelegateProxy
    }

    private func unregisterDisplayedChart(for cell: UITableViewCell, at indexPath: IndexPath) {
        guard let registrationIndex = displayedChartRegistrations.firstIndex(where: {
            $0.cell === cell && $0.indexPath == indexPath
        }) else {
            return
        }
        let registration = displayedChartRegistrations.remove(at: registrationIndex)
        guard let chart = registration.chart,
              !displayedChartRegistrations.contains(where: { $0.chart === chart }) else {
            return
        }
        if let primaryChart = chart as? ElevationChart {
            chartSynchronizer.unregisterPrimaryChart(primaryChart)
            if chartView === primaryChart {
                chartView = nil
            }
        } else if let barChart = chart as? HorizontalBarChartView {
            chartSynchronizer.unregisterBarChart(barChart)
        }
    }

    private func chartSegment(for analysis: GpxTrackAnalysis, gpxFile: GpxFile) -> TrkSegment? {
        if let segment = gpxFile.getGeneralSegment(), segment.points.count > 0 {
            return segment
        }
        if let segment = TrackChartHelper.getTrackSegment(analysis, gpxItem: gpxFile) {
            return segment
        }

        for trackObject in gpxFile.tracks {
            guard let track = trackObject as? Track else { continue }
            for segmentObject in track.segments {
                guard let segment = segmentObject as? TrkSegment, segment.points.count > 0 else { continue }
                return segment
            }
        }
        return nil
    }

    private func trackChartHelper(for gpxFile: GpxFile) -> TrackChartHelper {
        if trackChartFilePath == gpxFile.path, let trackChartHelper {
            return trackChartHelper
        }
        let helper = TrackChartHelper(gpxDoc: gpxFile)
        helper.delegate = self
        trackChartHelper = helper
        trackChartFilePath = gpxFile.path
        return helper
    }

    private func hideChartLocation() {
        dataSource?.hideChartHighlight()
    }

    private func handleChartViewPortChanged(_ chart: ChartViewBase) {
        guard let chart = chart as? BarLineChartViewBase else { return }
        chartSynchronizer.syncViewPort(from: chart)
    }

    private func resolvedYAxisTypes() -> (GPXDataSetType, GPXDataSetType) {
        let first = effectiveYAxisTypes.first.flatMap { GPXDataSetType(rawValue: $0.intValue) } ?? .none
        let second = effectiveYAxisTypes.count > 1
            ? (GPXDataSetType(rawValue: effectiveYAxisTypes[1].intValue) ?? .none)
            : .none
        return (first, second)
    }

    private func resolveState(isRouteCalculating: Bool,
                              isElevationCalculating: Bool,
                              hasOverviewData: Bool,
                              roadAttributeStatistics: [OARouteStatistics]) -> AnalyzeState {
        if isRouteCalculating { return .routeCalculating }
        if isElevationCalculating {
            return hasOverviewData || !roadAttributeStatistics.isEmpty ? .hasData : .elevationCalculating
        }
        if hasOverviewData || !roadAttributeStatistics.isEmpty { return .hasData }
        return .noData
    }

    private func yAxisButtonTitle() -> String {
        let titles = effectiveYAxisTypes.compactMap { GPXDataSetType(rawValue: $0.intValue)?.getTitle() }
        guard let firstTitle = titles.first else { return "" }
        guard titles.count > 1, let secondTitle = titles.last else { return firstTitle }
        return String(format: localizedString("ltr_or_rtl_combine_via_slash"), firstTitle, secondTitle)
    }

    private func updateAxisButtons() {
        updateAxisButton(yAxisButton, title: yAxisButtonTitle())
        updateAxisButton(xAxisButton, title: selectedXAxisType.getName())
    }

    private func updateAxisButton(_ button: UIButton?, title: String) {
        guard let button else { return }
        var configuration = button.configuration ?? UIButton.Configuration.plain()
        configuration.title = title
        button.configuration = configuration
    }

    private func makeRenderState(analysisData: PlanRouteAnalysisData?) -> AnalyzeRenderState {
        AnalyzeRenderState(
            state: cachedState,
            hasOverviewData: cachedHasOverviewData,
            statusSignature: statusSignature(for: cachedState),
            graphSignature: graphSignature(for: analysisData),
            statsSignature: statsSignature(for: analysisData),
            roadAttributeSignatures: cachedRoadAttributeStatistics.map(roadAttributeSignature(for:))
        )
    }

    private func statusSignature(for state: AnalyzeState) -> String {
        switch state {
        case .noData:
            return "noData"
        case .elevationCalculating:
            return "elevationCalculating"
        case .routeCalculating:
            return "routeCalculating"
        case .hasData:
            return "hasData:\(cachedHasOverviewData)"
        }
    }

    private func graphSignature(for analysisData: PlanRouteAnalysisData?) -> String? {
        guard cachedHasOverviewData,
              let analysis = analysisData?.gpxAnalysis,
              let gpxFile = analysisData?.gpxFile else {
            return nil
        }
        let yTypes = effectiveYAxisTypes.map(\.stringValue).joined(separator: ",")
        return [
            gpxFile.path,
            String(analysis.totalDistance),
            String(analysis.timeSpan),
            String(analysis.startTime),
            selectedXAxisType.getName(),
            yTypes
        ].joined(separator: "|")
    }

    private func chartDataSignature(for analysisData: PlanRouteAnalysisData?) -> String? {
        guard let analysis = analysisData?.gpxAnalysis,
              let gpxFile = analysisData?.gpxFile else { return nil }
        return [
            gpxFile.path,
            String(analysis.totalDistance),
            String(analysis.timeSpan),
            String(analysis.startTime)
        ].joined(separator: "|")
    }

    private func statsSignature(for analysisData: PlanRouteAnalysisData?) -> String? {
        guard cachedHasOverviewData, let analysisData else { return nil }
        return [
            String(analysisData.hasElevationData),
            String(analysisData.hasSpeedData),
            String(analysisData.uphill),
            String(analysisData.downhill),
            String(analysisData.altMin ?? .nan),
            String(analysisData.altMax ?? .nan),
            String(analysisData.avgSpeed ?? .nan),
            String(analysisData.maxSpeed ?? .nan),
            String(analysisData.timeInMotion ?? .nan)
        ].joined(separator: "|")
    }

    private func roadAttributeSignature(for stat: OARouteStatistics) -> String {
        let elementsSignature = stat.elements.enumerated().map { index, element in
            let propertyName = element.getUserPropertyName() ?? element.propertyName ?? ""
            let distance = stat.partition[propertyName]?.distance ?? element.distance
            return [
                String(index),
                propertyName,
                String(Int(distance.rounded())),
                String(element.color)
            ].joined(separator: ":")
        }.joined(separator: ";")
        return "\(stat.name ?? "")|\(elementsSignature)"
    }

    private func applyRenderState(_ renderState: AnalyzeRenderState) {
        let previousState = lastRenderState
        lastRenderState = renderState
        guard let previousState else {
            measuredRowHeights.removeAll()
            tableView.reloadData()
            return
        }
        guard previousState.state == renderState.state,
              previousState.hasOverviewData == renderState.hasOverviewData,
              previousState.sectionCount == renderState.sectionCount else {
            measuredRowHeights.removeAll()
            tableView.reloadData()
            return
        }

        var changedSections = IndexSet()
        switch renderState.state {
        case .noData, .elevationCalculating, .routeCalculating:
            if previousState.statusSignature != renderState.statusSignature {
                changedSections.insert(0)
            }
        case .hasData:
            if renderState.hasOverviewData {
                if previousState.graphSignature != renderState.graphSignature {
                    changedSections.insert(Self.graphSection)
                }
                if previousState.statsSignature != renderState.statsSignature {
                    changedSections.insert(Self.statsSection)
                }
            }
            for (index, signature) in renderState.roadAttributeSignatures.enumerated()
            where previousState.roadAttributeSignatures[index] != signature {
                changedSections.insert(index + renderState.roadAttributesSectionStart)
            }
        }

        guard !changedSections.isEmpty else { return }
        measuredRowHeights.removeAll()
        tableView.reloadSections(changedSections, with: .none)
    }
}

// MARK: - State

private enum AnalyzeState: Equatable {
    case noData
    case elevationCalculating
    case routeCalculating
    case hasData
}

// MARK: - Section indices

private extension PlanRouteAnalyzeViewController {
    static let graphSection = 0
    static let statsSection = 1
    static let roadAttributesBase = 2
    static let cardHorizontalInset: CGFloat = 16
    static let roadAttrCardChartTopInset: CGFloat = 20
    static let roadAttrCardChartHeight: CGFloat = 54
    static let fallbackEstimatedRowHeight: CGFloat = 160
    static let compactLegendBorderWidth: CGFloat = 1
    static let compactLegendMarkerSize: CGFloat = 16
    static let compactLegendInnerSpacing: CGFloat = 6
    static let compactLegendMinimumContrastRatio: CGFloat = 1.5
    static let expandedLegendFadeDelay: TimeInterval = 0.08
    static let expandedLegendFadeDuration: TimeInterval = 0.17
    static let steepnessAttributeName = "routeInfo_steepness"
    static let roadClassAttributeName = "routeInfo_roadClass"
    static let millisecondsPerHour: Int64 = 3_600_000
    static let routeAttributeNames = [
        roadClassAttributeName,
        steepnessAttributeName,
        "routeInfo_surface",
        "routeInfo_smoothness"
    ]
    static let minIncline = -101
    static let minDividedIncline = -20
    static let maxIncline = 100
    static let maxDividedIncline = 21
    static let steepnessBoundaryStep = 4
    static let steepnessDistanceStep = 5.0
    static let steepnessApproxDistance = 100.0
    static let steepnessBoundaryValues: [Int] = {
        var values = [minIncline]
        var current = minDividedIncline
        while current <= 20 {
            values.append(current)
            current += steepnessBoundaryStep
        }
        values.append(maxIncline)
        return values
    }()
    static var steepnessBoundaryClasses: [String] {
        var classes = [steepnessBoundaryClass(from: -100, to: -20)]
        for index in 1..<(steepnessBoundaryValues.count - 1) {
            let lowerBound = steepnessBoundaryValues[index - 1] + 1
            let upperBound = steepnessBoundaryValues[index]
            classes.append(steepnessBoundaryClass(from: lowerBound, to: upperBound))
        }
        classes.append(steepnessBoundaryClass(from: maxDividedIncline, to: maxIncline))
        return classes
    }

    private static func steepnessBoundaryClass(from lower: Int, to upper: Int) -> String {
        "steepness=\(lower)_\(upper)"
    }
}

// MARK: - UITableViewDataSource

extension PlanRouteAnalyzeViewController: UITableViewDataSource {

    func numberOfSections(in tableView: UITableView) -> Int {
        lastRenderState?.sectionCount ?? 1
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        1
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        switch currentState {
        case .noData:
            return makeNoElevationStatusCardCell(tableView, indexPath)
        case .elevationCalculating:
            return makeElevationCalculatingStatusCardCell(tableView, indexPath)
        case .routeCalculating:
            return makeRouteCalculatingStatusCardCell(tableView, indexPath)
        case .hasData:
            if hasOverviewData {
                switch indexPath.section {
                case Self.graphSection:  return makeChartSectionCell(tableView, indexPath)
                case Self.statsSection:  return makeStatsSectionCell(tableView, indexPath)
                default:
                    let statIndex = indexPath.section - roadAttributesSectionStart
                    return makeRoadAttrCard(tableView, indexPath, statIndex: statIndex)
                }
            } else if indexPath.section == 0 {
                return makeNoElevationStatusCardCell(tableView, indexPath)
            } else {
                let statIndex = indexPath.section - roadAttributesSectionStart
                return makeRoadAttrCard(tableView, indexPath, statIndex: statIndex)
            }
        }
    }

    // MARK: - Chart section card

    private func makeChartSectionCell(_ tableView: UITableView, _ indexPath: IndexPath) -> UITableViewCell {
        guard let analysis = dataSource?.analysisData?.gpxAnalysis,
              let cell = dequeueCardCell(tableView, indexPath) else { return UITableViewCell() }
        let card = cell.cardView

        let yBtn = axisPickerButton(title: yAxisButtonTitle()) { [weak self] in
            self?.showAxisPicker(startingOnYAxis: true)
        }
        yAxisButton = yBtn
        let xBtn = axisPickerButton(title: selectedXAxisType.getName()) { [weak self] in
            self?.showAxisPicker(startingOnYAxis: false)
        }
        xAxisButton = xBtn
        let buttonStack = UIStackView(arrangedSubviews: [yBtn, xBtn])
        buttonStack.axis = .horizontal
        buttonStack.spacing = 8
        buttonStack.distribution = .fillEqually
        buttonStack.translatesAutoresizingMaskIntoConstraints = false

        let chart = ElevationChart(frame: .zero)
        chart.translatesAutoresizingMaskIntoConstraints = false

        let useHours = (analysis.timeSpan / Self.millisecondsPerHour) > 0
        GpxUIHelper.setupElevationChart(chartView: chart,
                                        topOffset: 20,
                                        bottomOffset: 4,
                                        useGesturesAndScale: true,
                                        showXInMarker: false,
                                        startTime: analysis.startTime,
                                        useHours: useHours)
        let (firstType, secondType) = resolvedYAxisTypes()
        GpxUIHelper.refreshRouteLineChart(chartView: chart,
                                          analysis: analysis,
                                          firstType: firstType,
                                          secondType: secondType,
                                          axisType: selectedXAxisType)
        chart.dragYEnabled = false
        chartView = chart
        bindChartDelegate(chart)

        let recalcSeparator = SeparatorView()
        recalcSeparator.backgroundColor = .separator
        recalcSeparator.translatesAutoresizingMaskIntoConstraints = false

        let recalcBtn = UIButton(type: .system)
        recalcBtn.setTitle(localizedString("recalculate_elevation"), for: .normal)
        recalcBtn.setTitleColor(.textColorActive, for: .normal)
        recalcBtn.titleLabel?.font = .preferredFont(forTextStyle: .body)
        recalcBtn.contentHorizontalAlignment = .left
        recalcBtn.addTarget(self, action: #selector(onRecalculateTapped), for: .touchUpInside)
        recalcBtn.isEnabled = dataSource?.isCalculatingElevation != true
        recalcBtn.translatesAutoresizingMaskIntoConstraints = false

        [buttonStack, chart, recalcSeparator, recalcBtn].forEach { card.addSubview($0) }

        let recalcBtnBottomConstraint = recalcBtn.bottomAnchor.constraint(equalTo: card.bottomAnchor)
        recalcBtnBottomConstraint.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            buttonStack.topAnchor.constraint(equalTo: card.topAnchor, constant: 16),
            buttonStack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            buttonStack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
            buttonStack.heightAnchor.constraint(equalToConstant: 36),

            chart.topAnchor.constraint(equalTo: buttonStack.bottomAnchor, constant: 8),
            chart.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            chart.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            chart.heightAnchor.constraint(equalToConstant: 130),

            recalcSeparator.topAnchor.constraint(equalTo: chart.bottomAnchor, constant: 10),
            recalcSeparator.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            recalcSeparator.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),

            recalcBtn.topAnchor.constraint(equalTo: recalcSeparator.bottomAnchor),
            recalcBtn.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            recalcBtn.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
            recalcBtnBottomConstraint,
            recalcBtn.heightAnchor.constraint(equalToConstant: 50)
        ])

        cell.chartView = chart
        return cell
    }

    private func axisPickerButton(title: String, action: @escaping () -> Void) -> UIButton {
        let button = UIButton(type: .system)
        button.backgroundColor = .cellButtonBg
        button.layer.cornerRadius = 18
        button.clipsToBounds = true
        button.contentHorizontalAlignment = .fill
        var config = UIButton.Configuration.plain()
        config.title = title
        config.baseForegroundColor = .textColorActive
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attrs in
            var out = attrs
            out.font = UIFont.scaledSystemFont(ofSize: 15, weight: .regular)
            return out
        }
        config.image = UIImage(systemName: "chevron.up.chevron.down",
                               withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .regular))
        config.imagePlacement = .trailing
        config.imagePadding = 4
        config.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12)
        button.configuration = config
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        return button
    }

    // MARK: - Stats section card

    private func makeStatsSectionCell(_ tableView: UITableView, _ indexPath: IndexPath) -> UITableViewCell {
        guard let data = dataSource?.analysisData,
              let cell = dequeueCardCell(tableView, indexPath) else { return UITableViewCell() }
        let card = cell.cardView

        let uphill = data.hasElevationData ? data.uphill : nil
        let downhill = data.hasElevationData ? data.downhill : nil
        let altitudeMinimum = data.hasElevationData ? data.altMin : nil
        let altitudeMaximum = data.hasElevationData ? data.altMax : nil
        let altRange: String
        if let min = altitudeMinimum, let max = altitudeMaximum {
            let minStr = OAOsmAndFormatter.getFormattedAlt(min) ?? "–"
            let maxStr = OAOsmAndFormatter.getFormattedAlt(max) ?? "–"
            altRange = "\(minStr), \(maxStr)"
        } else {
            altRange = "–"
        }
        let items = [
            AnalyzeStatItem(
                value: fmtAlt(uphill),
                label: localizedString("shared_string_uphill"),
                accessibilityValue: accessibilityAltitude(uphill)
            ),
            AnalyzeStatItem(
                value: fmtAlt(downhill),
                label: localizedString("shared_string_downhill"),
                accessibilityValue: accessibilityAltitude(downhill)
            ),
            AnalyzeStatItem(
                value: altRange,
                label: localizedString("altitude_range"),
                accessibilityValue: accessibilityAltitudeRange(minimum: altitudeMinimum, maximum: altitudeMaximum)
            ),
            AnalyzeStatItem(
                value: fmtSpeed(data.avgSpeed),
                label: localizedString("average_speed"),
                accessibilityValue: accessibilitySpeed(data.avgSpeed)
            ),
            AnalyzeStatItem(
                value: fmtSpeed(data.maxSpeed),
                label: localizedString("shared_string_max_speed"),
                accessibilityValue: accessibilitySpeed(data.maxSpeed)
            ),
            AnalyzeStatItem(
                value: fmtTime(data.timeInMotion),
                label: localizedString("moving_time"),
                accessibilityValue: accessibilityDuration(data.timeInMotion)
            )
        ]

        let topRow = makeGridRow(items: Array(items[0...2]))
        topRow.translatesAutoresizingMaskIntoConstraints = false

        let hDivider = SeparatorView()
        hDivider.backgroundColor = .separator
        hDivider.translatesAutoresizingMaskIntoConstraints = false

        let bottomRow = makeGridRow(items: Array(items[3...5]))
        bottomRow.translatesAutoresizingMaskIntoConstraints = false

        [topRow, hDivider, bottomRow].forEach { card.addSubview($0) }

        NSLayoutConstraint.activate([
            topRow.topAnchor.constraint(equalTo: card.topAnchor),
            topRow.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            topRow.trailingAnchor.constraint(equalTo: card.trailingAnchor),

            hDivider.topAnchor.constraint(equalTo: topRow.bottomAnchor),
            hDivider.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            hDivider.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),

            bottomRow.topAnchor.constraint(equalTo: hDivider.bottomAnchor),
            bottomRow.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            bottomRow.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            bottomRow.bottomAnchor.constraint(equalTo: card.bottomAnchor)
        ])
        return cell
    }

    private func makeGridRow(items: [AnalyzeStatItem]) -> UIStackView {
        let itemViews = items.map(statItemView)
        var arranged: [UIView] = []
        for (i, view) in itemViews.enumerated() {
            arranged.append(view)
            if i < itemViews.count - 1 {
                arranged.append(makeVerticalDivider())
            }
        }
        let row = UIStackView(arrangedSubviews: arranged)
        row.axis = .horizontal
        row.spacing = 0
        row.distribution = .fill
        row.alignment = .fill
        for i in 1..<itemViews.count {
            itemViews[i].widthAnchor.constraint(equalTo: itemViews[0].widthAnchor).isActive = true
        }
        return row
    }

    private func makeVerticalDivider() -> UIView {
        let wrapper = UIView()
        wrapper.translatesAutoresizingMaskIntoConstraints = false

        let line = VerticalSeparatorView()
        line.backgroundColor = .separator
        line.translatesAutoresizingMaskIntoConstraints = false
        wrapper.addSubview(line)
        NSLayoutConstraint.activate([
            line.leadingAnchor.constraint(equalTo: wrapper.leadingAnchor),
            line.trailingAnchor.constraint(equalTo: wrapper.trailingAnchor),
            line.topAnchor.constraint(equalTo: wrapper.topAnchor, constant: 12),
            line.bottomAnchor.constraint(equalTo: wrapper.bottomAnchor, constant: -9)
        ])
        return wrapper
    }

    private func statItemView(_ item: AnalyzeStatItem) -> UIView {
        let valueLabel = UILabel()
        valueLabel.text = item.value
        valueLabel.font = .preferredFont(forTextStyle: .footnote)
        valueLabel.textColor = .textColorActive
        valueLabel.adjustsFontSizeToFitWidth = true
        valueLabel.minimumScaleFactor = 0.7

        let nameLabel = UILabel()
        nameLabel.text = item.label
        nameLabel.font = .preferredFont(forTextStyle: .caption2)
        nameLabel.textColor = .textColorSecondary

        let stack = UIStackView(arrangedSubviews: [valueLabel, nameLabel])
        stack.axis = .vertical
        stack.spacing = 2
        stack.layoutMargins = UIEdgeInsets(top: 12, left: 16, bottom: 9, right: 16)
        stack.isLayoutMarginsRelativeArrangement = true
        stack.isAccessibilityElement = true
        stack.accessibilityLabel = item.label
        stack.accessibilityValue = item.accessibilityValue
        return stack
    }

    // MARK: - Road attribute card

    private func makeRoadAttrCard(_ tableView: UITableView, _ indexPath: IndexPath, statIndex: Int) -> UITableViewCell {
        guard statIndex < roadAttributeStatistics.count,
              let analysis = dataSource?.analysisData?.gpxAnalysis,
              let cell = dequeueCardCell(tableView, indexPath) else { return UITableViewCell() }
        let card = cell.cardView

        let stat = roadAttributeStatistics[statIndex]
        let isExpanded = expandedStatIndexes.contains(statIndex)

        let barChart = HorizontalBarChartView(frame: .zero)
        barChart.translatesAutoresizingMaskIntoConstraints = false
        GpxUIHelper.refreshRouteBarChart(chartView: barChart,
                                         statistics: stat,
                                         analysis: analysis,
                                         nightMode: OAAppSettings.sharedManager().isAppMapNightMode)
        barChart.dragYEnabled = false
        barChart.extraTopOffset = 0
        barChart.extraBottomOffset = 12
        barChart.minOffset = 0
        barChart.drawBordersEnabled = false
        let rightAxis = barChart.rightAxis
        rightAxis.drawAxisLineEnabled = true
        rightAxis.axisLineColor = .chartAxisGridLine
        rightAxis.drawGridLinesEnabled = true
        rightAxis.gridColor = .chartAxisGridLine
        rightAxis.labelTextColor = .textColorSecondary
        bindChartDelegate(barChart)

        let legendView = isExpanded ? makeExpandedRoadAttrLegend(stat: stat, chart: barChart) : makeCompactRoadAttrLegend(stat: stat, chart: barChart)
        card.addSubview(barChart)
        addRoadAttrLegend(legendView, to: card, below: barChart)

        NSLayoutConstraint.activate([
            barChart.topAnchor.constraint(equalTo: card.topAnchor, constant: Self.roadAttrCardChartTopInset),
            barChart.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            barChart.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            barChart.heightAnchor.constraint(equalToConstant: Self.roadAttrCardChartHeight)
        ])

        cell.chartView = barChart
        return cell
    }

    private func addRoadAttrLegend(_ legendView: UIView, to card: UIView, below barChart: UIView) {
        legendView.isUserInteractionEnabled = false
        legendView.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(legendView)
        let legendBottomConstraint = legendView.bottomAnchor.constraint(equalTo: card.bottomAnchor)
        legendBottomConstraint.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            legendView.topAnchor.constraint(equalTo: barChart.bottomAnchor),
            legendView.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            legendView.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            legendBottomConstraint
        ])
    }

    private func makeCompactRoadAttrLegend(stat: OARouteStatistics, chart: HorizontalBarChartView? = nil) -> UIView {
        let items = routeAttributeLegendItems(for: stat)
        let container = UIView()
        let stack = UIStackView()
        stack.axis = .vertical
        stack.alignment = .fill
        stack.spacing = 8
        stack.layoutMargins = UIEdgeInsets(top: 8, left: 16, bottom: 12, right: 16)
        stack.isLayoutMarginsRelativeArrangement = true
        stack.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(stack)

        let maxWidth = tableView.bounds.width - (Self.cardHorizontalInset * 2) - 32
        for rowItems in compactLegendRows(items: items, maxWidth: maxWidth) {
            let rowStack = UIStackView()
            rowStack.axis = .horizontal
            rowStack.alignment = .center
            rowStack.spacing = 16
            rowItems.forEach { item in
                let itemView = compactLegendItem(item: item, chart: chart)
                rowStack.addArrangedSubview(itemView)
            }
            let spacer = UIView()
            spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
            rowStack.addArrangedSubview(spacer)
            stack.addArrangedSubview(rowStack)
        }

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: container.topAnchor),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])

        return container
    }

    private func makeExpandedRoadAttrLegend(stat: OARouteStatistics,
                                            chart: HorizontalBarChartView? = nil,
                                            reservesSelectedFont: Bool = false) -> UIView {
        let items = routeAttributeLegendItems(for: stat)
        let container = UIView()
        let stack = UIStackView()
        stack.axis = .vertical
        stack.alignment = .fill
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(stack)

        for (index, item) in items.enumerated() {
            let rowView = OARouteInfoLegendItemView(title: item.title, color: item.color, distance: item.distance)
            rowView.isSelected = reservesSelectedFont
            if let chart {
                chartSynchronizer.registerLegendItem(rowView, propertyName: item.propertyName, chart: chart)
            }
            stack.addArrangedSubview(rowView)

            guard index < items.count - 1 else { continue }
            let separatorContainer = UIView()

            let separator = SeparatorView()
            separator.translatesAutoresizingMaskIntoConstraints = false
            separatorContainer.addSubview(separator)
            NSLayoutConstraint.activate([
                separator.leadingAnchor.constraint(equalTo: separatorContainer.leadingAnchor, constant: 56),
                separator.trailingAnchor.constraint(equalTo: separatorContainer.trailingAnchor),
                separator.topAnchor.constraint(equalTo: separatorContainer.topAnchor),
                separator.bottomAnchor.constraint(equalTo: separatorContainer.bottomAnchor)
            ])

            stack.addArrangedSubview(separatorContainer)
        }

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: container.topAnchor),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])

        return container
    }

    private func compactLegendItem(item: RoadAttributeLegendItem, chart: HorizontalBarChartView?) -> UIView {
        let dot = UIView()
        dot.backgroundColor = item.color
        dot.layer.cornerRadius = Self.compactLegendMarkerSize / 2
        dot.layer.borderColor = UIColor.customSeparatorSolid.resolvedColor(with: traitCollection).cgColor
        let contrastRatio = contrastRatio(foreground: item.color, background: .groupBg)
        dot.layer.borderWidth = contrastRatio < Self.compactLegendMinimumContrastRatio
            ? Self.compactLegendBorderWidth
            : 0
        dot.translatesAutoresizingMaskIntoConstraints = false
        dot.widthAnchor.constraint(equalToConstant: Self.compactLegendMarkerSize).isActive = true
        dot.heightAnchor.constraint(equalToConstant: Self.compactLegendMarkerSize).isActive = true

        let label = UILabel()
        label.text = item.title
        label.font = .preferredFont(forTextStyle: .footnote)
        label.textColor = .textColorPrimary
        label.numberOfLines = 1

        if let chart {
            chartSynchronizer.registerLegendLabel(label, propertyName: item.propertyName, chart: chart)
        }
        let stack = UIStackView(arrangedSubviews: [dot, label])
        stack.axis = .horizontal
        stack.spacing = Self.compactLegendInnerSpacing
        stack.alignment = .center
        stack.setContentHuggingPriority(.required, for: .horizontal)
        return stack
    }

    // MARK: - Status card cell (no data / calculating)

    private func makeNoElevationStatusCardCell(_ tableView: UITableView, _ indexPath: IndexPath) -> UITableViewCell {
        guard let cell = dequeueHorizontalEmptyCell(tableView, indexPath) else { return UITableViewCell() }
        cell.configure(
            title: localizedString("no_elevation_data"),
            description: localizedString("no_elevation_data_description"),
            icon: .icCustomDesert,
            iconTint: .secondaryLabel,
            actionTitle: localizedString("get_elevation_data"),
            separatorColor: .separator,
            isSpinner: false,
            containerStyle: .card,
            action: { [weak self] in
                self?.showGetElevationSheet()
            }
        )
        return cell
    }

    private func makeElevationCalculatingStatusCardCell(_ tableView: UITableView, _ indexPath: IndexPath) -> UITableViewCell {
        guard let cell = dequeueHorizontalEmptyCell(tableView, indexPath) else { return UITableViewCell() }
        cell.configure(
            title: localizedString("route_is_being_calculated"),
            description: localizedString("calculating_elevation_terrain_maps_description"),
            icon: nil,
            iconTint: .clear,
            actionTitle: localizedString("shared_string_cancel"),
            separatorColor: .separator,
            isSpinner: true,
            containerStyle: .card,
            action: { [weak self] in self?.dataSource?.cancelElevationCalculation() }
        )
        return cell
    }

    private func routeCalculatingTexts() -> (title: String, description: String) {
        let message = localizedString("message_graph_will_be_available_after_recalculation")
        let parts = message.components(separatedBy: "\n")
        let description = parts.count > 1
            ? parts.dropFirst().joined(separator: "\n")
            : localizedString("plan_route_graph_available_after_recalculation")
        return (localizedString("route_is_being_calculated"), description)
    }

    private func dequeueHorizontalEmptyCell(_ tableView: UITableView, _ indexPath: IndexPath) -> HorizontalEmptyCell? {
        tableView.dequeueReusableCell(withIdentifier: HorizontalEmptyCell.reuseIdentifier, for: indexPath) as? HorizontalEmptyCell
    }

    private func dequeueCardCell(_ tableView: UITableView, _ indexPath: IndexPath) -> AnalyzeCardCell? {
        tableView.dequeueReusableCell(withIdentifier: AnalyzeCardCell.reuseIdentifier, for: indexPath) as? AnalyzeCardCell
    }

    private func makeRouteCalculatingStatusCardCell(_ tableView: UITableView, _ indexPath: IndexPath) -> UITableViewCell {
        guard let cell = dequeueHorizontalEmptyCell(tableView, indexPath) else { return UITableViewCell() }
        let texts = routeCalculatingTexts()
        cell.configure(
            title: texts.title,
            description: texts.description,
            icon: nil,
            iconTint: .clear,
            actionTitle: nil,
            isSpinner: true,
            containerStyle: .card,
            action: nil
        )
        return cell
    }

    // MARK: - Formatters

    private func fmtAlt(_ value: Double?) -> String {
        guard let value else { return "–" }
        return OAOsmAndFormatter.getFormattedAlt(value) ?? "–"
    }

    private func fmtSpeed(_ value: Double?) -> String {
        guard let value, value > 0 else { return "–" }
        return OAOsmAndFormatter.getFormattedSpeed(Float(value)) ?? "–"
    }

    private func fmtTime(_ interval: TimeInterval?) -> String {
        guard let interval, interval > 0 else { return "–" }
        return OAOsmAndFormatter.getFormattedDuration(interval) ?? "–"
    }

    private func accessibilityAltitude(_ value: Double?) -> String {
        let formatter = MeasurementFormatter.accessibilityIntegerFormatter
        guard let value, value.isFinite else { return localizedString("shared_string_not_available") }
        let altitudeMetric = OAAppSettings.sharedManager().altitudeMetric.get()
        let unit: UnitLength = OAAltitudeMetricsConstant.shouldUseFeet(altitudeMetric) ? .feet : .meters
        let measurement = Measurement(value: value, unit: UnitLength.meters).converted(to: unit)
        return formatter.string(from: measurement)
    }

    private func accessibilityAltitudeRange(minimum: Double?, maximum: Double?) -> String {
        let listFormatter = ListFormatter.accessibilityFormatter
        guard let minimum, minimum.isFinite, let maximum, maximum.isFinite else {
            return localizedString("shared_string_not_available")
        }
        let values = [accessibilityAltitude(minimum), accessibilityAltitude(maximum)]
        return listFormatter.string(from: values)
            ?? String(format: localizedString("ltr_or_rtl_combine_via_comma"), values[0], values[1])
    }

    private func accessibilitySpeed(_ value: Double?) -> String {
        guard let value, value.isFinite, value > 0 else {
            return localizedString("shared_string_not_available")
        }
        let valueUnitArray: NSMutableArray = []
        OAOsmAndFormatter.getFormattedSpeed(Float(value), valueUnitArray: valueUnitArray)
        guard let formattedValue = valueUnitArray.firstObject as? String, formattedValue != "-" else {
            return localizedString("shared_string_not_available")
        }
        let speedSystem = OAAppSettings.sharedManager().speedSystem.get()
        if speedSystem == EOASpeedConstant.KILOMETERS_PER_HOUR {
            return accessibilityMeasurement(formattedValue, unit: UnitSpeed.kilometersPerHour)
        } else if speedSystem == EOASpeedConstant.MILES_PER_HOUR {
            return accessibilityMeasurement(formattedValue, unit: UnitSpeed.milesPerHour)
        } else if speedSystem == EOASpeedConstant.NAUTICALMILES_PER_HOUR {
            return accessibilityMeasurement(formattedValue, unit: UnitSpeed.knots)
        } else if speedSystem == EOASpeedConstant.MINUTES_PER_KILOMETER {
            return accessibilityPace(formattedValue, unit: .kilometers)
        } else if speedSystem == EOASpeedConstant.MINUTES_PER_MILE {
            return accessibilityPace(formattedValue, unit: .miles)
        } else if speedSystem == EOASpeedConstant.FEET_PER_SECOND {
            return accessibilityFeetPerSecond(formattedValue)
        }
        return accessibilityMeasurement(formattedValue, unit: UnitSpeed.metersPerSecond)
    }

    private func accessibilityMeasurement<UnitType: Dimension>(_ value: String, unit: UnitType) -> String {
        guard let number = NumberFormatter.localizedNumberFormatter.number(from: value) else {
            return localizedString("shared_string_not_available")
        }
        let measurement = Measurement<Unit>(value: number.doubleValue, unit: unit)
        return MeasurementFormatter.accessibilityDecimalFormatter.string(from: measurement)
    }

    private func accessibilityPace(_ value: String, unit: UnitLength) -> String {
        let formatter = MeasurementFormatter.accessibilityIntegerFormatter
        let durationComponents = value.split(separator: ":")
        let duration: String
        if durationComponents.count == 2,
           let minutes = Double(durationComponents[0]),
           let seconds = Double(durationComponents[1]) {
            let minutesMeasurement = Measurement<Unit>(value: minutes, unit: UnitDuration.minutes)
            let secondsMeasurement = Measurement<Unit>(value: seconds, unit: UnitDuration.seconds)
            let values = [
                formatter.string(from: minutesMeasurement),
                formatter.string(from: secondsMeasurement)
            ]
            duration = ListFormatter.accessibilityFormatter.string(from: values)
                ?? String(format: localizedString("ltr_or_rtl_combine_via_comma"), values[0], values[1])
        } else {
            duration = accessibilityMeasurement(value, unit: UnitDuration.minutes)
        }
        let lengthMeasurement = Measurement<Unit>(value: 1, unit: unit)
        let length = formatter.string(from: lengthMeasurement)
        return String(format: localizedString("ltr_or_rtl_combine_via_per"), duration, length)
    }

    private func accessibilityFeetPerSecond(_ value: String) -> String {
        let formatter = MeasurementFormatter.accessibilityIntegerFormatter
        let length = accessibilityMeasurement(value, unit: UnitLength.feet)
        let durationMeasurement = Measurement<Unit>(value: 1, unit: UnitDuration.seconds)
        let duration = formatter.string(from: durationMeasurement)
        return String(format: localizedString("ltr_or_rtl_combine_via_per"), length, duration)
    }

    private func accessibilityDuration(_ interval: TimeInterval?) -> String {
        let formatter = MeasurementFormatter.accessibilityIntegerFormatter
        let listFormatter = ListFormatter.accessibilityFormatter
        guard let interval, interval.isFinite, interval > 0 else {
            return localizedString("shared_string_not_available")
        }
        let totalSeconds = Int(interval.rounded())
        let hours = totalSeconds / 3_600
        let minutes = totalSeconds / 60 % 60
        let seconds = totalSeconds % 60
        var values = [String]()
        if hours > 0 {
            values.append(formatter.string(from: Measurement(value: Double(hours), unit: UnitDuration.hours)))
        }
        if minutes > 0 {
            values.append(formatter.string(from: Measurement(value: Double(minutes), unit: UnitDuration.minutes)))
        }
        if seconds > 0 || values.isEmpty {
            values.append(formatter.string(from: Measurement(value: Double(seconds), unit: UnitDuration.seconds)))
        }
        return listFormatter.string(from: values) ?? localizedString("shared_string_not_available")
    }
}

// MARK: - UITableViewDelegate

extension PlanRouteAnalyzeViewController: UITableViewDelegate {

    func tableView(_ tableView: UITableView, willDisplay cell: UITableViewCell, forRowAt indexPath: IndexPath) {
        guard let chart = (cell as? AnalyzeCardCell)?.chartView else { return }
        displayedChartRegistrations.append(AnalyzeDisplayedChartRegistration(cell: cell,
                                                                              indexPath: indexPath,
                                                                              chart: chart))
        cell.layoutIfNeeded()
        if let primaryChart = chart as? ElevationChart {
            chartView = primaryChart
            chartSynchronizer.setPrimaryChart(primaryChart)
        } else if let barChart = chart as? HorizontalBarChartView {
            chartSynchronizer.registerBarChart(barChart)
        }
    }

    func tableView(_ tableView: UITableView, didEndDisplaying cell: UITableViewCell, forRowAt indexPath: IndexPath) {
        unregisterDisplayedChart(for: cell, at: indexPath)
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: false)
        guard case .hasData = currentState,
              indexPath.section >= roadAttributesSectionStart else { return }
        toggleRoadAttribute(at: indexPath.section - roadAttributesSectionStart)
    }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        exactRoadAttrRowHeight(for: indexPath) ?? UITableView.automaticDimension
    }

    func tableView(_ tableView: UITableView, estimatedHeightForRowAt indexPath: IndexPath) -> CGFloat {
        exactRoadAttrRowHeight(for: indexPath) ?? Self.fallbackEstimatedRowHeight
    }

    func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        guard case .hasData = currentState,
              section >= roadAttributesSectionStart,
              let header = tableView.dequeueReusableHeaderFooterView(withIdentifier: CollapsibleSectionHeaderView.reuseIdentifier) as? CollapsibleSectionHeaderView,
              let stat = roadAttributeStatistic(for: section) else { return nil }

        let statIndex = section - roadAttributesSectionStart
        header.fixedHorizontalInsets = Self.attributeHeaderInsets
        header.configure(
            title: roadAttributeTitle(for: stat),
            isExpanded: expandedStatIndexes.contains(statIndex),
            onTap: { [weak self] in
                self?.toggleRoadAttribute(at: statIndex)
            }
        )
        return header
    }

    func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        guard section != 0 else { return Self.contentTopInset }
        guard case .hasData = currentState, section >= roadAttributesSectionStart else {
            return .leastNormalMagnitude
        }
        return 48
    }
    func tableView(_ tableView: UITableView, viewForFooterInSection section: Int) -> UIView? { nil }
    func tableView(_ tableView: UITableView, heightForFooterInSection section: Int) -> CGFloat { 12 }
}

// MARK: - StatisticsSelectionDelegate

extension PlanRouteAnalyzeViewController: StatisticsSelectionDelegate {

    func onGraphModeChanged(_ selectedXAxisMode: GPXDataSetAxisType, types: [NSNumber]) {
        selectedYAxisTypes = types
        selectedXAxisType = selectedXAxisMode
        updateAxisButtons()
        refreshChart()
        lastRenderState = makeRenderState(analysisData: dataSource?.analysisData)
    }
}

// MARK: - ChartHelperDelegate

extension PlanRouteAnalyzeViewController: ChartHelperDelegate {

    func showCurrentHighlitedLocation(_ trackChartPoints: TrackChartPoints) {
        dataSource?.showChartHighlightedLocation(trackChartPoints)
    }

    func showCurrentStatisticsLocation(_ trackChartPoints: TrackChartPoints) {
        dataSource?.showChartStatisticsLocation(trackChartPoints)
    }
}

// MARK: - Actions

private extension PlanRouteAnalyzeViewController {
    var hasOverviewData: Bool {
        cachedHasOverviewData
    }

    var roadAttributesSectionStart: Int {
        hasOverviewData ? Self.roadAttributesBase : 1
    }

    var roadAttributeStatistics: [OARouteStatistics] {
        cachedRoadAttributeStatistics
    }

    private func scheduleSteepnessComputationIfNeeded(analysisData: PlanRouteAnalysisData?) {
        guard let analysisData,
              let gpxAnalysis = analysisData.gpxAnalysis,
              isRoadAttributeDataAvailable(analysisData),
              !analysisData.routeStatistics.contains(where: { $0.name == Self.steepnessAttributeName }) else {
            return
        }
        let sig = Double(gpxAnalysis.totalDistance)
        guard sig > 0, cachedSyntheticSteepnessSignature != sig, pendingSteepnessSignature != sig else { return }
        pendingSteepnessSignature = sig
        var renderingCache = [String: (propertyName: String, color: Int)]()
        for boundaryClass in Self.steepnessBoundaryClasses {
            if let rendering = steepnessRendering(for: boundaryClass) {
                renderingCache[boundaryClass] = rendering
            }
        }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let result = self.buildSyntheticSteepnessStatistics(from: gpxAnalysis, renderingCache: renderingCache)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.pendingSteepnessSignature == sig else { return }
                self.cachedSyntheticSteepness = result
                self.cachedSyntheticSteepnessSignature = sig
                self.pendingSteepnessSignature = -1
                self.reloadData()
            }
        }
    }

    private func buildRoadAttributeStatistics(from analysisData: PlanRouteAnalysisData?) -> [OARouteStatistics] {
        guard let analysisData else {
            guard let fallback = buildImmediateTerrainFallbackSteepnessStatistics() else { return [] }
            return Self.routeAttributeNames.compactMap { $0 == Self.steepnessAttributeName ? fallback : nil }
        }
        guard isRoadAttributeDataAvailable(analysisData) else { return [] }
        let routeStatistics = analysisData.routeStatistics
        let groupedStatistics = Dictionary(grouping: routeStatistics) { $0.name }
        let syntheticSteepness: OARouteStatistics?
        if groupedStatistics[Self.steepnessAttributeName]?.first == nil {
            let sig = Double(analysisData.gpxAnalysis?.totalDistance ?? 0)
            if cachedSyntheticSteepnessSignature == sig {
                syntheticSteepness = cachedSyntheticSteepness
            } else {
                syntheticSteepness = buildFallbackSteepnessStatistics(from: analysisData)
            }
        } else {
            syntheticSteepness = nil
        }
        return Self.routeAttributeNames.compactMap { attributeName in
            if attributeName == Self.steepnessAttributeName {
                return groupedStatistics[attributeName]?.first ?? syntheticSteepness
            }
            return groupedStatistics[attributeName]?.first
        }
    }

    private func isRoadAttributeDataAvailable(_ analysisData: PlanRouteAnalysisData) -> Bool {
        hasCompletedElevationCalculation || allowsTerrainFallbackSteepness || !analysisData.routeStatistics.isEmpty
    }

    private func buildImmediateTerrainFallbackSteepnessStatistics() -> OARouteStatistics? {
        guard allowsTerrainFallbackSteepness, !hasOverviewData else { return nil }
        let totalDistance = dataSource?.routeInfo.totalDistance ?? 0
        return buildFlatSteepnessStatistics(totalDistance: totalDistance)
    }

    private func roadAttributeStatistic(for section: Int) -> OARouteStatistics? {
        let statIndex = section - roadAttributesSectionStart
        guard statIndex >= 0, statIndex < roadAttributeStatistics.count else { return nil }
        return roadAttributeStatistics[statIndex]
    }

    private func roadAttrHeightKey(name: String?, isExpanded: Bool) -> String {
        "\(name ?? "")|\(isExpanded ? "expanded" : "collapsed")"
    }

    private func exactRoadAttrRowHeight(for indexPath: IndexPath) -> CGFloat? {
        guard case .hasData = currentState,
              indexPath.section >= roadAttributesSectionStart,
              let stat = roadAttributeStatistic(for: indexPath.section) else {
            return nil
        }
        let isExpanded = expandedStatIndexes.contains(indexPath.section - roadAttributesSectionStart)
        let key = roadAttrHeightKey(name: stat.name, isExpanded: isExpanded)
        if let cached = measuredRowHeights[key] {
            return cached
        }
        guard let computed = roadAttrRowHeight(for: stat, isExpanded: isExpanded) else {
            return nil
        }
        measuredRowHeights[key] = computed
        return computed
    }

    private func roadAttrRowHeight(for stat: OARouteStatistics, isExpanded: Bool) -> CGFloat? {
        let width = tableView.bounds.width - Self.cardHorizontalInset * 2
        guard width > 0 else { return nil }
        let legend = isExpanded ? makeExpandedRoadAttrLegend(stat: stat, reservesSelectedFont: true) : makeCompactRoadAttrLegend(stat: stat)
        legend.translatesAutoresizingMaskIntoConstraints = false
        let legendHeight = legend.systemLayoutSizeFitting(
            CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel
        ).height
        return Self.roadAttrCardChartTopInset + Self.roadAttrCardChartHeight + legendHeight
    }

    private func roadAttributeTitle(for stat: OARouteStatistics) -> String {
        if stat.name == Self.roadClassAttributeName {
            return localizedString("routeInfo_road_types_name")
        }
        return OAUtilities.getLocalizedRouteInfoProperty(stat.name)
    }

    private func routeAttributeLegendItems(for stat: OARouteStatistics) -> [RoadAttributeLegendItem] {
        var seen = Set<String>()
        return stat.elements.compactMap { element in
            let key = element.getUserPropertyName() ?? element.propertyName ?? ""
            guard seen.insert(key).inserted, let segment = stat.partition[key] else { return nil }
            let title = localizedLegendTitle(for: segment, statName: stat.name)
            let distance = OAOsmAndFormatter.getFormattedDistance(segment.distance) ?? ""
            let color = UIColor(argbValue: UInt32(truncatingIfNeeded: segment.color))
            return RoadAttributeLegendItem(propertyName: key, title: title, color: color, distance: distance)
        }
    }

    private func localizedLegendTitle(for segment: OARouteSegmentAttribute, statName: String) -> String {
        let propertyName = segment.getUserPropertyName() ?? segment.propertyName ?? ""
        if statName == Self.steepnessAttributeName, propertyName != "undefined" {
            return propertyName
        }
        let localizedKey = "rendering_attr_\(propertyName)_name"
        let localizedTitle = localizedString(localizedKey)
        return localizedTitle == localizedKey ? propertyName : localizedTitle
    }

    private func compactLegendRows(items: [RoadAttributeLegendItem], maxWidth: CGFloat) -> [[RoadAttributeLegendItem]] {
        let regularFont = UIFont.preferredFont(forTextStyle: .footnote)
        let descriptor = regularFont.fontDescriptor.withSymbolicTraits(.traitBold) ?? regularFont.fontDescriptor
        let font = UIFont(descriptor: descriptor, size: regularFont.pointSize)
        let itemSpacing: CGFloat = 16
        return items.reduce(into: [[RoadAttributeLegendItem]]()) { rows, item in
            let itemWidth = compactLegendItemWidth(title: item.title, font: font)
            if var lastRow = rows.last {
                let lastRowWidth = rowWidth(for: lastRow, font: font, itemSpacing: itemSpacing)
                let newWidth = lastRowWidth + itemSpacing + itemWidth
                if newWidth <= maxWidth {
                    lastRow.append(item)
                    rows[rows.count - 1] = lastRow
                    return
                }
            }
            rows.append([item])
        }
    }

    private func compactLegendItemWidth(title: String, font: UIFont) -> CGFloat {
        let titleWidth = ceil((title as NSString).size(withAttributes: [.font: font]).width)
        return Self.compactLegendMarkerSize + Self.compactLegendInnerSpacing + titleWidth
    }

    private func contrastRatio(foreground: UIColor, background: UIColor) -> CGFloat {
        guard let foregroundComponents = rgbaComponents(for: foreground),
              let backgroundComponents = rgbaComponents(for: background) else { return .greatestFiniteMagnitude }
        let alpha = foregroundComponents.alpha
        let inverseAlpha = 1 - alpha
        let red = foregroundComponents.red * alpha + backgroundComponents.red * inverseAlpha
        let green = foregroundComponents.green * alpha + backgroundComponents.green * inverseAlpha
        let blue = foregroundComponents.blue * alpha + backgroundComponents.blue * inverseAlpha
        let foregroundLuminance = relativeLuminance(red: red, green: green, blue: blue)
        let backgroundLuminance = relativeLuminance(
            red: backgroundComponents.red,
            green: backgroundComponents.green,
            blue: backgroundComponents.blue
        )
        let lighter = max(foregroundLuminance, backgroundLuminance)
        let darker = min(foregroundLuminance, backgroundLuminance)
        return (lighter + 0.05) / (darker + 0.05)
    }

    private func rgbaComponents(for color: UIColor) -> (red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat)? {
        let resolvedColor = color.resolvedColor(with: traitCollection)
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        guard resolvedColor.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return nil }
        return (red, green, blue, alpha)
    }

    private func relativeLuminance(red: CGFloat, green: CGFloat, blue: CGFloat) -> CGFloat {
        0.2126 * linearizedColorComponent(red)
            + 0.7152 * linearizedColorComponent(green)
            + 0.0722 * linearizedColorComponent(blue)
    }

    private func linearizedColorComponent(_ component: CGFloat) -> CGFloat {
        if component <= 0.03928 {
            return component / 12.92
        }
        return pow((component + 0.055) / 1.055, 2.4)
    }

    private func rowWidth(for items: [RoadAttributeLegendItem], font: UIFont, itemSpacing: CGFloat) -> CGFloat {
        let widths = items.map { compactLegendItemWidth(title: $0.title, font: font) }
        let totalWidths = widths.reduce(0, +)
        let totalSpacing = CGFloat(max(items.count - 1, 0)) * itemSpacing
        return totalWidths + totalSpacing
    }

    private func toggleRoadAttribute(at index: Int) {
        guard roadAttributeStatistics.indices.contains(index) else { return }
        if expandedStatIndexes.contains(index) {
            expandedStatIndexes.remove(index)
        } else {
            expandedStatIndexes.insert(index)
        }

        let section = index + roadAttributesSectionStart
        let isExpanded = expandedStatIndexes.contains(index)
        let stat = roadAttributeStatistics[index]
        (tableView.headerView(forSection: section) as? CollapsibleSectionHeaderView)?.setExpanded(isExpanded)

        if let height = roadAttrRowHeight(for: stat, isExpanded: isExpanded) {
            measuredRowHeights[roadAttrHeightKey(name: stat.name, isExpanded: isExpanded)] = height
        }

        let indexPath = IndexPath(row: 0, section: section)
        guard let cell = tableView.cellForRow(at: indexPath) as? AnalyzeCardCell,
              let barChart = cell.cardView.subviews.first(where: { $0 is HorizontalBarChartView }) as? HorizontalBarChartView else {
            tableView.beginUpdates()
            tableView.endUpdates()
            return
        }

        let legendView = isExpanded ? makeExpandedRoadAttrLegend(stat: stat, chart: barChart) : makeCompactRoadAttrLegend(stat: stat, chart: barChart)
        legendView.alpha = isExpanded ? 0 : 1

        cell.cardView.subviews.filter { $0 !== barChart }.forEach { $0.removeFromSuperview() }
        addRoadAttrLegend(legendView, to: cell.cardView, below: barChart)

        tableView.beginUpdates()
        tableView.endUpdates()

        guard isExpanded else { return }
        UIView.animate(
            withDuration: Self.expandedLegendFadeDuration,
            delay: Self.expandedLegendFadeDelay,
            options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseIn],
            animations: { legendView.alpha = 1 }
        )
    }

    private func buildSyntheticSteepnessStatistics(
        from analysis: GpxTrackAnalysis?,
        renderingCache: [String: (propertyName: String, color: Int)]? = nil
    ) -> OARouteStatistics? {
        guard let analysis else { return nil }
        let totalDistance = Double(analysis.totalDistance)
        guard totalDistance > 0 else { return nil }

        let elevationSamples = elevationSamples(for: analysis)
        guard elevationSamples.count > 1 else { return nil }

        let interpolator = GPXInterpolator(
            pointsCount: elevationSamples.count,
            totalLength: totalDistance,
            step: Self.steepnessDistanceStep,
            getX: { elevationSamples[$0].x },
            getY: { elevationSamples[$0].elevation }
        )
        interpolator.interpolate()

        let calculatedDistances = interpolator.getCalculatedX()
        let calculatedHeights = interpolator.getCalculatedY()
        guard !calculatedDistances.isEmpty, calculatedDistances.count == calculatedHeights.count else { return nil }

        let threshold = max(2, Int((Self.steepnessApproxDistance / Self.steepnessDistanceStep) / 2))
        guard calculatedDistances.count > threshold * 2 else { return nil }

        var minSlope = Int.max
        var maxSlope = Int.min
        var slopeClasses = [Int]()
        slopeClasses.reserveCapacity(calculatedDistances.count)

        for index in 0..<calculatedDistances.count {
            let slope: Double
            if index < threshold {
                slope = (-1.5 * calculatedHeights[index]
                    + 2.0 * calculatedHeights[index + 1]
                    - 0.5 * calculatedHeights[index + 2]) * 100 / Self.steepnessDistanceStep
            } else if index >= calculatedDistances.count - threshold {
                slope = (0.5 * calculatedHeights[index - 2]
                    - 2.0 * calculatedHeights[index - 1]
                    + 1.5 * calculatedHeights[index]) * 100 / Self.steepnessDistanceStep
            } else {
                slope = (calculatedHeights[index + threshold] - calculatedHeights[index - threshold]) * 100 / Self.steepnessApproxDistance
            }

            let normalizedSlope = slope.isNaN ? 0 : Int(slope)
            minSlope = min(minSlope, normalizedSlope)
            maxSlope = max(maxSlope, normalizedSlope)
            slopeClasses.append(steepnessClassIndex(for: normalizedSlope))
        }

        guard minSlope != Int.max, maxSlope != Int.min else { return nil }

        let classTitles = steepnessClassTitles(minSlope: minSlope, maxSlope: maxSlope)
        let syntheticSegments = syntheticSteepnessSegments(
            totalDistance: totalDistance,
            slopeClasses: slopeClasses
        )
        guard !syntheticSegments.isEmpty else { return nil }

        var elements = [OARouteSegmentAttribute]()
        var partition = [String: OARouteSegmentAttribute]()

        for segment in syntheticSegments {
            let title = classTitles[segment.classIndex]
            let boundaryClass = Self.steepnessBoundaryClasses[segment.classIndex]
            let rendering = renderingCache?[boundaryClass] ?? steepnessRendering(for: boundaryClass)
            let propertyName = rendering?.propertyName ?? boundaryClass
            let color = rendering?.color ?? Int(UIColor.lightGray.toARGBNumber())
            guard let attribute = OARouteSegmentAttribute(
                propertyName: propertyName,
                color: color,
                slopeIndex: segment.classIndex,
                boundariesClass: Self.steepnessBoundaryClasses
            ) else {
                continue
            }
            attribute.distance = Float(segment.distance)
            attribute.userPropertyName = title
            elements.append(attribute)

            if let existing = partition[title] {
                existing.distance += Float(segment.distance)
            } else {
                guard let aggregated = OARouteSegmentAttribute(segmentAttribute: attribute) else {
                    continue
                }
                aggregated.distance = Float(segment.distance)
                aggregated.userPropertyName = title
                partition[title] = aggregated
            }
        }

        guard !elements.isEmpty else { return nil }
        return OARouteStatistics(
            name: Self.steepnessAttributeName,
            elements: elements,
            partition: partition,
            totalDistance: Float(totalDistance)
        )
    }

    private func buildFallbackSteepnessStatistics(from analysisData: PlanRouteAnalysisData) -> OARouteStatistics? {
        guard hasCompletedElevationCalculation || allowsTerrainFallbackSteepness, !hasOverviewData else { return nil }

        let totalDistance = max(Double(analysisData.gpxAnalysis?.totalDistance ?? 0), dataSource?.routeInfo.totalDistance ?? 0)
        return buildFlatSteepnessStatistics(totalDistance: totalDistance)
    }

    private func buildFlatSteepnessStatistics(totalDistance: Double) -> OARouteStatistics? {
        guard totalDistance > 0 else { return nil }

        let classIndex = steepnessClassIndex(for: 0)
        let classTitles = steepnessClassTitles(minSlope: 0, maxSlope: 0)
        let title = classTitles[classIndex]
        let boundaryClass = Self.steepnessBoundaryClasses[classIndex]
        let rendering = steepnessRendering(for: boundaryClass)
        let propertyName = rendering?.propertyName ?? boundaryClass
        let color = rendering?.color ?? Int(UIColor.lightGray.toARGBNumber())

        guard let attribute = OARouteSegmentAttribute(
            propertyName: propertyName,
            color: color,
            slopeIndex: classIndex,
            boundariesClass: Self.steepnessBoundaryClasses
        ) else {
            return nil
        }

        attribute.distance = Float(totalDistance)
        attribute.userPropertyName = title

        guard let aggregated = OARouteSegmentAttribute(segmentAttribute: attribute) else { return nil }
        aggregated.distance = Float(totalDistance)
        aggregated.userPropertyName = title

        return OARouteStatistics(
            name: Self.steepnessAttributeName,
            elements: [attribute],
            partition: [title: aggregated],
            totalDistance: Float(totalDistance)
        )
    }

    private func elevationSamples(for analysis: GpxTrackAnalysis) -> [(x: Double, elevation: Double)] {
        var samples: [(x: Double, elevation: Double)] = []
        var nextX = 0.0
        var previousElevation = -80000.0
        var previousNormalizedElevation = 0.0
        var index = -1
        let lastIndex = analysis.pointAttributes.count - 1
        var lastSample: (x: Double, elevation: Double)?
        var lastXSameY = -1.0
        var hasSameElevation = false

        for case let pointAttribute as OsmAndShared.PointAttributes in analysis.pointAttributes {
            index += 1
            let distance = Double(pointAttribute.distance)
            if distance < 0 {
                continue
            }

            nextX += distance
            if pointAttribute.elevation.isNaN {
                continue
            }

            let elevation = Double(pointAttribute.elevation)
            if previousElevation != -80000.0 {
                if previousElevation == elevation && index < lastIndex {
                    hasSameElevation = true
                    lastXSameY = nextX
                    continue
                }
                if previousNormalizedElevation == elevation && index < lastIndex {
                    hasSameElevation = true
                    lastXSameY = nextX
                    continue
                }
                if hasSameElevation, let lastSample {
                    samples.append((x: lastXSameY, elevation: lastSample.elevation))
                }
                hasSameElevation = false
            }

            previousElevation = elevation
            previousNormalizedElevation = elevation
            let sample = (x: nextX, elevation: elevation)
            lastSample = sample
            samples.append(sample)
        }

        return samples
    }

    private func syntheticSteepnessSegments(totalDistance: Double, slopeClasses: [Int]) -> [SyntheticSteepnessSegment] {
        guard !slopeClasses.isEmpty else { return [] }

        var segments = [SyntheticSteepnessSegment]()
        for (index, slopeClass) in slopeClasses.enumerated() {
            let distance = index == 0
                ? max(totalDistance - Self.steepnessDistanceStep * Double(slopeClasses.count - 1), 0)
                : Self.steepnessDistanceStep
            guard distance > 0 else { continue }

            if let lastIndex = segments.indices.last, segments[lastIndex].classIndex == slopeClass {
                let lastSegment = segments[lastIndex]
                segments[lastIndex] = SyntheticSteepnessSegment(
                    classIndex: lastSegment.classIndex,
                    distance: lastSegment.distance + distance
                )
            } else {
                segments.append(SyntheticSteepnessSegment(classIndex: slopeClass, distance: distance))
            }
        }
        return segments
    }

    private func steepnessClassIndex(for slope: Int) -> Int {
        for (index, boundaryValue) in Self.steepnessBoundaryValues.enumerated() where slope <= boundaryValue {
            return index
        }
        return Self.steepnessBoundaryValues.count - 1
    }

    private func steepnessClassTitles(minSlope: Int, maxSlope: Int) -> [String] {
        var titles = Array(repeating: "", count: Self.steepnessBoundaryValues.count)
        guard titles.count > 1 else { return titles }
        let title = slopeTitle(minSlope, Self.minDividedIncline)
        titles[0] = title
        titles[1] = title

        guard Self.steepnessBoundaryValues.count > 3 else {
            titles[Self.steepnessBoundaryValues.count - 1] = slopeTitle(Self.maxDividedIncline, maxSlope)
            return titles
        }

        for index in 2..<(Self.steepnessBoundaryValues.count - 1) {
            titles[index] = slopeTitle(Self.steepnessBoundaryValues[index - 1], Self.steepnessBoundaryValues[index])
        }
        titles[Self.steepnessBoundaryValues.count - 1] = slopeTitle(Self.maxDividedIncline, maxSlope)
        return titles
    }

    private func slopeTitle(_ from: Int, _ to: Int) -> String {
        let fromText = NumberFormatter.percentFormatter.string(from: (Double(from) / 100.0) as NSNumber) ?? "\(from)%"
        let toText = NumberFormatter.percentFormatter.string(from: (Double(to) / 100.0) as NSNumber) ?? "\(to)%"
        return "\(fromText) → \(toText)"
    }

    private func steepnessRendering(for boundaryClass: String) -> (propertyName: String, color: Int)? {
        guard let mapViewController = OARootViewController.instance()?.mapPanel?.mapViewController else {
            return nil
        }
        let renderingAttributes = mapViewController.getRoadRenderingAttributes(
            Self.steepnessAttributeName,
            additionalSettings: ["additional": boundaryClass]
        )
        guard let propertyName = renderingAttributes.keys.first,
              let color = renderingAttributes[propertyName]?.intValue else {
            return nil
        }
        return (propertyName, color)
    }
}

private extension PlanRouteAnalyzeViewController {

    @objc private func onRecalculateTapped() {
        showGetElevationSheet()
    }
}
