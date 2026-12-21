import Foundation

@available(macOS 14, *)
extension QSPurchase {
    /// Custom Funcs

    public func observeVipState(
        deliverCurrent: Bool = true,
        handler: @escaping (QSVipState) -> Void
    ) -> QSPurchaseObservation {
        let token = vipObservers.add(handler: handler)
        if deliverCurrent { handler(vipState) }
        return token
    }

    public func vipStateStream(deliverCurrent: Bool = true) -> AsyncStream<QSVipState> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let token = observeVipState(deliverCurrent: deliverCurrent) { continuation.yield($0) }
            continuation.onTermination = { _ in
                Task { @MainActor in token.cancel() }
            }
        }
    }

    /// 包含补单、续订、退款、升级等变化。是否仍有会员权益以 vipState 为准。
    public func observeTransactionUpdates(
        handler: @escaping (QSPurchaseTransaction) -> Void
    ) -> QSPurchaseObservation {
        transactionObservers.add(handler: handler)
    }

    /// 仅通知使用 context 发起并核验成功的新交易。启动时另读 pendingPurchaseSuccesses 恢复未确认结果。
    public func observePurchaseSuccess(handler: @escaping (QSPurchaseSuccess) -> Void) -> QSPurchaseObservation {
        successObservers.add(handler: handler)
    }

    public func pendingPurchaseSuccesses() async throws -> [QSPurchaseSuccess] {
        do { return try await directStore.pending() }
        catch { throw QSPurchaseError.storageError(error.localizedDescription) }
    }

    /// 业务上报确认与 StoreKit 的交易交付相互独立。
    public func acknowledgePurchaseSuccess(transactionID: UInt64) async throws {
        do { try await directStore.acknowledge(transactionID: transactionID) }
        catch { throw QSPurchaseError.storageError(error.localizedDescription) }
    }

    public func observeRenewalState(
        deliverCurrent: Bool = true,
        handler: @escaping ([QSRenewalState]) -> Void
    ) -> QSPurchaseObservation {
        let token = renewalObservers.add(handler: handler)
        if deliverCurrent, hasRenewalSnapshot { handler(currentRenewalStates) }
        return token
    }

    /// 注册后补发尚未确认的事件。先于 start 注册时，会在启动读取队列后补发。
    public func observeRenewalEvents(
        handler: @escaping (QSRenewalEvent) -> Void
    ) -> QSPurchaseObservation {
        let token = eventObservers.add(handler: handler)
        for event in pendingEvents ?? [] { handler(event) }
        return token
    }

    public func pendingRenewalEvents() async throws -> [QSRenewalEvent] {
        do {
            return try await storage.pendingEvents()
        } catch {
            throw QSPurchaseError.storageError(error.localizedDescription)
        }
    }

    /// 业务端确认上报成功后再调用。重复确认同一个 ID 没有副作用。
    public func acknowledgeRenewalEvent(id: String) async throws {
        do {
            try await storage.acknowledge(id: id)
            pendingEvents?.removeAll { $0.eventID == id }
        } catch {
            throw QSPurchaseError.storageError(error.localizedDescription)
        }
    }

    public func observeDiagnostics(handler: @escaping (QSPurchaseError) -> Void) -> QSPurchaseObservation {
        diagnostics.add(handler: handler)
    }

    /// 由串行刷新任务调用，保存基线和事件后才通知上层。
    func processRenewals(states: [QSRenewalState], persistEvents: Bool) async {
        do {
            if pendingEvents == nil {
                let pending = try await storage.pendingEvents()
                pendingEvents = pending
                for event in pending { eventObservers.send(value: event) }
            }
            let events = try await storage.record(states: states, persistEvents: persistEvents)
            for event in events {
                if persistEvents { pendingEvents?.append(event) }
                eventObservers.send(value: event)
            }
        } catch {
            diagnostics.send(value: .storageError(error.localizedDescription))
        }
    }
}
