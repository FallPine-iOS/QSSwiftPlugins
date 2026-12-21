enum RetryPolicy {
    /// Custom Funcs

    static func delay(previousFailures: Int) -> Double {
        min(1800, Double(5 << min(max(0, previousFailures), 9)))
    }

    static func shouldRetry(error: QSEventAnalyticsError) -> Bool {
        switch error {
        case .httpStatus(let status):
            return ![400, 401, 403, 404, 422].contains(status)
        case .network, .userIdUnavailable, .invalidResponse, .businessCode, .database:
            return true
        default:
            return false
        }
    }

    /// Properties

    static let initializationDelays: [UInt64] = [5, 10, 30, 60, 120]
}
