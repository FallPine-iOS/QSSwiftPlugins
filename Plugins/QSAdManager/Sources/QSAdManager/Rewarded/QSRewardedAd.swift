import GoogleMobileAds
import UIKit

@MainActor
enum QSRewardedAd {
    /// Custom Funcs

    static func load(id: String) async throws -> QSLoadedAd {
        let ad = try await RewardedAd.load(with: id, request: Request())
        return QSLoadedAd(ad: ad) { controller, event, reward in
            ad.paidEventHandler = { value in
                event(.paid(QSAdRevenue(type: .rewarded, id: id, value: value)))
            }
            try ad.canPresent(from: controller)
            let item = ad.adReward
            var granted = false
            ad.present(from: controller) {
                guard !granted else { return }
                granted = true
                reward(QSAdReward(type: item.type, amount: item.amount))
            }
        }
    }
}
