import CryptoKit
import Foundation

actor QSDeviceIdentifier {
    /// System Funcs

    init(bundleId: String, storage: any QSDeviceStorage) {
        self.bundleId = bundleId
        self.storage = storage
    }

    /// Custom Funcs

    func getUserId(vendorId: @escaping @MainActor @Sendable () -> String?) async -> String? {
        guard !bundleId.isEmpty else { return nil }
        if let cached { return cached }
        if let pending { return await pending.value }

        // 读取 Keychain 和切换到主线程期间 actor 可重入，并发调用共用这次结果。
        let task = Task {
            defer { pending = nil }
            let value = try? await load(vendorId: vendorId)
            cached = value
            return value
        }
        pending = task
        return await task.value
    }

    private func load(vendorId: @MainActor @Sendable () -> String?) async throws -> String? {
        if let saved = try await storage.read() { return validated(value: saved) }

        let source = await vendorId() ?? UUID().uuidString
        let digest = SHA256.hash(data: Data("\(bundleId):\(source)".utf8))
        let value = digest.map { String(format: "%02x", $0) }.joined()
        if try await storage.insert(value: value) { return value }

        // 首次写入发生竞争时，以 Keychain 中已保存的值为准。
        guard let saved = try await storage.read() else { return nil }
        return validated(value: saved)
    }

    private func validated(value: String) -> String? {
        guard value.utf8.count == 64,
              value.utf8.allSatisfy({ "0123456789abcdef".utf8.contains($0) }) else { return nil }
        return value
    }

    /// Properties

    private let bundleId: String
    private let storage: any QSDeviceStorage
    private var pending: Task<String?, Never>?
    private var cached: String?
}
