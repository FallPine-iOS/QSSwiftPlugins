import Foundation
import StoreKit

@available(macOS 14, *)
extension QSPurchase {
    /// Custom Funcs

    func rescan() {
        resetRetries()
        checkHistory()
        checkUnfinished()
        Task { await refresh() }
    }

    /// 并发请求共享一次扫描。扫描中发生配置或交易变化时丢弃旧结果，重新读取。
    @discardableResult
    func refresh() async -> QSEntitlementSnapshot {
        if let refreshTask {
            needsRefresh = true
            return await refreshTask.value
        }
        let task = Task {
            var snapshot = QSEntitlementSnapshot()
            repeat {
                needsRefresh = false
                guard let configuration else { break }
                snapshot = await QSEntitlementScanner.scan(configuration: configuration)
                guard !needsRefresh, !configuration.vipProductIDs.isEmpty else { continue }
                commit(snapshot: snapshot)
                await processRenewals(
                    states: snapshot.renewals,
                    persistEvents: configuration.enableRenewalEventPersistence
                )
            } while needsRefresh
            refreshTask = nil
            return snapshot
        }
        refreshTask = task
        return await task.value
    }

    func checkHistory() {
        historyTask?.cancel()
        historyTask = Task {
            let hasHistory = await QSEntitlementScanner.hasHistory()
            guard !Task.isCancelled else { return }
            hasHistoryTransactions = hasHistory
            historyTask = nil
        }
    }

    func clearEntitlements() {
        expirationTask?.cancel()
        activeVipEntitlements = []
        currentRenewalStates = []
        let notifyRenewals = hasRenewalSnapshot
        hasRenewalSnapshot = false
        QSPurchaseStorage.cachedVipHint = false
        if vipState != .unknown {
            vipState = .unknown
            vipObservers.send(value: .unknown)
        }
        if notifyRenewals { renewalObservers.send(value: []) }
    }

    private func commit(snapshot: QSEntitlementSnapshot) {
        if let error = snapshot.verificationError {
            scheduleRetry()
            if snapshot.entitlements.isEmpty {
                // 无法核验期间，仅沿用尚未到期且配置未变的已验签权益。
                activeVipEntitlements = snapshot.retainedEntitlements(previous: activeVipEntitlements, now: Date())
                if activeVipEntitlements.isEmpty {
                    clearEntitlements()
                } else {
                    let ids = Set(activeVipEntitlements.map(\.transactionID))
                    let old = currentRenewalStates
                    currentRenewalStates.removeAll { !ids.contains($0.transactionID) }
                    scheduleExpiration(date: activeVipEntitlements.compactMap(\.expirationDate).min())
                    if old != currentRenewalStates { renewalObservers.send(value: currentRenewalStates) }
                }
                diagnostics.send(value: error)
                return
            }
        }
        if snapshot.needsRetry { scheduleRetry() }
        let previous = vipState
        let renewalsChanged = !hasRenewalSnapshot || currentRenewalStates != snapshot.renewals

        activeVipEntitlements = snapshot.entitlements
        currentRenewalStates = snapshot.renewals
        hasRenewalSnapshot = true
        vipState = activeVipEntitlements.isEmpty ? .inactive : .active
        if isVip {
            historyTask?.cancel()
            hasHistoryTransactions = true
        }
        QSPurchaseStorage.cachedVipHint = isVip
        scheduleExpiration(date: snapshot.nextRecheck)

        if previous != vipState { vipObservers.send(value: vipState) }
        if renewalsChanged { renewalObservers.send(value: currentRenewalStates) }
        if let error = snapshot.verificationError { diagnostics.send(value: error) }
    }

    private func scheduleExpiration(date: Date?) {
        expirationTask?.cancel()
        guard let date else { return }
        let delay = max(1, min(date.timeIntervalSinceNow + 2, 7 * 24 * 3600))
        expirationTask = Task {
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            guard !Task.isCancelled else { return }
            resetRetries()
            await refresh()
            checkUnfinished()
        }
    }

    func resetRetries() {
        retryTask?.cancel()
        retryTask = nil
        retryIndex = 0
    }

    /// 一轮最多五次，前台、手动刷新、配置更新及新交易可重新启动。
    func scheduleRetry() {
        let delays = [2, 5, 15, 60, 300]
        guard retryTask == nil, retryIndex < delays.count else { return }
        let delay = delays[retryIndex]
        retryIndex += 1
        retryTask = Task {
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            guard !Task.isCancelled else { return }
            retryTask = nil
            await refresh()
            checkUnfinished()
        }
    }
}
