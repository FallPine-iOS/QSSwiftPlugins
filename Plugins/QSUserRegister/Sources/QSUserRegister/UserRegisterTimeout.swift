import Foundation

enum UserRegisterTimeout {
    /// Custom Funcs

    // IP 查询可能在等待不可取消的共享任务。超时只结束本次等待，不让迟到结果阻塞注册。
    static func value<Value: Sendable>(
        seconds: UInt64, operation: @escaping @Sendable () async -> Value?
    ) async -> Value? {
        guard !Task.isCancelled else { return nil }
        let (stream, continuation) = AsyncStream<Value>.makeStream()
        let work = Task {
            defer { continuation.finish() }
            guard !Task.isCancelled, let value = await operation() else { return }
            continuation.yield(value)
        }
        let timer = Task {
            try await Task.sleep(nanoseconds: seconds * 1_000_000_000)
            continuation.finish()
        }
        defer {
            work.cancel()
            timer.cancel()
        }
        var iterator = stream.makeAsyncIterator()
        return await iterator.next()
    }
}
