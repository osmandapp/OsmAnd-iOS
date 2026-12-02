// Copyright © 2026 OsmAnd. All rights reserved.

/// Track recording content and state, corresponding to Android's GpxNotification.
@available(iOS 16.2, *)
@MainActor
final class TrackRecordingLiveActivity: BaseLiveActivity {
    init() {
        super.init(kind: .recording,
                   relevanceScore: 0.5,
                   sessionIdentifier: OASavingTrackHelper.sharedInstance()?.currentTrackIdentifier,
                   sessionDefaultsKey: .recordingLiveActivitySession)
    }

    override func isActive() -> Bool {
        guard let trackHelper = OASavingTrackHelper.sharedInstance() else { return false }
        let isRecordingPluginEnabled = OAPluginsHelper.getEnabledPlugin(OAMonitoringPlugin.self) != nil
        return isRecordingPluginEnabled && (trackHelper.getIsRecording() || trackHelper.hasRecordedData)
    }

    override func isEnabled() -> Bool {
        OAAppSettings.sharedManager().recordingLiveActivityEnabled.get()
    }

    override func refreshActivity() {
        if let identifier = OASavingTrackHelper.sharedInstance()?.currentTrackIdentifier {
            resetSession(identifier: identifier)
        }
        super.refreshActivity()
    }

    override func buildContent() async -> LiveActivityContent? {
        guard let trackHelper = OASavingTrackHelper.sharedInstance() else { return nil }
        let snapshot: TrackRecordingSnapshot = await withCheckedContinuation { continuation in
            trackHelper.readTrackRecordingSnapshot { snapshot in
                continuation.resume(returning: snapshot)
            }
        }
        guard snapshot.trackIndex == trackHelper.currentTrackIndex else {
            // The track was saved/cleared while the snapshot was returning to the main actor.
            refreshActivity()
            return nil
        }
        let isRecording = trackHelper.getIsRecording()
        guard isRecording || snapshot.hasRecordedData else { return nil }
        var content = LiveActivityContent()
        content.phase = isRecording ? .active : .paused
        content.title = localizedString(isRecording ? "record_plugin_name" : "shared_string_paused")
        content.distanceText = OAOsmAndFormatter.getFormattedDistance(snapshot.distance) ?? ""
        content.durationText = OAOsmAndFormatter.getFormattedDuration(snapshot.duration) ?? ""
        content.uphillText = OAOsmAndFormatter.getFormattedAlt(snapshot.uphill) ?? ""
        content.downhillText = OAOsmAndFormatter.getFormattedAlt(snapshot.downhill) ?? ""
        return content
    }
}
