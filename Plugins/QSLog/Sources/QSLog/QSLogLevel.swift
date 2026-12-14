/// 声明顺序即日志优先级，从低到高。
public enum QSLogLevel: Comparable, Sendable {
    case debug
    case info
    case warning
    case error

    /// Properties

    var title: String {
        switch self {
        case .debug: return "🐛 DEBUG"
        case .info: return "💡 INFO"
        case .warning: return "⚠️ WARNING"
        case .error: return "❌ ERROR"
        }
    }
}
