enum RetryPolicy {
    static func delay(previousFailures: Int) -> Double {
        min(1800, Double(5 << min(max(0, previousFailures), 9)))
    }
}
