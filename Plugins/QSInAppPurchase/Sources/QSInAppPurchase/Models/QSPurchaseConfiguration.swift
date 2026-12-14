import Foundation
import StoreKit

/// 内购配置项
public struct QSPurchaseConfiguration: Equatable, Sendable {
    /// System Funcs

    public init(
        vipProductIDs: Set<String>,
        nonRenewableDurations: [String: TimeInterval] = [:],
        nonRenewableExpirationPolicy: QSNonRenewableExpirationPolicy = .stackDurations,
        allowsCachedVipHint: Bool = true,
        enableRenewalEventPersistence: Bool = true
    ) {
        self.vipProductIDs = vipProductIDs
        self.nonRenewableDurations = nonRenewableDurations
        self.nonRenewableExpirationPolicy = nonRenewableExpirationPolicy
        self.allowsCachedVipHint = allowsCachedVipHint
        self.enableRenewalEventPersistence = enableRenewalEventPersistence
    }

    /// Custom Funcs

    func duration(for productID: String) -> TimeInterval? {
        guard let duration = nonRenewableDurations[productID], duration.isFinite, duration > 0 else { return nil }
        return duration
    }

    @available(macOS 14, *)
    func owns(transaction: Transaction) -> Bool {
        guard vipProductIDs.contains(transaction.productID) else { return false }
        switch transaction.productType {
        case .nonConsumable, .autoRenewable: return true
        case .nonRenewable: return duration(for: transaction.productID) != nil
        default: return false
        }
    }

    /// Properties

    /// 显式配置的会员商品 ID 白名单（必填）。
    /// 库只负责该名单内的自动续订、会员买断及配置了有效期的非自动续订商品。
    public var vipProductIDs: Set<String>

    /// 非自动续订商品的有效期映射（Key 为商品 ID，Value 为单次购买有效时长，单位：秒）。
    public var nonRenewableDurations: [String: TimeInterval]

    /// 非自动续订商品的复购有效期计算策略，默认 `.stackDurations`（累加）。
    public var nonRenewableExpirationPolicy: QSNonRenewableExpirationPolicy

    /// 冷启动完成首次校验前，是否允许通过 `cachedIsVipHint` 读取本地展示占位提示（绝不参与真实授权校验），默认 `true`。
    public var allowsCachedVipHint: Bool

    /// 是否保存新产生的待确认事件。关闭后仍记录续订状态、实时通知并保留已有队列。
    public var enableRenewalEventPersistence: Bool
}
