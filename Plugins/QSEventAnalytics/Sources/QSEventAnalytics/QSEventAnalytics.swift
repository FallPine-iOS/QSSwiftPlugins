import Foundation
import QSDeviceInfo

public enum QSEventAnalytics {
    public typealias CommonParameters = @Sendable () -> [String: QSEventValue]

    /// Custom Funcs

    /// 等待必要清理和渠道就绪，不等待历史事件发送完成。
    @MainActor
    public static func initialize(category: QSEventCategory, commonParameters: CommonParameters? = nil) async throws {
        initialization?.cancel()
        initialization = nil
        var api: QSApiConfig?
        var wantsFirebase = false
        switch category {
        case .api(let config): api = config
        #if os(iOS) || os(macOS) || os(tvOS)
        case .firebase: wantsFirebase = true
        #endif
        case .all(let config):
            api = config
            #if os(iOS) || os(macOS) || os(tvOS)
            wantsFirebase = true
            #endif
        }

        var failure: QSEventAnalyticsError?
        // API 初始化仅做本地配置校验，网络故障由上报队列处理。
        do { try api?.validate() }
        catch {
            let reason = error as? QSEventAnalyticsError ?? .invalidParameterNames
            failure = reason
            AnalyticsLog.error(reason)
            api = nil
        }
        var firebase = DeliveryConfiguration.FirebaseState.disabled
        #if os(iOS) || os(macOS) || os(tvOS)
        if wantsFirebase {
            firebase = prepareFirebase()
            if firebase == .waiting {
                let validAPI = api
                initialization = Task { @MainActor in
                    for delay in RetryPolicy.initializationDelays {
                        do { try await Task.sleep(nanoseconds: delay * 1_000_000_000) }
                        catch { return }
                        guard !Task.isCancelled else { return }
                        let state = prepareFirebase()
                        if state != .waiting {
                            do { try await configure(api: validAPI, firebase: state) }
                            catch { AnalyticsLog.error(error as? QSEventAnalyticsError ?? .notInitialized) }
                            return
                        }
                    }
                }
            }
            if firebase != .ready {
                failure = failure ?? (firebase == .waiting ? .notInitialized : .invalidFirebaseConfiguration)
            }
        }
        #endif
        try await configure(api: api, firebase: firebase, commonParameters: commonParameters)
        if api == nil, firebase != .ready, let failure { throw failure }
    }

    #if os(iOS) || os(macOS) || os(tvOS)
    @MainActor
    private static func prepareFirebase() -> DeliveryConfiguration.FirebaseState {
        do {
            try FirebaseEventReporter.configure()
            return .ready
        } catch QSEventAnalyticsError.invalidFirebaseConfiguration {
            AnalyticsLog.error(.invalidFirebaseConfiguration)
            return .disabled
        } catch {
            AnalyticsLog.error(.notInitialized)
            return .waiting
        }
    }
    #endif

    @MainActor
    private static func configure(api: QSApiConfig?, firebase: DeliveryConfiguration.FirebaseState,
                                  commonParameters: CommonParameters? = nil) async throws {
        let config = DeliveryConfiguration(api: api, firebase: firebase)
        try await withCheckedThrowingContinuation { continuation in
            router.configure(config: config, systemVersion: QSDeviceInfo.getDeviceOSVersion(),
                             commonParameters: commonParameters, readiness: continuation)
        }
        guard router.isCurrent(configurationId: config.id) else { throw QSEventAnalyticsError.configurationSuperseded }
    }

    /// 同步拒绝后续采集，后台按顺序清理旧任务和缓存。重新初始化才恢复。
    @MainActor
    public static func stop() {
        initialization?.cancel()
        initialization = nil
        router.stop()
    }

    public static func setCommonParameters(provider: CommonParameters?) {
        router.setCommonParameters(provider: provider)
    }

    public static func addEvent(
        code: String, name: String, type: QSApiEventType, belongPage: String? = nil,
        timestamp: Int64? = nil, extra: [String: QSEventValue]? = nil, pageInstanceId: String? = nil
    ) {
        router.add(code: code, name: name, type: type, belongPage: belongPage, timestamp: timestamp,
                   extra: extra, pageInstanceId: pageInstanceId)
    }

    /// 每个路由实例创建一次，由宿主保存到该实例销毁。
    public static func makePageInstanceId() -> String { UUID().uuidString }

    public static func pageIn(pageInstanceId: String, code: String, name: String,
                              extra: [String: QSEventValue]? = nil) {
        router.navigate(action: .push(QSPageData(pageInstanceId: pageInstanceId, code: code, name: name, extra: extra)))
    }

    public static func pageOut(pageInstanceId: String) {
        router.navigate(action: .exit(pageInstanceId))
    }

    public static func pageBack(pageInstanceId: String, toPageInstanceId: String? = nil) {
        router.navigate(action: .back(current: pageInstanceId, target: toPageInstanceId))
    }

    public static func replacePage(currentPageInstanceId: String, pageInstanceId: String,
                                   code: String, name: String, extra: [String: QSEventValue]? = nil) {
        let page = QSPageData(pageInstanceId: pageInstanceId, code: code, name: name, extra: extra)
        router.navigate(action: .replace(current: currentPageInstanceId, page: page))
    }

    public static func resetPages(pageInstanceId: String, code: String, name: String,
                                  extra: [String: QSEventValue]? = nil) {
        router.navigate(action: .reset(QSPageData(pageInstanceId: pageInstanceId, code: code, name: name, extra: extra)))
    }

    public static func switchTab(pageInstanceId: String, code: String, name: String,
                                 resetToRoot: Bool = false, extra: [String: QSEventValue]? = nil) {
        let root = QSPageData(pageInstanceId: pageInstanceId, code: code, name: name, extra: extra)
        router.navigate(action: .tab(root, reset: resetToRoot))
    }

    public static func resetTab(code: String, newRootPageInstanceId: String? = nil) {
        router.navigate(action: .resetTab(code: code, newRootId: newRootPageInstanceId))
    }

    public static func updateSessionId() { router.updateSessionId() }

    /// Properties

    public static var sessionId: String { router.sessionId }
    public static var currentPageData: QSPageData? { router.currentPage }
    public static var currentPageCode: String { currentPageData?.code ?? "" }

    @MainActor private static var initialization: Task<Void, Never>?
    private static let router: EventRouter = {
        let journal = CleanupJournal(directory: EventDatabase.storageDirectory)
        let router = EventRouter(journal: journal)
        let stream = router.commands
        let lifecycle = PageLifecycle(router: router)
        Task(priority: .utility) {
            defer { withExtendedLifetime(lifecycle) {} }
            let manager = AnalyticsManager(journal: journal)
            for await command in stream {
                switch command {
                case .configure(let config, let readiness):
                    do {
                        try await manager.configure(config: config)
                        readiness?.resume()
                    } catch { readiness?.resume(throwing: error) }
                case .submit(let record, let targets):
                    await manager.submit(record: record, targets: targets)
                case .stop(let sequence): await manager.stop(sequence: sequence)
                }
            }
        }
        return router
    }()
}
