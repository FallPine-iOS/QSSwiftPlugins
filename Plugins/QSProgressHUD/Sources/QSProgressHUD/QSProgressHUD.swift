import SwiftUI

@MainActor
public enum QSProgressHUD {
    public private(set) static var configuration = HUDConfiguration()

    public static func configure(_ changes: (inout HUDConfiguration) -> Void) {
        var style = configuration
        changes(&style)
        configuration = style
    }

    public static func resetConfiguration() {
        configuration = HUDConfiguration()
    }

    public static func showLoading(
        _ title: String? = nil, in container: HUDContainer? = nil,
        position: HUDPosition? = nil, mask: HUDMask = .automatic,
        style: HUDStyle? = nil, onDismiss: HUDCompletion? = nil
    ) -> HUDTask {
        present(.loading, title: title, in: container,
                position: position, mask: mask, duration: nil, style: style, onDismiss: onDismiss)
    }

    public static func showProgress(
        _ value: Double, title: String? = nil, in container: HUDContainer? = nil,
        position: HUDPosition? = nil, mask: HUDMask = .automatic,
        style: HUDStyle? = nil, onDismiss: HUDCompletion? = nil
    ) -> HUDTask {
        present(.fraction(value), title: title, in: container,
                position: position, mask: mask, duration: nil, style: style, onDismiss: onDismiss)
    }

    public static func showSuccess(
        _ title: String? = nil, in container: HUDContainer? = nil,
        position: HUDPosition? = nil, mask: HUDMask = .automatic,
        duration: TimeInterval? = -1,
        style: HUDStyle? = nil, onDismiss: HUDCompletion? = nil
    ) {
        present(.success, title: title, in: container,
                position: position, mask: mask, duration: duration,
                style: style, onDismiss: onDismiss)
    }

    public static func showError(
        _ title: String? = nil, in container: HUDContainer? = nil,
        position: HUDPosition? = nil, mask: HUDMask = .automatic,
        duration: TimeInterval? = -1,
        style: HUDStyle? = nil, onDismiss: HUDCompletion? = nil
    ) {
        present(.error, title: title, in: container,
                position: position, mask: mask, duration: duration,
                style: style, onDismiss: onDismiss)
    }

    public static func showWarning(
        _ title: String? = nil, in container: HUDContainer? = nil,
        position: HUDPosition? = nil, mask: HUDMask = .automatic,
        duration: TimeInterval? = -1,
        style: HUDStyle? = nil, onDismiss: HUDCompletion? = nil
    ) {
        present(.warning, title: title, in: container,
                position: position, mask: mask, duration: duration,
                style: style, onDismiss: onDismiss)
    }

    public static func showInfo(
        _ title: String? = nil, in container: HUDContainer? = nil,
        position: HUDPosition? = nil, mask: HUDMask = .automatic,
        duration: TimeInterval? = -1,
        style: HUDStyle? = nil, onDismiss: HUDCompletion? = nil
    ) {
        present(.info, title: title, in: container,
                position: position, mask: mask, duration: duration,
                style: style, onDismiss: onDismiss)
    }

    public static func showText(
        _ title: String, in container: HUDContainer? = nil,
        position: HUDPosition? = nil, mask: HUDMask = .automatic,
        duration: TimeInterval? = -1,
        style: HUDStyle? = nil, onDismiss: HUDCompletion? = nil
    ) {
        present(.text, title: title, in: container,
                position: position, mask: mask, duration: duration,
                style: style, onDismiss: onDismiss)
    }

    public static func showImage(
        _ image: HUDImage, title: String? = nil, in container: HUDContainer? = nil,
        position: HUDPosition? = nil, mask: HUDMask = .automatic,
        duration: TimeInterval? = -1,
        style: HUDStyle? = nil, onDismiss: HUDCompletion? = nil
    ) {
        present(.image(image), title: title, in: container,
                position: position, mask: mask, duration: duration,
                style: style, onDismiss: onDismiss)
    }

    public static func showCustom<Content: View>(
        title: String? = nil, in container: HUDContainer? = nil,
        position: HUDPosition? = nil, mask: HUDMask = .automatic,
        duration: TimeInterval? = -1,
        style: HUDStyle? = nil, onDismiss: HUDCompletion? = nil,
        @ViewBuilder content: () -> Content
    ) {
        present(.custom(AnyView(content())), title: title, in: container,
                position: position, mask: mask, duration: duration,
                style: style, onDismiss: onDismiss)
    }

    #if !os(watchOS)
    public static func showCustom(
        view: HUDContainer, title: String? = nil, in container: HUDContainer? = nil,
        position: HUDPosition? = nil, mask: HUDMask = .automatic,
        duration: TimeInterval? = -1,
        style: HUDStyle? = nil, onDismiss: HUDCompletion? = nil
    ) {
        present(.custom(AnyView(HUDNativeContent(view: view))), title: title, in: container,
                position: position, mask: mask, duration: duration,
                style: style, onDismiss: onDismiss)
    }
    #endif

    /// 关闭指定容器内的全部提示，包括被临时覆盖的任务。
    public static func dismiss(in container: HUDContainer? = nil, animated: Bool = true) {
        HUDRegistry.resolve(container, create: false)?.dismissAll(animated: animated)
    }

    public static func dismissAll(animated: Bool = true) {
        HUDRegistry.dismissAll(animated: animated)
    }

    @discardableResult
    private static func present(
        _ kind: HUDItem.Kind, title: String?, in container: HUDContainer?,
        position: HUDPosition?, mask: HUDMask, duration: TimeInterval?,
        style: HUDStyle?, onDismiss: HUDCompletion?
    ) -> HUDTask {
        var settings = configuration
        style?.apply(&settings)
        if let position {
            settings.position = position
            settings.textPosition = position
        }
        if mask != .automatic {
            settings.loadingMask = mask
            settings.mask = mask
        }
        let item = HUDItem(kind, title: title, style: settings, completion: onDismiss)
        let store = HUDRegistry.resolve(container, create: true)
        if let store {
            // 省略或传负值时使用配置，显式 nil 则持续展示。
            let interval = (duration ?? 0) < 0 ? item.defaultDuration : duration
            store.show(item, duration: interval)
        } else {
            onDismiss?(.containerRemoved)
        }
        return HUDTask(store: store, id: item.id)
    }
}
