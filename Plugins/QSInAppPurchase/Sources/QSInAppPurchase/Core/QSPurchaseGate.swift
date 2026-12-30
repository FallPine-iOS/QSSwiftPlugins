/// 所有购买入口共用，在查找商品前占用，覆盖整个支付请求。
@available(macOS 14, *)
struct QSPurchaseGate {
    /// Custom Funcs

    mutating func begin(productID: String, configuration: QSPurchaseConfiguration) throws {
        if let currentProductID {
            throw QSPurchaseError.purchaseInProgress(productID: currentProductID)
        }
        guard !configuration.excludedProductIDs.contains(productID) else {
            throw QSPurchaseError.excludedProduct(productID: productID)
        }
        currentProductID = productID
    }

    mutating func end() {
        currentProductID = nil
    }

    /// Properties

    private var currentProductID: String?
}
