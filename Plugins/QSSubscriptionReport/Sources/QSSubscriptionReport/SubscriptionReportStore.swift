import CryptoKit
import Foundation
import QSSharedPreferences

/// 每笔交易使用一个独立的偏好键，准备阶段和上传阶段原位替换。
struct SubscriptionReportStore: Sendable {
    /// System Funcs

    init(config: SubscriptionReportConfig) throws {
        // 按接口、字段映射、密钥和 IV 隔离任务。sct 允许轮换，恢复时使用新配置的值。
        let context = try JSONEncoder().encode([Self.prefix, config.apiUrl] + config.names.keys)
        key = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: SymmetricKey(data: Data(config.aesSecretKey.utf8)),
            salt: Data(config.aesIv.utf8), info: context, outputByteCount: 32
        )
    }

    /// Custom Funcs

    static func storageKey(transactionId: String) -> String {
        prefix + Data(SHA256.hash(data: Data(transactionId.utf8))).base64EncodedString()
    }

    static func pendingKeys() -> [String] {
        QSSharedPreferences.getAllKeys().filter { $0.hasPrefix(prefix) }
    }

    static func contains(id: String) -> Bool {
        QSSharedPreferences.contains(key: id)
    }

    static func remove(id: String) {
        QSSharedPreferences.remove(key: id)
    }

    func save(record: SubscriptionReportRecord, id: String) throws {
        let data = try JSONEncoder().encode(record)
        // 本地密封使用随机 nonce，并绑定交易摘要，避免记录互换。
        let sealed = try AES.GCM.seal(data, using: key, authenticating: Data(id.utf8))
        guard let value = sealed.combined else { throw CocoaError(.fileWriteUnknown) }
        QSSharedPreferences.setData(key: id, value: value)
    }

    func load(id: String) throws -> SubscriptionReportRecord {
        guard let value = QSSharedPreferences.getData(key: id) else { throw CocoaError(.fileReadCorruptFile) }
        let box = try AES.GCM.SealedBox(combined: value)
        let data = try AES.GCM.open(box, using: key, authenticating: Data(id.utf8))
        return try JSONDecoder().decode(SubscriptionReportRecord.self, from: data)
    }

    /// Properties

    private static let prefix = "QSSubscriptionReport.pending.v1."
    private let key: SymmetricKey
}
