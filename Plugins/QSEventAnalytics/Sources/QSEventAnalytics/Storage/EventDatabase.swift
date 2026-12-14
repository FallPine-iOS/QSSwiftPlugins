import Foundation
import SQLite3

/// 只在 AnalyticsManager 的 actor 内使用，独占一个 SQLite 连接。
final class EventDatabase {
    init(url: URL) throws {
        var connection: OpaquePointer?
        guard sqlite3_open(url.path, &connection) == SQLITE_OK, let connection else {
            sqlite3_close(connection)
            throw QSEventAnalyticsError.database
        }
        db = connection
        sqlite3_busy_timeout(db, 2000)
        try execute("""
            CREATE TABLE IF NOT EXISTS events (
                id TEXT PRIMARY KEY NOT NULL,
                snapshot BLOB NOT NULL,
                failures INTEGER NOT NULL DEFAULT 0,
                due REAL
            )
            """)
        try execute("CREATE INDEX IF NOT EXISTS pending ON events(due)")
        // NULL 表示尚在首次发送。上次进程未能完成的请求在下次启动时恢复。
        try execute("UPDATE events SET due = 0 WHERE due IS NULL")
        checkSize()
    }

    deinit { sqlite3_close(db) }

    static func open() throws -> EventDatabase {
        let manager = FileManager.default
        #if os(tvOS)
        let base = FileManager.SearchPathDirectory.cachesDirectory
        #else
        let base = FileManager.SearchPathDirectory.applicationSupportDirectory
        #endif
        let root = try manager.url(for: base, in: .userDomainMask, appropriateFor: nil, create: true)
        var directory = root.appendingPathComponent(Bundle.main.bundleIdentifier ?? "Application", isDirectory: true)
            .appendingPathComponent("QSEventAnalytics", isDirectory: true)
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        #if !os(tvOS)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
        #endif
        return try EventDatabase(url: directory.appendingPathComponent("QSEventAnalytics.sqlite"))
    }

    func insert(_ record: StoredEvent) throws {
        try execute("INSERT INTO events(id,snapshot) VALUES(?,?)", id: record.id, snapshot: record)
        checkSize()
    }

    func update(_ record: StoredEvent) throws {
        try execute("UPDATE events SET snapshot = ?2 WHERE id = ?1", id: record.id, snapshot: record)
        checkSize()
    }

    func delete(id: UUID) throws {
        try execute("DELETE FROM events WHERE id = ?", id: id)
    }

    func postpone(id: UUID, until: TimeInterval) throws {
        try execute("UPDATE events SET failures = failures + 1, due = ?2 WHERE id = ?1", id: id, due: until)
    }

    func nextDeadline() throws -> TimeInterval? {
        try query("SELECT MIN(due) FROM events") { statement in
            guard sqlite3_step(statement) == SQLITE_ROW else { throw QSEventAnalyticsError.database }
            return sqlite3_column_type(statement, 0) == SQLITE_NULL ? nil : sqlite3_column_double(statement, 0)
        }
    }

    /// 每次仅取一页。补发完成后记录会被删除或推迟，无须 OFFSET。
    func pending(at now: TimeInterval) throws -> [(record: StoredEvent, failures: Int)] {
        try query("SELECT id, snapshot, failures FROM events WHERE due <= ? ORDER BY due, rowid LIMIT 50") { statement in
            guard sqlite3_bind_double(statement, 1, now) == SQLITE_OK else { throw QSEventAnalyticsError.database }
            var rows: [(StoredEvent, Int)] = []
            var unreadable: [UUID] = []
            while true {
                switch sqlite3_step(statement) {
                case SQLITE_ROW:
                    guard let key = sqlite3_column_text(statement, 0),
                          let id = UUID(uuidString: String(cString: key)) else { throw QSEventAnalyticsError.database }
                    let length = Int(sqlite3_column_bytes(statement, 1))
                    guard let bytes = sqlite3_column_blob(statement, 1),
                          let record = try? JSONDecoder().decode(StoredEvent.self, from: Data(bytes: bytes, count: length)),
                          record.id == id else {
                        unreadable.append(id)
                        continue
                    }
                    rows.append((record, Int(sqlite3_column_int64(statement, 2))))
                case SQLITE_DONE:
                    for id in unreadable {
                        AnalyticsLog.error(.database)
                        try postpone(id: id, until: now + 1800)
                    }
                    return rows
                default: throw QSEventAnalyticsError.database
                }
            }
        }
    }

    private func checkSize() {
        let now = Date().timeIntervalSince1970
        guard now >= nextSizeCheck else { return }
        guard let bytes = try? query("SELECT page_count * page_size FROM pragma_page_count(), pragma_page_size()", operation: { statement in
            guard sqlite3_step(statement) == SQLITE_ROW else { throw QSEventAnalyticsError.database }
            return sqlite3_column_int64(statement, 0)
        }) else {
            AnalyticsLog.error(.database)
            return
        }
        if bytes > 100 * 1024 * 1024 {
            AnalyticsLog.warning()
            nextSizeCheck = now + 3600
        } else {
            nextSizeCheck = now + 60
        }
    }

    private func execute(_ sql: String, id: UUID? = nil, snapshot: StoredEvent? = nil, due: TimeInterval? = nil) throws {
        try query(sql) { statement in
            let copy = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            if let id, sqlite3_bind_text(statement, 1, id.uuidString, -1, copy) != SQLITE_OK {
                throw QSEventAnalyticsError.database
            }
            if let snapshot {
                let data = try JSONEncoder().encode(snapshot)
                let status = data.withUnsafeBytes {
                    sqlite3_bind_blob64(statement, 2, $0.baseAddress, UInt64($0.count), copy)
                }
                guard status == SQLITE_OK else { throw QSEventAnalyticsError.database }
            }
            if let due, sqlite3_bind_double(statement, 2, due) != SQLITE_OK { throw QSEventAnalyticsError.database }
            guard sqlite3_step(statement) == SQLITE_DONE else { throw QSEventAnalyticsError.database }
        }
    }

    private func query<T>(_ sql: String, operation: (OpaquePointer) throws -> T) throws -> T {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw QSEventAnalyticsError.database
        }
        defer { sqlite3_finalize(statement) }
        return try operation(statement)
    }

    private let db: OpaquePointer
    private var nextSizeCheck: TimeInterval = 0
}
