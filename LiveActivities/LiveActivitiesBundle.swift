// Copyright © 2026 OsmAnd. All rights reserved.

import ActivityKit
import CoreFoundation
import SwiftUI
import WidgetKit

@main
struct LiveActivitiesBundle: WidgetBundle {
    var body: some Widget {
        LiveActivityWidget()
    }
}

struct LiveActivityWidget: Widget {
    private enum Constants {
        static let expandedSymbolSize: CGFloat = 36
        static let compactSymbolSize: CGFloat = 22
        static let compactDistanceMaxWidth: CGFloat = 64
        static let compactHorizontalMargin: Double = 8
        static let expandedTextMinimumScaleFactor: CGFloat = 0.7
        static let compactDistanceMinimumScaleFactor: CGFloat = 0.6
        static let singleLineLimit = 1
    }

    var body: some WidgetConfiguration {
        activityConfiguration
    }

    private var activityConfiguration: some WidgetConfiguration {
        ActivityConfiguration(for: LiveActivityAttributes.self) { context in
            lockScreenView(context)
        } dynamicIsland: { context in
            dynamicIsland(context)
        }
    }

    private var compactSlotLayoutDirection: LayoutDirection {
        // RTL mirrored the compact slots on iOS 27.2 Simulator. On iPhone with iOS 27.3, compactLeading stayed on the left.
        if #available(iOS 27.3, *) {
            return .leftToRight
        }

        // The extension's preferred languages can reflect OsmAnd's per-app override.
        let systemLanguages = CFPreferencesCopyValue(
            "AppleLanguages" as CFString,
            kCFPreferencesAnyApplication,
            kCFPreferencesCurrentUser,
            kCFPreferencesCurrentHost
        ) as? [String]
        return systemLanguages?.first.map(Locale.Language.init(identifier:))?.layoutDirection ?? .leftToRight
    }

    private func lockScreenView(_ context: ActivityViewContext<LiveActivityAttributes>) -> some View {
        ActivityView(attributes: context.attributes, state: context.state, isDataOutdated: context.isStale)
            .widgetURL(deepLinkURL(for: context.attributes.kind))
            .background(LiveActivityColors.lockScreenBackground)
            .activityBackgroundTint(LiveActivityColors.lockScreenBackground)
            .activitySystemActionForegroundColor(.white)
            .environment(\.colorScheme, .dark)
    }

    private func dynamicIsland(_ context: ActivityViewContext<LiveActivityAttributes>) -> DynamicIsland {
        let activityLayoutDirection = context.state.localizedLayoutDirection
        let isRightToLeft = activityLayoutDirection == .rightToLeft
        let showsSymbolInLeadingSlot = activityLayoutDirection.map { $0 == compactSlotLayoutDirection } ?? true
        // The expanded leading and trailing regions stay on the same physical sides in RTL.
        let isNavigation = context.attributes.kind == .navigation
        let maneuverPosition: DynamicIslandExpandedRegionPosition = isRightToLeft ? .trailing : .leading
        let expandedView = ActivityView(attributes: context.attributes, state: context.state, isDynamicIsland: true, isDataOutdated: context.isStale)
        return DynamicIsland {
            DynamicIslandExpandedRegion(isNavigation ? maneuverPosition : .center) {
                if isNavigation {
                    expandedManeuverView(context)
                } else {
                    expandedView.expandedRecordingHeaderView
                }
            }
            DynamicIslandExpandedRegion(isRightToLeft ? .leading : .trailing) {
                if isNavigation {
                    expandedTurnDistanceView(context)
                }
            }
            DynamicIslandExpandedRegion(.bottom) {
                expandedView
            }
        } compactLeading: {
            compactRegion(context, showsSymbol: showsSymbolInLeadingSlot)
        } compactTrailing: {
            compactRegion(context, showsSymbol: !showsSymbolInLeadingSlot)
        } minimal: {
            minimalView(context)
        }
        .widgetURL(deepLinkURL(for: context.attributes.kind))
        .keylineTint(LiveActivityColors.accent)
        // Symmetric margins keep the mirrored compact content away from the island edges.
        .contentMargins(.horizontal, Constants.compactHorizontalMargin, for: .compactLeading)
        .contentMargins(.horizontal, Constants.compactHorizontalMargin, for: .compactTrailing)
    }

    private func deepLinkURL(for kind: LiveActivityKind) -> URL? {
        kind == .recording ? DeepLinkAppRoute.tripRecording.url : nil
    }

    private func expandedManeuverView(_ context: ActivityViewContext<LiveActivityAttributes>) -> some View {
        let isPaused = context.state.phase == .paused
        return activitySymbolView(context)
            .frame(width: Constants.expandedSymbolSize, height: Constants.expandedSymbolSize, alignment: isPaused ? .leading : .center)
            .padding(.leading, isPaused ? ActivityView.expandedHorizontalPadding : .zero)
            .environment(\.layoutDirection, context.state.localizedLayoutDirection ?? .leftToRight)
            // The bottom region reads distance and street details separately.
            .accessibilityValue("")
    }

    private func expandedTurnDistanceView(_ context: ActivityViewContext<LiveActivityAttributes>) -> some View {
        Text(displayedDistanceText(context))
            .font(.title3.bold()).monospacedDigit()
            .lineLimit(Constants.singleLineLimit).minimumScaleFactor(Constants.expandedTextMinimumScaleFactor)
            // The bottom region reads the distance with the street details.
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private func compactRegion(_ context: ActivityViewContext<LiveActivityAttributes>, showsSymbol: Bool) -> some View {
        if showsSymbol {
            compactSymbolView(context)
        } else {
            compactDistanceView(context)
        }
    }

    private func compactSymbolView(_ context: ActivityViewContext<LiveActivityAttributes>) -> some View {
        activitySymbolView(context).frame(width: Constants.compactSymbolSize, height: Constants.compactSymbolSize)
    }

    private func compactDistanceView(_ context: ActivityViewContext<LiveActivityAttributes>) -> some View {
        Text(displayedDistanceText(context))
            .font(.caption.bold()).monospacedDigit()
            .lineLimit(Constants.singleLineLimit).minimumScaleFactor(Constants.compactDistanceMinimumScaleFactor)
            .frame(maxWidth: Constants.compactDistanceMaxWidth)
            // The activity symbol includes this distance in its VoiceOver description.
            .accessibilityHidden(true)
    }

    private func minimalView(_ context: ActivityViewContext<LiveActivityAttributes>) -> some View {
        activitySymbolView(context).frame(width: Constants.compactSymbolSize, height: Constants.compactSymbolSize)
    }

    private func activitySymbolView(_ context: ActivityViewContext<LiveActivityAttributes>) -> some View {
        ActivitySymbolView(kind: context.attributes.kind, state: context.state, isDataOutdated: context.isStale)
    }

    private func displayedDistanceText(_ context: ActivityViewContext<LiveActivityAttributes>) -> String {
        if context.attributes.kind == .navigation {
            return context.state.isLocationUnavailable ? "" : context.state.turnDistanceText
        }
        return context.state.distanceText
    }
}

private struct LiveActivityWidget_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            navigationPreview(ActivityView_Previews.navigation).previewDisplayName("Expanded · navigation")
            navigationPreview(ActivityView_Previews.pausedNavigation).previewDisplayName("Expanded · paused")
            navigationPreview(ActivityView_Previews.calculating).previewDisplayName("Expanded · calculating")
            navigationPreview(ActivityView_Previews.calculationError).previewDisplayName("Expanded · error")
            navigationPreview(ActivityView_Previews.calculationErrorWithoutLocation, isDataOutdated: true).previewDisplayName("Expanded · error without location")
            navigationPreview(ActivityView_Previews.navigation, isDataOutdated: true).previewDisplayName("Expanded · stale")
            navigationPreview(ActivityView_Previews.locationUnavailable, isDataOutdated: true).previewDisplayName("Expanded · location unavailable")
            navigationPreview(ActivityView_Previews.longStreetName).previewDisplayName("Expanded · long text")
            navigationPreview(ActivityView_Previews.navigation).previewDisplayName("Expanded · large text")
                .dynamicTypeSize(.accessibility3)
            navigationPreview(ActivityView_Previews.rtlNavigation).previewDisplayName("Expanded · RTL")
                .environment(\.layoutDirection, .rightToLeft)
            ActivityView_Previews.attributes(.recording)
                .previewContext(ActivityView_Previews.recording, viewKind: .dynamicIsland(.expanded))
                .previewDisplayName("Expanded · recording")
            ActivityView_Previews.attributes(.recording)
                .previewContext(ActivityView_Previews.pausedRecording, viewKind: .dynamicIsland(.expanded))
                .previewDisplayName("Expanded · recording paused")
            ActivityView_Previews.attributes(.navigation)
                .previewContext(ActivityView_Previews.navigation, viewKind: .dynamicIsland(.compact))
                .previewDisplayName("Compact")
            ActivityView_Previews.attributes(.navigation)
                .previewContext(ActivityView_Previews.navigation, viewKind: .dynamicIsland(.minimal))
                .previewDisplayName("Minimal")
        }
    }

    private static func navigationPreview(_ state: LiveActivityContent, isDataOutdated: Bool = false) -> some View {
        ActivityView_Previews.attributes(.navigation)
            .previewContext(state, isStale: isDataOutdated, viewKind: .dynamicIsland(.expanded))
    }
}
