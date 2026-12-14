enum AnalyticsCommand: Sendable {
    case configure(enabled: Bool)
    case submit(StoredEvent, persist: Bool, callbacks: EventCallbacks)
    case firebase(code: String, extra: [String: QSEventValue]?)
}
