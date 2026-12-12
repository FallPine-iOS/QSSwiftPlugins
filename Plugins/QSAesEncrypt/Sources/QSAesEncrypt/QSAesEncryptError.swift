import Foundation

/// 参数校验、密文解析和 CommonCrypto 加解密错误。
public enum QSAesEncryptError: LocalizedError, Equatable, Sendable {
    case invalidKeyLength
    case invalidIVLength
    case emptyContent
    case emptyCiphertext
    case invalidBase64
    case invalidCiphertextLength
    case invalidPadding
    case invalidUTF8
    case encryptionFailed(status: Int32)
    case decryptionFailed(status: Int32)

    /// Properties

    public var errorDescription: String? {
        switch self {
        case .invalidKeyLength:
            return "密钥的 UTF-8 长度应为 16、24 或 32 字节。"
        case .invalidIVLength:
            return "IV 的 UTF-8 长度应为 16 字节。"
        case .emptyContent:
            return "明文不能为空。"
        case .emptyCiphertext:
            return "密文不能为空。"
        case .invalidBase64:
            return "密文的 Base64 格式无效。"
        case .invalidCiphertextLength:
            return "Base64 解码后的密文长度应为 16 字节的正整数倍。"
        case .invalidPadding:
            return "解密后的 PKCS#7 填充无效。"
        case .invalidUTF8:
            return "解密结果无法解析为 UTF-8 字符串。"
        case .encryptionFailed(let status):
            return "加密失败，CommonCrypto 错误码为 \(status)。"
        case .decryptionFailed(let status):
            return "解密失败，CommonCrypto 错误码为 \(status)。"
        }
    }
}
