import AppTrackingTransparency
import UserMessagingPlatform

public struct QSAdConsentResult {
    public let canRequestAds: Bool
    public let umpStatus: ConsentStatus?
    public let attStatus: ATTrackingManager.AuthorizationStatus
    public let error: QSAdError?
}
