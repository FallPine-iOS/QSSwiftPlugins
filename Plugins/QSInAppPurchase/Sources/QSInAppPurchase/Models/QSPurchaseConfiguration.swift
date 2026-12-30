import Foundation
import StoreKit

/// 内购配置项
public struct QSPurchaseConfiguration: Equatable, Sendable {
    /// System Funcs

    public init(
        excludedProductIDs: Set<String> = [],
        nonRenewableDurations: [String: TimeInterval] = [:],
        nonRenewableExpirationPolicy: QSNonRenewableExpirationPolicy = .stackDurations,
        allowsCachedVipHint: Bool = true,
        enableRenewalEventPersistence: Bool = true
    ) {
        self.excludedProductIDs = excludedProductIDs
        self.nonRenewableDurations = nonRenewableDurations
        self.nonRenewableExpirationPolicy = nonRenewableExpirationPolicy
        self.allowsCachedVipHint = allowsCachedVipHint
        self.enableRenewalEventPersistence = enableRenewalEventPersistence
    }

    /// Custom Funcs

    func duration(for productID: String) -> TimeInterval? {
        guard !excludedProductIDs.contains(productID),
              let duration = nonRenewableDurations[productID], duration.isFinite, duration > 0 else { return nil }
        return duration
    }

    @available(macOS 14, *)
    func owns(transaction: Transaction) -> Bool {
        (try? validate(productID: transaction.productID, productType: transaction.productType)) != nil
    }

    /// 购买前和处理历史交易时使用相同规则，不依赖当前在售商品列表。
    @available(macOS 14, *)
    func validate(productID: String, productType: Product.ProductType) throws {
        guard !excludedProductIDs.contains(productID) else {
            throw QSPurchaseError.excludedProduct(productID: productID)
        }
        switch productType {
        case .nonConsumable, .autoRenewable:
            return
        case .nonRenewable:
            guard duration(for: productID) != nil else {
                throw QSPurchaseError.missingNonRenewableDuration(productID: productID)
            }
        default:
            throw QSPurchaseError.unsupportedProductType(productID: productID, productType: productType)
        }
    }

    /// Properties

    /// 非会员商品 ID 黑名单。默认接管所有自动续订、非消耗型买断及配置了有效期的非自动续订商品。
    public var excludedProductIDs: Set<String>

    /// 非自动续订商品的有效期映射（Key 为商品 ID，Value 为单次购买有效时长，单位：秒）。
    public var nonRenewableDurations: [String: TimeInterval]

    /// 非自动续订商品的复购有效期计算策略，默认 `.stackDurations`（累加）。
    public var nonRenewableExpirationPolicy: QSNonRenewableExpirationPolicy

    /// 冷启动完成首次校验前，是否允许通过 `cachedIsVipHint` 读取本地展示占位提示（绝不参与真实授权校验），默认 `true`。
    public var allowsCachedVipHint: Bool

    /// 是否保存新产生的待确认事件。关闭后仍记录续订状态、实时通知并保留已有队列。
    public var enableRenewalEventPersistence: Bool
}
