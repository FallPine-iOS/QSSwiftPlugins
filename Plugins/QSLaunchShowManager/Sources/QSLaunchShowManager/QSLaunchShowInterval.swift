/// 固定时长，支持小数。一天按 24 小时计算。
public enum QSLaunchShowInterval: Sendable {
    case seconds(Double)
    case minutes(Double)
    case hours(Double)
    case days(Double)

    /// Custom Funcs

    func isDue(after elapsedSeconds: Double?) -> Bool {
        let duration = seconds
        guard duration.isFinite, duration > 0 else {
            assertionFailure("QSLaunchShowManager：展示间隔换算为秒后必须是大于 0 的有限数值，收到 \(self)")
            return false
        }
        guard let elapsedSeconds else { return false }
        return elapsedSeconds >= duration
    }

    /// Properties

    private var seconds: Double {
        switch self {
        case .seconds(let value): return value
        case .minutes(let value): return value * 60
        case .hours(let value): return value * 3_600
        case .days(let value): return value * 86_400
        }
    }
}
