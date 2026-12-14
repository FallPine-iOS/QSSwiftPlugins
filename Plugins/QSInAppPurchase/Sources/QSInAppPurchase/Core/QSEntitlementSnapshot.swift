import Foundation
import StoreKit

@available(macOS 14, *)
struct QSEntitlementSnapshot: Sendable {
    /// Custom Funcs

    /// 逐笔按购买时间计算。不同商品共用累加到期日，购买中断的间隔不计入时长。
    mutating func applyNonRenewables(
        transactions: [QSPurchaseTransaction],
        configuration: QSPurchaseConfiguration,
        now: Date
    ) {
        var valid: [UInt64: QSPurchaseTransaction] = [:]
        var revoked = Set<UInt64>()
        for transaction in transactions where transaction.productType == .nonRenewable {
            if transaction.isRevoked || transaction.isUpgraded {
                revoked.insert(transaction.transactionID)
            } else if configuration.vipProductIDs.contains(transaction.productID) {
                valid[transaction.transactionID] = transaction
            }
        }
        for id in revoked { valid.removeValue(forKey: id) }

        let sorted = valid.values.sorted {
            ($0.purchaseDate, $0.transactionID) < ($1.purchaseDate, $1.transactionID)
        }
        var end = Date.distantPast
        var currentStack: [UInt64] = []
        var latest: [String: QSPurchaseTransaction] = [:]
        let stack = configuration.nonRenewableExpirationPolicy == .stackDurations
        for var transaction in sorted {
            guard let duration = configuration.duration(for: transaction.productID) else { continue }
            if stack {
                if transaction.purchaseDate > end { currentStack.removeAll(keepingCapacity: true) }
                currentStack.append(transaction.transactionID)
            }
            let start = stack ? max(end, transaction.purchaseDate) : transaction.purchaseDate
            end = start.addingTimeInterval(duration)
            transaction.expirationDate = end
            nonRenewableEnds[transaction.transactionID] = end
            latest[transaction.productID] = transaction
        }
        if stack, end > now {
            for id in currentStack { nonRenewableEnds[id] = end }
            activeStack = Set(currentStack)
        }
        for transaction in latest.values {
            // 累加模式只展示统一权益的最后一笔，交付核对仍保留每一笔的凭据。
            if stack && transaction.transactionID != currentStack.last { continue }
            guard let expiration = transaction.expirationDate, expiration > now else { continue }
            entitlements.append(transaction)
            schedule(date: expiration)
        }
    }

    mutating func schedule(date: Date?) {
        guard let date else { return }
        nextRecheck = min(date, nextRecheck ?? date)
    }

    func delivery(for transaction: QSPurchaseTransaction, now: Date) -> QSDelivery {
        let id = transaction.transactionID
        let active = entitlements.first { $0.transactionID == id && $0.productID == transaction.productID }
        if transaction.isRevoked || transaction.isUpgraded {
            guard active == nil, nonRenewableEnds[id] == nil, unverified[transaction.productID] == nil else {
                return .waiting(transaction)
            }
            return .ended(transaction)
        }
        if let active { return .active(active) }
        if let end = nonRenewableEnds[id] {
            var delivered = transaction
            delivered.expirationDate = end
            if activeStack.contains(id), end > now {
                return .active(delivered)
            }
            return .ended(delivered)
        }
        guard unverified[transaction.productID] == nil else { return .waiting(transaction) }
        if transaction.productType == .autoRenewable {
            // 过往周期可能已被同一订阅链的新周期取代，不能用其他商品的 VIP 代替本次交付。
            let replaced = entitlements.contains {
                $0.productType == .autoRenewable &&
                $0.originalTransactionID == transaction.originalTransactionID && $0.purchaseDate > transaction.purchaseDate
            }
            if replaced || endedSubscriptions.contains(id) || (transaction.expirationDate.map { $0 <= now } ?? false) {
                return .ended(transaction)
            }
        }
        return .waiting(transaction)
    }

    /// 仅在整个扫描没有可验证权益时使用。其他商品的校验异常不能保留已被收回的权益。
    func retainedEntitlements(
        previous: [QSPurchaseTransaction], now: Date
    ) -> [QSPurchaseTransaction] {
        previous.filter {
            unverified[$0.productID] != nil && !endedSubscriptions.contains($0.transactionID)
                && ($0.expirationDate ?? .distantFuture) > now
        }
    }

    /// Properties

    var verificationError: QSPurchaseError? {
        guard let id = unverified.keys.sorted().first, let reason = unverified[id] else { return nil }
        return .unverifiedEntitlementCandidates(productIDs: unverified.keys.sorted(), reason: reason)
    }

    var entitlements: [QSPurchaseTransaction] = []
    var renewals: [QSRenewalState] = []
    var unverified: [String: String] = [:]
    var endedSubscriptions: Set<UInt64> = []
    var nextRecheck: Date?
    var needsRetry = false
    private(set) var nonRenewableEnds: [UInt64: Date] = [:]
    private var activeStack: Set<UInt64> = []
}
