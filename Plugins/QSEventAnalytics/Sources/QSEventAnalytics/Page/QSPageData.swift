public struct QSPageData: Sendable, Equatable {
    public let code: String
    public let name: String
    public let extra: [String: QSEventValue]?
}
