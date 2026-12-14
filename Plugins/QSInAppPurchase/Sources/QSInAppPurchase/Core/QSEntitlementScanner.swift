import Foundation
import StoreKit

/// 不继承 QSPurchase 的 MainActor。历史扫描、排序及有效期重建均在此完成。
@available(macOS 14, *)
enum QSEntitlementScanner {
    /// Custom Funcs

    static func scan(configuration: QSPurchaseConfiguration) async -> QSEntitlementSnapshot {
        var snapshot = QSEntitlementSnapshot()
        guard !configuration.vipProductIDs.isEmpty else { return snapshot }

        for await result in Transaction.currentEntitlements {
            guard !Task.isCancelled else { return snapshot }
            switch result {
            case let .unverified(transaction, error):
                if configuration.owns(transaction: transaction) {
                    snapshot.unverified[transaction.productID] = error.localizedDescription
                }
            case let .verified(transaction):
                guard configuration.owns(transaction: transaction),
                      transaction.revocationDate == nil, !transaction.isUpgraded else { continue }
                let purchase = QSPurchaseTransaction(transaction: transaction, jwsRepresentation: result.jwsRepresentation)
                switch transaction.productType {
                case .nonConsumable:
                    snapshot.entitlements.append(purchase)
                case .autoRenewable:
                    let status = await transaction.subscriptionStatus
                    applySubscription(purchase: purchase, status: status, snapshot: &snapshot)
                default:
                    continue
                }
            }
        }

        if configuration.vipProductIDs.contains(where: { configuration.duration(for: $0) != nil }) {
            var history: [QSPurchaseTransaction] = []
            for await result in Transaction.all {
                guard !Task.isCancelled else { return snapshot }
                switch result {
                case let .verified(transaction):
                    guard transaction.productType == .nonRenewable,
                          configuration.owns(transaction: transaction) else { continue }
                    history.append(QSPurchaseTransaction(transaction: transaction, jwsRepresentation: result.jwsRepresentation))
                case let .unverified(transaction, error):
                    if transaction.productType == .nonRenewable, configuration.owns(transaction: transaction) {
                        snapshot.unverified[transaction.productID] = error.localizedDescription
                    }
                }
            }
            snapshot.applyNonRenewables(transactions: history, configuration: configuration, now: Date())
        }
        snapshot.entitlements.sort { ($0.productID, $0.transactionID) < ($1.productID, $1.transactionID) }
        snapshot.renewals.sort { ($0.productID, $0.transactionID) < ($1.productID, $1.transactionID) }
        return snapshot
    }

    static func hasHistory() async -> Bool {
        for await result in Transaction.all {
            if Task.isCancelled { return false }
            if case .verified = result { return true }
        }
        return false
    }

    private static func applySubscription(
        purchase: QSPurchaseTransaction,
        status: Product.SubscriptionInfo.Status?,
        snapshot: inout QSEntitlementSnapshot
    ) {
        var entitlement = purchase
        if let status, case let .verified(current) = status.transaction, current.id == purchase.transactionID {
            switch status.state {
            case .expired, .revoked, .inBillingRetryPeriod:
                snapshot.endedSubscriptions.insert(current.id)
                return
            case .subscribed, .inGracePeriod:
                break
            default:
                snapshot.needsRetry = true
            }
            if case let .verified(info) = status.renewalInfo {
                if status.state == .inGracePeriod, let end = info.gracePeriodExpirationDate {
                    entitlement.expirationDate = end
                }
                snapshot.renewals.append(QSRenewalState(
                    productID: purchase.productID,
                    transactionID: purchase.transactionID,
                    originalTransactionID: purchase.originalTransactionID,
                    willAutoRenew: info.willAutoRenew,
                    expirationDate: purchase.expirationDate,
                    isFreeTrial: purchase.isFreeTrial
                ))
            } else {
                snapshot.needsRetry = true
            }
        } else {
            // 离线时保留 currentEntitlements 中已验签的当期权益，不能仅凭账单日期截断宽限期。
            snapshot.needsRetry = true
        }
        snapshot.entitlements.append(entitlement)
        if let end = entitlement.expirationDate, end > Date() {
            snapshot.schedule(date: end)
        } else {
            snapshot.needsRetry = true
        }
    }
}
