struct EventCallbacks: Sendable {
    func finish(event: QSApiEventModel, error: QSEventAnalyticsError?) {
        guard success != nil || failure != nil else { return }
        Task { @MainActor in
            if let error { failure?(error, event) }
            else { success?() }
        }
    }

    var success: (@MainActor @Sendable () -> Void)?
    var failure: (@MainActor @Sendable (QSEventAnalyticsError, QSApiEventModel) -> Void)?
}
