import AppTrackingTransparency
import GoogleMobileAds
import UserMessagingPlatform
import UIKit

@MainActor
final class QSAdConsentManager {
    /// Custom Funcs

    func configure(_ value: QSAdConfiguration) {
        guard configuration == nil else {
            QSAdLogger.log(QSAdError.busy)
            return
        }
        configuration = value
        // UMP 不会转发年龄标记。这个属性同时支持 13.1 和 13.2。
        MobileAds.shared.requestConfiguration.tagForUnderAgeOfConsent = NSNumber(value: value.isTaggedForUnderAgeOfConsent)
        #if DEBUG
        MobileAds.shared.requestConfiguration.testDeviceIdentifiers = value.debugConfiguration?.testDeviceIDs
        #endif
    }

    func prepare(from controller: UIViewController) async -> QSAdConsentResult {
        guard let configuration else { return result(.notConfigured) }
        if editingPrivacy { return result(.busy) }
        if let preparation { return await preparation.value }
        if prepared && allowed { return result(nil) }
        guard controller.qsCanPresent else { return result(.invalidPresenter) }

        let task = Task { @MainActor in
            defer { self.preparation = nil }
            var failure: QSAdError?
            if configuration.isUMPEnabled {
                do {
                    try await self.update(configuration, from: controller)
                } catch {
                    failure = .wrap(error)
                    QSAdLogger.log(error)
                }
            }
            guard self.allowed else { return self.result(failure ?? .consentRequired) }
            if configuration.isATTAuthorizationEnabled,
               ATTrackingManager.trackingAuthorizationStatus == .notDetermined {
                guard controller.qsCanPresent else { return self.result(.invalidPresenter) }
                _ = await ATTrackingManager.requestTrackingAuthorization()
            }
            if !self.started {
                _ = await MobileAds.shared.start()
                self.started = true
            }
            self.prepared = failure == nil
            return self.result(failure)
        }
        preparation = task
        return await task.value
    }

    func requireReady(from controller: UIViewController) async throws {
        let status = await prepare(from: controller)
        guard started, status.canRequestAds, allowed else {
            throw status.error ?? QSAdError.consentRequired
        }
    }

    private func update(_ config: QSAdConfiguration, from controller: UIViewController) async throws {
        let parameters = RequestParameters()
        parameters.isTaggedForUnderAgeOfConsent = config.isTaggedForUnderAgeOfConsent
        #if DEBUG
        if let debug = config.debugConfiguration {
            let settings = DebugSettings()
            settings.geography = debug.geography
            settings.testDeviceIdentifiers = debug.testDeviceIDs
            parameters.debugSettings = settings
        }
        #endif
        try await info.requestConsentInfoUpdate(with: parameters)
        guard controller.qsCanPresent else { throw QSAdError.invalidPresenter }
        try await ConsentForm.loadAndPresentIfRequired(from: controller)
    }

    func options(from controller: UIViewController) async throws {
        guard configuration?.isUMPEnabled == true else { throw QSAdError.consentRequired }
        guard preparation == nil, !editingPrivacy, !QSFullScreenAd.busy else { throw QSAdError.busy }
        guard controller.qsCanPresent else { throw QSAdError.invalidPresenter }
        editingPrivacy = true
        defer {
            editingPrivacy = false
            invalidate()
        }
        try await ConsentForm.presentPrivacyOptionsForm(from: controller)
    }

    #if DEBUG
    func reset() throws {
        guard preparation == nil, !editingPrivacy, !QSFullScreenAd.busy else { throw QSAdError.busy }
        info.reset()
        prepared = false
        invalidate()
    }
    #endif

    private func invalidate() {
        generation = UUID()
        NotificationCenter.default.post(name: Self.invalidated, object: nil)
    }

    private func result(_ error: QSAdError?) -> QSAdConsentResult {
        QSAdConsentResult(canRequestAds: allowed,
                          umpStatus: configuration?.isUMPEnabled == true ? info.consentStatus : nil,
                          attStatus: ATTrackingManager.trackingAuthorizationStatus, error: error)
    }

    /// Properties

    private let info = ConsentInformation.shared
    private(set) var configuration: QSAdConfiguration?
    private(set) var generation = UUID()
    private var preparation: Task<QSAdConsentResult, Never>?
    private var prepared = false
    private var started = false
    private var editingPrivacy = false
    static let invalidated = Notification.Name("QSAdManager.invalidated")

    var allowed: Bool {
        guard let configuration else { return false }
        return !editingPrivacy && (!configuration.isUMPEnabled || info.canRequestAds)
    }

    var requiresOptions: Bool {
        configuration?.isUMPEnabled == true && info.privacyOptionsRequirementStatus == .required
    }
}

extension UIViewController {
    var qsCanPresent: Bool {
        viewIfLoaded?.window?.windowScene?.activationState == .foregroundActive &&
        presentedViewController == nil && !isBeingDismissed && !isMovingFromParent &&
        navigationController?.isBeingDismissed != true &&
        (navigationController == nil || navigationController?.visibleViewController === self)
    }
}
