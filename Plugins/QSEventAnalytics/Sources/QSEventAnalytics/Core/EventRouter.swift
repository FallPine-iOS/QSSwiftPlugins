import Foundation

/// 锁只保护同步可见的状态和命令入队顺序，不等待磁盘、网络或业务回调。
final class EventRouter: @unchecked Sendable {
    func configure(api: QSApiConfig?, firebase: Bool, systemVersion: String, appVersion: String) {
        lock.withLock {
            self.api = api
            self.firebase = firebase
            self.systemVersion = systemVersion
            self.appVersion = appVersion
            if api == nil { pages = PageTracker() }
            channel.continuation.yield(.configure(enabled: api != nil))
        }
    }

    func add(
        code: String, name: String?, type: QSApiEventType?, belongPage: String?,
        timestamp: Int64?, extra: [String: QSEventValue]?, callbacks: EventCallbacks
    ) {
        lock.withLock {
            guard firebase || api != nil else {
                assertionFailure("请先初始化 QSEventAnalytics。")
                AnalyticsLog.error(.notInitialized)
                return
            }
            if firebase {
                if FirebaseEventReporter.isValid(code: code, extra: extra) {
                    channel.continuation.yield(.firebase(code: code, extra: extra))
                } else {
                    assertionFailure("Firebase 事件名称或参数无效。")
                    AnalyticsLog.error(.invalidFirebaseEvent)
                }
            }
            guard let api else { return }
            let event = QSApiEventModel(
                sessionId: session, code: code, name: name, type: type, belongPage: belongPage,
                timestamp: timestamp ?? Int64(Date().timeIntervalSince1970 * 1000), extra: extra
            )
            guard event.isValid else {
                assertionFailure("API 事件编码、名称、类型或参数无效。")
                AnalyticsLog.error(.invalidEvent)
                callbacks.finish(event: event, error: .invalidEvent)
                return
            }
            if let exit = pages.record(event: event) {
                enqueue(event: exit, config: api, callbacks: EventCallbacks())
            }
            enqueue(event: event, config: api, callbacks: callbacks)
        }
    }

    func updateSessionId() { lock.withLock { session = UUID().uuidString } }

    private func enqueue(event: QSApiEventModel, config: QSApiConfig, callbacks: EventCallbacks) {
        #if DEBUG
        let environment = "dev"
        #else
        let environment = "prd"
        #endif
        let record = StoredEvent(id: UUID(), api: config.api, names: config.parameterNameModel, event: event,
                                 systemVersion: systemVersion, appVersion: appVersion, environment: environment)
        channel.continuation.yield(.submit(record, persist: !config.ignoreFailedEventCodes.contains(event.code), callbacks: callbacks))
    }

    /// Properties

    var sessionId: String { lock.withLock { session } }
    var currentPage: QSPageData? { lock.withLock { pages.current } }

    private let lock = NSLock()
    private var pages = PageTracker()
    private var session = UUID().uuidString
    private var api: QSApiConfig?
    private var firebase = false
    private var systemVersion = ""
    private var appVersion = ""

    private let channel = AsyncStream<AnalyticsCommand>.makeStream()
    var commands: AsyncStream<AnalyticsCommand> { channel.stream }
}
