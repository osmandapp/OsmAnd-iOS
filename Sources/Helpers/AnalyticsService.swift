import Foundation

final class AnalyticsService: NSObject {
    struct Upload {
        private let task: URLSessionDataTask
        private let types: Set<AnalyticsEventType>

        init(task: URLSessionDataTask, events: [AnalyticsEvent]) {
            self.task = task
            types = Set(events.map(\.type))
        }

        func cancelIfDisallowed(by allowed: Set<AnalyticsEventType>) {
            if !types.isSubset(of: allowed) {
                task.cancel()
            }
        }
    }

    @objc static let shared = AnalyticsService()

    private static let lastAttemptKey = "analyticsLastAttempt"
    private static let databaseURL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("analytics.sqlite")

    private let queue = DispatchQueue(label: "net.osmand.analytics", qos: .utility)
    private let session = URLSession(configuration: .ephemeral)
    private var store: AnalyticsEventStore?
    private var upload: Upload?

    private var allowed: Set<AnalyticsEventType> {
        let settings = OAAppSettings.sharedManager()
        var types = Set<AnalyticsEventType>()
        if settings.sendAnonymousAppUsageData.get() {
            types.insert(.usage)
        }
        if settings.sendAnonymousMapDownloadsData.get() {
            types.insert(.download)
        }
        return types
    }

    private override init() {
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(settingsChanged(_:)), name: NSNotification.Name(kNotificationSetProfileSetting), object: nil)
    }

    static func downloadResult(status: Int?, error: NSError?) -> String? {
        if let error, error.domain == NSURLErrorDomain, error.code == NSURLErrorCancelled {
            return nil
        }
        if let status, !(200...299).contains(status) {
            return "map_download_failed: reason=\(status)"
        }
        if let error {
            return "map_download_failed: reason=\(error.domain):\(error.code)"
        }
        return "map_download_done"
    }

    @objc func start(withProfile profile: OAApplicationMode) {
        updateConsent()
        let key: String
        if profile.isCustomProfile() {
            if let parent = profile.parent, !parent.isCustomProfile() {
                key = "custom_" + parent.stringKey
            } else {
                key = "custom_"
            }
        } else {
            key = profile.stringKey
        }
        record("app_start: \(key)", type: .usage)
    }

    @objc func logEvent(_ event: String) {
        guard AnalyticsEvent.allowedActions.contains(event) else { return }
        record(event, type: .usage)
    }

    func logScreen(_ name: String) {
        record("screen_open: \(name)", type: .usage)
    }

    @objc func downloadStarted() {
        record("map_download_start", type: .download)
    }

    @objc func downloadFinished(withResponse response: URLResponse?, error: NSError?) {
        guard let event = Self.downloadResult(status: (response as? HTTPURLResponse)?.statusCode, error: error) else { return }
        record(event, type: .download)
    }

    private func openStore() -> AnalyticsEventStore? {
        guard let url = Self.databaseURL else { return nil }
        if store == nil {
            store = AnalyticsEventStore(url: url)
        }
        return store
    }

    private func updateConsent() {
        let types = allowed
        queue.async {
            self.upload?.cancelIfDisallowed(by: types)
            if let url = Self.databaseURL, self.store != nil || FileManager.default.fileExists(atPath: url.path) {
                if let store = self.openStore() {
                    store.removeDisallowed(types)
                } else {
                    AnalyticsEventStore.markDisallowed(types, at: url)
                }
            }
            self.submitIfNeeded()
        }
    }

    private func record(_ event: String, type: AnalyticsEventType) {
        guard allowed.contains(type) else { return }
        let date = Int64(Date().timeIntervalSince1970 * 1000)
        queue.async {
            guard self.allowed.contains(type), let store = self.openStore() else { return }
            guard store.insert(event, type: type, date: date) else { return }
            self.submitIfNeeded()
        }
    }

    private func submitIfNeeded() {
        let now = Date().timeIntervalSince1970
        let key = Self.lastAttemptKey
        let lastAttempt = UserDefaults.standard.double(forKey: key)
        let types = allowed
        guard upload == nil, !types.isEmpty, now - lastAttempt >= AnalyticsParcel.interval,
              let store else { return }
        let events = store.pending(allowed: types, now: Int64(now * 1000))
        guard !events.isEmpty, let app = OsmAndApp.swiftInstance(),
              let aid = app.getUserIosId(),
              let request = AnalyticsParcel.request(events: events,
                                                    version: OAAppVersion.getFullVersionWithAppName(),
                                                    language: app.getLanguageCode(),
                                                    days: app.getAppInstalledDays(),
                                                    starts: app.getAppExecCount(),
                                                    aid: aid),
              allowed == types else { return }
        let task = session.dataTask(with: request) { [weak self] _, response, error in
            guard let self else { return }
            self.queue.async {
                if error == nil, (response as? HTTPURLResponse)?.statusCode == 200 {
                    store.remove(events)
                }
                self.upload = nil
            }
        }
        upload = Upload(task: task, events: events)
        UserDefaults.standard.set(now, forKey: key)
        task.resume()
    }

    @objc private func settingsChanged(_ notification: Notification) {
        let settings = OAAppSettings.sharedManager()
        guard let keys = notification.userInfo?[kPreferenceKeysUserInfoKey] as? Set<String>,
              keys.contains(settings.sendAnonymousMapDownloadsData.key) || keys.contains(settings.sendAnonymousAppUsageData.key) else { return }
        updateConsent()
    }
}
