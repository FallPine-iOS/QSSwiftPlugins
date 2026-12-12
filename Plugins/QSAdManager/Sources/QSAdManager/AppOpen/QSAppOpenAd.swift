import GoogleMobileAds
import UIKit

@MainActor
enum QSAppOpenAd {
    /// Custom Funcs

    static func load(id: String) async throws -> QSLoadedAd {
        let ad = try await AppOpenAd.load(with: id, request: Request())
        return QSLoadedAd(ad: ad) { controller, event, _ in
            ad.paidEventHandler = { value in
                event(.paid(QSAdRevenue(type: .appOpen, id: id, value: value)))
            }
            try ad.canPresent(from: controller)
            ad.present(from: controller)
        }
    }
}
