import Foundation

/// 参数校验、数据解析和钥匙串操作错误。
public enum QSSecureStorageError: LocalizedError, Equatable, Sendable {
    case emptyKey
    case emptyValue
    case invalidBundleIdentifier
    case invalidAppIdentifierPrefix
    case invalidAccessGroup
    case invalidUTF8
    case unexpectedData
    case migrationVerificationFailed
    case keychainError(status: Int32)

    /// Properties

    public var errorDescription: String? {
        switch self {
        case .emptyKey:
            return "键不能为空或仅包含空白字符。"
        case .emptyValue:
            return "保存的字符串或二进制数据不能为空。"
        case .invalidBundleIdentifier:
            return "无法获取有效的应用 Bundle Identifier。"
        case .invalidAppIdentifierPrefix:
            return "请在宿主 Info.plist 中配置有效的 QSSecureStorageAppIdentifierPrefix。"
        case .invalidAccessGroup:
            return "请传入完整的钥匙串共享访问组标识。"
        case .invalidUTF8:
            return "数据无法解码为 UTF-8 字符串。"
        case .unexpectedData:
            return "钥匙串返回的数据类型异常。"
        case .migrationVerificationFailed:
            return "迁移后的数据校验失败，已保留旧记录。"
        case .keychainError(let status):
            return "钥匙串操作失败，系统错误码为 \(status)。"
        }
    }
}
