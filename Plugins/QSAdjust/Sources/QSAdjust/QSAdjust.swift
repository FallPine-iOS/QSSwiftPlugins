import AdjustSdk
import Foundation
import QSAsaAttributionInfo
import QSDeviceInfo
import QSLog

@MainActor
public enum QSAdjust {
    /// Custom Funcs
    public static func initialize(config: QSAdjustConfig) {
        guard !initializing, !started, !events.excluded else { return }
        initializing = true
        Task {
            defer { initializing = false }
            QSLog.debug(message: "开始初始化", tag: "Adjust")
            var attempt = 0
            while !Task.isCancelled {
                if let userID = await QSDeviceInfo.getUserId(), !userID.isEmpty {
                    if !config.skipAsaCheck, await isAppleAds() {
                        events.exclude()
                        QSLog.debug(message: "ASA 归因为 true，跳过初始化并清空事件", tag: "Adjust")
                        return
                    }
                    await start(settings: config, userID: userID)
                    return
                }
                QSLog.debug(message: "暂未获取用户 ID，稍后重试", tag: "Adjust")
                await pause(attempt: attempt)
                attempt += 1
            }
        }
    }

    public static func trackEvent(eventToken: String, transactionID: UInt64? = nil) {
        if let event = events.submit(event: (eventToken, transactionID)) {
            send(event: event)
        } else if !events.excluded {
            QSLog.debug(message: "初始化前暂存事件，token=\(eventToken)", tag: "Adjust")
        }
    }

    private static func isAppleAds() async -> Bool {
        var attempt = 0
        while true {
            if let result = AdjustPolicy.appleAdsStatus(fields: await QSAsaAttributionInfo.getAttributionInfo()) {
                return result
            }
            QSLog.debug(message: "ASA 归因未明确，稍后重试", tag: "Adjust")
            await pause(attempt: attempt)
            attempt += 1
        }
    }

    private static func start(settings: QSAdjustConfig, userID: String) async {
        #if DEBUG
        let environment = ADJEnvironmentSandbox
        let suppress = false
        #else
        let environment = ADJEnvironmentProduction
        let suppress = true
        #endif
        guard let config = ADJConfig(appToken: settings.appToken, environment: environment,
                                     suppressLogLevel: suppress) else {
            QSLog.error(message: "初始化失败，无法创建配置", tag: "Adjust")
            return
        }
        #if DEBUG
        config.logLevel = .verbose
        #else
        config.logLevel = .suppress
        #endif
        reporter = AdjustAttributionReporter(settings: settings, userID: userID)
        config.delegate = reporter
        config.externalDeviceId = userID
        config.enableCostDataInAttribution()
        config.enableSendingInBackground()
        config.disableAdServices()
        config.attConsentWaitingInterval = 30
        Adjust.addGlobalCallbackParameter(userID, forKey: "external_device_id")
        Adjust.initSdk(config)
        started = true
        QSLog.debug(message: "初始化调用完成，环境=\(environment)", tag: "Adjust")
        for event in events.start() { send(event: event) }
        if let reporter {
            await reporter.fetchInitial()
        } else if settings.reportConfig.apiParameterNameModel.isValid {
            QSLog.debug(message: "归因已上报，跳过业务归因上传", tag: "Adjust")
        }
    }

    private static func send(event: AdjustEventQueue.Event) {
        guard let item = ADJEvent(eventToken: event.token) else {
            QSLog.error(message: "创建事件失败，token=\(event.token)", tag: "Adjust")
            return
        }
        if let id = event.transactionID { item.setDeduplicationId(String(id)) }
        Adjust.trackEvent(item)
        QSLog.debug(message: "已提交事件至 SDK，token=\(event.token)", tag: "Adjust")
    }

    static func pause(attempt: Int) async {
        try? await Task.sleep(nanoseconds: AdjustPolicy.retryDelay(attempt: attempt) * 1_000_000_000)
    }

    /// Properties
    private static var reporter: AdjustAttributionReporter?
    private static var events = AdjustEventQueue()
    private static var initializing = false
    private static var started = false
}
