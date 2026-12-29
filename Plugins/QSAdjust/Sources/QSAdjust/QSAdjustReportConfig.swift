public struct QSAdjustReportConfig: Sendable {
    /// System Funcs
    public init(
        iosAppId: String,
        apiUrl: String,
        apiParameterNameModel: QSAdjustApiParameterNameModel,
        aesSecretKey: String,
        aesIv: String,
        aesSctToken: String
    ) {
        self.iosAppId = iosAppId
        self.apiUrl = apiUrl
        self.apiParameterNameModel = apiParameterNameModel
        self.aesSecretKey = aesSecretKey
        self.aesIv = aesIv
        self.aesSctToken = aesSctToken
    }

    /// Properties
    public let iosAppId: String
    public let apiUrl: String
    public let apiParameterNameModel: QSAdjustApiParameterNameModel
    public let aesSecretKey: String
    public let aesIv: String
    public let aesSctToken: String
}
