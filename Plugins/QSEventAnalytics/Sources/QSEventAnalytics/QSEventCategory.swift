public enum QSEventCategory: Sendable {
    case api(config: QSApiConfig)
    #if os(iOS) || os(macOS) || os(tvOS)
    case firebase
    #endif
    /// watchOS 和 visionOS 自动使用 API 通道。
    case all(apiConfig: QSApiConfig)
}
