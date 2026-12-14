enum AttributionReportCommand: Sendable {
    case configure(AttributionReportConfig)
    case report(fcmId: String, locale: String, pushState: Bool)
}
