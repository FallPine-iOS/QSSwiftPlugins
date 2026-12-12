import UIKit

@MainActor
public enum QSAdManager {
    /// Custom Funcs

    public static func configure(_ configuration: QSAdConfiguration) {
        consent.configure(configuration)
    }

    @discardableResult
    public static func prepare(from controller: UIViewController) async -> QSAdConsentResult {
        await consent.prepare(from: controller)
    }

    public static func requestPrivacyOptions(from controller: UIViewController) async throws {
        try await consent.options(from: controller)
    }

    #if DEBUG
    public static func resetConsentInfo() throws {
        try consent.reset()
    }
    #endif

    public static func cancelToShowAppOpenAd() {
        appOpen.cancelPending()
    }

    @discardableResult
    public static func loadAppOpenAd(from controller: UIViewController) async -> Result<Void, QSAdError> {
        await preload(appOpen, from: controller)
    }

    public static func showAppOpenAd(
        from controller: UIViewController,
        onEvent: @escaping (QSAdEvent) -> Void
    ) async {
        await appOpen.show(from: controller, onEvent: onEvent)
    }

    @discardableResult
    public static func loadInterstitialAd(from controller: UIViewController) async -> Result<Void, QSAdError> {
        await preload(interstitial, from: controller)
    }

    public static func showInterstitialAd(
        from controller: UIViewController,
        onEvent: @escaping (QSAdEvent) -> Void
    ) async {
        await interstitial.show(from: controller, onEvent: onEvent)
    }

    @discardableResult
    public static func loadRewardedAd(from controller: UIViewController) async -> Result<Void, QSAdError> {
        await preload(rewarded, from: controller)
    }

    public static func showRewardedAd(
        from controller: UIViewController,
        onEvent: @escaping (QSAdEvent) -> Void,
        onReward: @escaping (QSAdReward) -> Void
    ) async {
        await rewarded.show(from: controller, onEvent: onEvent, onReward: onReward)
    }

    private static func preload(_ ad: QSFullScreenAd, from controller: UIViewController) async -> Result<Void, QSAdError> {
        do {
            try await ad.preload(from: controller)
            return .success(())
        } catch {
            QSAdLogger.log(error)
            return .failure(.wrap(error))
        }
    }

    /// Properties

    public static var canRequestAds: Bool { consent.allowed }
    public static var isPrivacyOptionsRequired: Bool { consent.requiresOptions }
    public static var isAppOpenAdReady: Bool { appOpen.isReady }
    public static var isInterstitialAdReady: Bool { interstitial.isReady }
    public static var isRewardedAdReady: Bool { rewarded.isReady }

    static let consent = QSAdConsentManager()
    private static let appOpen = QSFullScreenAd(type: .appOpen, loader: QSAppOpenAd.load)
    private static let interstitial = QSFullScreenAd(type: .interstitial, loader: QSInterstitialAd.load)
    private static let rewarded = QSFullScreenAd(type: .rewarded, loader: QSRewardedAd.load)
}
