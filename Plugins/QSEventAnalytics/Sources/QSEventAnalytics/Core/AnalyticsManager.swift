import Foundation
import QSDeviceInfo
import QSIpLocation

/// SQLite 由一个 actor 独占。API 串行取批，Firebase 有独立的完成状态。
actor AnalyticsManager {
    /// System Funcs

    init(journal: CleanupJournal) {
        self.journal = journal
        sequence = journal.revision
    }

    /// Custom Funcs

    func handle(command: AnalyticsCommand) {
        switch command {
        case .configure(let config, let readiness):
            do {
                try configure(config: config)
                readiness?.resume()
            } catch { readiness?.resume(throwing: error) }
        case .submit(let record, let targets):
            submit(record: record, targets: targets)
        case .reliable(let record, let targets, let key, let completion):
            do {
                let result = try submitReliable(record: record, targets: targets, sequenceKey: key)
                completion.resume(returning: result)
            } catch { completion.resume(throwing: error) }
        case .status(let eventID, let completion):
            do { completion.resume(returning: try status(eventID: eventID)) }
            catch { completion.resume(throwing: error) }
        case .stop(let sequence): stop(sequence: sequence)
        }
    }

    func configure(config: DeliveryConfiguration) throws {
        if configuration?.apiVersion !== config.apiVersion { cancelAPI() }
        if configuration?.api == nil, config.api != nil { checkDestination = true }
        configuration = config
        sequence = config.sequence
        if config.removal.contains(.api) { completedAPI.removeAll() }
        if config.removal.contains(.firebase) { handedOff.removeAll() }
        if config.api != nil, monitor == nil, config.apiVersion.isActive {
            let token = config.apiVersion
            monitor = NetworkMonitor(onChange: { [weak self] connected in
                Task { await self?.connectionChanged(connected: connected, token: token) }
            }, onForeground: { [weak self] in
                Task { await self?.schedule() }
            })
        }
        performCleanup()
        guard !journal.blocksCollection else { throw QSEventAnalyticsError.cleanupFailed }
        if !config.apiVersion.isActive || !config.firebaseVersion.isActive {
            throw QSEventAnalyticsError.configurationSuperseded
        }
        let usable = config.activeTargets.subtracting(journal.blockedTargets)
        if (config.api != nil || config.firebase == .ready) &&
            !usable.contains(.api) && !(config.firebase == .ready && usable.contains(.firebase)) {
            throw QSEventAnalyticsError.cleanupFailed
        }
    }

    func stop(sequence: UInt64) {
        configuration?.apiVersion.invalidate()
        configuration?.firebaseVersion.invalidate()
        configuration = nil
        cancelAPI()
        storageRetry?.cancel()
        storageRetry = nil
        completedAPI.removeAll()
        handedOff.removeAll()
        self.sequence = sequence
        checkDestination = false
        performCleanup()
        store = nil
    }

    func submit(record: StoredEvent, targets requested: DeliveryTargets) {
        guard !journal.blocksCollection else { return }
        var snapshot = record
        let targets: DeliveryTargets
        if requested == .unbound {
            targets = configuration == nil ? .unbound : destinations(record: &snapshot)
        } else {
            guard let config = configuration else { return }
            targets = requested.intersection(config.activeTargets).subtracting(journal.blockedTargets)
        }
        guard !targets.isEmpty else { return }
        let db: EventDatabase
        do {
            db = try database()
        } catch {
            // 清理未完成时禁止通过直发绕过停止采集。
            guard !journal.blocksCollection else { return }
            deliverDirectly(record: snapshot, targets: targets)
            return
        }
        do {
            guard try db.insert(snapshot, targets: targets, generation: sequence) else { return }
        } catch {
            // 结果不明时必须查明原主键确实不存在，不能把查库失败当成未写入。
            guard (try? db.contains(id: snapshot.id)) == false else {
                retryStorage()
                return
            }
            deliverDirectly(record: snapshot, targets: targets)
            return
        }
        if targets.contains(.firebase) { deliverFirebase() }
        if targets.contains(.api) { schedule() }
    }

    /// 可靠事件必须先落库。无法确认结果时由宿主使用同一 ID 重交，禁止降级为直发。
    private func submitReliable(record: StoredEvent, targets: DeliveryTargets, sequenceKey: String?) throws
        -> QSReliableEventReceipt.Status {
        guard let config = configuration, let api = config.api, record.matches(config: api),
              let eventID = record.reliableID, targets.contains(.api),
              config.apiVersion.isActive else { throw QSEventAnalyticsError.notInitialized }
        let eligible = targets.intersection(config.activeTargets).subtracting(journal.blockedTargets)
        guard eligible == targets else { throw QSEventAnalyticsError.cleanupFailed }
        let db = try database()
        guard try db.insert(record, targets: eligible, generation: sequence, sequenceKey: sequenceKey) else {
            guard let previous = try db.status(api: api.api, eventID: eventID)
            else { throw QSEventAnalyticsError.database }
            return previous
        }
        if eligible.contains(.firebase) { deliverFirebase() }
        schedule()
        return .pending
    }

    private func status(eventID: String) throws -> QSReliableEventReceipt.Status? {
        guard let config = configuration, let api = config.api,
              canSend(token: config.apiVersion) else { throw QSEventAnalyticsError.notInitialized }
        return try database().status(api: api.api, eventID: eventID)
    }

    private func destinations(record: inout StoredEvent) -> DeliveryTargets {
        guard let config = configuration else { return .unbound }
        var targets: DeliveryTargets = []
        if let api = config.api {
            if record.event.isValid {
                record.bind(api: api)
                targets.insert(.api)
            } else {
                AnalyticsLog.error(.invalidEvent)
            }
        }
        if config.firebase != .disabled, record.apiOnly != true {
            if FirebaseEventReporter.isValid(code: record.event.code) {
                targets.insert(.firebase)
            } else {
                AnalyticsLog.error(.invalidFirebaseEvent)
            }
        }
        return targets.subtracting(journal.blockedTargets)
    }

    /// 无第二套缓存。仅对已就绪渠道尝试一次，任务完成即释放。
    private func deliverDirectly(record: StoredEvent, targets: DeliveryTargets) {
        logFallback(error: .database)
        guard let config = configuration else { return }
        #if os(iOS) || os(macOS) || os(tvOS)
        if targets.contains(.firebase), config.firebase == .ready, canSend(token: config.firebaseVersion, target: .firebase) {
            FirebaseEventReporter.send(code: record.event.code, extra: record.event.extra, appVersion: record.appVersion)
        }
        #endif
        let token = config.apiVersion
        guard targets.contains(.api), canSend(token: token), directRequests[record.id] == nil else { return }
        guard directRequests.count < 3 else {
            logFallback(error: .directLimit)
            return
        }
        directRequests[record.id] = Task {
            _ = await send(record: record, token: token, stored: false)
            directRequests.removeValue(forKey: record.id)
        }
    }

    private func logFallback(error: QSEventAnalyticsError) {
        let now = ProcessInfo.processInfo.systemUptime
        if error == .directLimit {
            guard now >= nextLimitLog else { return }
            nextLimitLog = now + 60
        } else {
            guard now >= nextFallbackLog else { return }
            nextFallbackLog = now + 60
        }
        AnalyticsLog.error(error)
    }

    /// 每个范围独立提交清理结果。全局清理有最高优先级，不能被直发绕过。
    private func performCleanup() {
        for request in journal.pending(through: sequence) {
            do {
                // 全局撤销期间禁止新采集，即使偏好设置重置也必须清空所有旧记录。
                if request.target == .all {
                    try database().discard(targets: .all)
                } else {
                    try database().discard(targets: request.target, before: request.version)
                }
                try journal.finish(target: request.target, version: request.version)
            } catch {
                retryStorage()
                if request.target == .all { return }
            }
        }
        guard let configuration, !journal.blocksCollection else { return }
        if checkDestination, let api = configuration.api, !journal.blockedTargets.contains(.api) {
            do {
                try database().discardMismatchedAPI(config: api)
                checkDestination = false
            } catch { retryStorage() }
        }
        resolvePending()
    }

    private func resolvePending() {
        guard configuration != nil else { return }
        do {
            let db = try database()
            // 绑定与清理按命令顺序完成。旧版本仅失去发送资格，不跳过数据库操作。
            while true {
                let rows = try db.pending(at: 0, target: .unbound)
                guard !rows.isEmpty else { break }
                for row in rows {
                    var snapshot = row.record
                    let targets = destinations(record: &snapshot)
                    try db.bind(record: snapshot, targets: targets)
                }
            }
            // 绑定完成即可接受新事件，历史 SDK 派发独立调度。
            Task { self.deliverFirebase() }
            schedule()
        } catch { retryStorage() }
    }

    private func deliverFirebase() {
        #if os(iOS) || os(macOS) || os(tvOS)
        guard !journal.blockedTargets.contains(.firebase), let config = configuration, config.firebase == .ready else { return }
        let token = config.firebaseVersion
        do {
            let db = try database()
            while token.isActive {
                let rows = try db.pending(at: 0, target: .firebase)
                guard !rows.isEmpty else { break }
                for row in rows {
                    guard canSend(token: token, target: .firebase) else { return }
                    let id = row.record.id
                    // 先交给 SDK，再清除待发位。写回失败时本进程仅重试完成标记。
                    if handedOff.insert(id).inserted {
                        FirebaseEventReporter.send(code: row.record.event.code, extra: row.record.event.extra,
                                                   appVersion: row.record.appVersion)
                    }
                    guard token.isActive else { return }
                    try db.complete(id: id, target: .firebase)
                    handedOff.remove(id)
                }
            }
        } catch { retryStorage() }
        #endif
    }

    private func retryStorage() {
        guard storageRetry == nil else { return }
        AnalyticsLog.error(.database)
        guard configuration != nil else { return }
        storageRetry = Task {
            do { try await Task.sleep(nanoseconds: 30_000_000_000) }
            catch { return }
            guard !Task.isCancelled else { return }
            storageRetry = nil
            performCleanup()
        }
    }

    private func canSend(token: ChannelVersion, target: DeliveryTargets = .api) -> Bool {
        token.isActive && !Task.isCancelled && !journal.blockedTargets.contains(target)
    }

    private func send(record: StoredEvent, token: ChannelVersion, stored: Bool) async -> QSEventAnalyticsError? {
        let body: Data
        let api: String
        do {
            guard let url = record.api, let config = configuration?.api,
                  record.matches(config: config) else { throw QSEventAnalyticsError.invalidURL }
            api = url
            guard canSend(token: token) else { return nil }
            if let existing = record.body {
                body = existing
            } else {
                guard let userId = await QSDeviceInfo.getUserId(), !userId.isEmpty else {
                    throw QSEventAnalyticsError.userIdUnavailable
                }
                guard canSend(token: token) else { return nil }
                let location = await QSIpLocation.getIpLocation()
                guard canSend(token: token) else { return nil }
                body = try ApiEventRequest.makeBody(
                    record: record, userId: userId, ip: location?.ip ?? "",
                    country: location?.countryName ?? "", city: location?.cityName ?? ""
                )
                if stored {
                    var completed = record
                    completed.body = body
                    try database().update(completed)
                }
            }
        } catch {
            guard canSend(token: token) else { return nil }
            let reason = error as? QSEventAnalyticsError ?? .encoding
            if stored { AnalyticsLog.error(reason) }
            else { logFallback(error: reason) }
            return reason
        }

        guard canSend(token: token) else { return nil }
        let failure: QSEventAnalyticsError?
        do {
            try await ApiEventRequest.upload(api: api, body: body, token: token)
            failure = nil
        } catch {
            failure = error as? QSEventAnalyticsError ?? .network
        }
        guard canSend(token: token) else { return nil }
        AnalyticsLog.apiResult(event: record.event, error: failure)
        return failure
    }

    private func finish(record: StoredEvent, failures: Int, error: QSEventAnalyticsError?) throws {
        let result: QSReliableEventReceipt.Status
        if let previous = completedAPI[record.id] {
            result = previous
        } else if let error, RetryPolicy.shouldRetry(error: error), record.ignoreFailure != true {
            let deadline = Date().timeIntervalSince1970 + RetryPolicy.delay(previousFailures: failures)
            try database().postpone(id: record.id, until: deadline)
            return
        } else {
            result = error == nil ? .confirmed : .rejected
            completedAPI[record.id] = result
        }
        if let eventID = record.reliableID {
            try database().finishReliable(id: record.id, status: result)
            if result == .confirmed {
                NotificationCenter.default.post(name: QSEventAnalytics.apiConfirmed, object: eventID)
            }
        } else {
            try database().complete(id: record.id, target: .api)
        }
        completedAPI.removeValue(forKey: record.id)
    }

    private func database() throws -> EventDatabase {
        if let store { return store }
        let db = try EventDatabase.open(directory: journal.directory)
        store = db
        return db
    }

    private func connectionChanged(connected: Bool, token: ChannelVersion) {
        guard token.isActive, token === configuration?.apiVersion else { return }
        online = connected
        if connected { schedule() }
        else { cancelTimer() }
    }

    private func schedule() {
        guard !journal.blockedTargets.contains(.api), let config = configuration, config.api != nil,
              config.apiVersion.isActive, !checkDestination, online, worker == nil else { return }
        do {
            guard let next = try database().nextDeadline() else { return }
            armTimer(at: max(next, blockedUntil), token: config.apiVersion)
        } catch { retryStorage() }
    }

    private func cancelAPI() {
        monitor = nil
        online = false
        blockedUntil = 0
        cancelTimer()
        worker?.cancel()
        for task in directRequests.values { task.cancel() }
    }

    private func cancelTimer() {
        timer?.cancel()
        timer = nil
        deadline = nil
    }

    private func armTimer(at time: TimeInterval, token: ChannelVersion) {
        if let deadline, deadline <= time { return }
        cancelTimer()
        deadline = time
        let delay = max(0, min(1800, time - Date().timeIntervalSince1970))
        timer = Task {
            do { try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000)) }
            catch { return }
            guard !Task.isCancelled, token.isActive else { return }
            timer = nil
            deadline = nil
            guard online, worker == nil, !journal.blockedTargets.contains(.api) else { return }
            worker = Task { await sendBatch(token: token) }
        }
    }

    /// 跨 await 保持唯一发送任务。旧任务退出后新配置才能重新取批。
    private func sendBatch(token: ChannelVersion) async {
        defer {
            worker = nil
            schedule()
        }
        do {
            guard canSend(token: token) else { return }
            let rows = try database().pending(at: Date().timeIntervalSince1970)
            for row in rows {
                guard online, canSend(token: token) else { return }
                let record = row.record
                let result = completedAPI[record.id] != nil ? nil :
                    await send(record: record, token: token, stored: true)
                guard canSend(token: token) else { return }
                try finish(record: record, failures: row.failures, error: result)
            }
        } catch {
            AnalyticsLog.error(.database)
            blockedUntil = Date().timeIntervalSince1970 + 30
        }
    }

    /// Properties

    private let journal: CleanupJournal
    private var sequence: UInt64 = 0
    private var checkDestination = false
    private var nextFallbackLog: TimeInterval = 0
    private var nextLimitLog: TimeInterval = 0
    private var configuration: DeliveryConfiguration?
    private var handedOff: Set<UUID> = []
    private var completedAPI: [UUID: QSReliableEventReceipt.Status] = [:]
    private var store: EventDatabase?
    private var monitor: NetworkMonitor?
    private var online = false
    private var worker: Task<Void, Never>?
    private var directRequests: [UUID: Task<Void, Never>] = [:]
    private var timer: Task<Void, Never>?
    private var storageRetry: Task<Void, Never>?
    private var deadline: TimeInterval?
    private var blockedUntil: TimeInterval = 0
}
