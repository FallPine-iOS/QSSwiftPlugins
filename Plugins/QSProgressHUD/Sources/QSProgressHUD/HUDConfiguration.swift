import SwiftUI

public enum HUDPosition: Sendable {
    case top, center, bottom
}

public enum HUDMask: Sendable {
    case automatic, none, clear, dimmed
}

public enum HUDBackground {
    case automatic
    case material(Material)
    case color(Color)
}

public enum HUDDismissReason: Sendable {
    case timeout, dismissed, replaced, containerRemoved
}

public typealias HUDCompletion = @MainActor (HUDDismissReason) -> Void
/// 将单次配置与尾随的消失回调区分开。
public struct HUDStyle {
    let apply: @MainActor (inout HUDConfiguration) -> Void

    public init(_ changes: @escaping @MainActor (inout HUDConfiguration) -> Void) {
        apply = changes
    }
}

/// 创建提示时复制配置，修改全局配置不会改变已有提示。
public struct HUDConfiguration {
    public var position: HUDPosition = .center
    public var textPosition: HUDPosition = .bottom
    public var offset: CGSize = .zero
    public var loadingMask: HUDMask = .clear
    public var mask: HUDMask = .none
    public var maskColor = Color.black.opacity(0.32)
    public var background: HUDBackground = .automatic
    public var cornerRadius: CGFloat = 20
    public var titleFont: Font = .body
    public var titleColor: Color = .primary

    public var loadingColor: Color = .primary
    public var progressColor: Color = .blue
    public var successColor: Color = .green
    public var errorColor: Color = .red
    public var warningColor: Color = .orange
    public var infoColor: Color = .blue
    public var imageColor: Color = .primary
    public var loadingIcon: HUDImage?
    public var successIcon: HUDImage = .system("checkmark.circle.fill")
    public var errorIcon: HUDImage = .system("xmark.circle.fill")
    public var warningIcon: HUDImage = .system("exclamationmark.triangle.fill")
    public var infoIcon: HUDImage = .system("info.circle.fill")

    public var loadingDelay: TimeInterval = 0.2
    public var minimumDisplayDuration: TimeInterval = 0.4
    public var successDuration: TimeInterval? = 1.5
    public var errorDuration: TimeInterval? = 2
    public var warningDuration: TimeInterval? = 2
    public var infoDuration: TimeInterval? = 2
    public var textDuration: TimeInterval? = 2
    public var imageDuration: TimeInterval? = 2
    public var customDuration: TimeInterval?
    public var hapticEnabled = true
    public var animationEnabled = true

    public init() {}
}
