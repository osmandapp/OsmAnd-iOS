import Foundation

final class AnalyticsConsent: NSObject {
    static var shouldPrompt: Bool {
        guard let app = OsmAndApp.swiftInstance() else { return false }
        let settings = OAAppSettings.sharedManager()
        return shouldPrompt(days: app.getAppInstalledDays(),
                            starts: app.getAppExecCount(),
                            processed: settings.sendAnonymousDataRequestProcessed.get(),
                            count: settings.sendAnonymousDataRequestCount.get(),
                            lastStart: settings.sendAnonymousDataLastRequestNs.get())
    }

    static func shouldPrompt(days: Int32, starts: Int32, processed: Bool, count: Int32, lastStart: Int32) -> Bool {
        !processed && (5...30).contains(days) && count < 3 && (count == 0 || starts - lastStart >= 3)
    }

    static func initialSelection(for preference: OACommonBoolean) -> Bool {
        UserDefaults.standard.object(forKey: preference.key) == nil || preference.get()
    }

    static func recordPresentation() {
        guard let starts = OsmAndApp.swiftInstance()?.getAppExecCount() else { return }
        let settings = OAAppSettings.sharedManager()
        guard settings.sendAnonymousDataLastRequestNs.get() != starts else { return }
        settings.sendAnonymousDataRequestCount.set(settings.sendAnonymousDataRequestCount.get() + 1)
        settings.sendAnonymousDataLastRequestNs.set(starts)
    }

    @objc static func disableSharing() {
        save(downloads: false, usage: false)
    }

    static func save(downloads: Bool, usage: Bool) {
        let settings = OAAppSettings.sharedManager()
        OAAppSettings.performBatchedPreferenceNotifications {
            settings.sendAnonymousDataRequestProcessed.set(true)
            settings.sendAnonymousMapDownloadsData.set(downloads)
            settings.sendAnonymousAppUsageData.set(usage)
        }
        if settings.isAnonymousDataEnabled {
            InstallAttribution.checkAndReport()
        }
    }
}
