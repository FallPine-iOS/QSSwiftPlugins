public struct QSAdjustApiParameterNameModel: Sendable {
    /// System Funcs
    public init(
        iosAppId: String,
        packageName: String,
        userId: String,
        adjustAdid: String,
        trackerToken: String,
        trackerName: String,
        network: String,
        campaign: String,
        campaignId: String,
        adgroup: String,
        adgroupId: String,
        creative: String,
        creativeId: String,
        clickLabel: String,
        costType: String,
        costAmount: String,
        costCurrency: String,
        platform: String,
        appVersion: String,
        rawData: String
    ) {
        self.iosAppId = iosAppId
        self.packageName = packageName
        self.userId = userId
        self.adjustAdid = adjustAdid
        self.trackerToken = trackerToken
        self.trackerName = trackerName
        self.network = network
        self.campaign = campaign
        self.campaignId = campaignId
        self.adgroup = adgroup
        self.adgroupId = adgroupId
        self.creative = creative
        self.creativeId = creativeId
        self.clickLabel = clickLabel
        self.costType = costType
        self.costAmount = costAmount
        self.costCurrency = costCurrency
        self.platform = platform
        self.appVersion = appVersion
        self.rawData = rawData
    }

    /// Properties
    var isValid: Bool {
        let names = [
            iosAppId, packageName, userId, adjustAdid,
            trackerToken, trackerName, network, campaign,
            campaignId, adgroup, adgroupId, creative,
            creativeId, clickLabel, costType, costAmount,
            costCurrency, platform, appVersion, rawData,
        ]
        return Set(names).count == 20 && !names.contains("")
    }

    public let iosAppId: String
    public let packageName: String
    public let userId: String
    public let adjustAdid: String
    public let trackerToken: String
    public let trackerName: String
    public let network: String
    public let campaign: String
    public let campaignId: String
    public let adgroup: String
    public let adgroupId: String
    public let creative: String
    public let creativeId: String
    public let clickLabel: String
    public let costType: String
    public let costAmount: String
    public let costCurrency: String
    public let platform: String
    public let appVersion: String
    public let rawData: String
}
