import Foundation

/// 会员权益状态
public enum QSVipState: Equatable, Sendable {
    /// 正在校验，或暂时无法确认有效权益
    case unknown
    /// 已确认拥有有效 VIP 权益
    case active
    /// 已确认无有效 VIP 权益
    case inactive

    /// Properties

    /// 是否已确认处于 VIP 有效状态
    public var isVip: Bool {
        self == .active
    }

    /// 是否已获得明确校验结论
    public var isVerified: Bool {
        self != .unknown
    }
}
