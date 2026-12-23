import Foundation
import QSDeviceInfo

/// 提交按顺序处理，统一维护会话、页面栈与渠道配置快照。
final class EventRouter: @unchecked Sendable {
    /// System Funcs

    init(journal: CleanupJournal) {
        self.journal = journal
    }

    /// Custom Funcs

    func configure(config: DeliveryConfiguration, systemVersion: String,
                   readiness: CheckedContinuation<Void, Error>? = nil) {
        lock.withLock {
            var next = config
            next.replace(previous: configuration)
            next.sequence = journal.request(targets: next.removal)
            configuration = next
            stopped = false
            self.systemVersion = systemVersion
            channel.continuation.yield(.configure(next, readiness))
        }
    }

    func stop() {
        lock.withLock {
            stopped = true
            configuration?.apiVersion.invalidate()
            configuration?.firebaseVersion.invalidate()
            configuration = nil
            pages.clear()
            let sequence = journal.request(targets: .all)
            channel.continuation.yield(.stop(sequence))
        }
    }

    func add(code: String, name: String, type: QSApiEventType, belongPage: String?,
             timestamp: Int64?, extra: [String: QSEventValue]?, pageInstanceId: String? = nil) {
        guard QSApiEventModel.validIdentity(code: code, name: name, type: type) else {
            AnalyticsLog.error(.invalidEvent)
            return
        }
        if type == .pageIn || type == .pageOut {
            guard let pageInstanceId else {
                AnalyticsLog.error(.invalidEvent)
                return
            }
            if type == .pageOut {
                navigate(action: .exit(pageInstanceId), timestamp: timestamp, exitExtra: extra)
            } else {
                let page = QSPageData(pageInstanceId: pageInstanceId, code: code, name: name, extra: extra)
                navigate(action: .push(page), timestamp: timestamp)
            }
            return
        }
        submit {
            if type == .appLaunch && launched { return [] }
            if let config = configuration, config.api == nil && !FirebaseEventReporter.isValid(code: code) {
                AnalyticsLog.error(.invalidFirebaseEvent)
                return []
            }
            return [EventDraft(code: code, name: name, type: type, page: belongPage ?? pages.current?.code,
                               time: timestamp ?? milliseconds, extra: extra?.validFields() ?? [:])]
        }
    }

    func addReliable(eventID: String, sequenceKey: String?, code: String, name: String, type: QSApiEventType,
                     belongPage: String?, timestamp: Int64?, extra: [String: QSEventValue]?) async throws
        -> QSReliableEventReceipt {
        guard QSApiEventModel.validIdentity(code: code, name: name, type: type),
              type != .appLaunch, type != .pageIn, type != .pageOut,
              !eventID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              sequenceKey?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != true
        else { throw QSEventAnalyticsError.invalidEvent }
        let status = try await withCheckedThrowingContinuation { continuation in
            let accepted = submit(sequenceKey: sequenceKey, receipt: continuation) {
                [EventDraft(code: code, name: name, type: type, page: belongPage ?? pages.current?.code,
                            time: timestamp ?? milliseconds, extra: extra?.validFields() ?? [:], reliableID: eventID)]
            }
            if !accepted { continuation.resume(throwing: QSEventAnalyticsError.notInitialized) }
        }
        return QSReliableEventReceipt(eventID: eventID, status: status)
    }

    func status(eventID: String) async throws -> QSReliableEventReceipt.Status? {
        try await withCheckedThrowingContinuation { continuation in
            lock.withLock {
                guard !stopped, configuration?.activeTargets.contains(.api) == true,
                      !journal.blockedTargets.contains(.api) else {
                    continuation.resume(throwing: QSEventAnalyticsError.notInitialized)
                    return
                }
                channel.continuation.yield(.status(eventID, continuation))
            }
        }
    }

    func navigate(action: PageAction, timestamp: Int64? = nil, exitExtra: [String: QSEventValue]? = nil) {
        submit {
            let time = timestamp ?? milliseconds
            let change = pages.transition(action: action, now: ProcessInfo.processInfo.systemUptime)
            let automaticExit = change.enter != nil
            var drafts: [EventDraft] = []
            if let exit = change.exit {
                drafts.append(EventDraft(code: exit.code, name: exit.name, type: .pageOut,
                                         page: exit.code, time: automaticExit ? time - 1 : time,
                                         history: exit.extra ?? [:], extra: exitExtra?.validFields() ?? [:],
                                         source: exit.inferredSource, duration: exit.extra?["duration_ms"],
                                         apiOnly: automaticExit))
            }
            if let enter = change.enter {
                drafts.append(EventDraft(code: enter.code, name: enter.name, type: .pageIn,
                                         page: enter.code, time: time, history: enter.extra ?? [:],
                                         source: enter.inferredSource))
            }
            return drafts
        }
    }

    func setBackground(value: Bool) {
        lock.withLock { pages.setBackground(value: value, now: ProcessInfo.processInfo.systemUptime) }
    }

    func updateSessionId() { lock.withLock { session = UUID().uuidString } }

    @discardableResult
    private func submit(sequenceKey: String? = nil,
                        receipt: CheckedContinuation<QSReliableEventReceipt.Status, Error>? = nil,
                        prepare: () -> [EventDraft]) -> Bool {
        lock.withLock {
            let config = configuration
            let allowed = config?.activeTargets.subtracting(journal.blockedTargets)
            guard !stopped, !journal.blocksCollection, allowed?.isEmpty != true,
                  receipt == nil || allowed?.contains(.api) == true else { return false }
            let drafts = prepare()
            guard !drafts.isEmpty else { return false }
            var targets = config?.activeTargets ?? .unbound
            targets.subtract(journal.blockedTargets)
            guard !targets.isEmpty else { return false }
            for draft in drafts {
                let event = draft.model(session: session, appVersion: appVersion)
                var record = StoredEvent(id: draft.id, event: event, systemVersion: systemVersion,
                                         appVersion: appVersion, environment: environment,
                                         reliableID: draft.reliableID, apiOnly: draft.apiOnly ? true : nil)
                var eligible = targets
                if draft.apiOnly { eligible.remove(.firebase) }
                if eligible.contains(.api) { record.bind(api: config?.api) }
                if eligible.contains(.firebase), !FirebaseEventReporter.isValid(code: event.code) {
                    eligible.remove(.firebase)
                    AnalyticsLog.error(.invalidFirebaseEvent)
                }
                guard !eligible.isEmpty else {
                    if receipt != nil { return false }
                    continue
                }
                if draft.type == .appLaunch { launched = true }
                if let receipt {
                    guard eligible.contains(.api) else { return false }
                    channel.continuation.yield(.reliable(record, eligible, sequenceKey, receipt))
                    return true
                }
                channel.continuation.yield(.submit(record, eligible))
            }
            return true
        }
    }

    func isCurrent(configurationId: UUID) -> Bool {
        lock.withLock { !stopped && configuration?.id == configurationId }
    }

    /// Properties

    var sessionId: String { lock.withLock { session } }
    var currentPage: QSPageData? { lock.withLock { pages.current } }
    var commands: AsyncStream<AnalyticsCommand> { channel.stream }

    private var milliseconds: Int64 { Int64(Date().timeIntervalSince1970 * 1000) }
    private let journal: CleanupJournal
    private let lock = NSLock()
    private var stopped = false
    private var launched = false
    private var configuration: DeliveryConfiguration?
    private var pages = PageTracker()
    private var session = UUID().uuidString
    private var systemVersion: String = {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        return "\(os.majorVersion).\(os.minorVersion)" + (os.patchVersion == 0 ? "" : ".\(os.patchVersion)")
    }()
    private let appVersion = QSDeviceInfo.getAppVersion()
    #if DEBUG
    private let environment = "dev"
    #else
    private let environment = "prd"
    #endif
    private let channel = AsyncStream<AnalyticsCommand>.makeStream()
}
