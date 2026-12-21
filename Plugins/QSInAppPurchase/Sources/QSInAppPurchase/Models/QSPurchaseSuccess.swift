import Foundation

/// 已核验、已交付并能关联到主动购买请求的交易。不包含签名凭证。
public struct QSPurchaseSuccess: Codable, Equatable, Sendable {
    /// Properties

    public let productID: String
    public let transactionID: UInt64
    public let purchaseDate: Date
    public let context: [String: String]
}
