import Foundation
import StoreKit

/// 已核验、已交付并能关联到主动购买请求的交易。不包含签名凭证。
public struct QSPurchaseSuccess: Codable, Equatable, Sendable {
    /// System Funcs

    @available(macOS 14, *)
    init(purchase: QSPurchaseTransaction, context: [String: String]) {
        productID = purchase.productID
        productTypeRawValue = purchase.productType.rawValue
        transactionID = purchase.transactionID
        originalTransactionID = purchase.originalTransactionID
        purchaseDate = purchase.purchaseDate
        originalPurchaseDate = purchase.originalPurchaseDate
        expirationDate = purchase.expirationDate
        revocationDate = purchase.revocationDate
        isUpgraded = purchase.isUpgraded
        price = purchase.price
        currencyCode = purchase.currencyCode
        isFreeTrial = purchase.isFreeTrial
        appAccountToken = purchase.appAccountToken
        self.context = context
    }

    /// Properties

    public let productID: String
    private let productTypeRawValue: String?
    @available(macOS 12, *)
    public var productType: Product.ProductType? {
        productTypeRawValue.map(Product.ProductType.init(rawValue:))
    }
    public let transactionID: UInt64
    /// 旧版待确认事件缺少原始交易信息，不能以本次交易替代。
    public let originalTransactionID: UInt64?
    public let purchaseDate: Date
    public let originalPurchaseDate: Date?
    /// 交付时的有效到期时间，包含已核验的宽限期或累加时长。
    public let expirationDate: Date?
    public let revocationDate: Date?
    public let isUpgraded: Bool?
    public let price: Decimal?
    public let currencyCode: String?
    public let isFreeTrial: Bool?
    /// 主动购买请求的关联标识。
    public let appAccountToken: UUID?
    public let context: [String: String]

    public var transactionIDString: String { String(transactionID) }
    public var originalTransactionIDString: String? { originalTransactionID.map(String.init) }
    public var priceString: String { price.map { NSDecimalNumber(decimal: $0).stringValue } ?? "" }
    public var isRevoked: Bool { revocationDate != nil }

    public var purchaseTimestampMs: Int64 {
        Int64((purchaseDate.timeIntervalSince1970 * 1000).rounded())
    }

    public var originalPurchaseTimestampMs: Int64? {
        originalPurchaseDate.map { Int64(($0.timeIntervalSince1970 * 1000).rounded()) }
    }
}
