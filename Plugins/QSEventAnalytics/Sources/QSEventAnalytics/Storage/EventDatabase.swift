import CryptoKit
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
            if version < 2 {
                // 保留已版本化的事件。升级前的记录属于第 0 代。
                try execute("ALTER TABLE events ADD COLUMN generation INTEGER NOT NULL DEFAULT 0")
            }
            if version < 3 {
                try execute("ALTER TABLE events ADD COLUMN receipt_key TEXT")
                try execute("ALTER TABLE events ADD COLUMN sequence_key TEXT")
                try execute("CREATE UNIQUE INDEX reliable_pending ON events(receipt_key) WHERE targets IN (1,3) AND receipt_key IS NOT NULL")
                try execute("CREATE INDEX ordered_pending ON events(sequence_key) WHERE targets IN (1,3) AND sequence_key IS NOT NULL")
                try execute("CREATE TABLE receipts (key TEXT PRIMARY KEY NOT NULL, status INTEGER NOT NULL)")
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
                generation: UInt64 = 0, enqueuedAt: TimeInterval = Date().timeIntervalSince1970,
                sequenceKey: String? = nil) throws -> Bool {
        guard !targets.isEmpty else { return false }
        var receiptKey: String?
        if let eventID = record.reliableID {
            guard let api = record.api, targets.contains(.api) else { throw QSEventAnalyticsError.notInitialized }
            guard try status(api: api, eventID: eventID) == nil else { return false }
            receiptKey = Self.digest(scope: api, value: eventID)
        }
        try execute("""
            INSERT INTO events(id,snapshot,due,targets,generation,receipt_key,sequence_key)
            VALUES(?1,?2,?3,\(targets.rawValue),\(generation),?4,?5)
            ON CONFLICT(id) DO NOTHING
            """, id: record.id, snapshot: record, due: enqueuedAt, receiptKey: receiptKey,
             groupKey: sequenceKey.map { Self.digest(scope: record.api ?? "", value: $0) })
        let inserted = sqlite3_changes(db) == 1
        checkSize()
        return inserted
    }

    private static func digest(scope: String, value: String) -> String {
        Data(SHA256.hash(data: Data((scope + "\0" + value).utf8))).base64EncodedString()
    }

    func status(api: String, eventID: String) throws -> QSReliableEventReceipt.Status? {
        try query("""
            SELECT status FROM receipts WHERE key = ?1
            UNION ALL SELECT 0 FROM events WHERE receipt_key = ?1 AND targets IN (1,3) LIMIT 1
            """) { statement in
            let key = Self.digest(scope: api, value: eventID)
            try bind(text: key, at: 1, to: statement)
            switch sqlite3_step(statement) {
            case SQLITE_DONE: return nil
            case SQLITE_ROW:
                guard let result = QSReliableEventReceipt.Status(rawValue: Int(sqlite3_column_int(statement, 0)))
                else { throw QSEventAnalyticsError.database }
                return result
            default: throw QSEventAnalyticsError.database
            }
        }
    }

    /// 回执与 API 待发位同一事务提交，清空最后一个渠道后只保留摘要和结果。
    func finishReliable(id: UUID, status: QSReliableEventReceipt.Status) throws {
        guard status != .pending else { throw QSEventAnalyticsError.invalidEvent }
        try execute("BEGIN IMMEDIATE")
        do {
            try execute("""
                INSERT INTO receipts(key,status) SELECT receipt_key,\(status.rawValue) FROM events
                WHERE id = ? AND receipt_key IS NOT NULL AND targets IN (1,3)
                """, id: id)
            guard sqlite3_changes(db) == 1 else { throw QSEventAnalyticsError.database }
            try complete(id: id, target: .api)
            guard sqlite3_changes(db) == 1 else { throw QSEventAnalyticsError.database }
            try execute("COMMIT")
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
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
            try execute("DELETE FROM receipts")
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
        try query("SELECT MIN(due) FROM events WHERE \(Self.sendableAPI)") { statement in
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
        case .api: filter = "due <= ? AND \(Self.sendableAPI) ORDER BY due, rowid"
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
        try query("SELECT rowid,id,snapshot,failures,receipt_key FROM events WHERE \(filter) LIMIT 50") { statement in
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
                          record.hasConsistentIdentity,
                          matchesReceipt(record: record, column: sqlite3_column_text(statement, 4)) else {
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

    private func matchesReceipt(record: StoredEvent, column: UnsafePointer<UInt8>?) -> Bool {
        guard let eventID = record.reliableID else { return column == nil }
        guard let column, let api = record.api else { return false }
        return String(cString: column) == Self.digest(scope: api, value: eventID)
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

    private func bind(text: String, at index: Int32, to statement: OpaquePointer) throws {
        let copy = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        guard sqlite3_bind_text(statement, index, text, -1, copy) == SQLITE_OK else { throw QSEventAnalyticsError.database }
    }

    private func execute(_ sql: String, id: UUID? = nil, snapshot: StoredEvent? = nil, due: TimeInterval? = nil,
                         receiptKey: String? = nil, groupKey: String? = nil) throws {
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
            if let receiptKey { try bind(text: receiptKey, at: 4, to: statement) }
            if let groupKey { try bind(text: groupKey, at: 5, to: statement) }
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
    // 定时器和取批共用队首条件，避免已到期的后续事件越过退避中的前一条或触发空转。
    private static let sendableAPI = """
        targets IN (1,3) AND (sequence_key IS NULL OR NOT EXISTS (
            SELECT 1 FROM events AS earlier WHERE earlier.sequence_key = events.sequence_key
            AND earlier.targets IN (1,3) AND earlier.rowid < events.rowid
        ))
        """
    private static let schemaVersion: Int32 = 3
    private let db: OpaquePointer
    private var nextSizeCheck: TimeInterval = 0
}
