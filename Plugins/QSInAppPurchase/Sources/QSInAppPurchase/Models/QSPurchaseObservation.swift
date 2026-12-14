import Foundation

/// 持有此凭证以接收通知。主动取消或释放凭证会停止监听。
@MainActor
public final class QSPurchaseObservation {
    /// System Funcs

    init(onCancel: @escaping @MainActor @Sendable () -> Void) {
        self.onCancel = onCancel
    }

    deinit {
        if let onCancel {
            Task { @MainActor in onCancel() }
        }
    }

    /// Custom Funcs

    public func cancel() {
        onCancel?()
        onCancel = nil
    }

    /// Properties

    private var onCancel: (@MainActor @Sendable () -> Void)?
}
