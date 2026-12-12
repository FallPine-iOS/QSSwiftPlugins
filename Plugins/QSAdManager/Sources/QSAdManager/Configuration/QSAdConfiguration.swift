import Foundation

public struct QSAdConfiguration {
    /// System Funcs

    public init(
        appOpenAdUnitID: String? = nil,
        interstitialAdUnitID: String? = nil,
        rewardedAdUnitID: String? = nil,
        bannerAdUnitID: String? = nil,
        maxInterstitialDisplays: Int? = nil,
        isUMPEnabled: Bool = true,
        isATTAuthorizationEnabled: Bool = false,
        isTaggedForUnderAgeOfConsent: Bool = false,
        debugConfiguration: QSAdDebugConfiguration? = nil,
        appOpenAdTimeout: TimeInterval = 10,
        rewardedAdTimeout: TimeInterval = 10,
        isBannerAutoRetryEnabled: Bool = false,
        bannerRetryInterval: TimeInterval = 30,
        maxBannerRetries: Int = 3
    ) {
        units = [.appOpen: appOpenAdUnitID, .interstitial: interstitialAdUnitID,
                 .rewarded: rewardedAdUnitID, .banner: bannerAdUnitID].compactMapValues { $0 }
        self.maxInterstitialDisplays = maxInterstitialDisplays
        self.isUMPEnabled = isUMPEnabled
        self.isATTAuthorizationEnabled = isATTAuthorizationEnabled
        self.isTaggedForUnderAgeOfConsent = isTaggedForUnderAgeOfConsent
        self.debugConfiguration = debugConfiguration
        self.appOpenAdTimeout = appOpenAdTimeout.isFinite ? max(0, appOpenAdTimeout) : 10
        self.rewardedAdTimeout = rewardedAdTimeout.isFinite ? max(0, rewardedAdTimeout) : 10
        self.isBannerAutoRetryEnabled = isBannerAutoRetryEnabled
        self.bannerRetryInterval = bannerRetryInterval.isFinite && bannerRetryInterval > 0 ? bannerRetryInterval : 30
        self.maxBannerRetries = max(0, maxBannerRetries)
    }

    /// Custom Funcs

    func id(for type: QSAdType) throws -> String {
        guard let id = units[type]?.trimmingCharacters(in: .whitespacesAndNewlines), !id.isEmpty else {
            throw QSAdError.missingUnitID
        }
        #if DEBUG
        return type.testID
        #else
        return id
        #endif
    }

    /// Properties

    let units: [QSAdType: String]
    let maxInterstitialDisplays: Int?
    let isUMPEnabled: Bool
    let isATTAuthorizationEnabled: Bool
    let isTaggedForUnderAgeOfConsent: Bool
    let debugConfiguration: QSAdDebugConfiguration?
    let appOpenAdTimeout: TimeInterval
    let rewardedAdTimeout: TimeInterval
    let isBannerAutoRetryEnabled: Bool
    let bannerRetryInterval: TimeInterval
    let maxBannerRetries: Int
}
