import Foundation
import QSDeviceInfo

public enum QSEventAnalytics {
    /// 在主线程准备 Firebase 和版本信息。配置失败时保留此前生效的通道。
    @MainActor
    public static func initialize(category: QSEventCategory) throws {
        let config: QSApiConfig?
        var firebase = false
        switch category {
        case .api(let api):
            try api.validate()
            config = api
        #if os(iOS) || os(macOS) || os(tvOS)
        case .firebase:
            try FirebaseEventReporter.configure()
            firebase = true
            config = nil
        #endif
        case .all(let api):
            try api.validate()
            config = api
            #if os(iOS) || os(macOS) || os(tvOS)
            do {
                try FirebaseEventReporter.configure()
                firebase = true
            } catch {
                AnalyticsLog.error(.invalidFirebaseConfiguration)
            }
            #endif
        }
        router.configure(api: config, firebase: firebase,
                         systemVersion: QSDeviceInfo.getDeviceOSVersion(), appVersion: QSDeviceInfo.getAppVersion())
        AnalyticsLog.debug("已更新埋点配置。")
    }

    /// 同步提交，网络和数据库操作异步进行。回调仅表示 API 首次上报的结果。
    public static func addEvent(
        code: String, name: String? = nil, type: QSApiEventType? = nil, belongPage: String? = nil,
        timestamp: Int64? = nil, extra: [String: QSEventValue]? = nil,
        onSuccess: (@MainActor @Sendable () -> Void)? = nil,
        onError: (@MainActor @Sendable (QSEventAnalyticsError, QSApiEventModel) -> Void)? = nil
    ) {
        router.add(code: code, name: name, type: type, belongPage: belongPage, timestamp: timestamp,
                   extra: extra, callbacks: EventCallbacks(success: onSuccess, failure: onError))
    }

    public static func returnToPage(_ pageData: QSPageData?) {
        guard let pageData else { return }
        addEvent(code: pageData.code, name: pageData.name, type: .pageIn,
                 belongPage: pageData.code, extra: pageData.extra)
    }

    public static func updateSessionId() { router.updateSessionId() }

    /// Properties

    public static var sessionId: String { router.sessionId }
    public static var currentPageData: QSPageData? { router.currentPage }
    public static var currentPageCode: String { currentPageData?.code ?? "" }

    private static let router: EventRouter = {
        let router = EventRouter()
        let stream = router.commands
        Task(priority: .utility) {
            let manager = AnalyticsManager()
            for await command in stream {
                switch command {
                case .configure(let enabled):
                    await manager.configure(enabled: enabled)
                case .submit(let record, let persist, let callbacks):
                    await manager.submit(record: record, persist: persist, callbacks: callbacks)
                case .firebase(let code, let extra):
                    #if os(iOS) || os(macOS) || os(tvOS)
                    FirebaseEventReporter.send(code: code, extra: extra)
                    AnalyticsLog.debug("已提交给 Firebase SDK。")
                    #endif
                }
            }
        }
        return router
    }()
}
