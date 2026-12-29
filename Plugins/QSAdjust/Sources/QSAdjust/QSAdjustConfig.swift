public struct QSAdjustConfig: Sendable {
    /// System Funcs
    public init(
        appToken: String,
        skipAsaCheck: Bool,
        reportConfig: QSAdjustReportConfig,
        hasReportedAttribution: Bool = false
    ) {
        self.appToken = appToken
        self.skipAsaCheck = skipAsaCheck
        self.reportConfig = reportConfig
        self.hasReportedAttribution = hasReportedAttribution
    }

    /// Properties
    public let appToken: String
    public let skipAsaCheck: Bool
    public let reportConfig: QSAdjustReportConfig
    public let hasReportedAttribution: Bool
}
