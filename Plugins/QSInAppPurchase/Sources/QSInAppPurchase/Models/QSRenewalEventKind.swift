import Foundation

/// 可靠上报的续订意愿变化类型
public enum QSRenewalEventKind: String, Codable, Equatable, Sendable {
    /// 关闭自动续订
    case autoRenewCancelled
    /// 关闭免费试用自动续订
    case freeTrialCancelled
    /// 同周期重新开启自动续订
    case autoRenewResumed
}
