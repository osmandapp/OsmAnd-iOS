//
//  GpxUIHelper.swift
//  OsmAnd
//
//  Created by Paul on 9/3/19.
//  Copyright © 2019 OsmAnd. All rights reserved.
//

import UIKit
import DGCharts
import OsmAndShared

@objc enum GpxDataSetTypeGroup: Int {
    case general
    case externalSensors
    case vehicleMetrics
    
    private var titleId: String? {
        switch self {
        case .general:
            return nil
        case .externalSensors:
            return "external_sensor_widgets"
        case .vehicleMetrics:
            return "vehicle_metrics_chart_category"
        }
    }
    
    func localizedName() -> String? {
        guard let titleId else { return nil }
        return localizedString(titleId)
    }
}

@objc enum GPXDataSetType: Int, CaseIterable {
    case none, altitude, speed, slope, sensorSpeed, sensorHeartRate, sensorBikePower, sensorBikeCadence, sensorTemperatureA, sensorTemperatureW, intakeTemperature, ambientTemperature, coolantTemperature, engineOilTemperature, engineSpeed, engineRuntime, engineLoad, fuelPressure, fuelConsumption, remainingFuel, batteryLevel, vehicleSpeed, throttlePosition

    func getTitle() -> String {
        OAGPXDataSetType.getTitle(rawValue)
    }

    func getIconName() -> String {
        OAGPXDataSetType.getIconName(rawValue)
    }

    func getDatakey() -> String {
        OAGPXDataSetType.getDataKey(rawValue)
    }
    
    func getTypeGroup() -> GpxDataSetTypeGroup {
        GpxDataSetTypeGroup(rawValue: OAGPXDataSetType.getTypeGroup(rawValue)) ?? .general
    }

    func getTextColor() -> UIColor {
        OAGPXDataSetType.getTextColor(rawValue)
    }

    func getFillColor() -> UIColor {
        OAGPXDataSetType.getFillColor(rawValue)
    }

    func getMainUnitY() -> String {
        OAGPXDataSetType.getMainUnitY(rawValue)
    }
}

@objc enum GPXDataSetAxisType: Int {
    case distance, time, timeOfDay

    func getName() -> String {
        switch self {
        case .distance:
            return OAUtilities.getLocalizedString("shared_string_distance")
        case .time:
            return OAUtilities.getLocalizedString("shared_string_time")
        case .timeOfDay:
            return OAUtilities.getLocalizedString("time_of_day")
        }
    }

    func getImageName() -> String {
        switch self {
        case .distance:
            return "ic_custom_distance"
        case .time:
            return "ic_custom_time_span"
        case .timeOfDay:
            return "ic_custom_time_of_day"
        }
    }
}

@objcMembers
class GpxUIHelper: NSObject {

    final class ValueFormatterLocal: AxisValueFormatter {

        private var formatX: String?
        private var unitsX: String

        init(formatX: String?, unitsX: String) {
            self.formatX = formatX
            self.unitsX = unitsX
        }

        func stringForValue(_ value: Double, axis: AxisBase?) -> String {
            let hasUnits = value == axis?.entries.first || value == axis?.entries.last || axis is YAxis
            if let formatX, formatX.length > 0 {
                return String(format: formatX, value) + (hasUnits ? (" " + unitsX) : "")
            } else {
                return String(format: "%.0f", value) + (hasUnits ? (" " + unitsX) : "")
            }
        }
    }

    private final class DistanceValueFormatter: AxisValueFormatter {
        private let formatter: NumberFormatter?
        private let unitsX: String

        init(maximumFractionDigits: Int?, unitsX: String) {
            self.unitsX = unitsX
            if let maximumFractionDigits {
                let formatter = NumberFormatter()
                formatter.numberStyle = .decimal
                formatter.minimumFractionDigits = 0
                formatter.maximumFractionDigits = maximumFractionDigits
                formatter.usesGroupingSeparator = false
                self.formatter = formatter
            } else {
                formatter = nil
            }
        }

        func stringForValue(_ value: Double, axis: AxisBase?) -> String {
            let formattedValue = formatter?.string(from: value as NSNumber) ?? String(format: "%.0f", value)
            let showsUnit = formatter == nil || value == axis?.entries.first
            return formattedValue + (showsUnit ? (" " + unitsX) : "")
        }
    }

    private class HeightFormatter: FillFormatter {
        func getFillLinePosition(dataSet: LineChartDataSetProtocol,
                                 dataProvider: LineChartDataProvider) -> CGFloat {
            CGFloat(dataProvider.chartYMin)
        }
    }
    
    private class GPXChartFormatHelper {
        static func formatXAxisTime(seconds: Int, useHours: Bool) -> String {
            if useHours {
                let hours = seconds / (60 * 60)
                let minutes = (seconds / 60) % 60
                let sec = seconds % 60
                let strHours = String(hours)
                let strMinutes = String(minutes)
                let strSeconds = String(sec)
                return strHours + ":" + (minutes < 10 ? "0" + strMinutes : strMinutes) + ":" + (sec < 10 ? "0" + strSeconds : strSeconds)
            } else {
                let minutes = (seconds / 60) % 60
                let sec = seconds % 60
                let strMinutes = String(minutes)
                let strSeconds = String(sec)
                return (minutes < 10 ? "0" + strMinutes : strMinutes) + ":" + (sec < 10 ? "0" + strSeconds : strSeconds)
            }
        }
        
        static func formatTimeOfDay(secondsSince1970: Double) -> String {
            DateFormatter.gpxTimeOfDayFormatter.string(from: Date(timeIntervalSince1970: secondsSince1970))
        }
    }

    private class TimeFormatter: AxisValueFormatter {

        private var useHours: Bool

        init(useHours: Bool) {
            self.useHours = useHours
        }

        func stringForValue(_ value: Double, axis: AxisBase?) -> String {
            GPXChartFormatHelper.formatXAxisTime(seconds: Int(value), useHours: useHours)
        }
    }

    private class TimeSpanFormatter: AxisValueFormatter {
        private var startTime: Int64

        init(startTime: Int64) {
            self.startTime = startTime
        }

        func stringForValue(_ value: Double, axis: AxisBase?) -> String {
            let seconds = Double(startTime / 1000) + value
            return GPXChartFormatHelper.formatTimeOfDay(secondsSince1970: seconds)
        }
    }

    final class OrderedLineDataSet: LineChartDataSet, IOrderedLineDataSet {

        private let leftAxis: Bool

        var units: String
        var priority: Float
        var divX: Double = 1
        var segmentGaps = [RouteChartGap]()

        private var dataSetType: GPXDataSetType
        private var dataSetAxisType: GPXDataSetAxisType

        var includesSegmentGaps: Bool {
            !segmentGaps.isEmpty
        }

        init(entries: [ChartDataEntry],
             label: String,
             dataSetType: GPXDataSetType,
             dataSetAxisType: GPXDataSetAxisType,
             leftAxis: Bool) {
            self.dataSetType = dataSetType
            self.dataSetAxisType = dataSetAxisType
            self.priority = 0
            self.units = ""
            self.leftAxis = leftAxis
            super.init(entries: entries, label: label)
            self.mode = LineChartDataSet.Mode.linear
        }

        required init() {
            fatalError("init() has not been implemented")
        }

        override func getDivX() -> Double {
            divX
        }

        func getDataSetType() -> GPXDataSetType {
            dataSetType
        }

        func getDataSetAxisType() -> GPXDataSetAxisType {
            dataSetAxisType
        }

        func isLeftAxis() -> Bool {
            leftAxis
        }

        func isInsideSegmentGap(at axisValue: Double) -> Bool {
            guard dataSetAxisType == .distance, includesSegmentGaps, axisValue.isFinite else { return false }
            let distance = axisValue * divX
            let tolerance = GpxUIHelper.gapPositionTolerance
            var lower = segmentGaps.startIndex
            var upper = segmentGaps.endIndex
            while lower < upper {
                let middle = lower + (upper - lower) / 2
                let gap = segmentGaps[middle]
                if distance >= gap.endDistance - tolerance {
                    lower = middle + 1
                } else if distance <= gap.endDistance - gap.distance + tolerance {
                    upper = middle
                } else {
                    return true
                }
            }
            return false
        }
    }

    private final class RouteGapHighlight: Highlight {}

    private final class RouteChartHighlighter: ChartHighlighter {
        override func getHighlight(xValue: Double, x: CGFloat, y: CGFloat) -> Highlight? {
            guard let dataSet = chart?.data?.dataSets.first as? OrderedLineDataSet,
                  dataSet.isHighlightEnabled, dataSet.isInsideSegmentGap(at: xValue) else {
                return super.getHighlight(xValue: xValue, x: x, y: y)
            }
            return RouteGapHighlight(x: xValue, y: 0, dataSetIndex: 0)
        }
    }

    private final class RouteLineChartRenderer: LineChartRenderer {
        override func drawHighlighted(context: CGContext, indices: [Highlight]) {
            guard let highlight = indices.first as? RouteGapHighlight,
                  let dataProvider,
                  let dataSet = dataProvider.lineData?.dataSets.first as? LineChartDataSetProtocol else {
                super.drawHighlighted(context: context, indices: indices)
                return
            }
            let point = dataProvider.getTransformer(forAxis: dataSet.axisDependency).pixelForValues(x: highlight.x, y: 0)
            highlight.setDraw(pt: point)
            context.saveGState()
            context.setStrokeColor(dataSet.highlightColor.cgColor)
            context.setLineWidth(dataSet.highlightLineWidth)
            drawHighlightLines(context: context, point: point, set: dataSet)
            context.restoreGState()
        }
    }

    public class GPXChartMarker: MarkerView {
        
        private let widthOffset: CGFloat = 3.0
        private let heightOffset: CGFloat = 2.0
        private var startTime: Int64 = 0
        private let textLayer = CATextLayer()
        private let outlineLayer = CALayer()

        private var text: NSAttributedString = NSAttributedString(string: "")
        private var showXAxisValue = false
        private var useHours = false

        override init(frame: CGRect) {
            super.init(frame: frame)

            setupLayers()
        }
        
        convenience init(frame: CGRect, showXAxisValue: Bool, startTime: Int64, useHours: Bool) {
            self.init(frame: frame)
            self.showXAxisValue = showXAxisValue
            self.startTime = startTime
            self.useHours = useHours
        }

        required init?(coder: NSCoder) {
            super.init(coder: coder)

            setupLayers()
        }

        private func setupLayers() {
            outlineLayer.borderColor = UIColor.chartSliderLabelStroke.cgColor
            outlineLayer.backgroundColor = UIColor.chartSliderLabelBg.cgColor
            outlineLayer.borderWidth = 1.0
            outlineLayer.cornerRadius = 2.0

            textLayer.alignmentMode = .center
            textLayer.contentsScale = UIScreen.main.scale

            outlineLayer.addSublayer(textLayer)
        }

        override func refreshContent(entry: ChartDataEntry, highlight: Highlight) {
            super.refreshContent(entry: entry, highlight: highlight)

            let chartData = chartView?.data
            let res = NSMutableAttributedString(string: "")

            if chartData?.dataSetCount ?? 0 == 1 {
                let dataSet = chartData?.dataSets[0] as! OrderedLineDataSet
                res.append(NSAttributedString(string: "\(lround(entry.y)) " + dataSet.units,
                                              attributes: [.foregroundColor: dataSet.color(atIndex: 0)]))
            } else if chartData?.dataSetCount ?? 0 == 2 {
                let dataSet1 = chartData?.dataSets[0] as! OrderedLineDataSet
                let dataSet2 = chartData?.dataSets[1] as! OrderedLineDataSet
                let useFirst = dataSet1.visible
                let useSecond = dataSet2.visible

                if useFirst {
                    let entry1 = dataSet1.entryForXValue(entry.x, closestToY: Double.nan, rounding: .up)
                    res.append(NSAttributedString(string: "\(lround(entry1?.y ?? 0)) " + dataSet1.units,
                                                  attributes: [.foregroundColor: dataSet1.color(atIndex: 0)]))
                }
                if useSecond {
                    let entry2 = dataSet2.entryForXValue(entry.x, closestToY: Double.nan, rounding: .up)
                    if useFirst {
                        res.append(NSAttributedString(string: ", \(lround(entry2?.y ?? 0)) " + dataSet2.units,
                                                      attributes: [.foregroundColor: dataSet2.color(atIndex: 0)]))
                    } else {
                        res.append(NSAttributedString(string: "\(lround(entry2?.y ?? 0)) " + dataSet2.units,
                                                      attributes: [.foregroundColor: dataSet2.color(atIndex: 0)]))
                    }
                }
            }
            
            if let dataSet = chartData?.dataSets.first as? OrderedLineDataSet, showXAxisValue {
                let xAxisString: String?
                switch dataSet.getDataSetAxisType() {
                case .distance:
                    let meters = entry.x * dataSet.getDivX()
                    xAxisString = OAOsmAndFormatter.getFormattedDistance(Float(meters))
                case .time:
                    xAxisString = GPXChartFormatHelper.formatXAxisTime(seconds: Int(entry.x), useHours: useHours)
                case .timeOfDay:
                    let seconds = Double(startTime / 1000) + entry.x
                    xAxisString = GPXChartFormatHelper.formatTimeOfDay(secondsSince1970: seconds)
                }
                
                if let xAxisString, !xAxisString.isEmpty {
                    res.append(NSAttributedString(string: (res.length > 0 ? ", " : "") + xAxisString, attributes: [.foregroundColor: UIColor.textColorPrimary]))
                }
            }
            
            text = res
            textLayer.string = res
        }

        override func draw(context: CGContext, point: CGPoint) {
            guard !(chartView?.highlighted.first is RouteGapHighlight) else { return }
            super.draw(context: context, point: point)

            context.saveGState()
            context.setLineDash(phase: 0, lengths: [])

            bounds.size = text.size()
            offset = CGPoint(x: 0.0, y: 0.0)

            let offset = offsetForDrawing(atPoint: CGPoint(x: point.x - text.size().width / 2 + widthOffset,
                                                           y: point.y))
            let labelRect = CGRect(origin: CGPoint(x: point.x - text.size().width / 2 + offset.x, y: heightOffset),
                                   size: bounds.size)

            outlineLayer.bounds = CGRect(origin: CGPoint(x: labelRect.origin.x - widthOffset,
                                                         y: labelRect.origin.y),
                                    size: CGSize(width: labelRect.size.width + widthOffset * 2,
                                                 height: labelRect.size.height + heightOffset * 2))
            textLayer.frame = labelRect
            outlineLayer.render(in: context)
            context.restoreGState()
        }

        override func offsetForDrawing(atPoint point: CGPoint) -> CGPoint {
            guard let chartView else { return offset }

            var offset = offset
            let width = bounds.size.width
            let height = bounds.size.height

            if point.x + offset.x < chartView.extraLeftOffset {
                offset.x = -point.x + chartView.extraLeftOffset + widthOffset * 2
            } else if point.x + width + offset.x > chartView.bounds.size.width - chartView.extraRightOffset {
                offset.x = chartView.bounds.size.width - point.x - width - chartView.extraRightOffset
            }

            if point.y + offset.y < 0 {
                offset.y = -point.y
            } else if point.y + height + offset.y > chartView.bounds.size.height {
                offset.y = chartView.bounds.size.height - point.y - height
            }

            return offset
        }
    }

    struct RouteChartGap {
        let position: Double
        let distance: Double
        let endDistance: Double
    }

    struct RouteChartDistanceLayout {
        let nonGapDistance: Double
        let totalDistance: Double
        let gaps: [RouteChartGap]
        let pointDistances: [Double]
    }

    private struct StatisticChartElement {
        let propertyName: String?
        let distance: Double
        let color: NSUIColor
    }

    static let metersInKilometer = 1000.0
    static let metersInOneNauticalmile = 1852.0
    static let metersInOneMile = 1609.344
    static let feetInOneMeter = 3.2808
    static let yardsInOneMeter = 1.0936

    private static let maxChartDataItems = 10000.0
    private static let gapPositionTolerance = 0.001

    static func getDivX(dataSet: ChartDataSetProtocol) -> Double {
        (dataSet as? OrderedLineDataSet)?.divX ?? 0
    }

    static func getDataSetAxisType(dataSet: ChartDataSetProtocol) -> GPXDataSetAxisType {
        (dataSet as? OrderedLineDataSet)?.getDataSetAxisType() ?? GPXDataSetAxisType.distance
    }

    static func refreshLineChart(chartView: ElevationChart,
                                 analysis: GpxTrackAnalysis,
                                 firstType: GPXDataSetType,
                                 secondType: GPXDataSetType,
                                 axisType: GPXDataSetAxisType,
                                 calcWithoutGaps: Bool) {
        chartView.clear()
        chartView.data = LineChartData(dataSets:
                                        Self.getDataSets(chartView: chartView,
                                                         analysis: analysis,
                                                         firstType: firstType,
                                                         secondType: secondType,
                                                         gpxDataSetAxisType: axisType,
                                                         calcWithoutGaps: calcWithoutGaps))
    }

    static func refreshRouteLineChart(chartView: ElevationChart,
                                      analysis: GpxTrackAnalysis,
                                      firstType: GPXDataSetType,
                                      secondType: GPXDataSetType,
                                      axisType: GPXDataSetAxisType) {
        let distanceLayout = routeChartDistanceLayout(analysis: analysis)
        chartView.clear()
        let dataSets = getDataSets(chartView: chartView,
                                   analysis: analysis,
                                   firstType: firstType,
                                   secondType: secondType,
                                   gpxDataSetAxisType: axisType,
                                   calcWithoutGaps: false,
                                   distanceLayout: distanceLayout)
        dataSets.compactMap { $0 as? OrderedLineDataSet }.forEach {
            $0.segmentGaps = distanceLayout?.gaps ?? []
        }
        if axisType == .distance, distanceLayout?.gaps.isEmpty == false, !(chartView.highlighter is RouteChartHighlighter) {
            chartView.highlighter = RouteChartHighlighter(chart: chartView)
            chartView.renderer = RouteLineChartRenderer(dataProvider: chartView,
                                                        animator: chartView.chartAnimator,
                                                        viewPortHandler: chartView.viewPortHandler)
        }
        chartView.data = LineChartData(dataSets: dataSets)
    }

    static func refreshRouteBarChart(chartView: HorizontalBarChartView,
                                     statistics: OARouteStatistics,
                                     analysis: GpxTrackAnalysis,
                                     nightMode: Bool) {
        refreshBarChart(chartView: chartView,
                        statistics: statistics,
                        analysis: analysis,
                        calcWithoutGaps: false,
                        distanceLayout: routeChartDistanceLayout(analysis: analysis),
                        nightMode: nightMode)
    }

    @nonobjc static func routeChartDistanceLayout(analysis: GpxTrackAnalysis) -> RouteChartDistanceLayout? {
        var nonGapDistance = 0.0
        var totalDistance = 0.0
        var gaps = [RouteChartGap]()
        var pointDistances = [Double]()
        for case let attribute as PointAttributes in analysis.pointAttributes {
            let distance = Double(attribute.distance)
            if distance.isFinite, distance > 0 {
                totalDistance += distance
                if attribute.firstPoint {
                    gaps.append(RouteChartGap(position: nonGapDistance, distance: distance, endDistance: totalDistance))
                } else {
                    nonGapDistance += distance
                }
            }
            pointDistances.append(totalDistance)
        }

        guard nonGapDistance > 0 else { return nil }
        return RouteChartDistanceLayout(nonGapDistance: nonGapDistance,
                                        totalDistance: totalDistance,
                                        gaps: gaps,
                                        pointDistances: pointDistances)
    }

    private static func refreshBarChart(chartView: HorizontalBarChartView,
                                        statistics: OARouteStatistics,
                                        analysis: GpxTrackAnalysis,
                                        calcWithoutGaps: Bool,
                                        distanceLayout: RouteChartDistanceLayout?,
                                        nightMode: Bool) {
        setupHorizontalGPXChart(chart: chartView,
                                yLabelsCount: 4,
                                topOffset: 20,
                                bottomOffset: 4,
                                useGesturesAndScale: true,
                                nightMode: nightMode)
        chartView.extraLeftOffset = 16
        chartView.extraRightOffset = 16
        let barData = buildStatisticChart(chartView: chartView,
                                          routeStatistics: statistics,
                                          analysis: analysis,
                                          calcWithoutGaps: calcWithoutGaps,
                                          distanceLayout: distanceLayout,
                                          useRightAxis: true,
                                          nightMode: nightMode)
        chartView.data = barData
    }

    static func setupHorizontalGPXChart(chart: HorizontalBarChartView,
                                        yLabelsCount: Int,
                                        topOffset: CGFloat,
                                        bottomOffset: CGFloat,
                                        useGesturesAndScale: Bool,
                                        nightMode: Bool) {
        chart.isUserInteractionEnabled = useGesturesAndScale
        chart.dragEnabled = useGesturesAndScale
        chart.scaleYEnabled = false
        chart.autoScaleMinMaxEnabled = true
        chart.drawBordersEnabled = true
        chart.chartDescription.enabled = false
        chart.dragDecelerationEnabled = false
        chart.highlightPerTapEnabled = false
        chart.highlightPerDragEnabled = true
        chart.renderer = HorizontalBarChartRenderer(dataProvider: chart,
                                                    animator: chart.chartAnimator,
                                                    viewPortHandler: chart.viewPortHandler)
        chart.extraTopOffset = topOffset
        chart.extraBottomOffset = bottomOffset

        let xl = chart.xAxis
        xl.drawLabelsEnabled = false
        xl.enabled = false
        xl.drawAxisLineEnabled = false
        xl.drawGridLinesEnabled = false

        let yl = chart.leftAxis
        yl.labelCount = yLabelsCount
        yl.drawLabelsEnabled = false
        yl.enabled = false
        yl.drawAxisLineEnabled = false
        yl.drawGridLinesEnabled = false
        yl.axisMinimum = 0.0

        let yr = chart.rightAxis
        yr.labelCount = yLabelsCount
        yr.drawAxisLineEnabled = false
        yr.drawGridLinesEnabled = false
        yr.axisMinimum = 0.0

        chart.minOffset = 16

        let mainFontColor = nightMode ? UIColor(rgbValue: color_icon_color_light) : .black
        yl.labelTextColor = mainFontColor
        yr.labelTextColor = mainFontColor

        chart.fitBars = true
        chart.highlightFullBarEnabled = false
        chart.borderColor = nightMode ? UIColor(rgbValue: color_icon_color_light) : .black
        chart.legend.enabled = false
    }

    static func setupElevationChart(chartView: ElevationChart, showXInMarker: Bool, startTime: Int64, useHours: Bool) {
        let marker = GPXChartMarker(frame: CGRect(x: 0, y: 0, width: 80, height: 40), showXAxisValue: showXInMarker, startTime: startTime, useHours: useHours)
        setupElevationChart(chartView: chartView,
                            markerView: marker,
                            topOffset: 24,
                            bottomOffset: 16,
                            useGesturesAndScale: true)
    }

    static func setupElevationChart(chartView: ElevationChart,
                                    topOffset: CGFloat,
                                    bottomOffset: CGFloat,
                                    useGesturesAndScale: Bool,
                                    showXInMarker: Bool,
                                    startTime: Int64,
                                    useHours: Bool) {
        let marker = GPXChartMarker(frame: CGRect(x: 0, y: 0, width: 80, height: 40), showXAxisValue: showXInMarker, startTime: startTime, useHours: useHours)
        setupElevationChart(chartView: chartView,
                            markerView: marker,
                            topOffset: topOffset,
                            bottomOffset: bottomOffset,
                            useGesturesAndScale: useGesturesAndScale)
    }

    static func setupElevationChart(chartView: ElevationChart,
                                    markerView: GPXChartMarker,
                                    topOffset: CGFloat,
                                    bottomOffset: CGFloat,
                                    useGesturesAndScale: Bool) {
        let axisGridColor = UIColor.chartAxisGridLine
        chartView.setupGPXChart(markerView: markerView,
                                topOffset: topOffset,
                                bottomOffset: bottomOffset,
                                xAxisGridColor: axisGridColor,
                                labelsColor: UIColor.textColorSecondary,
                                yAxisGridColor: axisGridColor,
                                useGesturesAndScale: useGesturesAndScale)
    }
    
    static func setupGradientChart(chart: LineChartView,
                                   useGesturesAndScale: Bool,
                                   xAxisGridColor: UIColor,
                                   labelsColor: UIColor) {
        chart.extraRightOffset = 20.0
        chart.extraLeftOffset = 20.0

        chart.isUserInteractionEnabled = useGesturesAndScale
        chart.dragEnabled = useGesturesAndScale
        chart.setScaleEnabled(useGesturesAndScale)
        chart.pinchZoomEnabled = useGesturesAndScale
        chart.scaleYEnabled = false
        chart.autoScaleMinMaxEnabled = true
        chart.drawBordersEnabled = false
        chart.chartDescription.enabled = false
        chart.maxVisibleCount = 10
        chart.minOffset = 0.0
        chart.dragDecelerationEnabled = false

        let xAxis = chart.xAxis
        xAxis.drawAxisLineEnabled = true
        xAxis.axisLineWidth = 1.0
        xAxis.axisLineColor = xAxisGridColor
        xAxis.drawGridLinesEnabled = true
        xAxis.gridLineWidth = 1.0
        xAxis.gridColor = xAxisGridColor
        xAxis.gridLineDashLengths = [8.0, CGFLOAT_MAX]
        xAxis.gridLineDashPhase = 0.0
        xAxis.labelPosition = .bottom
        xAxis.labelTextColor = labelsColor
        xAxis.avoidFirstLastClippingEnabled = true
        xAxis.enabled = true

        chart.leftAxis.enabled = false
        chart.rightAxis.enabled = false
        chart.legend.enabled = false
    }

    static func buildGradientChart(chart: LineChartView,
                                   colorPalette: OsmAndShared.ColorPalette,
                                   valueFormatter: AxisValueFormatter) -> LineChartData {
        chart.xAxis.enabled = false

        let colorValues = colorPalette.colors.compactMap { $0 as? OsmAndShared.ColorPalette.ColorValue }
        var colors = [NSUIColor]()
        var entries = [ChartDataEntry]()

        for i in 0..<colorValues.count {
            colors.append(NSUIColor(argb: Int(colorValues[i].clr)))
            entries.append(ChartDataEntry(x: Double(colorValues[i].value), y: 0))
        }

        let barDataSet = LineChartDataSet(entries: entries, label: "")
        barDataSet.colors = colors
        barDataSet.highlightColor = .textColorSecondary
        barDataSet.fillAlpha = 1.0
        barDataSet.drawFilledEnabled = true
    
        let dataSet = LineChartData(dataSet: barDataSet)
        dataSet.setDrawValues(false)
        chart.xAxis.valueFormatter = valueFormatter

        return dataSet
    }

    static func getScalingY(_ graphType: GPXDataSetType) -> Pair<Double, Double>? {
        if graphType == GPXDataSetType.speed || graphType == GPXDataSetType.sensorSpeed {
            var mulSpeed: Double = Double.nan
            var divSpeed: Double = Double.nan
            let speedConstants: EOASpeedConstant = OAAppSettings.sharedManager().speedSystem.get()
            if speedConstants == EOASpeedConstant.KILOMETERS_PER_HOUR {
                mulSpeed = 3.6
            } else if speedConstants == EOASpeedConstant.MILES_PER_HOUR {
                mulSpeed = 3.6 * GpxUIHelper.metersInKilometer / GpxUIHelper.metersInOneMile
            } else if speedConstants == EOASpeedConstant.NAUTICALMILES_PER_HOUR {
                mulSpeed = 3.6 * GpxUIHelper.metersInKilometer / GpxUIHelper.metersInOneNauticalmile
            } else if speedConstants == EOASpeedConstant.MINUTES_PER_KILOMETER {
                divSpeed = GpxUIHelper.metersInKilometer / 60.0
            } else if speedConstants == EOASpeedConstant.MINUTES_PER_MILE {
                divSpeed = GpxUIHelper.metersInOneMile / 60.0
            } else {
                mulSpeed = 1
            }
            return Pair(mulSpeed, divSpeed)
        }
        return nil
    }

    static func getDivX(lineChart: LineChartView,
                        analysis: GpxTrackAnalysis,
                        axisType: GPXDataSetAxisType,
                        calcWithoutGaps: Bool) -> Double {
        getDivX(lineChart: lineChart,
                analysis: analysis,
                axisType: axisType,
                calcWithoutGaps: calcWithoutGaps,
                distanceAxisMeters: nil)
    }

    private static func getDivX(lineChart: LineChartView,
                                analysis: GpxTrackAnalysis,
                                axisType: GPXDataSetAxisType,
                                calcWithoutGaps: Bool,
                                distanceAxisMeters: Double?) -> Double {
        let xAxis: XAxis = lineChart.xAxis
        if axisType == .time && analysis.isTimeSpecified() {
            return setupXAxisTime(xAxis: xAxis,
                                  timeSpan: Int64(calcWithoutGaps ? analysis.timeSpanWithoutGaps : analysis.timeSpan))
        } else if axisType == .timeOfDay && analysis.isTimeSpecified() {
            return setupXAxisTimeOfDay(xAxis: xAxis,
                                       startTime: Int64(analysis.startTime))
        } else {
            return setupAxisDistance(axisBase: xAxis,
                                     meters: distanceAxisMeters
                                     ?? Double(calcWithoutGaps ? analysis.totalDistanceWithoutGaps : analysis.totalDistance))
        }
    }

    static func getYAxis(chart: LineChartView, textColor: UIColor, useRightAxis: Bool) -> YAxis {
        let yAxis: YAxis = useRightAxis ? chart.rightAxis : chart.leftAxis
        yAxis.enabled = true
        yAxis.labelTextColor = textColor
        yAxis.labelBackgroundColor = UIColor.chartAxisValueBg
        return yAxis
    }

    static func getPointAttributeValues(key: String,
                                        pointAttributes: [PointAttributes],
                                        axisType: GPXDataSetAxisType,
                                        divX: Double,
                                        mulY: Double,
                                        divY: Double,
                                        calcWithoutGaps: Bool) -> [ChartDataEntry] {
        var values: [ChartDataEntry] = []
        var currentX: Double = 0

        for i in 0..<pointAttributes.count {
            
            let attribute: PointAttributes = pointAttributes[i]
            let stepX: Double = Double(axisType == .time || axisType == .timeOfDay ? attribute.timeDiff : attribute.distance)
            if i == 0 || stepX > 0 {
                if !(calcWithoutGaps && attribute.firstPoint) {
                    currentX += stepX / divX
                }
                if attribute.hasValidValue(tag: key) {
                    let value: Float = attribute.getAttributeValue(tag: key)
                    var currentY: Float = divY.isNaN ? value * Float(mulY) : Float(divY) / value
                    if currentY < 0 || currentY.isInfinite {
                        currentY = 0
                    }
                    if attribute.firstPoint && currentY != 0 {
                        values.append(ChartDataEntry(x: currentX, y: 0))
                    }
                    values.append(ChartDataEntry(x: currentX, y: Double(currentY)))
                    if attribute.lastPoint && currentY != 0 {
                        values.append(ChartDataEntry(x: currentX, y: 0))
                    }
                }
            }
        }
        return values
    }

    static func setupDataSet(dataSet: OrderedLineDataSet,
                             color: UIColor,
                             fillColor: UIColor,
                             drawFilled: Bool,
                             drawCircles: Bool,
                             useRightAxis: Bool) {
        if drawCircles {
            dataSet.setCircleColor(color)
            dataSet.circleRadius = 3
            dataSet.circleHoleColor = UIColor.black
            dataSet.circleHoleRadius = 2
            dataSet.drawCircleHoleEnabled = false
            dataSet.drawCirclesEnabled = true
            dataSet.setColor(UIColor.black)
        } else {
            dataSet.drawCirclesEnabled = false
            dataSet.drawCircleHoleEnabled = false
            dataSet.setColor(color)
        }
        dataSet.lineWidth = 1
        if drawFilled && !drawCircles {
            dataSet.fillAlpha = 0.1
            dataSet.fillColor = fillColor
        }
        dataSet.drawFilledEnabled = drawFilled && !drawCircles
        dataSet.drawValuesEnabled = false
        if drawCircles {
            dataSet.highlightEnabled = false
            dataSet.drawVerticalHighlightIndicatorEnabled = false
            dataSet.drawHorizontalHighlightIndicatorEnabled = false
        } else {
            dataSet.valueFont = UIFont.systemFont(ofSize: 9)
            dataSet.formLineWidth = 1
            dataSet.formSize = 15
            dataSet.highlightEnabled = true
            dataSet.drawVerticalHighlightIndicatorEnabled = true
            dataSet.drawHorizontalHighlightIndicatorEnabled = false
            dataSet.highlightColor = .chartSliderLine
        }
        if useRightAxis {
            dataSet.axisDependency = YAxis.AxisDependency.right
        }
    }

    static func getDataSets(chartView: LineChartView?,
                            analysis: GpxTrackAnalysis?,
                            firstType: GPXDataSetType,
                            secondType: GPXDataSetType,
                            gpxDataSetAxisType: GPXDataSetAxisType,
                            calcWithoutGaps: Bool) -> [LineChartDataSet] {
        getDataSets(chartView: chartView,
                    analysis: analysis,
                    firstType: firstType,
                    secondType: secondType,
                    gpxDataSetAxisType: gpxDataSetAxisType,
                    calcWithoutGaps: calcWithoutGaps,
                    distanceLayout: nil)
    }

    private static func getDataSets(chartView: LineChartView?,
                                    analysis: GpxTrackAnalysis?,
                                    firstType: GPXDataSetType,
                                    secondType: GPXDataSetType,
                                    gpxDataSetAxisType: GPXDataSetAxisType,
                                    calcWithoutGaps: Bool,
                                    distanceLayout: RouteChartDistanceLayout?) -> [LineChartDataSet] {
        guard let chartView, let analysis else {
            return [LineChartDataSet]()
        }
        var result = [LineChartDataSet]()
        if secondType == .none {
            if let dataSet = getDataSet(chartView: chartView,
                                        analysis: analysis,
                                        type: firstType,
                                        otherType: nil,
                                        gpxDataSetAxisType: gpxDataSetAxisType,
                                        calcWithoutGaps: calcWithoutGaps,
                                        distanceLayout: distanceLayout,
                                        useRightAxis: false) {
                result.append(dataSet)
            }
        } else {
            let dataSet1 = getDataSet(chartView: chartView,
                                      analysis: analysis,
                                      type: firstType,
                                      otherType: secondType,
                                      gpxDataSetAxisType: gpxDataSetAxisType,
                                      calcWithoutGaps: calcWithoutGaps,
                                      distanceLayout: distanceLayout,
                                      useRightAxis: false)
            let dataSet2 = getDataSet(chartView: chartView,
                                      analysis: analysis,
                                      type: secondType,
                                      otherType: firstType,
                                      gpxDataSetAxisType: gpxDataSetAxisType,
                                      calcWithoutGaps: calcWithoutGaps,
                                      distanceLayout: distanceLayout,
                                      useRightAxis: true)
            guard let dataSet1 else {
                if let dataSet2 {
                    result.append(dataSet2)
                }
                return result
            }
            guard let dataSet2 else {
                result.append(dataSet1)
                return result
            }

            if dataSet1.priority < dataSet2.priority {
                result.append(dataSet2)
                result.append(dataSet1)
            } else {
                result.append(dataSet1)
                result.append(dataSet2)
            }
        }
        /* Do not show extremums because of too heavy approximation
         if ((firstType == GPXDataSetType.ALTITUDE || secondType == GPXDataSetType.ALTITUDE)
         && PluginsHelper.isActive(OsmandDevelopmentPlugin.class)) {
         OrderedLineDataSet dataSet = getDataSet(app, chart, analysis, GPXDataSetType.ALTITUDE_EXTRM, calcWithoutGaps, false);
         if (dataSet != null) {
         result.add(dataSet);
         }
         }
         */
        return result
    }
    
    private static func getDataSet(chartView: LineChartView,
                                   analysis: GpxTrackAnalysis,
                                   type: GPXDataSetType,
                                   otherType: GPXDataSetType?,
                                   gpxDataSetAxisType: GPXDataSetAxisType,
                                   calcWithoutGaps: Bool,
                                   distanceLayout: RouteChartDistanceLayout?,
                                   useRightAxis: Bool) -> OrderedLineDataSet? {
        switch type {
        case .altitude:
            return createGPXElevationDataSet(chartView: chartView,
                                             analysis: analysis,
                                             graphType: type,
                                             axisType: gpxDataSetAxisType,
                                             useRightAxis: useRightAxis,
                                             drawFilled: true,
                                             calcWithoutGaps: calcWithoutGaps,
                                             distanceLayout: distanceLayout)
        case .slope:
            return createGPXSlopeDataSet(chartView: chartView,
                                         analysis: analysis,
                                         graphType: type,
                                         axisType: gpxDataSetAxisType,
                                         eleValues: nil,
                                         useRightAxis: useRightAxis,
                                         drawFilled: true,
                                         calcWithoutGaps: calcWithoutGaps,
                                         distanceAxisMeters: distanceLayout?.totalDistance)
        case .speed:
            return createGPXSpeedDataSet(chartView: chartView,
                                         analysis: analysis,
                                         graphType: type,
                                         axisType: gpxDataSetAxisType,
                                         useRightAxis: useRightAxis,
                                         setYAxisMinimum: true,
                                         drawFilled: true,
                                         calcWithoutGaps: calcWithoutGaps,
                                         distanceAxisMeters: distanceLayout?.totalDistance)
        default:
            return OAPluginsHelper.getOrderedLineDataSet(chart: chartView,
                                                         analysis: analysis,
                                                         graphType: type,
                                                         axisType: gpxDataSetAxisType,
                                                         calcWithoutGaps: calcWithoutGaps,
                                                         useRightAxis: useRightAxis)
        }
    }

    private static func buildStatisticChart(chartView: HorizontalBarChartView,
                                            routeStatistics: OARouteStatistics,
                                            analysis: GpxTrackAnalysis,
                                            calcWithoutGaps: Bool,
                                            distanceLayout: RouteChartDistanceLayout?,
                                            useRightAxis: Bool,
                                            nightMode: Bool) -> BarChartData? {
        let xAxis = chartView.xAxis
        xAxis.enabled = false

        var yAxis: YAxis
        if useRightAxis {
            yAxis = chartView.rightAxis
            yAxis.enabled = true
        } else {
            yAxis = chartView.leftAxis
        }
        let sourceDistance = Double(routeStatistics.totalDistance)
        let analysisDistance = Double(calcWithoutGaps ? analysis.totalDistanceWithoutGaps : analysis.totalDistance)
        let targetDistance = distanceLayout?.totalDistance
            ?? (analysisDistance.isFinite && analysisDistance > 0 ? analysisDistance : sourceDistance)
        let targetNonGapDistance = distanceLayout?.nonGapDistance ?? targetDistance
        let distanceScale = sourceDistance.isFinite && sourceDistance > 0 ? targetNonGapDistance / sourceDistance : 1
        let divX = setupAxisDistance(axisBase: yAxis, meters: targetDistance)
        let segments = routeStatistics.elements
        var elements = [StatisticChartElement]()
        var entries = [BarChartDataEntry]()

        if let segments {
            elements = segments.map { segment in
                StatisticChartElement(propertyName: segment.getUserPropertyName(),
                                      distance: Double(segment.distance) * distanceScale,
                                      color: NSUIColor(cgColor: UIColor(argbValue: UInt32(segment.color)).cgColor))
            }
        }
        if let distanceLayout {
            elements = statisticChartElements(elements, inserting: distanceLayout.gaps)
        }
        guard !elements.isEmpty else {
            chartView.rightAxis.axisMaximum = 0
            chartView.leftAxis.axisMaximum = 0
            return nil
        }

        let stacks = elements.map { $0.distance / divX }
        let colors = elements.map(\.color)

        entries.append(BarChartDataEntry(x: 0, yValues: stacks, data: elements.map(\.propertyName)))

        let barDataSet = BarChartDataSet(entries: entries, label: "")
        barDataSet.colors = colors
        barDataSet.highlightColor = UIColor(rgbValue: color_primary_purple)

        let dataSet = BarChartData(dataSet: barDataSet)
        dataSet.setDrawValues(false)
        dataSet.barWidth = 1

        chartView.rightAxis.axisMaximum = dataSet.yMax
        chartView.leftAxis.axisMaximum = dataSet.yMax
        return dataSet
    }

    private static func statisticChartElements(_ elements: [StatisticChartElement],
                                                inserting gaps: [RouteChartGap]) -> [StatisticChartElement] {
        let gapPositionTolerance = Self.gapPositionTolerance
        var result = [StatisticChartElement]()
        var gapIndex = 0
        var nonGapPosition = 0.0

        for element in elements {
            var remainingDistance = element.distance
            while gapIndex < gaps.count {
                let gap = gaps[gapIndex]
                let distanceBeforeGap = max(gap.position - nonGapPosition, 0)
                guard distanceBeforeGap <= remainingDistance + gapPositionTolerance else { break }
                if distanceBeforeGap > 0 {
                    let coloredDistance = min(distanceBeforeGap, remainingDistance)
                    if coloredDistance > 0 {
                        result.append(StatisticChartElement(propertyName: element.propertyName, distance: coloredDistance, color: element.color))
                        remainingDistance -= coloredDistance
                        nonGapPosition += coloredDistance
                    }
                }
                result.append(StatisticChartElement(propertyName: nil,
                                                    distance: gap.distance,
                                                    color: .clear))
                gapIndex += 1
            }
            if remainingDistance > 0 {
                result.append(StatisticChartElement(propertyName: element.propertyName, distance: remainingDistance, color: element.color))
                nonGapPosition += remainingDistance
            }
        }
        return result
    }

    private static func createGPXElevationDataSet(chartView: LineChartView,
                                                  analysis: GpxTrackAnalysis,
                                                  graphType: GPXDataSetType,
                                                  axisType: GPXDataSetAxisType,
                                                  useRightAxis: Bool,
                                                  drawFilled: Bool,
                                                  calcWithoutGaps: Bool,
                                                  distanceLayout: RouteChartDistanceLayout?) -> OrderedLineDataSet {
        let useFeet: Bool = OAAltitudeMetricsConstant.shouldUseFeet(OAAppSettings.sharedManager().altitudeMetric.get())
        let convEle: Double = useFeet ? 3.28084 : 1.0
        let divX: Double = getDivX(lineChart: chartView,
                                   analysis: analysis,
                                   axisType: axisType,
                                   calcWithoutGaps: calcWithoutGaps,
                                   distanceAxisMeters: distanceLayout?.totalDistance)
        let mainUnitY: String = graphType.getMainUnitY()
        let yAxis = getYAxis(chart: chartView,
                             textColor: .chartTextColorElevation,
                             useRightAxis: useRightAxis)
        yAxis.granularity = 1
        yAxis.resetCustomAxisMin()
        yAxis.valueFormatter = ValueFormatterLocal(formatX: nil, unitsX: mainUnitY)
        let values = calculateElevationArray(analysis: analysis,
                                             axisType: axisType,
                                             divX: divX,
                                             convEle: convEle,
                                             useGeneralTrackPoints: true,
                                             calcWithoutGaps: calcWithoutGaps,
                                             pointDistances: axisType == .distance ? distanceLayout?.pointDistances : nil)
        let dataSet = OrderedLineDataSet(entries: values,
                                         label: "",
                                         dataSetType: graphType,
                                         dataSetAxisType: axisType,
                                         leftAxis: !useRightAxis)
        dataSet.priority = Float((analysis.avgElevation - analysis.minElevation) * convEle)
        dataSet.divX = divX
        dataSet.units = mainUnitY

        let color = graphType.getFillColor()
        setupDataSet(dataSet: dataSet,
                     color: color,
                     fillColor: color,
                     drawFilled: drawFilled,
                     drawCircles: false,
                     useRightAxis: useRightAxis)
        dataSet.fillFormatter = HeightFormatter()
        return dataSet
    }

    private static func createGPXSlopeDataSet(chartView: LineChartView,
                                              analysis: GpxTrackAnalysis,
                                              graphType: GPXDataSetType,
                                              axisType: GPXDataSetAxisType,
                                              eleValues: [ChartDataEntry]?,
                                              useRightAxis: Bool,
                                              drawFilled: Bool,
                                              calcWithoutGaps: Bool,
                                              distanceAxisMeters: Double?) -> OrderedLineDataSet? {
        let useFeet: Bool = OAAltitudeMetricsConstant.shouldUseFeet(OAAppSettings.sharedManager().altitudeMetric.get())
        let convEle: Double = useFeet ? 3.28084 : 1.0
        let totalDistance = distanceAxisMeters
            ?? Double(calcWithoutGaps ? analysis.totalDistanceWithoutGaps : analysis.totalDistance)
        let divX: Double = getDivX(lineChart: chartView,
                                   analysis: analysis,
                                   axisType: axisType,
                                   calcWithoutGaps: calcWithoutGaps,
                                   distanceAxisMeters: distanceAxisMeters)
        let mainUnitY: String = graphType.getMainUnitY()
        let yAxis: YAxis = getYAxis(chart: chartView,
                                    textColor: UIColor.chartTextColorSlope,
                                    useRightAxis: useRightAxis)
        yAxis.granularity = 1.0
        yAxis.resetCustomAxisMin()
        yAxis.valueFormatter = ValueFormatterLocal(formatX: nil, unitsX: mainUnitY)

        var values = [ChartDataEntry]()
        if let eleValues {
            for e in eleValues {
                values.append(ChartDataEntry(x: e.x * divX, y: e.y / convEle))
            }
        } else {
            values = calculateElevationArray(analysis: analysis,
                                             axisType: .distance,
                                             divX: 1.0,
                                             convEle: 1.0,
                                             useGeneralTrackPoints: false,
                                             calcWithoutGaps: calcWithoutGaps,
                                             pointDistances: nil)
        }

        if values.isEmpty {
            if useRightAxis {
                yAxis.enabled = false
            }
            return nil
        }

        var lastIndex = values.count - 1
        var step: Double = 5
        var l: Int = 10

        while l > 0 && totalDistance / step > Self.maxChartDataItems {
            step = max(step, totalDistance / Double(values.count * l))
            l -= 1
        }

        let interpolator = GPXInterpolator(pointsCount: values.count, totalLength: totalDistance, step: step,
                                           getX: { index in return values[index].x },
                                           getY: { index in return values[index].y })
        interpolator.interpolate()

        let calculatedDist = interpolator.getCalculatedX()
        let calculatedH = interpolator.getCalculatedY()
        if calculatedDist.isEmpty || calculatedH.isEmpty {
            return nil
        }

        let slopeProximity: Double = max(20, step * 2)
        if totalDistance - slopeProximity < 0 {
            if useRightAxis {
                yAxis.enabled = false
            }
            return nil
        }

        var calculatedSlopeDist: [Double] = Array(repeating: 0, count: Int((totalDistance / step)) + 1)
        var calculatedSlope: [Double] = Array(repeating: 0, count: Int((totalDistance / step)) + 1)
        let threshold = max(2, Int((slopeProximity / step) / 2))

        if calculatedSlopeDist.count <= 4 {
            return nil
        }
        for k in 0..<calculatedSlopeDist.count {
            calculatedSlopeDist[k] = calculatedDist[k]

            if k < threshold {
                calculatedSlope[k] = (-1.5 * calculatedH[k] + 2.0 * calculatedH[k + 1] - 0.5 * calculatedH[k + 2]) * 100 / step
            } else if k >= calculatedSlopeDist.count - threshold {
                calculatedSlope[k] = (0.5 * calculatedH[k - 2] - 2.0 * calculatedH[k - 1] + 1.5 * calculatedH[k]) * 100 / step
            } else {
                calculatedSlope[k] = (calculatedH[threshold + k] - calculatedH[k - threshold]) * 100 / slopeProximity
            }
            if calculatedSlope[k].isNaN { // }|| abs(calculatedSlope[k]) > 1000 {
                calculatedSlope[k] = 0
            }
        }

        var slopeValues = [ChartDataEntry]()
        var prevSlope: Double = -80000
        var slope: Double
        var x: Double
        var lastXSameY: Double = 0
        var hasSameY = false
        var lastEntry: ChartDataEntry?
        lastIndex = calculatedSlopeDist.count - 1
        let timeSpanInSeconds = Double(analysis.timeSpan) / 1000.0
        for i in 0..<calculatedSlopeDist.count {
            if (axisType == .timeOfDay || axisType == .time), analysis.isTimeSpecified() {
                x = (timeSpanInSeconds * Double(i)) / Double(calculatedSlopeDist.count)
            } else {
                x = calculatedSlopeDist[i] / divX
            }
            slope = calculatedSlope[i]
            if prevSlope != -80000 {
                if prevSlope == slope && i < lastIndex {
                    hasSameY = true
                    lastXSameY = x
                    continue
                }
                if hasSameY, let lastEntry {
                    slopeValues.append(ChartDataEntry(x: lastXSameY, y: lastEntry.y))
                }
                hasSameY = false
            }
            prevSlope = slope
            lastEntry = ChartDataEntry(x: x, y: slope)
            if let lastEntry {
                slopeValues.append(lastEntry)
            }
        }

        let dataSet = OrderedLineDataSet(entries: slopeValues,
                                         label: "",
                                         dataSetType: .slope,
                                         dataSetAxisType: axisType,
                                         leftAxis: !useRightAxis)
        dataSet.divX = divX
        dataSet.units = mainUnitY

        let color = graphType.getFillColor()
        GpxUIHelper.setupDataSet(dataSet: dataSet,
                                 color: color,
                                 fillColor: color,
                                 drawFilled: drawFilled,
                                 drawCircles: false,
                                 useRightAxis: useRightAxis)
        return dataSet
    }

    private static func setupAxisDistance(axisBase: AxisBase, meters: Double) -> Double {
        let settings: OAAppSettings = OAAppSettings.sharedManager()
        let mc: EOAMetricsConstant = settings.metricSystem.get()
        var divX: Double = 0

        var maximumFractionDigits: Int?
        var granularity: Double = 1
        var mainUnitStr: String
        var mainUnitInMeters: Double
        if mc == EOAMetricsConstant.KILOMETERS_AND_METERS {
            mainUnitStr = OAUtilities.getLocalizedString("km")
            mainUnitInMeters = GpxUIHelper.metersInKilometer
        } else if mc == EOAMetricsConstant.NAUTICAL_MILES_AND_METERS || mc == EOAMetricsConstant.NAUTICAL_MILES_AND_FEET {
            mainUnitStr = OAUtilities.getLocalizedString("nm")
            mainUnitInMeters = GpxUIHelper.metersInOneNauticalmile
        } else {
            mainUnitStr = OAUtilities.getLocalizedString("mile")
            mainUnitInMeters = GpxUIHelper.metersInOneMile
        }
        if meters > 9.99 * mainUnitInMeters {
            maximumFractionDigits = 1
            granularity = 0.1
        }
        if meters >= 100 * mainUnitInMeters ||
            meters > 9.99 * mainUnitInMeters ||
                meters > 0.999 * mainUnitInMeters ||
            mc == EOAMetricsConstant.MILES_AND_FEET && meters > 0.249 * mainUnitInMeters ||
            mc == EOAMetricsConstant.MILES_AND_METERS && meters > 0.249 * mainUnitInMeters ||
            mc == EOAMetricsConstant.MILES_AND_YARDS && meters > 0.249 * mainUnitInMeters ||
            mc == EOAMetricsConstant.NAUTICAL_MILES_AND_METERS && meters > 0.99 * mainUnitInMeters ||
            mc == EOAMetricsConstant.NAUTICAL_MILES_AND_FEET && meters > 0.99 * mainUnitInMeters {

            divX = mainUnitInMeters
            if maximumFractionDigits == nil {
                maximumFractionDigits = 2
                granularity = 0.01
            }
        } else {
            maximumFractionDigits = nil
            granularity = 1
            if mc == EOAMetricsConstant.KILOMETERS_AND_METERS || mc == EOAMetricsConstant.MILES_AND_METERS {
                divX = 1
                mainUnitStr = OAUtilities.getLocalizedString("m")
            } else if mc == EOAMetricsConstant.MILES_AND_FEET || mc == EOAMetricsConstant.NAUTICAL_MILES_AND_FEET {
                divX = Double(1.0 / GpxUIHelper.feetInOneMeter)
                mainUnitStr = OAUtilities.getLocalizedString("foot")
            } else if mc == EOAMetricsConstant.MILES_AND_YARDS {
                divX = Double(1.0 / GpxUIHelper.yardsInOneMeter)
                mainUnitStr = OAUtilities.getLocalizedString("yard")
            } else {
                divX = 1.0
                mainUnitStr = OAUtilities.getLocalizedString("m")
            }
        }

        axisBase.granularity = granularity
        axisBase.valueFormatter = DistanceValueFormatter(maximumFractionDigits: maximumFractionDigits,
                                                         unitsX: mainUnitStr)

        return divX
    }

    private static func calculateElevationArray(analysis: GpxTrackAnalysis, 
                                                axisType: GPXDataSetAxisType,
                                                divX: Double,
                                                convEle: Double,
                                                useGeneralTrackPoints: Bool,
                                                calcWithoutGaps: Bool,
                                                pointDistances: [Double]?) -> [ChartDataEntry] {
        var values: [ChartDataEntry] = []
        if !analysis.hasElevationData() {
            return values
        }
        var nextX: Double = 0
        var nextY: Double
        var elev: Double
        var prevElevOrig: Double = -80000
        var prevElev: Double = 0
        var i: Int = -1
        let lastIndex: Int = analysis.pointAttributes.count - 1
        var lastEntry: ChartDataEntry?
        var lastXSameY: Double = -1
        var hasSameY = false
        var x: Double
        for e in analysis.pointAttributes {
            guard let e = e as? OsmAndShared.PointAttributes else { continue }
            i += 1
            if axisType == .time || axisType == .timeOfDay {
                x = Double(e.timeDiff)
            } else {
                x = Double(e.distance)
            }
            if x >= 0 {
                if let pointDistances, pointDistances.indices.contains(i) {
                    nextX = pointDistances[i] / divX
                } else if !(calcWithoutGaps && e.firstPoint && lastEntry != nil) {
                    nextX += x / divX
                }
                if !e.elevation.isNaN {
                    elev = Double(e.elevation)
                    if prevElevOrig != -80000 {
                        if elev > prevElevOrig {
                            // elev -= 1
                        } else if prevElevOrig == elev && i < lastIndex {
                            hasSameY = true
                            lastXSameY = nextX
                            continue
                        }
                        if prevElev == elev && i < lastIndex {
                            hasSameY = true
                            lastXSameY = nextX
                            continue
                        }
                        if hasSameY, let lastEntry {
                            values.append(ChartDataEntry(x: lastXSameY, y: lastEntry.y))
                        }
                        hasSameY = false
                    }
                    if useGeneralTrackPoints, e.firstPoint, let lastEntry {
                        values.append(ChartDataEntry(x: nextX, y: lastEntry.y))
                    }
                    prevElevOrig = Double(e.elevation)
                    prevElev = elev
                    nextY = elev * convEle
                    lastEntry = ChartDataEntry(x: nextX, y: nextY)
                    if let lastEntry {
                        values.append(lastEntry)
                    }
                }
            }
        }
        return values
    }

    private static func createGPXSpeedDataSet(chartView: LineChartView,
                                              analysis: GpxTrackAnalysis,
                                              graphType: GPXDataSetType,
                                              axisType: GPXDataSetAxisType,
                                              useRightAxis: Bool,
                                              setYAxisMinimum: Bool,
                                              drawFilled: Bool,
                                              calcWithoutGaps: Bool,
                                              distanceAxisMeters: Double?) -> OrderedLineDataSet {
        let divX: Double = getDivX(lineChart: chartView,
                                   analysis: analysis,
                                   axisType: axisType,
                                   calcWithoutGaps: calcWithoutGaps,
                                   distanceAxisMeters: distanceAxisMeters)

        let pair: Pair<Double, Double>? = getScalingY(graphType)
        let mulSpeed: Double = pair?.first ?? Double.nan
        let divSpeed: Double = pair?.second ?? Double.nan
        let yAxis = getYAxis(chart: chartView,
                             textColor: .chartTextColorSpeed,
                             useRightAxis: useRightAxis)

        if setYAxisMinimum {
            yAxis.axisMinimum = 0.0
        } else {
            yAxis.resetCustomAxisMin()
        }
        var dateKey = graphType.getDatakey()
        if case .speed = graphType {
            dateKey = "point_speed"
        }

        let values = getPointAttributeValues(key: dateKey,
                                             pointAttributes: analysis.pointAttributes as! [PointAttributes],
                                             axisType: axisType,
                                             divX: divX,
                                             mulY: mulSpeed,
                                             divY: divSpeed,
                                             calcWithoutGaps: calcWithoutGaps)

        let dataSet = OrderedLineDataSet(entries: values,
                                         label: "",
                                         dataSetType: graphType,
                                         dataSetAxisType: axisType,
                                         leftAxis: !useRightAxis)
        let mainUnitY: String = graphType.getMainUnitY()

        yAxis.valueFormatter = ValueFormatterLocal(formatX: dataSet.yMax < 3 ? "%.0f" : nil, unitsX: mainUnitY)

        if divSpeed.isNaN {
            dataSet.priority = analysis.avgSpeed * Float(mulSpeed)
        } else {
            dataSet.priority = Float(divSpeed) / analysis.avgSpeed
        }
        dataSet.divX = divX
        dataSet.units = mainUnitY

        let color = graphType.getFillColor()
        GpxUIHelper.setupDataSet(dataSet: dataSet,
                                 color: color,
                                 fillColor: color,
                                 drawFilled: drawFilled,
                                 drawCircles: false,
                                 useRightAxis: useRightAxis)
        return dataSet
    }

    private static func setupXAxisTime(xAxis: XAxis, timeSpan: Int64) -> Double {
        let useHours: Bool = timeSpan / 3600000 > 0
        xAxis.granularity = 1
        xAxis.valueFormatter = TimeFormatter(useHours: useHours)
        return 1
    }

    private static func setupXAxisTimeOfDay(xAxis: XAxis, startTime: Int64) -> Double {
        xAxis.granularity = 1
        xAxis.valueFormatter = TimeSpanFormatter(startTime: startTime)
        return 1
    }
}
