struct AttributionReportRetry {
    /// Custom Funcs

    mutating func nextDelay() -> UInt64 {
        let seconds = Self.delays[index]
        index = min(index + 1, Self.delays.count - 1)
        return seconds
    }

    /// Properties

    private static let delays: [UInt64] = [2, 5, 10, 20, 40, 60]
    private var index = 0
}
