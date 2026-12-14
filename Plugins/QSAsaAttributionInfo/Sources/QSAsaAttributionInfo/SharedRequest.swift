import Foundation

/// 同一个请求可以有多个等待者，每个等待者都能单独取消。
actor SharedRequest<Value: Sendable> {
    /// Custom Funcs

    func value(operation: @escaping @Sendable () async -> Value?) async -> Value? {
        let id = UUID()
        let result = await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Value?, Never>) in
                guard !Task.isCancelled else {
                    continuation.resume(returning: nil)
                    return
                }
                waiters[id] = continuation
                guard task == nil else { return }
                task = Task {
                    let value = await operation()
                    // 最后一位等待者取消后，新一轮请求可能已经开始。
                    guard !Task.isCancelled else { return }
                    finish(value: value)
                }
            }
        } onCancel: {
            Task { await self.cancel(id: id) }
        }
        return Task.isCancelled ? nil : result
    }

    private func cancel(id: UUID) {
        guard let waiter = waiters.removeValue(forKey: id) else { return }
        if waiters.isEmpty {
            task?.cancel()
            task = nil
        }
        waiter.resume(returning: nil)
    }

    private func finish(value: Value?) {
        task = nil
        let current = waiters.values
        waiters.removeAll()
        for waiter in current {
            waiter.resume(returning: value)
        }
    }

    /// Properties

    private var task: Task<Void, Never>?
    private var waiters: [UUID: CheckedContinuation<Value?, Never>] = [:]
}
