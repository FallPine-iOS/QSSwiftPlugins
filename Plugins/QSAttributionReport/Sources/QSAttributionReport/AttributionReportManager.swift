import CryptoKit
import Foundation
import QSLog

/// 只串行处理配置和用户状态。不同用户的网络任务可以独立等待和补报。
actor AttributionReportManager {
    /// System Funcs

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    /// Custom Funcs

    func configure(config: AttributionReportConfig) {
        guard config.isValid else {
            self.config = nil
            QSLog.error(message: "归因配置无效，请检查接口、字段名、AES 参数和请求头。", tag: "QSAttributionReport")
            return
        }
        self.config = config
    }

    // 先保留调用时的配置。等待设备标识期间不阻塞后续配置，也不重复启动重试。
    func beginLookup() -> Bool {
        guard lookupConfig == nil else { return false }
        guard let config else {
            QSLog.error(message: "请先调用 configure() 配置归因上报。", tag: "QSAttributionReport")
            return false
        }
        lookupConfig = config
        return true
    }

    func start(userId: String?, fcmId: String, locale: String, pushState: Bool) -> AttributionReportRequest? {
        guard let config = lookupConfig else { return nil }
        lookupConfig = nil
        guard let userId, !userId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        guard !defaults.bool(forKey: storageKey(userId: userId)),
              activeUsers.insert(userId).inserted else { return nil }
        return AttributionReportRequest(
            config: config, userId: userId, fcmId: fcmId, locale: locale, pushState: pushState
        )
    }

    func finish(userId: String, success: Bool) {
        if success {
            defaults.set(true, forKey: storageKey(userId: userId))
        }
        activeUsers.remove(userId)
    }

    private func storageKey(userId: String) -> String {
        // 不把原始用户 ID 写入偏好设置键名，保持与 Swift 字符串相等性一致。
        let data = Data(userId.precomposedStringWithCanonicalMapping.utf8)
        return "QSAttributionReport.success." + Data(SHA256.hash(data: data)).base64EncodedString()
    }

    /// Properties

    private let defaults: UserDefaults
    private var config: AttributionReportConfig?
    private var lookupConfig: AttributionReportConfig?
    private var activeUsers: Set<String> = []
}
