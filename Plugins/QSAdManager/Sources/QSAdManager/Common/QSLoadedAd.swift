import GoogleMobileAds
import UIKit

@MainActor
struct QSLoadedAd {
    let ad: FullScreenPresentingAd
    let loadedAt = Date()
    let present: (UIViewController, @escaping (QSAdEvent) -> Void, @escaping (QSAdReward) -> Void) throws -> Void
}
