enum AnalyticsCommand: Sendable {
    case configure(DeliveryConfiguration, CheckedContinuation<Void, Error>?)
    case submit(StoredEvent, DeliveryTargets)
    case stop(UInt64)
}
