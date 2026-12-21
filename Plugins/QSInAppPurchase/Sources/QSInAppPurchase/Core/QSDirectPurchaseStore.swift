import Foundation
import StoreKit

/// 原子保存主动购买上下文与待确认结果，和会员权益、续订意愿的存储相互独立。
actor QSDirectPurchaseStore {
    /// System Funcs

    init(directory: URL) {
        file = directory.appendingPathComponent("direct-purchases.json")
    }

    /// Custom Funcs

    func begin(productID: String, context: [String: String]) throws -> UUID {
        var ledger = try load()
        let token = ledger.begin(productID: productID, context: context)
        try save(ledger: ledger)
        return token
    }

    func cancel(token: UUID) throws {
        var ledger = try load()
        ledger.cancel(token: token)
        try save(ledger: ledger)
    }

    @available(macOS 14, *)
    func resolve(purchase: QSPurchaseTransaction, reason: Transaction.Reason,
                 ownership: Transaction.OwnershipType, active: Bool) throws -> QSPurchaseSuccess? {
        guard reason == .purchase, ownership == .purchased, let token = purchase.appAccountToken else { return nil }
        var ledger = try load()
        guard ledger.matches(token: token, productID: purchase.productID) else { return nil }
        let success = ledger.resolve(
            token: token, productID: purchase.productID, transactionID: purchase.transactionID,
            purchaseDate: purchase.purchaseDate, active: active && !purchase.isRevoked && !purchase.isUpgraded
        )
        try save(ledger: ledger)
        return success
    }

    func pending() throws -> [QSPurchaseSuccess] {
        try load().pending
    }

    func acknowledge(transactionID: UInt64) throws {
        var ledger = try load()
        guard ledger.pending.contains(where: { $0.transactionID == transactionID }) else { return }
        ledger.acknowledge(transactionID: transactionID)
        try save(ledger: ledger)
    }

    private func load() throws -> QSDirectPurchaseLedger {
        if let cached { return cached }
        do {
            let ledger = try JSONDecoder().decode(QSDirectPurchaseLedger.self, from: Data(contentsOf: file))
            cached = ledger
            return ledger
        } catch CocoaError.fileReadNoSuchFile {
            return QSDirectPurchaseLedger()
        }
    }

    private func save(ledger: QSDirectPurchaseLedger) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(ledger).write(to: file, options: .atomic)
        cached = ledger
    }

    /// Properties

    private let file: URL
    private var cached: QSDirectPurchaseLedger?
}
