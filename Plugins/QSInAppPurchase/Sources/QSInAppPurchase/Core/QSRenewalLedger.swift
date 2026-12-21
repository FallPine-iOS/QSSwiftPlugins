import Foundation

/// 同一订阅链跨续费周期保持基线。事件 ID 只在明确的状态变化时生成一次。
struct QSRenewalLedger: Codable, Sendable {
    /// Custom Funcs

    mutating func record(states: [QSRenewalState], persistEvents: Bool) -> [QSRenewalEvent] {
        var events: [QSRenewalEvent] = []
        for state in states {
            let id = String(state.originalTransactionID)
            let previous = baseline[id]
            guard previous != state.willAutoRenew else { continue }

            if previous == nil {
                order.append(id)
                if order.count > 500 {
                    baseline.removeValue(forKey: order.removeFirst())
                }
            }
            baseline[id] = state.willAutoRenew
            guard previous != nil else { continue }

            let kinds: [QSRenewalEventKind]
            if state.willAutoRenew {
                kinds = [.autoRenewResumed]
            } else if state.isFreeTrial == true {
                kinds = [.autoRenewCancelled, .freeTrialCancelled]
            } else {
                kinds = [.autoRenewCancelled]
            }
            events += kinds.map { kind in
                QSRenewalEvent(
                    kind: kind,
                    productID: state.productID,
                    transactionID: state.transactionID,
                    expirationDate: state.expirationDate,
                    isFreeTrial: state.isFreeTrial,
                    originalTransactionID: state.originalTransactionID
                )
            }
        }
        if persistEvents { pending.append(contentsOf: events) }
        return events
    }

    mutating func acknowledge(id: String) {
        pending.removeAll { $0.eventID == id }
    }

    /// Properties

    private(set) var baseline: [String: Bool] = [:]
    private var order: [String] = []
    private(set) var pending: [QSRenewalEvent] = []
}
