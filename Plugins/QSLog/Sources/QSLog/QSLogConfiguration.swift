import Foundation

/// 同一把锁保护开关和级别。消息求值、格式化和打印均在锁外执行。
final class QSLogConfiguration: @unchecked Sendable {
    /// Custom Funcs

    func shouldLog(level: QSLogLevel) -> Bool {
        lock.withLock { enabled && level >= threshold }
    }

    /// Properties

    var isEnabled: Bool {
        get { lock.withLock { enabled } }
        set { lock.withLock { enabled = newValue } }
    }

    var minimumLevel: QSLogLevel {
        get { lock.withLock { threshold } }
        set { lock.withLock { threshold = newValue } }
    }

    private let lock = NSLock()
    private var threshold: QSLogLevel = .debug
    #if DEBUG
    private var enabled = true
    #else
    private var enabled = false
    #endif
}
