import Foundation

/// 只有本次交易已生效、或已经确认其终态，才能结束对应 StoreKit 交易。
@available(macOS 14, *)
enum QSDelivery: Equatable, Sendable {
    case active(QSPurchaseTransaction)
    case waiting(QSPurchaseTransaction)
    case ended(QSPurchaseTransaction)
}
