import Foundation
import SQLite3

enum AnalyticsEventType: Int32, CaseIterable {
    case usage = 1
    case download

    fileprivate func removalKey(for url: URL) -> String {
        "analyticsPendingRemoval.\(url.lastPathComponent).\(rawValue)"
    }
}

struct AnalyticsEvent {
    static let allowedActions: Set<String> = [
        "search_open", "drawer_config_map_open", "drawer_markers_open", "drawer_directions_open",
        "drawer_config_screen_open", "drawer_plugins_open", "drawer_myplaces_open", "drawer_settings_new_open",
        "drawer_download_maps_open", "drawer_help_open", "screen_open: map_route_info_menu",
        "screen_open: favorite_point_editor", "screen_open: wpt_pt_editor"
    ]

    let identifier: Int64
    let date: Int64
    let type: AnalyticsEventType
    let text: String
}

final class AnalyticsEventStore {
    private let database: OpaquePointer
    private let url: URL

    init?(url: URL) {
        var handle: OpaquePointer?
        guard sqlite3_open(url.path, &handle) == SQLITE_OK, let handle else {
            sqlite3_close(handle)
            return nil
        }
        database = handle
        self.url = url
        sqlite3_busy_timeout(handle, 1_000)
        let actions = AnalyticsEvent.allowedActions.map { "'\($0)'" }.joined(separator: ",")
        guard execute("CREATE TABLE IF NOT EXISTS events (id INTEGER PRIMARY KEY AUTOINCREMENT, date INTEGER NOT NULL, type INTEGER NOT NULL, event TEXT NOT NULL)"),
              execute("""
                DELETE FROM events WHERE type = \(AnalyticsEventType.usage.rawValue)
                AND event NOT GLOB 'screen_open: *' AND event NOT GLOB 'app_start: *'
                AND event NOT IN (\(actions))
                """) else { return nil }
    }

    static func markDisallowed(_ allowed: Set<AnalyticsEventType>, at url: URL) {
        for type in AnalyticsEventType.allCases where !allowed.contains(type) {
            UserDefaults.standard.set(true, forKey: type.removalKey(for: url))
        }
    }

    @discardableResult func insert(_ event: String, type: AnalyticsEventType, date: Int64) -> Bool {
        guard removeIfNeeded(type),
              let statement = prepare("INSERT INTO events (date, type, event) VALUES (?, ?, ?)") else { return false }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_int64(statement, 1, date)
        sqlite3_bind_int(statement, 2, type.rawValue)
        return event.withCString { text in
            sqlite3_bind_text(statement, 3, text, -1, nil) == SQLITE_OK && sqlite3_step(statement) == SQLITE_DONE
        }
    }

    func pending(allowed: Set<AnalyticsEventType>, now: Int64) -> [AnalyticsEvent] {
        let types = allowed.filter(removeIfNeeded).map { String($0.rawValue) }.joined(separator: ",")
        guard !types.isEmpty else { return [] }
        let predicate = "type IN (\(types))"
        guard let summary = prepare("SELECT COUNT(*), MIN(date) FROM events WHERE \(predicate)") else { return [] }
        defer { sqlite3_finalize(summary) }
        guard sqlite3_step(summary) == SQLITE_ROW,
              AnalyticsParcel.isReady(count: sqlite3_column_int64(summary, 0), oldest: sqlite3_column_int64(summary, 1), now: now),
              let query = prepare("SELECT id, date, type, event FROM events WHERE \(predicate) ORDER BY date, id LIMIT \(AnalyticsParcel.limit)") else {
            return []
        }
        defer { sqlite3_finalize(query) }
        var events = [AnalyticsEvent]()
        while sqlite3_step(query) == SQLITE_ROW {
            guard let type = AnalyticsEventType(rawValue: sqlite3_column_int(query, 2)),
                  let text = sqlite3_column_text(query, 3) else { continue }
            events.append(AnalyticsEvent(identifier: sqlite3_column_int64(query, 0),
                                         date: sqlite3_column_int64(query, 1),
                                         type: type,
                                         text: String(cString: text)))
        }
        return events
    }

    func remove(_ events: [AnalyticsEvent]) {
        guard !events.isEmpty else { return }
        let identifiers = events.map { String($0.identifier) }.joined(separator: ",")
        execute("DELETE FROM events WHERE id IN (\(identifiers))")
    }

    func removeDisallowed(_ allowed: Set<AnalyticsEventType>) {
        Self.markDisallowed(allowed, at: url)
        for type in AnalyticsEventType.allCases {
            removeIfNeeded(type)
        }
    }

    @discardableResult private func removeIfNeeded(_ type: AnalyticsEventType) -> Bool {
        let key = type.removalKey(for: url)
        guard UserDefaults.standard.bool(forKey: key) else { return true }
        guard execute("DELETE FROM events WHERE type = \(type.rawValue)") else { return false }
        UserDefaults.standard.removeObject(forKey: key)
        return true
    }

    @discardableResult private func execute(_ sql: String) -> Bool {
        let result = sqlite3_exec(database, sql, nil, nil, nil)
        if result != SQLITE_OK {
            NSLog("Analytics database error: %d", result)
        }
        return result == SQLITE_OK
    }

    private func prepare(_ sql: String) -> OpaquePointer? {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK else { return nil }
        return statement
    }

    deinit {
        sqlite3_close(database)
    }
}
