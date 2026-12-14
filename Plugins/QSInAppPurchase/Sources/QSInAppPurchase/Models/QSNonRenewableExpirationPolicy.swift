import Foundation

/// 非自动续订商品复购时的有效期计算策略
public enum QSNonRenewableExpirationPolicy: String, Equatable, Sendable {
    /// 累加时长：跨商品去重并排除撤销交易，按购买时间顺延有效期（例如 30 天卡第 20 天复购，延至第 60 天）
    case stackDurations
    /// 不叠加：仅按该商品最新一笔未撤销交易的 `purchaseDate + duration` 计算（例如 30 天卡第 20 天复购，到第 50 天）
    case fromLatestPurchase
}
