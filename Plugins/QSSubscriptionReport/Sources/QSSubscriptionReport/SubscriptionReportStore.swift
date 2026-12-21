import CryptoKit
import Foundation
import QSSharedPreferences

/// 每笔交易使用一个独立的偏好键，准备阶段和上传阶段原位替换。
struct SubscriptionReportStore: Sendable {
    /// System Funcs

    init(config: SubscriptionReportConfig) throws {
        // 按接口、字段映射、密钥和 IV 隔离任务。sct 允许轮换，恢复时使用新配置的值。
        scope = "QSSubscriptionReport.order.v2." + Self.digest(value: config.apiUrl) + "."
        // 兼容旧任务的密钥派生上下文，记录仍绑定各自的完整偏好键。
        let context = try JSONEncoder().encode([Self.legacyPrefix, config.apiUrl] + config.names.keys)
        key = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: SymmetricKey(data: Data(config.aesSecretKey.utf8)),
            salt: Data(config.aesIv.utf8), info: context, outputByteCount: 32
        )
    }

    /// Custom Funcs

    private static func digest(value: String) -> String {
        Data(SHA256.hash(data: Data(value.utf8))).base64EncodedString()
    }

    func storageKey(transactionId: String) -> String {
        scope + Self.digest(value: transactionId)
    }

    func pendingKeys() -> [String] {
        var pending = Set<String>()
        for key in QSSharedPreferences.getAllKeys() {
            if key.hasPrefix(scope), QSSharedPreferences.getBool(key: key) != true {
                pending.insert(key)
            } else if key.hasPrefix(Self.legacyPrefix), let record = try? load(id: key) {
                // 旧上传阶段仅有请求密文。沿用键中的交易摘要，解密成功才能确定所属接口。
                let id = scope + key.dropFirst(Self.legacyPrefix.count)
                if !Self.contains(id: id) {
                    do { try save(record: record, id: id) } catch { continue }
                }
                if QSSharedPreferences.getBool(key: id) != true {
                    guard (try? load(id: id)) != nil else { continue }
                    pending.insert(id)
                }
                QSSharedPreferences.remove(key: key)
            }
        }
        return Array(pending)
    }

    static func contains(id: String) -> Bool {
        QSSharedPreferences.contains(key: id)
    }

    static func complete(id: String) {
        // 在同一个键上以成功标记替换密文，避免删除任务与登记成功之间的空窗。
        QSSharedPreferences.setBool(key: id, value: true)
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

    private static let legacyPrefix = "QSSubscriptionReport.pending.v1."
    private let scope: String
    private let key: SymmetricKey
}
