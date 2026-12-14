import Foundation

/// 续订基线和待上报队列共用一个键，串行读改写。损坏的原始数据不被空队列覆盖。
actor QSPurchaseStorage {
    /// Custom Funcs

    func pendingEvents() throws -> [QSRenewalEvent] {
        try load().pending
    }

    func record(states: [QSRenewalState], persistEvents: Bool) throws -> [QSRenewalEvent] {
        guard !states.isEmpty else { return [] }
        var ledger = try load()
        guard states.contains(where: { ledger.baseline[String($0.originalTransactionID)] != $0.willAutoRenew }) else {
            return []
        }
        let events = ledger.record(states: states, persistEvents: persistEvents)
        try save(ledger: ledger)
        return events
    }

    func acknowledge(id: String) throws {
        var ledger = try load()
        guard ledger.pending.contains(where: { $0.eventID == id }) else { return }
        ledger.acknowledge(id: id)
        try save(ledger: ledger)
    }

    private func load() throws -> QSRenewalLedger {
        if let cachedLedger { return cachedLedger }
        let ledger: QSRenewalLedger
        if let raw = defaults.object(forKey: Self.ledgerKey) {
            guard let data = raw as? Data else { throw CocoaError(.coderReadCorrupt) }
            ledger = try JSONDecoder().decode(QSRenewalLedger.self, from: data)
        } else {
            ledger = QSRenewalLedger()
        }
        cachedLedger = ledger
        return ledger
    }

    private func save(ledger: QSRenewalLedger) throws {
        defaults.set(try JSONEncoder().encode(ledger), forKey: Self.ledgerKey)
        cachedLedger = ledger
    }

    /// 仅在主线程提交交付结果，防止并发重复通知。重入补单仍须 finish。
    @MainActor
    static func markDelivered(fingerprint: String) -> Bool {
        guard !delivered.contains(fingerprint) else { return false }
        delivered.append(fingerprint)
        if delivered.count > 500 { delivered.removeFirst(delivered.count - 500) }
        UserDefaults.standard.set(delivered, forKey: deliveryKey)
        return true
    }

    /// Properties

    @MainActor
    static var cachedVipHint: Bool {
        get { UserDefaults.standard.bool(forKey: hintKey) }
        set {
            if newValue != cachedVipHint { UserDefaults.standard.set(newValue, forKey: hintKey) }
        }
    }

    private static let ledgerKey = "com.fallpine.qsinapppurchase.v1.renewals"
    private static let hintKey = "com.fallpine.qsinapppurchase.v1.hint"
    private static let deliveryKey = "com.fallpine.qsinapppurchase.v1.delivered"
    @MainActor private static var delivered = UserDefaults.standard.stringArray(forKey: deliveryKey) ?? []

    private let defaults = UserDefaults.standard
    private var cachedLedger: QSRenewalLedger?
}
