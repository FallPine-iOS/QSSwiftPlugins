import Foundation

/// 仅控制创建它的任务。释放凭证不会自动关闭 HUD，请配对调用 dismiss()。
@MainActor
public final class HUDTask {
    private weak var store: HUDStore?
    private let id: UUID

    init(store: HUDStore?, id: UUID) {
        self.store = store
        self.id = id
    }

    public func update(title: String) {
        store?.update(id: id, title: title)
    }

    public func update(progress: Double, title: String? = nil) {
        store?.update(id: id, kind: .fraction(progress), title: title)
    }

    public func showLoading(_ title: String? = nil) {
        store?.update(id: id, kind: .loading, title: title)
    }

    public func dismiss(animated: Bool = true) {
        store?.dismiss(id: id, animated: animated)
    }
}
