import CryptoKit
import Foundation

actor QSDeviceIdentifier {
    /// System Funcs

    init(bundleId: String, storage: any QSDeviceStorage) {
        self.bundleId = bundleId
        self.storage = storage
    }

    /// Custom Funcs

    func enableFlutterCompatibility(storage: any QSDeviceStorage, requireExisting: Bool) -> Bool {
        guard !started, legacy == nil else { return false }
        legacy = storage
        requiresLegacy = requireExisting
        return true
    }

    func getUserId(vendorId: @escaping @MainActor @Sendable () -> String?) async -> String? {
        guard !bundleId.isEmpty else { return nil }
        started = true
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
        // 旧端保存原始 IDFV 或 UUID。不要将原值转换为哈希或改写旧记录。
        if let legacy {
            if let old = try await legacy.read() {
                guard UUID(uuidString: old) != nil else { return nil }
                return old
            }
            guard !requiresLegacy else { return nil }
        }
        if let saved = try await storage.read() { return uuid(from: saved) }

        let source = await vendorId() ?? UUID().uuidString
        let digest = SHA256.hash(data: Data("\(bundleId):\(source)".utf8))
        let value = digest.map { String(format: "%02x", $0) }.joined()
        if try await storage.insert(value: value) { return uuid(from: value) }

        // 首次写入发生竞争时，以 Keychain 中已保存的值为准。
        guard let saved = try await storage.read() else { return nil }
        return uuid(from: saved)
    }

    private func uuid(from digest: String) -> String? {
        guard digest.utf8.count == 64,
              digest.utf8.allSatisfy({ "0123456789abcdef".utf8.contains($0) }) else { return nil }

        // 保留 Keychain 的完整哈希，用前 128 位按 RFC 9562 附录 B.2 生成 UUIDv8。
        var hex = Array(digest.prefix(32))
        for offset in [20, 16, 12, 8] { hex.insert("-", at: offset) }
        guard var bytes = UUID(uuidString: String(hex))?.uuid else { return nil }
        bytes.6 = (bytes.6 & 0x0F) | 0x80
        bytes.8 = (bytes.8 & 0x3F) | 0x80
        return UUID(uuid: bytes).uuidString
    }

    /// Properties

    private let bundleId: String
    private let storage: any QSDeviceStorage
    private var started = false
    private var legacy: (any QSDeviceStorage)?
    private var requiresLegacy = false
    private var pending: Task<String?, Never>?
    private var cached: String?
}
