import Foundation
import StoreKit

/// 两个购买入口共用，在查找商品前占用，覆盖整个支付请求。
@available(macOS 14, *)
struct QSPurchaseGate {
    /// Custom Funcs

    mutating func begin(productID: String, configuration: QSPurchaseConfiguration) throws {
        if let currentProductID {
            throw QSPurchaseError.purchaseInProgress(productID: currentProductID)
        }
        guard configuration.vipProductIDs.contains(productID) else {
            throw QSPurchaseError.unconfiguredProduct(productID: productID)
        }
        currentProductID = productID
    }

    mutating func end() {
        currentProductID = nil
    }

    func validate(productType: Product.ProductType, configuration: QSPurchaseConfiguration) throws {
        guard let id = currentProductID, configuration.vipProductIDs.contains(id) else {
            throw QSPurchaseError.unconfiguredProduct(productID: currentProductID ?? "")
        }
        switch productType {
        case .autoRenewable, .nonConsumable:
            return
        case .nonRenewable:
            guard configuration.duration(for: id) != nil else {
                throw QSPurchaseError.missingNonRenewableDuration(productID: id)
            }
        default:
            throw QSPurchaseError.unsupportedProductType(productID: id, productType: productType)
        }
    }

    /// Properties

    private var currentProductID: String?
}
