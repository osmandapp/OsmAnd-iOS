import Foundation
import SQLite3

enum AnalyticsEventType: Int32, CaseIterable {
    case usage = 1
    case download
}

struct AnalyticsEvent {
    let identifier: Int64
    let date: Int64
    let type: AnalyticsEventType
    let text: String
}

final class AnalyticsEventStore {
    private let database: OpaquePointer

    init?(url: URL) {
        var handle: OpaquePointer?
        guard sqlite3_open(url.path, &handle) == SQLITE_OK, let handle else {
            sqlite3_close(handle)
            return nil
        }
        database = handle
        guard sqlite3_exec(handle, "CREATE TABLE IF NOT EXISTS events (id INTEGER PRIMARY KEY AUTOINCREMENT, date INTEGER NOT NULL, type INTEGER NOT NULL, event TEXT NOT NULL)", nil, nil, nil) == SQLITE_OK else {
            return nil
        }
    }

    func insert(_ event: String, type: AnalyticsEventType, date: Int64) {
        guard let statement = prepare("INSERT INTO events (date, type, event) VALUES (?, ?, ?)") else { return }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_int64(statement, 1, date)
        sqlite3_bind_int(statement, 2, type.rawValue)
        event.withCString { text in
            sqlite3_bind_text(statement, 3, text, -1, nil)
            sqlite3_step(statement)
        }
    }

    func pending(allowed: Set<AnalyticsEventType>, now: Int64) -> [AnalyticsEvent] {
        guard !allowed.isEmpty else { return [] }
        let types = allowed.map { String($0.rawValue) }.joined(separator: ",")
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
        sqlite3_exec(database, "DELETE FROM events WHERE id IN (\(identifiers))", nil, nil, nil)
    }

    func removeDisallowed(_ allowed: Set<AnalyticsEventType>) {
        for type in AnalyticsEventType.allCases where !allowed.contains(type) {
            sqlite3_exec(database, "DELETE FROM events WHERE type = \(type.rawValue)", nil, nil, nil)
        }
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
