enum AnalyticsCommand: Sendable {
    case configure(DeliveryConfiguration, CheckedContinuation<Void, Error>?)
    case submit(StoredEvent, DeliveryTargets)
    case reliable(StoredEvent, DeliveryTargets, String?, CheckedContinuation<QSReliableEventReceipt.Status, Error>)
    case status(String, CheckedContinuation<QSReliableEventReceipt.Status?, Error>)
    case stop(UInt64)
}
