import UserMessagingPlatform

public struct QSAdDebugConfiguration {
    /// System Funcs

    public init(testDeviceIDs: [String] = [], geography: DebugGeography = .disabled) {
        self.testDeviceIDs = testDeviceIDs
        self.geography = geography
    }

    /// Properties

    public let testDeviceIDs: [String]
    public let geography: DebugGeography
}
