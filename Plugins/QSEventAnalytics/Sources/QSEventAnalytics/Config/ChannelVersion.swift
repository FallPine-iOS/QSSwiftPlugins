import Foundation

/// 路由层同步作废旧版本，异步消费者无需等到配置命令出队就能停止派发。
final class ChannelVersion: @unchecked Sendable {
    /// Custom Funcs

    func invalidate() {
        lock.withLock { active = false }
    }

    /// Properties

    var isActive: Bool { lock.withLock { active } }

    private let lock = NSLock()
    private var active = true
}
