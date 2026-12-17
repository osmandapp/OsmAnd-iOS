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
}
