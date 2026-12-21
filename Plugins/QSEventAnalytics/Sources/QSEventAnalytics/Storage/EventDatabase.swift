import Foundation
import SQLite3

/// 只在 AnalyticsManager 的 actor 内使用，独占一个 SQLite 连接。
final class EventDatabase {
    /// System Funcs

    init(url: URL) throws {
        var connection: OpaquePointer?
        guard sqlite3_open(url.path, &connection) == SQLITE_OK, let connection else {
            sqlite3_close(connection)
            throw QSEventAnalyticsError.database
        }
        db = connection
        sqlite3_busy_timeout(db, 2000)
        do {
            try execute("BEGIN IMMEDIATE")
            let version = try query("PRAGMA user_version") { statement in
                guard sqlite3_step(statement) == SQLITE_ROW else { throw QSEventAnalyticsError.database }
                return sqlite3_column_int(statement, 0)
            }
            guard version <= Self.schemaVersion else { throw QSEventAnalyticsError.database }
            if version == 0 {
                // 无版本标记的旧缓存不兼容。清表、建表和版本号在一个事务中提交。
                try execute("DROP TABLE IF EXISTS events")
                try execute("""
                    CREATE TABLE events (
                        id TEXT PRIMARY KEY NOT NULL,
                        snapshot BLOB NOT NULL,
                        failures INTEGER NOT NULL DEFAULT 0,
                        due REAL NOT NULL,
                        targets INTEGER NOT NULL
                    )
                    """)
                try execute("CREATE INDEX pending ON events(due)")
                try execute("CREATE INDEX destinations ON events(targets)")
                try execute("""
                    CREATE TRIGGER remove_completed AFTER UPDATE OF targets ON events
                    WHEN NEW.targets = 0 BEGIN DELETE FROM events WHERE id = NEW.id; END
                    """)
            }
            if version < Self.schemaVersion {
                // 保留已版本化的事件。升级前的记录属于第 0 代。
                try execute("ALTER TABLE events ADD COLUMN generation INTEGER NOT NULL DEFAULT 0")
                try execute("PRAGMA user_version = \(Self.schemaVersion)")
            }
            try execute("COMMIT")
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
        checkSize()
    }

    deinit { sqlite3_close(db) }

    /// Custom Funcs

    static var storageDirectory: URL {
        let manager = FileManager.default
        #if os(tvOS)
        let base = FileManager.SearchPathDirectory.cachesDirectory
        #else
        let base = FileManager.SearchPathDirectory.applicationSupportDirectory
        #endif
        let root = manager.urls(for: base, in: .userDomainMask)[0]
        return root.appendingPathComponent(Bundle.main.bundleIdentifier ?? "Application", isDirectory: true)
            .appendingPathComponent("QSEventAnalytics", isDirectory: true)
    }

    static func open(directory: URL) throws -> EventDatabase {
        var directory = directory
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        #if !os(tvOS)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
        #endif
        return try EventDatabase(url: directory.appendingPathComponent("QSEventAnalytics.sqlite"))
    }

    /// 首次提交是唯一的 INSERT。暂存转派发、渠道完成和重试均更新同一行。
    @discardableResult
    func insert(_ record: StoredEvent, targets: DeliveryTargets = .api,
                generation: UInt64 = 0, enqueuedAt: TimeInterval = Date().timeIntervalSince1970) throws -> Bool {
        guard !targets.isEmpty else { return false }
        try execute("""
            INSERT INTO events(id,snapshot,due,targets,generation) VALUES(?1,?2,?3,\(targets.rawValue),\(generation))
            ON CONFLICT(id) DO NOTHING
            """, id: record.id, snapshot: record, due: enqueuedAt)
        let inserted = sqlite3_changes(db) == 1
        checkSize()
        return inserted
    }

    func contains(id: UUID) throws -> Bool {
        try query("SELECT 1 FROM events WHERE id = ?") { statement in
            let copy = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            guard sqlite3_bind_text(statement, 1, id.uuidString, -1, copy) == SQLITE_OK else {
                throw QSEventAnalyticsError.database
            }
            switch sqlite3_step(statement) {
            case SQLITE_ROW: return true
            case SQLITE_DONE: return false
            default: throw QSEventAnalyticsError.database
            }
        }
    }

    func discard(targets: DeliveryTargets, before generation: UInt64 = UInt64(Int64.max)) throws {
        guard !targets.isEmpty else { return }
        if targets == .all {
            try execute("DELETE FROM events WHERE generation < \(generation)")
        } else {
            try execute("UPDATE events SET targets = targets & ~\(targets.rawValue) WHERE generation < \(generation) AND targets & \(targets.rawValue) != 0")
        }
    }

    func bind(record: StoredEvent, targets: DeliveryTargets) throws {
        try execute("UPDATE events SET snapshot = ?2, targets = \(targets.rawValue) WHERE id = ?1 AND targets = 4",
                    id: record.id, snapshot: record)
    }

    func update(_ record: StoredEvent) throws {
        try execute("UPDATE events SET snapshot = ?2 WHERE id = ?1", id: record.id, snapshot: record)
        checkSize()
    }

    func complete(id: UUID, target: DeliveryTargets) throws {
        try execute("UPDATE events SET targets = targets & ~\(target.rawValue) WHERE id = ?", id: id)
    }

    func postpone(id: UUID, until: TimeInterval) throws {
        try execute("UPDATE events SET failures = failures + 1, due = ?2 WHERE id = ?1", id: id, due: until)
    }

    func nextDeadline() throws -> TimeInterval? {
        try query("SELECT MIN(due) FROM events WHERE targets & 1 != 0") { statement in
            guard sqlite3_step(statement) == SQLITE_ROW else { throw QSEventAnalyticsError.database }
            return sqlite3_column_type(statement, 0) == SQLITE_NULL ? nil : sqlite3_column_double(statement, 0)
        }
    }

    /// 进程重启后仍按原始目标核对缓存，字段映射或地址变化只撤销 API 位。
    func discardMismatchedAPI(config: QSApiConfig) throws {
        var after: Int64 = 0
        while true {
            let batch = try readBatch(filter: "targets IN (1,3) AND rowid > \(after) ORDER BY rowid")
            for row in batch.rows where !row.record.matches(config: config) {
                try complete(id: row.record.id, target: .api)
            }
            guard let last = batch.last else { return }
            after = last
        }
    }

    func pending(at now: TimeInterval, target: DeliveryTargets = .api) throws -> [Row] {
        let filter: String
        switch target {
        case .api: filter = "due <= ? AND targets IN (1,3) ORDER BY due, rowid"
        case .firebase: filter = "targets IN (2,3) ORDER BY rowid"
        case .unbound: filter = "targets = 4 ORDER BY rowid"
        default: throw QSEventAnalyticsError.database
        }
        while true {
            let batch = try readBatch(filter: filter, cutoff: target == .api ? now : nil)
            // 一整批都已损坏时继续查。只有没有读到任何行时才真正结束。
            if !batch.rows.isEmpty || batch.last == nil { return batch.rows }
        }
    }

    private func readBatch(filter: String, cutoff: TimeInterval? = nil) throws -> (rows: [Row], last: Int64?) {
        var rows: [Row] = []
        var damaged: [Int64] = []
        var last: Int64?
        let decoder = JSONDecoder()
        decoder.nonConformingFloatDecodingStrategy = .convertFromString(
            positiveInfinity: "Infinity", negativeInfinity: "-Infinity", nan: "NaN"
        )
        try query("SELECT rowid,id,snapshot,failures FROM events WHERE \(filter) LIMIT 50") { statement in
            if let cutoff, sqlite3_bind_double(statement, 1, cutoff) != SQLITE_OK {
                throw QSEventAnalyticsError.database
            }
            while true {
                switch sqlite3_step(statement) {
                case SQLITE_ROW:
                    let rowID = sqlite3_column_int64(statement, 0)
                    last = rowID
                    let length = Int(sqlite3_column_bytes(statement, 2))
                    guard let key = sqlite3_column_text(statement, 1),
                          let bytes = sqlite3_column_blob(statement, 2),
                          let record = try? decoder.decode(StoredEvent.self, from: Data(bytes: bytes, count: length)),
                          String(cString: key) == record.id.uuidString,
                          record.hasConsistentIdentity else {
                        damaged.append(rowID)
                        continue
                    }
                    rows.append((record, Int(sqlite3_column_int64(statement, 3))))
                case SQLITE_DONE: return
                default: throw QSEventAnalyticsError.database
                }
            }
        }
        if !damaged.isEmpty {
            // 只使用 SQLite 返回的整数行号，即使主键本身损坏也能精确删除。
            try execute("DELETE FROM events WHERE rowid IN (\(damaged.map(String.init).joined(separator: ",")))")
            guard sqlite3_changes(db) == damaged.count else { throw QSEventAnalyticsError.database }
            AnalyticsLog.error(.corruptRecord)
        }
        return (rows, last)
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
                let encoder = JSONEncoder()
                // 暂存时保留非法 API 数值，独立验证后仍允许 Firebase 派发编码。
                encoder.nonConformingFloatEncodingStrategy = .convertToString(
                    positiveInfinity: "Infinity", negativeInfinity: "-Infinity", nan: "NaN"
                )
                let data = try encoder.encode(snapshot)
                let status = data.withUnsafeBytes {
                    sqlite3_bind_blob64(statement, 2, $0.baseAddress, UInt64($0.count), copy)
                }
                guard status == SQLITE_OK else { throw QSEventAnalyticsError.database }
            }
            if let due, sqlite3_bind_double(statement, snapshot == nil ? 2 : 3, due) != SQLITE_OK { throw QSEventAnalyticsError.database }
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

    /// Properties

    typealias Row = (record: StoredEvent, failures: Int)
    private static let schemaVersion: Int32 = 2
    private let db: OpaquePointer
    private var nextSizeCheck: TimeInterval = 0
}
