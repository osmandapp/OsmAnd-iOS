// Copyright © 2026 OsmAnd. All rights reserved.

import OsmAndShared
import SwiftUI

struct ActivityView: View {
    private enum Constants {
        static let contentSpacing: CGFloat = 6
        static let contentPadding: CGFloat = 10
        static let dynamicIslandPadding: CGFloat = 0
        static let detailsItemSpacing: CGFloat = 12
        static let expandedStatusItemSpacing: CGFloat = 6
        static let detailsSpacerMinLength: CGFloat = 0
        static let descriptionTextSpacing: CGFloat = 2
        static let metricLabelSpacing: CGFloat = 2
        static let metricsSpacerMinLength: CGFloat = 8
        static let symbolSize: CGFloat = 42
        static let expandedStatusSymbolSize: CGFloat = 28
        static let progressBarHeight: CGFloat = 4
        static let progressBarBackgroundOpacity = 0.12
        static let progressPercentageDecimalPlaces = 0
        static let singleLineLimit = 1
        static let metricValueMinimumScaleFactor: CGFloat = 0.7
    }

    static let expandedHorizontalPadding: CGFloat = 16

    let attributes: LiveActivityAttributes
    let state: LiveActivityContent
    var isDynamicIsland = false
    var isDataOutdated = false

    var body: some View {
        applyLiveActivityStyle(to: contentView)
    }

    var expandedRecordingHeaderView: some View {
        applyLiveActivityStyle(
            to: ViewThatFits(in: .horizontal) {
                activityDetailsView()
                activityDetailsView(isProminentSpeed: false)
                    .dynamicTypeSize(...DynamicTypeSize.large)
                activityDetailsView(isProminentSpeed: false)
                    .dynamicTypeSize(...DynamicTypeSize.small)
            }
            .minimumScaleFactor(Constants.metricValueMinimumScaleFactor)
            .padding(.horizontal, Self.expandedHorizontalPadding)
        )
    }

    private var isExpandedRecording: Bool {
        isDynamicIsland && attributes.kind == .recording
    }

    private var showsRecordingSpeed: Bool {
        attributes.kind == .recording && !isDataOutdated && !state.isLocationUnavailable && !state.speedText.isEmpty
    }

    private var contentView: some View {
        VStack(alignment: .leading, spacing: Constants.contentSpacing) {
            if !isDynamicIsland {
                headerView
            }
            if !isExpandedRecording {
                activityDetailsView()
                    .padding(.leading, isDynamicIsland && state.phase == .paused ? Self.expandedHorizontalPadding : Constants.dynamicIslandPadding)
            }
            if !state.isLocationUnavailable, let progress = state.progress {
                routeProgressView(progress)
            }
            if !state.isLocationUnavailable || attributes.kind == .recording {
                tripMetricsView
                    .padding(.horizontal, isDynamicIsland && attributes.kind == .navigation ? Self.expandedHorizontalPadding : Constants.dynamicIslandPadding)
            }
        }
        .padding(isDynamicIsland ? Constants.dynamicIslandPadding : Constants.contentPadding)
        .padding(.horizontal, isExpandedRecording ? Self.expandedHorizontalPadding : Constants.dynamicIslandPadding)
    }

    private var activityDescriptionAccessibilityLabel: String {
        let title = attributes.kind == .recording ? state.accessibilityTitle(for: .recording) : ""
        let distance = !state.isLocationUnavailable && attributes.kind == .navigation && state.phase != .paused ? state.turnDistanceText : ""
        let distanceDescription = distance.isEmpty ? "" : "\(state.localizedString("shared_string_distance")): \(distance)"
        return [title, distanceDescription, state.displayedSubtitle].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    private var recordingElevationAccessibilityLabel: String {
        let uphill = String(format: state.localizedString("ltr_or_rtl_combine_via_colon"), state.localizedString("map_widget_trip_recording_uphill"), state.uphillText)
        let downhill = String(format: state.localizedString("ltr_or_rtl_combine_via_colon"), state.localizedString("map_widget_trip_recording_downhill"), state.downhillText)
        return String(format: state.localizedString("ltr_or_rtl_combine_via_comma"), uphill, downhill)
    }

    private var appNameView: some View {
        Text(attributes.appName)
            .font(.subheadline.bold())
            .foregroundStyle(LiveActivityColors.accent)
    }

    private var activityDescriptionView: some View {
        VStack(alignment: .leading, spacing: Constants.descriptionTextSpacing) {
            if !state.isLocationUnavailable, attributes.kind == .navigation, !state.turnDistanceText.isEmpty, !isDynamicIsland, state.phase != .paused {
                turnDistanceView
            }
            activityTitleView
            if !state.displayedSubtitle.isEmpty {
                activitySubtitleView
            }
        }
        .accessibilityElement(children: .ignore)
        // Keep the recording title separately focusable; navigation instructions are read by the symbol.
        .accessibilityLabel(activityDescriptionAccessibilityLabel)
        .accessibilityHidden(activityDescriptionAccessibilityLabel.isEmpty)
    }

    private var activityTitleView: some View {
        let title = state.isLocationUnavailable ? state.localizedText("shared_string_location_unknown") : Text(verbatim: state.title)
        return title
            .font(.subheadline.weight(.semibold))
            .lineLimit(Constants.singleLineLimit)
    }

    private var tripMetricsRowView: some View {
        HStack(alignment: .firstTextBaseline) {
            distanceView
            Spacer(minLength: Constants.metricsSpacerMinLength)
            durationView
            if attributes.kind == .recording, !state.uphillText.isEmpty, !state.downhillText.isEmpty {
                Spacer(minLength: Constants.metricsSpacerMinLength)
                recordingElevationView
            } else if !isDataOutdated, !state.isLocationUnavailable, let arrivalTime = state.arrivalTime {
                Spacer(minLength: Constants.metricsSpacerMinLength)
                arrivalTimeView(arrivalTime)
            }
        }
    }

    private var distanceView: some View {
        metricView(state.distanceText, label: state.localizedText("shared_string_distance"))
            .accessibilityLabel(state.localizedString(attributes.kind == .navigation ? "map_widget_distance_to_destination" : "shared_string_distance"))
    }

    private var durationView: some View {
        let label = state.localizedText(attributes.kind == .navigation ? "shared_string_time" : "map_widget_trip_recording_duration")
        return metricView(state.durationText, label: label)
            .accessibilityLabel(state.localizedString(attributes.kind == .navigation ? "map_widget_time_to_destination" : "map_widget_trip_recording_duration"))
    }

    private var recordingElevationView: some View {
        let format = state.localizedString("ltr_or_rtl_combine_via_slash")
        let uphill = state.localizedString("map_widget_trip_recording_uphill")
        let downhill = state.localizedString("map_widget_trip_recording_downhill")
        return metricView(String(format: format, state.uphillText, state.downhillText),
                          label: Text(verbatim: String(format: format, uphill, downhill)))
            .accessibilityLabel(recordingElevationAccessibilityLabel)
            .accessibilityValue("")
    }

    private var headerView: some View {
        HStack {
            appNameView
            Spacer()
            if attributes.kind == .navigation {
                navigationSummaryView
            }
        }
    }

    private var navigationSummaryView: some View {
        let showsSpeed = !isDataOutdated && !state.isLocationUnavailable && !state.speedText.isEmpty
        let summary = showsSpeed ? Text(verbatim: state.speedText) : state.localizedText("shared_string_navigation")
        return summary
            .font(.caption).foregroundStyle(.secondary).lineLimit(Constants.singleLineLimit)
            .accessibilityLabel(state.localizedString("shared_string_speed"))
            .accessibilityValue(state.speedText)
            .accessibilityHidden(!showsSpeed)
    }

    private var activitySymbolView: some View {
        let symbolSize = isExpandedRecording ? Constants.expandedStatusSymbolSize : Constants.symbolSize
        return ActivitySymbolView(kind: attributes.kind, state: state, isDataOutdated: isDataOutdated)
            .frame(width: symbolSize, height: symbolSize)
            // The adjacent description and metrics already include these details.
            .accessibilityValue("")
    }

    private var turnDistanceView: some View {
        Text(state.turnDistanceText).font(.title3.bold()).monospacedDigit()
    }

    private var activitySubtitleView: some View {
        Text(state.displayedSubtitle)
            .font(.caption).foregroundStyle(.secondary)
            .lineLimit(state.phase == .calculating ? nil : Constants.singleLineLimit)
    }

    @ViewBuilder private var tripMetricsView: some View {
        if attributes.kind == .recording {
            ViewThatFits(in: .horizontal) {
                tripMetricsRowView
                tripMetricsRowView.dynamicTypeSize(...DynamicTypeSize.large)
            }
        } else {
            tripMetricsRowView
        }
    }

    private func activityDetailsView(isProminentSpeed: Bool = true) -> some View {
        HStack(spacing: isExpandedRecording ? Constants.expandedStatusItemSpacing : Constants.detailsItemSpacing) {
            if !isDynamicIsland || isExpandedRecording {
                activitySymbolView
            }
            activityDescriptionView
            Spacer(minLength: Constants.detailsSpacerMinLength)
            if showsRecordingSpeed {
                recordingSpeedView(isProminent: isProminentSpeed)
            }
        }
    }

    private func recordingSpeedView(isProminent: Bool) -> some View {
        metricView(state.speedText, label: state.localizedText("shared_string_speed"), isProminent: isProminent, alignment: .trailing)
    }

    private func applyLiveActivityStyle<Content: View>(to content: Content) -> some View {
        let layoutDirection = state.localizedLayoutDirection
        return content
            // Keep recording content within the Live Activity height limit.
            .dynamicTypeSize(...(attributes.kind == .recording ? DynamicTypeSize.xxLarge : .accessibility5))
            .foregroundStyle(.primary)
            .accessibilityElement(children: .contain)
            .transformEnvironment(\.layoutDirection) { $0 = layoutDirection ?? $0 }
    }

    private func routeProgressView(_ progress: Double) -> some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(Constants.progressBarBackgroundOpacity))
                Capsule().fill(LiveActivityColors.accent).frame(width: geometry.size.width * progress)
            }
        }
        .frame(height: Constants.progressBarHeight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(state.localizedString("shared_string_progress"))
        .accessibilityValue(Text(progress, format: .percent.precision(.fractionLength(Constants.progressPercentageDecimalPlaces))))
    }

    private func arrivalTimeView(_ arrivalTime: Date) -> some View {
        let label = state.localizedText("access_arrival_time")
        return VStack(alignment: .leading, spacing: Constants.metricLabelSpacing) {
            Text(arrivalTime, style: .time)
                .font(.subheadline.bold()).monospacedDigit()
                .lineLimit(Constants.singleLineLimit).minimumScaleFactor(Constants.metricValueMinimumScaleFactor)
            label.font(.caption2).foregroundStyle(.secondary).lineLimit(Constants.singleLineLimit)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(Text(arrivalTime, style: .time))
    }

    private func metricView(_ value: String, label: Text, isProminent: Bool = false, alignment: HorizontalAlignment = .leading) -> some View {
        VStack(alignment: alignment, spacing: Constants.metricLabelSpacing) {
            Text(value.isEmpty ? "—" : value)
                .font(isProminent ? .title2.bold() : .subheadline.bold())
                .monospacedDigit().lineLimit(Constants.singleLineLimit).minimumScaleFactor(Constants.metricValueMinimumScaleFactor)
            label.font(.caption2).foregroundStyle(.secondary).lineLimit(Constants.singleLineLimit)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(value)
        .accessibilityHidden(value.isEmpty)
    }
}

struct ActivityView_Previews: PreviewProvider {
    private enum Constants {
        static let previewWidth: CGFloat = 360
        static let narrowWidth: CGFloat = 320
        static let wideWidth: CGFloat = 430
        static let timeUntilArrival: TimeInterval = 1080
        static let routeProgress = 0.35
    }

    static var previews: some View {
        Group {
            preview(navigation).previewDisplayName("Navigation · dark iOS")
                .preferredColorScheme(.dark)
            preview(navigation).previewDisplayName("Navigation · light iOS")
                .preferredColorScheme(.light)
            preview(recording, kind: .recording).previewDisplayName("Recording")
            preview(pausedNavigation).previewDisplayName("Navigation paused")
            preview(pausedRecording, kind: .recording).previewDisplayName("Recording paused")
            preview(calculating).previewDisplayName("Calculating")
            preview(calculationError).previewDisplayName("Calculation error")
            preview(calculationErrorWithoutLocation, isDataOutdated: true).previewDisplayName("Calculation error · location unavailable")
            preview(navigation, isDataOutdated: true).previewDisplayName("Last known maneuver")
            preview(recording, kind: .recording, isDataOutdated: true).previewDisplayName("Recording · stale location")
            preview(locationUnavailable, isDataOutdated: true).previewDisplayName("Location unavailable")
            preview(recordingLocationUnavailable, kind: .recording, isDataOutdated: true).previewDisplayName("Recording · location unavailable")
            preview(longStreetName, width: Constants.narrowWidth).previewDisplayName("Long text · 320 pt")
            preview(navigation, width: Constants.wideWidth).previewDisplayName("Large text · 430 pt")
                .dynamicTypeSize(.accessibility3)
            preview(rtlNavigation, width: Constants.narrowWidth).previewDisplayName("RTL · 320 pt")
        }
    }

    static var navigation: LiveActivityContent {
        var state = LiveActivityContent()
        state.title = "Turn right"
        state.subtitle = "Shevchenko Boulevard"
        state.turnTypeValue = TurnType.companion.TR
        state.turnDistanceText = "250 m"
        state.distanceText = "12.4 km"
        state.durationText = "18 min"
        state.arrivalTime = Date().addingTimeInterval(Constants.timeUntilArrival)
        state.speedText = "42 km/h"
        state.progress = Constants.routeProgress
        return state
    }

    static var recording: LiveActivityContent {
        var state = LiveActivityContent()
        state.title = "Trip recording"
        state.distanceText = "8.6 km"
        state.durationText = "32 min"
        state.uphillText = "120 m"
        state.downhillText = "80 m"
        state.speedText = "23.8 km/h"
        return state
    }

    static var pausedNavigation: LiveActivityContent {
        var state = navigation
        state.phase = .paused
        state.title = "Paused"
        state.subtitle = ""
        state.turnDistanceText = ""
        state.arrivalTime = nil
        state.progress = nil
        state.speedText = ""
        return state
    }

    static var pausedRecording: LiveActivityContent {
        var state = recording
        state.phase = .paused
        state.title = "Paused"
        state.speedText = ""
        return state
    }

    static var calculating: LiveActivityContent {
        var state = LiveActivityContent()
        state.phase = .calculating
        state.title = "Navigation"
        state.subtitle = "Route calculation..."
        return state
    }

    static var calculationError: LiveActivityContent {
        var state = calculating
        state.subtitle = "Route could not be calculated. Download the missing maps."
        return state
    }

    static var locationUnavailable: LiveActivityContent {
        var state = navigation
        state.isLocationUnavailable = true
        return state
    }

    static var calculationErrorWithoutLocation: LiveActivityContent {
        var state = calculationError
        state.isLocationUnavailable = true
        return state
    }

    static var recordingLocationUnavailable: LiveActivityContent {
        var state = recording
        state.isLocationUnavailable = true
        return state
    }

    static var longStreetName: LiveActivityContent {
        var state = navigation
        state.title = "Im Kreisverkehr die dritte Ausfahrt nehmen"
        state.subtitle = "Bürgermeister-Wilhelm-Drexelius-Straße / Bundesstraße 75"
        state.turnTypeValue = TurnType.companion.RNDB
        state.turnAngle = 270
        state.exitNumber = 3
        state.distanceText = "1,234.5 km"
        state.durationText = "12 h 45 min"
        return state
    }

    static var rtlNavigation: LiveActivityContent {
        var state = navigation
        state.languageCode = "ar"
        state.title = "انعطف يمينًا ثم تابع السير"
        state.subtitle = "شارع الشيخ محمد بن راشد آل مكتوم"
        return state
    }

    static func attributes(_ kind: LiveActivityKind) -> LiveActivityAttributes {
        LiveActivityAttributes(kind: kind, appName: "OsmAnd Maps")
    }

    private static func preview(_ state: LiveActivityContent,
                                kind: LiveActivityKind = .navigation,
                                isDataOutdated: Bool = false,
                                width: CGFloat = Constants.previewWidth) -> some View {
        ActivityView(attributes: attributes(kind), state: state, isDataOutdated: isDataOutdated)
            .frame(width: width)
            .background(LiveActivityColors.lockScreenBackground)
            .environment(\.colorScheme, .dark)
            .previewLayout(.sizeThatFits)
    }
}
