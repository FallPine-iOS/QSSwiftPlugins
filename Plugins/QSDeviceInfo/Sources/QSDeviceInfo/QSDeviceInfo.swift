#if os(iOS)
import Darwin
import Foundation
import UIKit

/// iPhone 和 iPad 的设备、窗口与应用信息。
public enum QSDeviceInfo {
    /// Custom Funcs

    /// 当前 App 的设备标识。Keychain 不可用时返回 nil，后续调用可重试。
    public static func getUserId() async -> String? {
        await identifier.getUserId { getIDFV() }
    }

    /// 系统提供的原始 IDFV，同一 Vendor 的应用可能获得相同的值。
    @MainActor
    public static func getIDFV() -> String? {
        UIDevice.current.identifierForVendor?.uuidString
    }

    @MainActor
    public static func isPad() -> Bool {
        UIDevice.current.userInterfaceIdiom == .pad
    }

    /// 硬件型号，例如 iPhone16,2。
    public static func getDeviceModel() -> String {
        var system = utsname()
        guard uname(&system) == 0 else { return "unknown" }
        return withUnsafeBytes(of: &system.machine) { bytes in
            String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
        }
    }

    @MainActor
    public static func getDeviceOSVersion() -> String {
        let device = UIDevice.current
        return "\(device.systemName) \(device.systemVersion)"
    }

    public static func getDeviceType() -> String {
        "ios"
    }

    /// 按逻辑点四舍五入，例如 390x844。没有前台窗口时返回空字符串。
    @available(iOSApplicationExtension, unavailable)
    @MainActor
    public static func getScreenInfo() -> String {
        let size = getScreenSize()
        guard size.width > 0, size.height > 0 else { return "" }
        return "\(Int(size.width.rounded()))x\(Int(size.height.rounded()))"
    }

    /// 前台场景主窗口的当前尺寸，单位为 pt。分屏时返回 App 实际窗口大小。
    @available(iOSApplicationExtension, unavailable)
    @MainActor
    public static func getScreenSize() -> CGSize {
        let application = UIApplication.shared
        let scenes = application.connectedScenes.compactMap { $0 as? UIWindowScene }
        // 兼容使用 AppDelegate 管理窗口的项目。
        if scenes.isEmpty, application.applicationState != .background,
           let window = application.delegate?.window ?? nil {
            return window.bounds.size
        }
        for state in [UIScene.ActivationState.foregroundActive, .foregroundInactive] {
            for scene in scenes where scene.activationState == state {
                if let window = scene.keyWindow { return window.bounds.size }
            }
        }
        return .zero
    }

    public static func getAppVersion() -> String {
        infoString(key: "CFBundleShortVersionString") ?? ""
    }

    public static func getBuildNumber() -> String {
        infoString(key: "CFBundleVersion") ?? ""
    }

    public static func getBundleId() -> String {
        Bundle.main.bundleIdentifier ?? ""
    }

    public static func getAppName() -> String {
        infoString(key: "CFBundleDisplayName") ?? infoString(key: "CFBundleName") ?? ""
    }

    private static func infoString(key: String) -> String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String,
              !value.isEmpty else { return nil }
        return value
    }

    /// Properties

    private static let identifier: QSDeviceIdentifier = {
        let bundleId = getBundleId()
        return QSDeviceIdentifier(bundleId: bundleId, storage: QSDeviceKeychain(service: bundleId))
    }()
}
#endif
