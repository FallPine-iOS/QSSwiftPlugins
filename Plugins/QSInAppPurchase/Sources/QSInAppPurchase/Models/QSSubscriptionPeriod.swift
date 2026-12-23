import StoreKit

/// 归一化后的订阅周期（将 7 的倍数天统一换算为周）
@available(macOS 14, *)
public struct QSSubscriptionPeriod: Equatable, Hashable, Sendable {
    /// System Funcs

    public init(unit: Product.SubscriptionPeriod.Unit, value: Int, periodCount: Int = 1) {
        guard value > 0 else {
            self.unit = unit
            self.value = value
            return
        }
        guard periodCount > 0 else {
            self.unit = unit
            self.value = 0
            return
        }
        let (total, overflow) = value.multipliedReportingOverflow(by: periodCount)
        guard !overflow else {
            self.unit = unit
            self.value = value
            return
        }
        if unit == .day, total % 7 == 0 {
            self.unit = .week
            self.value = total / 7
        } else {
            self.unit = unit
            self.value = total
        }
    }

    public init(_ period: Product.SubscriptionPeriod, periodCount: Int = 1) {
        self.init(unit: period.unit, value: period.value, periodCount: periodCount)
    }

    /// Properties

    /// 归一化后的周期单位
    public let unit: Product.SubscriptionPeriod.Unit
    /// 归一化后的周期数值
    public let value: Int
}
