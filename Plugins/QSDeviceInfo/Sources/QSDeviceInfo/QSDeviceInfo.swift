import Darwin
import Foundation
#if os(watchOS)
import WatchKit
#elseif os(macOS)
import AppKit
#else
import UIKit
#endif

/// 设备、窗口与应用信息。
public enum QSDeviceInfo {
    /// Custom Funcs

    #if os(iOS)
    /// 在首次 getUserId 之前调用一次。返回 false 表示配置无效或已经开始使用标识。
    public static func enableFlutterCompatibility(
        appIdentifierPrefix: String,
        requireExisting: Bool
    ) async -> Bool {
        let bundle = getBundleId()
        let prefix = appIdentifierPrefix.hasSuffix(".") ? String(appIdentifierPrefix.dropLast()) : appIdentifierPrefix
        guard !bundle.isEmpty, prefix.range(of: "^[A-Z0-9]{10}$", options: .regularExpression) != nil else {
            return false
        }
        let old = QSDeviceKeychain(service: "flutter_secure_storage_service",
                                   account: "_deviceIdKey",
                                   accessGroup: prefix + "." + bundle)
        return await identifier.enableFlutterCompatibility(storage: old, requireExisting: requireExisting)
    }
    #endif

    /// 当前 App 的设备标识，使用 UUID 格式。Keychain 不可用时返回 nil，后续调用可重试。
    public static func getUserId() async -> String? {
        #if os(macOS)
        return await identifier.getUserId { nil }
        #else
        return await identifier.getUserId { getIDFV() }
        #endif
    }

    #if !os(macOS)
    /// 系统提供的原始 IDFV，同一 Vendor 的应用可能获得相同的值。
    @MainActor
    public static func getIDFV() -> String? {
        #if os(watchOS)
        WKInterfaceDevice.current().identifierForVendor?.uuidString
        #else
        UIDevice.current.identifierForVendor?.uuidString
        #endif
    }
    #endif

    #if os(iOS)
    @MainActor
    public static func isPad() -> Bool {
        UIDevice.current.userInterfaceIdiom == .pad
    }
    #endif

    /// 硬件型号，例如 iPhone16,2。
    public static func getDeviceModel() -> String {
        #if os(macOS)
        // macOS 的 uname.machine 返回处理器架构。
        var length = 0
        guard sysctlbyname("hw.model", nil, &length, nil, 0) == 0, length > 1 else { return "unknown" }
        var model = [UInt8](repeating: 0, count: length)
        guard sysctlbyname("hw.model", &model, &length, nil, 0) == 0 else { return "unknown" }
        return String(decoding: model.prefix { $0 != 0 }, as: UTF8.self)
        #else
        var system = utsname()
        guard uname(&system) == 0 else { return "unknown" }
        return withUnsafeBytes(of: &system.machine) { bytes in
            String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
        }
        #endif
    }

    @MainActor
    public static func getDeviceOSVersion() -> String {
        #if os(macOS)
        let version = ProcessInfo.processInfo.operatingSystemVersion
        let patch = version.patchVersion == 0 ? "" : ".\(version.patchVersion)"
        return "macOS \(version.majorVersion).\(version.minorVersion)\(patch)"
        #elseif os(watchOS)
        return "watchOS \(WKInterfaceDevice.current().systemVersion)"
        #else
        let device = UIDevice.current
        return "\(device.systemName) \(device.systemVersion)"
        #endif
    }

    public static func getDeviceType() -> String {
        #if os(macOS)
        "macos"
        #elseif os(watchOS)
        "watchos"
        #elseif os(tvOS)
        "tvos"
        #elseif os(visionOS)
        "visionos"
        #else
        "ios"
        #endif
    }

    /// 按逻辑点四舍五入，例如 390x844。没有前台窗口时返回空字符串。
    @available(iOSApplicationExtension, unavailable)
    @available(tvOSApplicationExtension, unavailable)
    @available(visionOSApplicationExtension, unavailable)
    @available(macOSApplicationExtension, unavailable)
    @MainActor
    public static func getScreenInfo() -> String {
        let size = getScreenSize()
        guard size.width > 0, size.height > 0 else { return "" }
        return "\(Int(size.width.rounded()))x\(Int(size.height.rounded()))"
    }

    /// 前台场景主窗口的当前尺寸，单位为 pt。分屏时返回 App 实际窗口大小。
    @available(iOSApplicationExtension, unavailable)
    @available(tvOSApplicationExtension, unavailable)
    @available(visionOSApplicationExtension, unavailable)
    @available(macOSApplicationExtension, unavailable)
    @MainActor
    public static func getScreenSize() -> CGSize {
        #if os(macOS)
        return NSApp?.keyWindow?.contentView?.bounds.size ?? NSApp?.mainWindow?.contentView?.bounds.size ?? .zero
        #elseif os(watchOS)
        return WKInterfaceDevice.current().screenBounds.size
        #else
        let application = UIApplication.shared
        let scenes = application.connectedScenes.compactMap { $0 as? UIWindowScene }
        #if !os(visionOS)
        // 兼容使用 AppDelegate 管理窗口的项目。
        if scenes.isEmpty, application.applicationState != .background,
           let window = application.delegate?.window ?? nil {
            return window.bounds.size
        }
        #endif
        for state in [UIScene.ActivationState.foregroundActive, .foregroundInactive] {
            for scene in scenes where scene.activationState == state {
                if let window = scene.keyWindow { return window.bounds.size }
            }
        }
        return .zero
        #endif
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
