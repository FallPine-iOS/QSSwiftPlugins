import CommonCrypto
import Foundation

/// 使用 AES-CBC 和 PKCS#7 填充处理 UTF-8 字符串。密钥与 IV 均按原始 UTF-8 字节使用。
public enum QSAesEncrypt {
    /// Custom Funcs

    /// 返回标准 Base64 密文，不包含 IV。每次加密应使用新的、不可预测的 IV。
    public static func encrypt(secretKey: String, iv: String, content: String) throws -> String {
        guard !content.isEmpty else { throw QSAesEncryptError.emptyContent }
        let ciphertext = try crypt(
            operation: CCOperation(kCCEncrypt), secretKey: secretKey, iv: iv, input: Data(content.utf8)
        )
        return ciphertext.base64EncodedString()
    }

    /// 解密标准 Base64 密文。CBC 不校验消息完整性，解密成功也无法证明密文未被篡改。
    public static func decrypt(secretKey: String, iv: String, ciphertext: String) throws -> String {
        guard !ciphertext.isEmpty else { throw QSAesEncryptError.emptyCiphertext }
        // Foundation 在不同系统上对多余的填充符容忍度不同，统一只接受标准编码。
        guard let bytes = Data(base64Encoded: ciphertext), bytes.base64EncodedString() == ciphertext else {
            throw QSAesEncryptError.invalidBase64
        }
        guard bytes.count.isMultiple(of: kCCBlockSizeAES128) else {
            throw QSAesEncryptError.invalidCiphertextLength
        }
        var plaintext = try crypt(
            operation: CCOperation(kCCDecrypt), secretKey: secretKey, iv: iv, input: bytes
        )
        // 解密时保留整个尾块，检查填充长度和每个填充字节后再移除。
        guard let padding = plaintext.last, (1...kCCBlockSizeAES128).contains(Int(padding)),
              plaintext.suffix(Int(padding)).allSatisfy({ $0 == padding }) else {
            throw QSAesEncryptError.invalidPadding
        }
        plaintext.removeLast(Int(padding))
        guard !plaintext.isEmpty else { throw QSAesEncryptError.emptyContent }
        guard let content = String(data: plaintext, encoding: .utf8) else {
            throw QSAesEncryptError.invalidUTF8
        }
        return content
    }

    private static func crypt(
        operation: CCOperation, secretKey: String, iv: String, input: Data
    ) throws -> Data {
        guard [kCCKeySizeAES128, kCCKeySizeAES192, kCCKeySizeAES256].contains(secretKey.utf8.count) else {
            throw QSAesEncryptError.invalidKeyLength
        }
        guard iv.utf8.count == kCCBlockSizeAES128 else {
            throw QSAesEncryptError.invalidIVLength
        }

        let key = Array(secretKey.utf8)
        let ivBytes = Array(iv.utf8)
        let encrypting = operation == CCOperation(kCCEncrypt)
        let options = encrypting ? CCOptions(kCCOptionPKCS7Padding) : 0
        var output = Data(count: input.count + (encrypting ? kCCBlockSizeAES128 : 0))
        var bytesWritten = 0
        let status = output.withUnsafeMutableBytes { destination in
            input.withUnsafeBytes { source in
                CCCrypt(
                    operation, CCAlgorithm(kCCAlgorithmAES), options,
                    key, key.count, ivBytes, source.baseAddress, source.count,
                    destination.baseAddress, destination.count, &bytesWritten
                )
            }
        }
        guard status == kCCSuccess else {
            if encrypting {
                throw QSAesEncryptError.encryptionFailed(status: status)
            }
            throw QSAesEncryptError.decryptionFailed(status: status)
        }
        output.count = bytesWritten
        return output
    }
}
