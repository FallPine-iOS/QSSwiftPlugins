enum AttributionReportCommand: Sendable {
    case configure(AttributionReportConfig)
    case report(userId: String, fcmId: String, locale: String, pushState: Bool)
}
