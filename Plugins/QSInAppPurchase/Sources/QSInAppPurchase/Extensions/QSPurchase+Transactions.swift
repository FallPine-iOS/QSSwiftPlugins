import Foundation
import StoreKit
#if canImport(UIKit) && !os(watchOS)
import UIKit
#endif

@available(macOS 14, *)
extension QSPurchase {
    /// Custom Funcs

    /// start 只注册一次，监听任务与单例同生命周期。
    func startListeners() {
        Task {
            for await result in Transaction.updates {
                retryIndex = 0
                await processInBackground(verification: result)
            }
        }
        Task {
            for await status in Product.SubscriptionInfo.Status.updates {
                guard case let .verified(transaction) = status.transaction,
                      configuration?.owns(transaction: transaction) == true else { continue }
                await refresh()
                if !waitingTransactions.isEmpty { checkUnfinished() }
            }
        }
        #if canImport(UIKit) && !os(watchOS)
        Task {
            for await _ in NotificationCenter.default.notifications(named: UIApplication.willEnterForegroundNotification) {
                rescan()
            }
        }
        #endif
    }

    func checkUnfinished() {
        unfinishedTask?.cancel()
        unfinishedTask = Task {
            var remaining = Set(waitingTransactions.keys)
            for await result in Transaction.unfinished {
                guard !Task.isCancelled else { return }
                if case let .verified(transaction) = result { remaining.remove(transaction.id) }
                await processInBackground(verification: result)
            }
            // 交易更新可能先于 unfinished 列表可见，例如已经结束的交易发生退款。
            for id in remaining {
                guard !Task.isCancelled else { return }
                if let verification = waitingTransactions[id] {
                    await processInBackground(verification: verification)
                }
            }
        }
    }

    private func processInBackground(verification: VerificationResult<Transaction>) async {
        if case let .unverified(candidate, _) = verification,
           configuration?.excludedProductIDs.contains(candidate.productID) == true { return }
        do {
            _ = try await process(verification: verification)
        } catch let error as QSPurchaseError {
            diagnostics.send(value: error)
        } catch {
            diagnostics.send(value: .storeKitError(error.localizedDescription))
        }
    }

    /// 购买结果、跨设备更新和补单均由本方法协调。只结束本库负责且已验证的交易。
    func process(verification: VerificationResult<Transaction>) async throws -> QSDelivery? {
        let transaction: Transaction
        switch verification {
        case let .unverified(candidate, error):
            if configuration?.owns(transaction: candidate) == true { scheduleRetry() }
            throw QSPurchaseError.unverifiedTransaction(productID: candidate.productID, reason: error.localizedDescription)
        case let .verified(verified):
            transaction = verified
        }

        guard configuration?.owns(transaction: transaction) == true else {
            waitingTransactions[transaction.id] = nil
            return nil
        }
        let purchase = QSPurchaseTransaction(transaction: transaction, jwsRepresentation: verification.jwsRepresentation)
        let fingerprint = purchase.deliveryFingerprint
        let previous = deliveries[transaction.id]
        if let previous, previous.fingerprint == fingerprint { return await previous.task.value }

        let task = Task<QSDelivery, Never> {
            // 同一交易先后发生购买、升级、退款时，后一个状态等待前一个处理结束后再核验。
            if let previous { _ = await previous.task.value }
            let snapshot = await refresh()
            guard configuration?.owns(transaction: transaction) == true else {
                return .waiting(purchase)
            }
            let delivery = snapshot.delivery(for: purchase, now: Date())
            switch delivery {
            case .waiting:
                waitingTransactions[transaction.id] = verification
                scheduleRetry()
            case let .active(value), let .ended(value):
                waitingTransactions[transaction.id] = nil
                if QSPurchaseStorage.markDelivered(fingerprint: fingerprint) {
                    transactionObservers.send(value: value)
                }
                // 与普通交易通知去重独立，补单仍可补齐中断时未持久化的成功记录。
                do {
                    let active: Bool
                    if case .active = delivery { active = true } else { active = false }
                    // 使用与购买返回值相同的交付结果，保留宽限期或累加后的有效到期时间。
                    if let event = try await directStore.resolve(
                        purchase: value, reason: transaction.reason,
                        ownership: transaction.ownershipType, active: active
                    ) {
                        successObservers.send(value: event)
                    }
                } catch {
                    diagnostics.send(value: .storageError(error.localizedDescription))
                    waitingTransactions[transaction.id] = verification
                    scheduleRetry()
                    return delivery
                }
                // 回调或异步存储期间配置可能已变更，不能结束已交给宿主处理的交易。
                guard configuration?.owns(transaction: transaction) == true else { return .waiting(purchase) }
                // 上次可能在持久化指纹后异常退出，重复指纹也必须能走到这里。
                await transaction.finish()
            }
            return delivery
        }
        deliveries[transaction.id] = (fingerprint, task)
        defer {
            if deliveries[transaction.id]?.task == task { deliveries[transaction.id] = nil }
        }
        return await task.value
    }
}
