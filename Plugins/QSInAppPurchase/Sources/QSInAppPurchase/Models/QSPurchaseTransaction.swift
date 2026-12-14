import Foundation
import StoreKit

/// 标准化后的已验证交易模型
@available(macOS 14, *)
public struct QSPurchaseTransaction: Equatable, Sendable {
    /// Properties

    /// 商品 ID
    public let productID: String
    /// 商品类型
    public let productType: Product.ProductType
    /// 交易 ID
    public let transactionID: UInt64
    /// 原始交易 ID
    public let originalTransactionID: UInt64
    /// 本次购买时间
    public let purchaseDate: Date
    /// 原始购买时间
    public let originalPurchaseDate: Date
    /// 有效到期时间（自动续订含已验证的宽限期，非自动续订按策略计算，买断为 nil）
    public internal(set) var expirationDate: Date?
    /// 退款或撤销时间
    public let revocationDate: Date?
    /// 是否已被更高等级订阅升级替代
    public let isUpgraded: Bool
    /// 原始价格数值
    public let price: Decimal?
    /// 非本地化的标准价格字符串（如 "9.99"），适合埋点与服务端解析
    public var priceString: String { price.map { NSDecimalNumber(decimal: $0).stringValue } ?? "" }
    /// 币种代码（如 "USD" / "CNY"）
    public let currencyCode: String?
    /// 是否属于免费试用；无优惠或非试用为 `false`，字段缺失或无法识别时为 `nil`
    public let isFreeTrial: Bool?
    /// StoreKit 2 原始 JWS 签名凭据
    public let jwsRepresentation: String

    /// 业务账号关联标识，来自 StoreKit 签名交易
    public let appAccountToken: UUID?

    /// 交易 ID 字符串
    public var transactionIDString: String {
        String(transactionID)
    }

    /// 原始交易 ID 字符串
    public var originalTransactionIDString: String {
        String(originalTransactionID)
    }

    /// 购买时间毫秒级整数时间戳
    public var purchaseTimestampMs: Int64 {
        Int64((purchaseDate.timeIntervalSince1970 * 1000).rounded())
    }

    /// 原始购买时间毫秒级整数时间戳
    public var originalPurchaseTimestampMs: Int64 {
        Int64((originalPurchaseDate.timeIntervalSince1970 * 1000).rounded())
    }

    /// 交易是否已撤销或退款
    public var isRevoked: Bool {
        revocationDate != nil
    }

    /// 交易状态复合指纹，用于在同 `transactionID` 发生退款/升级变更时避免被错误去重
    internal var deliveryFingerprint: String {
        let revocationPart: String
        if let revocationDate {
            revocationPart = String(Int64((revocationDate.timeIntervalSince1970 * 1000).rounded()))
        } else {
            revocationPart = "none"
        }
        return "\(transactionID)|\(revocationPart)|\(isUpgraded ? "1" : "0")"
    }
}

@available(macOS 14, *)
extension QSPurchaseTransaction {
    /// System Funcs

    init(transaction: Transaction, jwsRepresentation: String) {
        self.init(
            productID: transaction.productID,
            productType: transaction.productType,
            transactionID: transaction.id,
            originalTransactionID: transaction.originalID,
            purchaseDate: transaction.purchaseDate,
            originalPurchaseDate: transaction.originalPurchaseDate,
            expirationDate: transaction.expirationDate,
            revocationDate: transaction.revocationDate,
            isUpgraded: transaction.isUpgraded,
            price: transaction.price,
            currencyCode: transaction.currency?.identifier,
            isFreeTrial: Self.resolveIsFreeTrial(for: transaction),
            jwsRepresentation: jwsRepresentation,
            appAccountToken: transaction.appAccountToken
        )
    }

    /// Custom Funcs

    /// 精确识别交易是否属于免费试用：
    /// 无优惠 -> `false`；有优惠时按 17.2+ 类型化字段或 17.0–17.1 JWS 字符串识别；缺失/未知 -> `nil`
    private static func resolveIsFreeTrial(for transaction: Transaction) -> Bool? {
        if #available(iOS 17.2, watchOS 10.2, macOS 14.2, *) {
            guard let offer = transaction.offer else {
                return false
            }
            guard let paymentMode = offer.paymentMode else {
                return nil
            }
            return paymentMode == .freeTrial
        } else {
            return resolveLegacyIsFreeTrial(for: transaction)
        }
    }

    @available(iOS, deprecated: 17.2)
    @available(watchOS, deprecated: 10.2)
    @available(macOS, deprecated: 14.2)
    private static func resolveLegacyIsFreeTrial(for transaction: Transaction) -> Bool? {
        guard transaction.offerType != nil else {
            return false
        }
        guard let rawMode = transaction.offerPaymentModeStringRepresentation else {
            return nil
        }
        switch rawMode {
        case "FREE_TRIAL":
            return true
        case "PAY_AS_YOU_GO", "PAY_UP_FRONT", "ONE_TIME":
            return false
        default:
            return nil
        }
    }
}
