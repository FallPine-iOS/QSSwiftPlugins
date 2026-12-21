import Foundation
#if os(iOS) || os(macOS) || os(tvOS)
import FirebaseCore
import FirebaseAnalytics
#endif

enum FirebaseEventReporter {
    #if os(iOS) || os(macOS) || os(tvOS)
    @MainActor
    static func configure() throws {
        if FirebaseApp.app() != nil { return }
        // 在调用 Firebase 前验证 plist，避免把缺少必需键的配置交给 Objective-C 初始化入口。
        guard let url = Bundle.main.url(forResource: "GoogleService-Info", withExtension: "plist") else {
            throw QSEventAnalyticsError.invalidFirebaseConfiguration
        }
        // 文件存在但暂时不可读时可重试，内容错误则等待修正配置。
        let data = try Data(contentsOf: url)
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              validConfiguration(plist, bundleID: Bundle.main.bundleIdentifier),
              let options = FirebaseOptions(contentsOfFile: url.path) else {
            throw QSEventAnalyticsError.invalidFirebaseConfiguration
        }
        FirebaseApp.configure(options: options)
    }

    static func send(code: String) {
        Analytics.logEvent(code, parameters: nil)
    }
    #endif

    static func validConfiguration(_ values: [String: Any], bundleID: String?) -> Bool {
        guard let bundleID, values["BUNDLE_ID"] as? String == bundleID,
              let id = values["GOOGLE_APP_ID"] as? String,
              let sender = values["GCM_SENDER_ID"] as? String,
              let key = values["API_KEY"] as? String, !key.isEmpty,
              let project = values["PROJECT_ID"] as? String, !project.isEmpty else { return false }
        let parts = id.split(separator: ":", omittingEmptySubsequences: false)
        return parts.count == 4 && parts[0] == "1" && parts[1] == sender &&
            UInt64(sender) != nil && parts[2] == "ios" && !parts[3].isEmpty && parts[3].allSatisfy(\.isHexDigit)
    }

    static func isValid(code: String) -> Bool {
        QSApiEventModel.validCode(code: code) && !reserved.contains(code) &&
            !["firebase_", "google_", "ga_"].contains(where: code.hasPrefix)
    }

    private static let reserved: Set<String> = [
        "ad_activeview", "ad_click", "ad_exposure", "ad_query", "ad_reward", "adunit_exposure",
        "app_clear_data", "app_exception", "app_remove", "app_store_refund", "app_store_subscription_cancel",
        "app_store_subscription_convert", "app_store_subscription_renew", "app_update", "app_upgrade",
        "dynamic_link_app_open", "dynamic_link_app_update", "dynamic_link_first_open", "error",
        "first_open", "first_visit", "notification_dismiss", "notification_foreground", "notification_open",
        "notification_receive", "os_update", "session_start", "session_start_with_rollout", "user_engagement"
    ]
}
