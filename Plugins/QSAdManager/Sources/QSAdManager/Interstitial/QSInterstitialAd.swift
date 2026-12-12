import GoogleMobileAds
import UIKit

@MainActor
enum QSInterstitialAd {
    /// Custom Funcs

    static func load(id: String) async throws -> QSLoadedAd {
        let ad = try await InterstitialAd.load(with: id, request: Request())
        return QSLoadedAd(ad: ad) { controller, event, _ in
            ad.paidEventHandler = { value in
                event(.paid(QSAdRevenue(type: .interstitial, id: id, value: value)))
            }
            try ad.canPresent(from: controller)
            ad.present(from: controller)
        }
    }
}
