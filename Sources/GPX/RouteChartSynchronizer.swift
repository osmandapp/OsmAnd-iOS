import DGCharts
import UIKit

private final class RouteStatisticsChartRenderer: HorizontalBarChartRenderer {
    private static let highlightLineWidth: CGFloat = 2

    var selectedTouchXProvider: (() -> CGFloat?)?

    override func drawHighlighted(context: CGContext, indices: [Highlight]) {
        guard !indices.isEmpty, let drawX = selectedTouchXProvider?() else { return }
        let highlightLineWidth = Self.highlightLineWidth
        guard viewPortHandler.isInBoundsX(drawX) else { return }

        context.saveGState()
        context.setStrokeColor(UIColor.chartSliderLine.cgColor)
        context.setLineWidth(highlightLineWidth)
        context.move(to: CGPoint(x: drawX, y: viewPortHandler.contentTop))
        context.addLine(to: CGPoint(x: drawX, y: viewPortHandler.contentBottom))
        context.strokePath()
        context.restoreGState()
    }
}

private final class RouteStatisticsYAxisRenderer: YAxisRendererHorizontalBarChart {
    private static let tickHalfLength: CGFloat = 3.5

    override func drawYLabels(context: CGContext,
                              fixedPosition: CGFloat,
                              positions: [CGPoint],
                              offset: CGFloat) {
        super.drawYLabels(context: context,
                          fixedPosition: fixedPosition,
                          positions: positions,
                          offset: offset)

        guard axis.drawAxisLineEnabled else { return }
        let tickHalfLength = Self.tickHalfLength
        context.saveGState()
        context.setStrokeColor(axis.axisLineColor.cgColor)
        context.setLineWidth(axis.axisLineWidth)
        context.beginPath()
        for position in positions where viewPortHandler.isInBoundsX(position.x) {
            context.move(to: CGPoint(x: position.x, y: viewPortHandler.contentBottom - tickHalfLength))
            context.addLine(to: CGPoint(x: position.x, y: viewPortHandler.contentBottom + tickHalfLength))
        }
        context.strokePath()
        context.restoreGState()
    }
}

@objcMembers
final class RouteChartSynchronizer: NSObject {
    private final class ClearTapGestureRecognizer: UITapGestureRecognizer, UIGestureRecognizerDelegate {
        weak var highlightToClear: Highlight?

        override func reset() {
            super.reset()
            highlightToClear = nil
        }

        override func shouldRequireFailure(of otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let tap = otherGestureRecognizer as? UITapGestureRecognizer else { return false }
            return tap.view === view && tap.numberOfTapsRequired == 2
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let tap = otherGestureRecognizer as? UITapGestureRecognizer else { return false }
            return tap.view === view && tap.numberOfTapsRequired == 1
        }
    }

    private struct LegendBinding {
        let propertyName: String
        let updateSelection: (Bool) -> Void
        weak var view: UIView?
        weak var chart: HorizontalBarChartView?
    }

    private static let maxHighlightDistance: CGFloat = 10_000
    private static let repeatTapTolerance: CGFloat = 4
    private static let stackBoundaryTolerance = 1e-9

    @nonobjc var onChartStateChanged: ((TrackChartState?) -> Void)?

    private let barCharts = NSHashTable<HorizontalBarChartView>.weakObjects()
    private var primarySelectionDataSet: GpxUIHelper.OrderedLineDataSet?
    private var primaryXAxisType: GPXDataSetAxisType?
    private var primaryXAxisRange: ClosedRange<Double>?
    private var primaryXAxisDivisor: Double?
    private var primaryIncludesSegmentGaps = false
    private var legendBindings = [LegendBinding]()
    private var selectedProgress: Double?
    private var selectedXAxisValue: Double?
    private var lastBarTouchProgress: Double?
    private var visibleProgressRange: ClosedRange<Double>?
    private var visibleXAxisRange: ClosedRange<Double>?
    private weak var primaryChart: ElevationChart?
    private weak var primaryTapChart: ElevationChart?

    private var synchronizedCharts: [BarLineChartViewBase] {
        var charts = barCharts.allObjects.map { $0 as BarLineChartViewBase }
        if let primaryChart {
            charts.append(primaryChart)
        }
        return charts
    }

    private var usesDistanceXAxis: Bool {
        primaryXAxisType == .distance
    }

    private var currentTrackChartState: TrackChartState? {
        guard let selectedProgress,
              let primaryXAxisType,
              let primaryXAxisRange,
              let primaryXAxisDivisor else { return nil }
        let selectedX: Double
        if usesDistanceXAxis, let selectedXAxisValue {
            selectedX = selectedXAxisValue
        } else {
            selectedX = value(for: selectedProgress, in: primaryXAxisRange)
        }
        let visibleRange: ClosedRange<Double>
        if usesDistanceXAxis, let visibleXAxisRange {
            visibleRange = visibleXAxisRange
        } else if let visibleProgressRange {
            visibleRange = valueRange(for: visibleProgressRange, in: primaryXAxisRange)
        } else {
            visibleRange = primaryXAxisRange
        }
        return TrackChartState(selectedX: selectedX,
                               visibleXRange: visibleRange,
                               axisType: primaryXAxisType,
                               axisDivisor: primaryXAxisDivisor,
                               includesSegmentGaps: primaryIncludesSegmentGaps)
    }

    func setPrimaryChart(_ chart: ElevationChart) {
        let dataSet = chart.lineData?.dataSets.first as? GpxUIHelper.OrderedLineDataSet
        let xAxisType = dataSet?.getDataSetAxisType()
        if primaryXAxisType != nil, primaryXAxisType != xAxisType {
            lastBarTouchProgress = nil
            selectedXAxisValue = nil
            visibleXAxisRange = nil
        }
        primarySelectionDataSet = dataSet
        primaryXAxisType = xAxisType
        primaryXAxisRange = horizontalRange(for: chart)
        primaryXAxisDivisor = dataSet?.getDivX()
        primaryIncludesSegmentGaps = dataSet?.includesSegmentGaps == true
        primaryChart = chart
        updatePrimaryTapChart(usesDistanceXAxis && primaryIncludesSegmentGaps ? chart : nil)
        chart.lineData?.dataSets
            .compactMap { $0 as? LineChartDataSetProtocol }
            .forEach { $0.highlightColor = .chartSliderLine }
        chart.notifyDataSetChanged()
        if primaryXAxisType != nil {
            barCharts.allObjects.forEach { barChart in
                updateHorizontalAxis(of: barChart)
                barChart.notifyDataSetChanged()
                applyStoredVisibleRange(to: barChart)
            }
        }
        applyStoredVisibleRange(to: chart)
        adjustSelectionToVisibleRange()
        applySelectionToPrimaryChart(callDelegate: false)
        applySelectionToBarCharts()
        notifyStateChanged()
    }

    func unregisterPrimaryChart(_ chart: ElevationChart) {
        guard primaryChart === chart else { return }
        updatePrimaryTapChart(nil)
        primaryChart = nil
    }

    func registerBarChart(_ chart: HorizontalBarChartView) {
        if !barCharts.contains(chart) {
            let maxHighlightDistance = Self.maxHighlightDistance
            chart.maxHighlightDistance = maxHighlightDistance
            chart.highlightPerTapEnabled = false
            chart.highlightPerDragEnabled = true
            chart.rightYAxisRenderer = RouteStatisticsYAxisRenderer(viewPortHandler: chart.viewPortHandler,
                                                                    axis: chart.rightAxis,
                                                                    transformer: chart.getTransformer(forAxis: .right))
            let renderer = RouteStatisticsChartRenderer(dataProvider: chart,
                                                        animator: chart.chartAnimator,
                                                        viewPortHandler: chart.viewPortHandler)
            renderer.selectedTouchXProvider = { [weak self, weak chart] in
                guard let self, let chart else { return nil }
                return touchX(in: chart)
            }
            chart.renderer = renderer
            barCharts.add(chart)
            installSelectionGestureTargets(in: chart)
        }
        updateHorizontalAxis(of: chart)
        chart.notifyDataSetChanged()
        applyStoredVisibleRange(to: chart)
        applySelection(to: chart)
    }

    func registerLegendItem(_ item: OARouteInfoLegendItemView, propertyName: String, chart: HorizontalBarChartView) {
        registerLegend(view: item, propertyName: propertyName, chart: chart) { [weak item] selected in
            item?.isSelected = selected
        }
    }

    func registerLegendLabel(_ label: UILabel, propertyName: String, chart: HorizontalBarChartView) {
        label.isAccessibilityElement = true
        let font = label.font ?? UIFont.preferredFont(forTextStyle: .footnote)
        let descriptor = font.fontDescriptor.withSymbolicTraits(.traitBold) ?? font.fontDescriptor
        let selectedFont = UIFont(descriptor: descriptor, size: font.pointSize)
        registerLegend(view: label, propertyName: propertyName, chart: chart) { [weak label] selected in
            guard let label, label.accessibilityTraits.contains(.selected) != selected else { return }
            label.font = selected ? selectedFont : font
            label.accessibilityTraits = selected ? [.staticText, .selected] : .staticText
        }
    }

    func unregisterBarChart(_ chart: HorizontalBarChartView) {
        removeSelectionGestureTargets(from: chart)
        barCharts.remove(chart)
    }

    func syncHighlight(_ highlight: Highlight, sourceChart: BarLineChartViewBase) {
        guard updateSelection(atValue: highlight.x, in: sourceChart) else { return }
        lastBarTouchProgress = nil
        applySelectionToPrimaryChart(callDelegate: false)
        sourceChart.lastHighlighted = highlight
        applySelectionToBarCharts()
        notifyStateChanged()
    }

    func syncViewPort(from sourceChart: BarLineChartViewBase) {
        lastBarTouchProgress = nil
        let targetCharts = synchronizedCharts.filter { $0 !== sourceChart }
        if usesDistanceXAxis {
            guard let visibleRange = visibleRange(in: sourceChart) else { return }
            visibleXAxisRange = visibleRange
            visibleProgressRange = normalizedVisibleRange(in: sourceChart)
            targetCharts.forEach { applyVisibleRange(visibleRange, to: $0) }
        } else {
            guard let visibleRange = normalizedVisibleRange(in: sourceChart) else { return }
            visibleXAxisRange = nil
            visibleProgressRange = visibleRange
            targetCharts.forEach { applyNormalizedVisibleRange(visibleRange, to: $0) }
        }
        adjustSelectionToVisibleRange()
        resolveSelectionWithoutPrimaryChart()
        let notifiedDelegate = applySelectionToPrimaryChart(callDelegate: true)
        applySelectionToBarCharts()
        if !notifiedDelegate {
            notifyStateChanged()
        }
    }

    func clearSynchronizedHighlights() {
        lastBarTouchProgress = nil
        selectedProgress = nil
        selectedXAxisValue = nil
        if let primaryChart {
            clearHighlight(in: primaryChart)
        }
        barCharts.allObjects.forEach { clearHighlight(in: $0) }
        onChartStateChanged?(nil)
    }

    func reset() {
        lastBarTouchProgress = nil
        selectedProgress = nil
        selectedXAxisValue = nil
        visibleProgressRange = nil
        visibleXAxisRange = nil
        if let primaryChart {
            clearHighlight(in: primaryChart)
        }
        updatePrimaryTapChart(nil)
        primaryChart = nil
        primarySelectionDataSet = nil
        primaryXAxisType = nil
        primaryXAxisRange = nil
        primaryXAxisDivisor = nil
        primaryIncludesSegmentGaps = false
        barCharts.allObjects.forEach { chart in
            clearHighlight(in: chart)
            removeSelectionGestureTargets(from: chart)
        }
        barCharts.removeAllObjects()
        legendBindings.forEach { $0.updateSelection(false) }
        legendBindings.removeAll { $0.view == nil || $0.chart == nil }
    }

    private func registerLegend(view: UIView,
                                propertyName: String,
                                chart: HorizontalBarChartView,
                                updateSelection: @escaping (Bool) -> Void) {
        legendBindings.removeAll { $0.view == nil || $0.chart == nil || $0.view === view }
        legendBindings.append(LegendBinding(propertyName: propertyName,
                                            updateSelection: updateSelection,
                                            view: view,
                                            chart: chart))
        updateLegend(in: chart, highlight: selectedProgress == nil ? nil : chart.lastHighlighted)
    }

    private func updateLegend(in chart: HorizontalBarChartView, highlight: Highlight?) {
        let stackBoundaryTolerance = Self.stackBoundaryTolerance
        var selectedPropertyName: String?
        if let highlight,
           let entry = chart.barData?.dataSets.first?.entryForIndex(0) as? BarChartDataEntry,
           let propertyNames = entry.data as? [String?] {
            var stackIndex = propertyNames.count == 1 ? 0 : highlight.stackIndex
            if propertyNames.indices.contains(stackIndex),
               propertyNames[stackIndex] == nil,
               propertyNames.indices.contains(stackIndex + 1),
               propertyNames[stackIndex + 1] != nil,
               let ranges = entry.ranges,
               ranges.indices.contains(stackIndex),
               let selectedProgress,
               let axisRange = horizontalRange(for: chart) {
                let selectedValue = selectedXAxisValue ?? value(for: selectedProgress, in: axisRange)
                if selectedValue + stackBoundaryTolerance >= ranges[stackIndex].to {
                    stackIndex += 1
                }
            }
            if propertyNames.indices.contains(stackIndex) {
                selectedPropertyName = propertyNames[stackIndex]
            }
        }
        for binding in legendBindings where binding.chart === chart {
            binding.updateSelection(binding.propertyName == selectedPropertyName)
        }
    }

    private func selectPrimaryChart(atX touchX: CGFloat, sourceChart: BarLineChartViewBase) {
        guard updateSelection(atX: touchX, in: sourceChart) else { return }
        let touchProgress = selectedProgress
        resolveSelectionWithoutPrimaryChart()
        let notifiedDelegate = applySelectionToPrimaryChart(callDelegate: true)
        lastBarTouchProgress = touchProgress
        applySelectionToBarCharts()
        if !notifiedDelegate {
            notifyStateChanged()
        }
    }

    private func clearHighlight(in chart: ChartViewBase) {
        chart.lastHighlighted = nil
        chart.highlightValue(nil)
        if let barChart = chart as? HorizontalBarChartView {
            updateLegend(in: barChart, highlight: nil)
        }
    }

    private func updatePrimaryTapChart(_ chart: ElevationChart?) {
        guard primaryTapChart !== chart else { return }
        if let primaryTapChart {
            removeSelectionGestureTargets(from: primaryTapChart)
            primaryTapChart.highlightPerTapEnabled = true
        }
        primaryTapChart = nil
        guard let chart, chart.highlightPerTapEnabled else { return }
        primaryTapChart = chart
        chart.highlightPerTapEnabled = false
        installSelectionGestureTargets(in: chart)
    }

    private func installSelectionGestureTargets(in chart: BarLineChartViewBase) {
        let recognizers = chart.gestureRecognizers ?? []
        for case let tap as UITapGestureRecognizer in recognizers where tap.numberOfTapsRequired == 1 {
            tap.removeTarget(self, action: #selector(onChartTap(_:)))
            tap.addTarget(self, action: #selector(onChartTap(_:)))
        }
        if chart.doubleTapToZoomEnabled {
            let clearTap = ClearTapGestureRecognizer(target: self, action: #selector(onClearTap(_:)))
            clearTap.delegate = clearTap
            chart.addGestureRecognizer(clearTap)
        }
        guard chart is HorizontalBarChartView else { return }
        for case let pan as UIPanGestureRecognizer in recognizers {
            pan.removeTarget(self, action: #selector(onBarChartPan(_:)))
            pan.addTarget(self, action: #selector(onBarChartPan(_:)))
        }
    }

    private func removeSelectionGestureTargets(from chart: BarLineChartViewBase) {
        chart.gestureRecognizers?.forEach { recognizer in
            if recognizer is ClearTapGestureRecognizer {
                chart.removeGestureRecognizer(recognizer)
                return
            }
            recognizer.removeTarget(self, action: #selector(onChartTap(_:)))
            recognizer.removeTarget(self, action: #selector(onBarChartPan(_:)))
        }
    }

    private func updateHorizontalAxis(of chart: HorizontalBarChartView) {
        guard primaryXAxisType != nil else { return }
        if usesDistanceXAxis,
           let primaryXAxisRange {
            setHorizontalAxisRange(primaryXAxisRange, of: chart)
        } else if let dataRange = horizontalDataRange(for: chart) {
            setHorizontalAxisRange(dataRange, of: chart)
        } else {
            chart.leftAxis.resetCustomAxisMin()
            chart.leftAxis.resetCustomAxisMax()
            chart.rightAxis.resetCustomAxisMin()
            chart.rightAxis.resetCustomAxisMax()
        }
    }

    private func setHorizontalAxisRange(_ range: ClosedRange<Double>, of chart: HorizontalBarChartView) {
        chart.leftAxis.axisMinimum = range.lowerBound
        chart.leftAxis.axisMaximum = range.upperBound
        chart.rightAxis.axisMinimum = range.lowerBound
        chart.rightAxis.axisMaximum = range.upperBound
    }

    private func horizontalDataRange(for chart: HorizontalBarChartView) -> ClosedRange<Double>? {
        guard let dataSet = chart.barData?.dataSets.first,
              let entry = dataSet.entryForIndex(0) as? BarChartDataEntry else { return nil }
        let upperBound = entry.positiveSum
        guard upperBound.isFinite, upperBound > 0 else { return nil }
        return 0...upperBound
    }

    private func normalizedVisibleRange(in chart: BarLineChartViewBase) -> ClosedRange<Double>? {
        guard let axisRange = horizontalRange(for: chart) else { return nil }
        guard let visibleRange = visibleRange(in: chart) else { return nil }
        let lowerBound = normalizedProgress(for: visibleRange.lowerBound, range: axisRange)
        let upperBound = normalizedProgress(for: visibleRange.upperBound, range: axisRange)
        guard lowerBound.isFinite, upperBound.isFinite, upperBound > lowerBound else { return nil }
        return lowerBound...upperBound
    }

    private func applyNormalizedVisibleRange(_ visibleRange: ClosedRange<Double>, to chart: BarLineChartViewBase) {
        guard let axisRange = horizontalRange(for: chart) else { return }
        let axisWidth = axisRange.upperBound - axisRange.lowerBound
        let lowerValue = axisRange.lowerBound + visibleRange.lowerBound * axisWidth
        let upperValue = axisRange.lowerBound + visibleRange.upperBound * axisWidth
        applyVisibleRange(lowerValue...upperValue, to: chart)
    }

    private func applyVisibleRange(_ visibleRange: ClosedRange<Double>, to chart: BarLineChartViewBase) {
        guard let axisRange = horizontalRange(for: chart), chart.viewPortHandler.contentWidth > 0 else { return }
        let visibleWidth = visibleRange.upperBound - visibleRange.lowerBound
        guard visibleWidth > 0 else { return }
        let scale = max((axisRange.upperBound - axisRange.lowerBound) / visibleWidth, 1)
        guard scale.isFinite else { return }

        let handler = chart.viewPortHandler
        let scaleMatrix = handler.setZoom(scaleX: scale, scaleY: handler.scaleY)
        handler.refresh(newMatrix: scaleMatrix, chart: chart, invalidate: false)
        let startPoint = chart.pixelForValues(x: visibleRange.lowerBound, y: 0, axis: .left)
        let translationMatrix = handler.translate(pt: CGPoint(x: startPoint.x, y: handler.contentTop))
        handler.refresh(newMatrix: translationMatrix, chart: chart, invalidate: true)
    }

    private func applyStoredVisibleRange(to chart: BarLineChartViewBase) {
        if usesDistanceXAxis, let visibleXAxisRange {
            applyVisibleRange(visibleXAxisRange, to: chart)
        } else if let visibleProgressRange {
            applyNormalizedVisibleRange(visibleProgressRange, to: chart)
        }
    }

    private func resolveSelectionWithoutPrimaryChart() {
        guard primaryChart == nil,
              usesDistanceXAxis,
              let selectedXAxisValue,
              let primaryXAxisRange,
              let dataSet = primarySelectionDataSet,
              dataSet.isHighlightEnabled,
              dataSet.segmentGapIndex(at: selectedXAxisValue) == nil,
              let entry = dataSet.entryForXValue(selectedXAxisValue, closestToY: .nan, rounding: .closest),
              entry.x.isFinite else { return }
        self.selectedXAxisValue = entry.x
        selectedProgress = normalizedProgress(for: entry.x, range: primaryXAxisRange)
    }

    @discardableResult
    private func applySelectionToPrimaryChart(callDelegate: Bool) -> Bool {
        guard let primaryChart,
              let touchX = touchX(in: primaryChart),
              let highlight = primaryChart.getHighlightByTouchPoint(CGPoint(x: touchX, y: 0)) else {
            return false
        }
        guard updateSelection(atValue: highlight.x, in: primaryChart) else { return false }
        primaryChart.lastHighlighted = highlight
        primaryChart.highlightValue(highlight, callDelegate: callDelegate)
        return true
    }

    private func applySelectionToBarCharts() {
        guard selectedProgress != nil else { return }
        barCharts.allObjects.forEach { applySelection(to: $0) }
    }

    private func applySelection(to chart: HorizontalBarChartView) {
        guard let touchX = touchX(in: chart),
              let highlight = chart.highlighter?.getHighlight(x: 1, y: touchX) else {
            clearHighlight(in: chart)
            return
        }
        highlight.setDraw(x: touchX, y: 0)
        chart.lastHighlighted = highlight
        chart.highlightValue(highlight)
        updateLegend(in: chart, highlight: highlight)
    }

    private func updateSelection(atX touchX: CGFloat, in chart: BarLineChartViewBase) -> Bool {
        let value = Double(chart.valueForTouchPoint(point: CGPoint(x: touchX, y: 0), axis: .left).x)
        return updateSelection(atValue: value, in: chart)
    }

    private func updateSelection(atValue value: Double, in chart: BarLineChartViewBase) -> Bool {
        guard value.isFinite,
              let axisRange = horizontalRange(for: chart) else { return false }
        selectedProgress = normalizedProgress(for: value, range: axisRange)
        selectedXAxisValue = usesDistanceXAxis ? value : nil
        return true
    }

    private func adjustSelectionToVisibleRange() {
        guard let state = currentTrackChartState else { return }
        let visibleRange = state.visibleXRange
        guard visibleRange.lowerBound != 0, visibleRange.upperBound != 0 else { return }
        let inset = (visibleRange.upperBound - visibleRange.lowerBound) * 0.1
        let adjustedX: Double
        if state.selectedX < visibleRange.lowerBound {
            adjustedX = visibleRange.lowerBound + inset
        } else if state.selectedX > visibleRange.upperBound {
            adjustedX = visibleRange.upperBound - inset
        } else {
            return
        }
        guard let primaryXAxisRange else { return }
        selectedProgress = normalizedProgress(for: adjustedX, range: primaryXAxisRange)
        selectedXAxisValue = usesDistanceXAxis ? adjustedX : nil
    }

    private func visibleRange(in chart: BarLineChartViewBase) -> ClosedRange<Double>? {
        let lowerBound: Double
        let upperBound: Double
        if chart is HorizontalBarChartView {
            let handler = chart.viewPortHandler
            let leftValue = chart.valueForTouchPoint(point: CGPoint(x: handler.contentLeft, y: 0), axis: .left).x
            let rightValue = chart.valueForTouchPoint(point: CGPoint(x: handler.contentRight, y: 0), axis: .left).x
            lowerBound = Double(min(leftValue, rightValue))
            upperBound = Double(max(leftValue, rightValue))
        } else {
            lowerBound = chart.lowestVisibleX
            upperBound = chart.highestVisibleX
        }
        guard lowerBound.isFinite, upperBound.isFinite, upperBound > lowerBound else { return nil }
        return lowerBound...upperBound
    }

    private func touchX(in chart: BarLineChartViewBase) -> CGFloat? {
        if usesDistanceXAxis, let selectedXAxisValue {
            let touchX = chart.pixelForValues(x: selectedXAxisValue, y: 0, axis: .left).x
            return touchX.isFinite ? touchX : nil
        }
        guard let selectedProgress,
              let axisRange = horizontalRange(for: chart) else { return nil }
        let value = axisRange.lowerBound + selectedProgress * (axisRange.upperBound - axisRange.lowerBound)
        let touchX = chart.pixelForValues(x: value, y: 0, axis: .left).x
        return touchX.isFinite ? touchX : nil
    }

    private func horizontalRange(for chart: BarLineChartViewBase) -> ClosedRange<Double>? {
        let lowerBound: Double
        let upperBound: Double
        if let barChart = chart as? HorizontalBarChartView {
            lowerBound = barChart.leftAxis.axisMinimum
            upperBound = barChart.leftAxis.axisMaximum
        } else {
            lowerBound = chart.chartXMin
            upperBound = chart.chartXMax
        }
        guard lowerBound.isFinite, upperBound.isFinite, upperBound > lowerBound else { return nil }
        return lowerBound...upperBound
    }

    private func normalizedProgress(for value: Double, range: ClosedRange<Double>) -> Double {
        let progress = (value - range.lowerBound) / (range.upperBound - range.lowerBound)
        return min(max(progress, 0), 1)
    }

    private func value(for progress: Double, in range: ClosedRange<Double>) -> Double {
        range.lowerBound + progress * (range.upperBound - range.lowerBound)
    }

    private func valueRange(for progressRange: ClosedRange<Double>,
                            in range: ClosedRange<Double>) -> ClosedRange<Double> {
        value(for: progressRange.lowerBound, in: range)...value(for: progressRange.upperBound, in: range)
    }

    private func notifyStateChanged() {
        guard let state = currentTrackChartState else { return }
        onChartStateChanged?(state)
    }

    private func isRepeatTap(at position: CGFloat, in chart: HorizontalBarChartView) -> Bool {
        let repeatTapTolerance = Self.repeatTapTolerance
        guard let cursor = touchX(in: chart), let highlight = chart.lastHighlighted else { return false }
        let point = CGPoint(x: position, y: 1)
        guard let tapped = chart.getHighlightByTouchPoint(point) else { return false }
        if abs(position - cursor) <= repeatTapTolerance, tapped.stackIndex == highlight.stackIndex {
            return true
        }
        guard let lastBarTouchProgress, let range = horizontalRange(for: chart) else { return false }
        let previousValue = value(for: lastBarTouchProgress, in: range)
        let previousPosition = chart.pixelForValues(x: previousValue, y: 0, axis: .left).x
        return abs(position - previousPosition) <= repeatTapTolerance
            && chart.getHighlightByTouchPoint(CGPoint(x: previousPosition, y: 1))?.stackIndex == tapped.stackIndex
    }

    private func isRepeatTap(_ highlight: Highlight, at position: CGFloat, in chart: ElevationChart) -> Bool {
        guard let previous = chart.lastHighlighted else { return false }
        if previous == highlight { return true }
        let previousX = chart.pixelForValues(x: previous.x, y: 0, axis: .left).x
        guard abs(previousX - position) <= Self.repeatTapTolerance,
              let dataSet = primarySelectionDataSet,
              let gap = dataSet.segmentGapIndex(at: previous.x) else { return false }
        return gap == dataSet.segmentGapIndex(at: highlight.x)
    }

    private func clearSelectionFromTap() {
        primaryChart?.lastHighlighted = nil
        primaryChart?.highlightValue(nil, callDelegate: true)
        if selectedProgress != nil {
            clearSynchronizedHighlights()
        }
    }

    @objc private func onChartTap(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended,
              let chart = recognizer.view as? BarLineChartViewBase else { return }
        let point = recognizer.location(in: chart)
        if let barChart = chart as? HorizontalBarChartView {
            if !isRepeatTap(at: point.x, in: barChart) {
                selectPrimaryChart(atX: point.x, sourceChart: barChart)
                return
            }
        } else if let primaryTapChart, chart === primaryTapChart {
            if let highlight = chart.getHighlightByTouchPoint(point),
               !isRepeatTap(highlight, at: point.x, in: primaryTapChart) {
                chart.lastHighlighted = highlight
                chart.highlightValue(highlight, callDelegate: true)
                return
            }
        }
        if let clearTap = chart.gestureRecognizers?.first(where: { $0 is ClearTapGestureRecognizer }) as? ClearTapGestureRecognizer {
            clearTap.highlightToClear = chart.lastHighlighted
        } else {
            clearSelectionFromTap()
        }
    }

    @objc private func onClearTap(_ recognizer: ClearTapGestureRecognizer) {
        guard recognizer.state == .ended,
              let chart = recognizer.view as? BarLineChartViewBase,
              let highlight = recognizer.highlightToClear,
              chart.lastHighlighted === highlight else { return }
        clearSelectionFromTap()
    }

    @objc private func onBarChartPan(_ recognizer: UIPanGestureRecognizer) {
        guard recognizer.state == .changed || recognizer.state == .ended,
              let chart = recognizer.view as? HorizontalBarChartView,
              chart.isFullyZoomedOut else { return }
        selectPrimaryChart(atX: recognizer.location(in: chart).x, sourceChart: chart)
    }
}
