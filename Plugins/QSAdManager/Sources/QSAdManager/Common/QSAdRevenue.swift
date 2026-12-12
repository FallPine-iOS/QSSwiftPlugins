import GoogleMobileAds

public struct QSAdRevenue {
    /// System Funcs

    init(type: QSAdType, id: String, value: AdValue) {
        adType = type
        adUnitID = id
        valueMicros = value.value.multiplying(byPowerOf10: 6).int64Value
        currencyCode = value.currencyCode
        precision = Int(value.precision.rawValue)
    }

    /// Properties

    public let adType: QSAdType
    public let adUnitID: String
    public let valueMicros: Int64
    public let currencyCode: String
    public let precision: Int
}
