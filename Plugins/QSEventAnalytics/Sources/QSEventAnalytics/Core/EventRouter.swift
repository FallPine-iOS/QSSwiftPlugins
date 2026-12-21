import Foundation
import QSDeviceInfo

/// 提交按顺序处理。宿主回调不占用状态锁，可安全读取当前页面和会话。
final class EventRouter: @unchecked Sendable {
    /// System Funcs

    init(journal: CleanupJournal) {
        self.journal = journal
    }

    /// Custom Funcs

    func configure(config: DeliveryConfiguration, systemVersion: String,
                   commonParameters: QSEventAnalytics.CommonParameters? = nil,
                   readiness: CheckedContinuation<Void, Error>? = nil) {
        lock.withLock {
            var next = config
            next.replace(previous: configuration)
            next.sequence = journal.request(targets: next.removal)
            if firstConfiguration == nil { firstConfiguration = next }
            configuration = next
            stopped = false
            self.systemVersion = systemVersion
            if let commonParameters { replaceProvider(provider: commonParameters) }
            channel.continuation.yield(.configure(next, readiness))
        }
    }

    func setCommonParameters(provider: QSEventAnalytics.CommonParameters?) {
        lock.withLock { replaceProvider(provider: provider) }
    }

    private func replaceProvider(provider: QSEventAnalytics.CommonParameters?) {
        self.provider = provider
        providerVersion &+= 1
        knownDynamicKeys.removeAll()
    }

    func stop() {
        lock.withLock {
            stopped = true
            epoch &+= 1
            configuration?.apiVersion.invalidate()
            configuration?.firebaseVersion.invalidate()
            configuration = nil
            firstConfiguration = nil
            pages.clear()
            replaceProvider(provider: nil)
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
                let key = code.hasPrefix("page_in_") ? String(code.dropFirst("page_in_".count)) : code
                let page = QSPageData(pageInstanceId: pageInstanceId, code: key, name: name, extra: extra)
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
            let change = pages.transition(action: action, now: ProcessInfo.processInfo.systemUptime,
                                          dynamicKeys: knownDynamicKeys)
            var drafts: [EventDraft] = []
            if let exit = change.exit {
                drafts.append(EventDraft(code: "page_out_" + exit.code, name: exit.name, type: .pageOut,
                                         page: exit.code, time: time, history: exit.extra ?? [:],
                                         extra: exitExtra?.validFields() ?? [:], source: exit.inferredSource,
                                         duration: exit.extra?["duration_ms"]))
            }
            if let enter = change.enter {
                drafts.append(EventDraft(code: "page_in_" + enter.code, name: enter.name, type: .pageIn,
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
        submissionLock.withLock {
            lock.lock()
            let config = configuration
            let allowed = config?.activeTargets.subtracting(journal.blockedTargets)
            guard !stopped, !journal.blocksCollection, allowed?.isEmpty != true,
                  receipt == nil || allowed?.contains(.api) == true else {
                lock.unlock()
                return false
            }
            let drafts = prepare()
            let version = epoch
            let session = self.session
            let systemVersion = self.systemVersion
            let read = provider
            let parametersVersion = providerVersion
            let previousKeys = knownDynamicKeys
            lock.unlock()
            guard !drafts.isEmpty else { return false }

            let raw = read?() ?? [:]
            let common = raw.validFields()
            let dynamicKeys = previousKeys.union(raw.keys)
            return lock.withLock {
                guard !stopped, !journal.blocksCollection, epoch == version else { return false }
                let newKeys = dynamicKeys.subtracting(previousKeys)
                if !newKeys.isEmpty {
                    if parametersVersion == providerVersion { knownDynamicKeys.formUnion(newKeys) }
                    pages.removeDynamicValues(keys: newKeys)
                }
                // 已确定的目标只能减少。回调期间首次完成初始化时也只匹配第一次配置。
                let origin = config ?? firstConfiguration
                var targets = origin?.activeTargets ?? .unbound
                if let allowed { targets.formIntersection(allowed) }
                targets.subtract(journal.blockedTargets)
                guard !targets.isEmpty else { return false }
                for draft in drafts {
                    let event = draft.model(session: session, common: common, dynamicKeys: dynamicKeys)
                    var record = StoredEvent(id: draft.id, event: event, systemVersion: systemVersion,
                                             appVersion: appVersion, environment: environment, reliableID: draft.reliableID)
                    var eligible = targets
                    if eligible.contains(.api) { record.bind(api: origin?.api) }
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
    private let submissionLock = NSLock()
    private let lock = NSLock()
    private var knownDynamicKeys: Set<String> = []
    private var stopped = false
    private var launched = false
    private var epoch: UInt64 = 0
    private var providerVersion: UInt64 = 0
    private var configuration: DeliveryConfiguration?
    private var firstConfiguration: DeliveryConfiguration?
    private var provider: QSEventAnalytics.CommonParameters?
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
