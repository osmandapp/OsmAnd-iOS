import AFNetworking
import SQLite3
import XCTest
@testable import OsmAnd_Maps

final class AnalyticsTests: XCTestCase {
    func testPromptWindowAndStartSpacing() {
        for days: Int32 in [4, 5, 30, 31] {
            XCTAssertEqual(AnalyticsConsent.shouldPrompt(days: days, starts: 1, processed: false, count: 0, lastStart: -1), days == 5 || days == 30)
        }
        XCTAssertFalse(AnalyticsConsent.shouldPrompt(days: 6, starts: 12, processed: false, count: 1, lastStart: 10))
        XCTAssertTrue(AnalyticsConsent.shouldPrompt(days: 6, starts: 13, processed: false, count: 2, lastStart: 10))
        XCTAssertFalse(AnalyticsConsent.shouldPrompt(days: 6, starts: 13, processed: false, count: 3, lastStart: 10))
        XCTAssertFalse(AnalyticsConsent.shouldPrompt(days: 6, starts: 13, processed: true, count: 1, lastStart: 10))
    }

    func testConsentSheetDistinguishesUnsetFromDeclined() {
        let key = UUID().uuidString
        defer { UserDefaults.standard.removeObject(forKey: key) }
        let preference = OACommonBoolean.withKey(key, defValue: false).makeGlobal()
        XCTAssertTrue(AnalyticsConsent.initialSelection(for: preference))
        XCTAssertFalse(preference.get())
        preference.set(false)
        XCTAssertFalse(AnalyticsConsent.initialSelection(for: preference))
        preference.set(true)
        XCTAssertTrue(AnalyticsConsent.initialSelection(for: preference))
    }

    func testImportRespectsLocalAnalyticsChoice() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }

        func restore(_ value: Bool) throws {
            let preferences = ["send_anonymous_map_downloads_data": String(value), "send_anonymous_app_usage_data": String(value)]
            try JSONEncoder().encode(preferences).write(to: file)
            let item = OAGlobalSettingsItem()
            try item.getReader().read(fromFile: file.path)
        }

        try withTemporaryConsentSettings { settings in
            let downloads = settings.sendAnonymousMapDownloadsData
            let usage = settings.sendAnonymousAppUsageData
            try restore(true)
            XCTAssertTrue(downloads.get())
            XCTAssertFalse(usage.get())
            AnalyticsConsent.disableSharing()
            try restore(true)
            XCTAssertFalse(downloads.get())
            XCTAssertFalse(usage.get())
            XCTAssertTrue(settings.sendAnonymousDataRequestProcessed.get())

            downloads.set(true)
            usage.set(true)
            try restore(false)
            XCTAssertFalse(downloads.get())
            XCTAssertFalse(usage.get())
        }
    }

    func testConsentDecisionNotifiesBothCategoriesTogether() {
        withTemporaryConsentSettings { settings in
            let keys: Set = [settings.sendAnonymousMapDownloadsData.key, settings.sendAnonymousAppUsageData.key]
            let notification = expectation(forNotification: Notification.Name(kNotificationSetProfileSetting), object: nil) { notification in
                guard let changed = notification.userInfo?[kPreferenceKeysUserInfoKey] as? Set<String> else { return false }
                return keys.isSubset(of: changed)
            }
            AnalyticsConsent.disableSharing()
            wait(for: [notification], timeout: 1)
        }
    }

    func testUploadIsCancelledOnlyWhenItsEventsLoseConsent() {
        let download = AnalyticsEvent(identifier: 1, date: 1, type: .download, text: "map_download_done")
        let usage = AnalyticsEvent(identifier: 2, date: 2, type: .usage, text: "search_open")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let downloadsTask = URLSession.shared.dataTask(with: url)
        let mixedTask = URLSession.shared.dataTask(with: url)
        defer {
            downloadsTask.cancel()
            mixedTask.cancel()
        }

        let downloads = AnalyticsService.Upload(task: downloadsTask, events: [download])
        let mixed = AnalyticsService.Upload(task: mixedTask, events: [download, usage])
        downloads.cancelIfDisallowed(by: [.download, .usage])
        downloads.cancelIfDisallowed(by: [.download])
        mixed.cancelIfDisallowed(by: [.download])
        XCTAssertEqual(downloadsTask.state, .suspended)
        XCTAssertNotEqual(mixedTask.state, .suspended)
        downloads.cancelIfDisallowed(by: [])
        XCTAssertNotEqual(downloadsTask.state, .suspended)
    }

    func testCloudRegistrationUsesRotatingIdentifier() throws {
        let settings = OAAppSettings.sharedManager()
        let cloud = try XCTUnwrap(OABackupHelper.sharedInstance())
        let app = try XCTUnwrap(OsmAndApp.swiftInstance())
        let originalId = settings.userIosId
        let originalExpiry = settings.userIosIdExpiredTime
        let idKey = UUID().uuidString
        let expiryKey = UUID().uuidString
        settings.userIosId = OACommonString.withKey(idKey, defValue: "").makeGlobal()
        settings.userIosIdExpiredTime = OACommonLong.withKey(expiryKey, defValue: 0).makeGlobal()
        defer {
            settings.userIosId = originalId
            settings.userIosIdExpiredTime = originalExpiry
            UserDefaults.standard.removeObject(forKey: idKey)
            UserDefaults.standard.removeObject(forKey: expiryKey)
        }

        let first = try XCTUnwrap(cloud.registrationDeviceId)
        XCTAssertFalse(first.isEmpty)
        XCTAssertEqual(first, settings.userIosId.get())
        XCTAssertEqual(first, cloud.registrationDeviceId)
        settings.userIosIdExpiredTime.set(1)
        let now = Date()
        let rotated = try XCTUnwrap(cloud.registrationDeviceId)
        XCTAssertFalse(rotated.isEmpty)
        XCTAssertNotEqual(first, rotated)
        XCTAssertEqual(rotated, settings.rotatingUserId)
        XCTAssertEqual(app.getUserIosId(), settings.isAnonymousDataEnabled ? rotated : "")
        let expected = try XCTUnwrap(Calendar.current.date(byAdding: .month, value: 3, to: now))
        XCTAssertEqual(TimeInterval(settings.userIosIdExpiredTime.get()), expected.timeIntervalSince1970, accuracy: 2)
    }

    func testScreenControllerNamesResolve() {
        let module = String(reflecting: AnalyticsScreen.self).components(separatedBy: ".").first ?? ""
        for name in AnalyticsScreen.names.keys {
            XCTAssertNotNil(NSClassFromString(name) ?? NSClassFromString("\(module).\(name)"), name)
        }
    }

    @MainActor
    func testTrackAndGalleryScreenNames() {
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in OARootViewController.instance() != nil }, object: nil)
        guard XCTWaiter.wait(for: [ready], timeout: 60) == .completed else {
            return XCTFail("Tracks requires an initialized root view controller")
        }
        XCTAssertEqual(AnalyticsScreen.name(for: TracksViewController(isRootFolder: true)), "available_tracks")
        XCTAssertEqual(AnalyticsScreen.name(for: TracksViewController(isRootFolder: false)), "track_folder")
        XCTAssertEqual(AnalyticsScreen.name(for: TracksViewController(isRootFolder: false, isSmartFolder: true)), "smart_folder")
        XCTAssertEqual(AnalyticsScreen.name(for: GalleryGridViewController()), "gallery_grid")
        XCTAssertEqual(AnalyticsScreen.names[String(describing: TracksFiltersViewController.self)], "tracks_filter")
        XCTAssertEqual(AnalyticsScreen.names[String(describing: OrganizeTracksByViewController.self)], "organize_tracks_by")
    }

    func testAstronomyScreenNames() {
        XCTAssertEqual(AnalyticsScreen.names[String(describing: StarMapViewController.self)], "star_map")
        XCTAssertEqual(AnalyticsScreen.names[String(describing: StarMapSearchViewController.self)], "star_map_search")
        XCTAssertEqual(AnalyticsScreen.names[String(describing: AstroContextMenuViewController.self)], "astro_context_menu")
    }

    func testUnapprovedActionsAreExcludedFromExistingQueue() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let rejected = ["buy_test_sku", "failed_test_sku", "subscription_pressed", "configure_map_open", "route_info_open"]
        let accepted = ["search_open", "drawer_config_map_open", "screen_open: configure_map", "app_start: car"]
        XCTAssertTrue(AnalyticsEvent.allowedActions.isDisjoint(with: rejected))
        do {
            let store = try XCTUnwrap(AnalyticsEventStore(url: url))
            for _ in 0..<5 {
                for action in accepted + rejected {
                    XCTAssertTrue(store.insert(action, type: .usage, date: 1))
                }
            }
        }
        let store = try XCTUnwrap(AnalyticsEventStore(url: url))
        let events = store.pending(allowed: [.usage], now: 700_000_000)
        XCTAssertEqual(events.map(\.text), Array(repeating: accepted, count: 5).flatMap { $0 })
    }

    func testFailureDetailsExcludePrivateData() {
        let error = NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut, userInfo: [
            NSLocalizedDescriptionKey: "sensitive message",
            NSFilePathErrorKey: "/private/map.obf"
        ])
        XCTAssertEqual(AnalyticsService.downloadResult(status: 200, error: nil), "map_download_done")
        XCTAssertEqual(AnalyticsService.downloadResult(status: 403, error: error), "map_download_failed: reason=403")
        XCTAssertEqual(AnalyticsService.downloadResult(status: nil, error: error), "map_download_failed: reason=NSURLErrorDomain:-1001")
        XCTAssertNil(AnalyticsService.downloadResult(status: nil, error: NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled)))
    }

    func testDownloadMoveFailureIsReportedWithoutFileDetails() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = directory.appendingPathComponent("source")
        let target = directory.appendingPathComponent("existing.obf")
        try Data([1]).write(to: source)
        try Data([2]).write(to: target)
        let manager = AFURLSessionManager(sessionConfiguration: .ephemeral)
        defer { manager.session.invalidateAndCancel() }
        let completed = expectation(description: "Failed to move download")
        let task = manager.downloadTask(with: URLRequest(url: source), progress: nil, destination: { _, _ in
            target
        }, completionHandler: { _, file, error in
            XCTAssertNil(file)
            XCTAssertEqual(AnalyticsService.downloadResult(status: 200, error: error as NSError?),
                           "map_download_failed: reason=\(NSCocoaErrorDomain):\(NSFileWriteFileExistsError)")
            completed.fulfill()
        })
        manager.urlSession(manager.session, downloadTask: task, didFinishDownloadingTo: source)
        manager.urlSession(manager.session, task: task, didCompleteWithError: nil)
        wait(for: [completed], timeout: 2)
        XCTAssertEqual(try Data(contentsOf: target), Data([2]))
    }

    func testParcelThresholds() {
        let week: Int64 = 7 * 24 * 60 * 60 * 1000
        XCTAssertFalse(AnalyticsParcel.isReady(count: 500, oldest: 0, now: week))
        XCTAssertTrue(AnalyticsParcel.isReady(count: 501, oldest: 0, now: 1))
        XCTAssertFalse(AnalyticsParcel.isReady(count: 19, oldest: 0, now: week + 1))
        XCTAssertTrue(AnalyticsParcel.isReady(count: 20, oldest: 0, now: week + 1))
    }

    func testOnlyAllowedRowsAreCountedAndRemoved() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let store = try XCTUnwrap(AnalyticsEventStore(url: url))
        for _ in 0..<20 {
            store.insert("screen_open: quick_search", type: .usage, date: 1)
            store.insert("map_download_start", type: .download, date: 2)
        }
        let now: Int64 = 700_000_000
        XCTAssertTrue(store.pending(allowed: [], now: now).isEmpty)
        let downloads = store.pending(allowed: [.download], now: now)
        XCTAssertEqual(downloads.count, 20)
        XCTAssertTrue(downloads.allSatisfy { $0.type == .download })
        store.insert("map_download_done", type: .download, date: 2)
        store.remove(downloads)
        let remaining = store.pending(allowed: [.download, .usage], now: now)
        XCTAssertEqual(remaining.count, 21)
        XCTAssertEqual(remaining.last?.text, "map_download_done")
        store.removeDisallowed([.download])
        XCTAssertTrue(store.pending(allowed: [.usage], now: now).isEmpty)
    }

    func testRevokedEventsStayExcludedAfterFailedRemovalAndReopening() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let now: Int64 = 700_000_000
        do {
            let store = try XCTUnwrap(AnalyticsEventStore(url: url))
            for _ in 0..<20 {
                XCTAssertTrue(store.insert("search_open", type: .usage, date: 1))
                XCTAssertTrue(store.insert("map_download_start", type: .download, date: 1))
            }
            var handle: OpaquePointer?
            XCTAssertEqual(sqlite3_open(url.path, &handle), SQLITE_OK)
            let lock = try XCTUnwrap(handle)
            defer { sqlite3_close(lock) }
            XCTAssertEqual(sqlite3_exec(lock, "BEGIN IMMEDIATE", nil, nil, nil), SQLITE_OK)
            store.removeDisallowed([.download])
            let events = store.pending(allowed: [.usage, .download], now: now)
            XCTAssertEqual(events.count, 20)
            XCTAssertTrue(events.allSatisfy { $0.type == .download })
            XCTAssertEqual(sqlite3_exec(lock, "ROLLBACK", nil, nil, nil), SQLITE_OK)
        }
        let reopened = try XCTUnwrap(AnalyticsEventStore(url: url))
        XCTAssertTrue(reopened.insert("screen_open: quick_search", type: .usage, date: 2))
        let events = reopened.pending(allowed: [.usage, .download], now: now)
        XCTAssertEqual(events.filter { $0.type == .usage }.map(\.text), ["screen_open: quick_search"])
        XCTAssertEqual(events.filter { $0.type == .download }.count, 20)
    }

    func testMultipartRequest() throws {
        let events = [AnalyticsEvent(identifier: 7, date: 1_000, type: .usage, text: "screen_open: main_settings")]
        let request = try XCTUnwrap(AnalyticsParcel.request(events: events, version: "OsmAnd Maps 5.5", language: "en", days: 7, starts: 12, aid: "test"))
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.host, "osmand.net")
        XCTAssertEqual(request.url?.path, "/api/submit_analytics")
        let components = try XCTUnwrap(URLComponents(url: XCTUnwrap(request.url), resolvingAgainstBaseURL: false))
        let parameters = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(parameters, ["os": "ios", "startDate": "1000", "finishDate": "1000", "version": "OsmAnd Maps 5.5",
                                    "lang": "en", "nd": "7", "ns": "12", "aid": "test"])
        let body = try XCTUnwrap(request.httpBody)
        XCTAssertNotNil(body.range(of: Data("name=\"file\"; filename=\"analytics.json.gz\"".utf8)))
        let start = try XCTUnwrap(body.range(of: Data("\r\n\r\n".utf8))).upperBound
        XCTAssertEqual(Array(body[start...].prefix(3)), [0x1f, 0x8b, 0x08])
    }

    private func withTemporaryConsentSettings(_ test: (OAAppSettings) throws -> Void) rethrows {
        let settings = OAAppSettings.sharedManager()
        let preferences = settings.getGlobalPreferences()
        let modifiedKey = "lastGlobalSettingsModifiedTime"
        let modifiedTime = UserDefaults.standard.object(forKey: modifiedKey)
        let downloads = settings.sendAnonymousMapDownloadsData
        let usage = settings.sendAnonymousAppUsageData
        let processed = settings.sendAnonymousDataRequestProcessed
        let downloadsKey = "send_anonymous_map_downloads_data" as NSString
        let usageKey = "send_anonymous_app_usage_data" as NSString
        let temporaryDownloads = OACommonBoolean.withKey(UUID().uuidString, defValue: false).makeGlobal().makeShared()
        let temporaryUsage = OACommonBoolean.withKey(UUID().uuidString, defValue: false).makeGlobal().makeShared()
        let temporaryProcessed = OACommonBoolean.withKey(UUID().uuidString, defValue: false).makeGlobal()
        settings.sendAnonymousMapDownloadsData = temporaryDownloads
        settings.sendAnonymousAppUsageData = temporaryUsage
        settings.sendAnonymousDataRequestProcessed = temporaryProcessed
        preferences.setObject(temporaryDownloads, forKey: downloadsKey)
        preferences.setObject(temporaryUsage, forKey: usageKey)
        defer {
            settings.sendAnonymousMapDownloadsData = downloads
            settings.sendAnonymousAppUsageData = usage
            settings.sendAnonymousDataRequestProcessed = processed
            preferences.setObject(downloads, forKey: downloadsKey)
            preferences.setObject(usage, forKey: usageKey)
            UserDefaults.standard.set(modifiedTime, forKey: modifiedKey)
            for preference in [temporaryDownloads, temporaryUsage, temporaryProcessed] {
                UserDefaults.standard.removeObject(forKey: preference.key)
            }
        }
        try test(settings)
    }
}
