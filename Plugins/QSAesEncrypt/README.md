# QSAesEncrypt

使用系统 CommonCrypto 对 UTF-8 字符串进行 AES-CBC 加解密，采用 PKCS#7 填充和标准 Base64 编码，无第三方依赖。给定相同的密钥、IV 和非空明文字节时，加密结果与 Flutter 插件 `qs_aes_encrypt` 一致。

支持 Swift tools 5.9 及以上，最低系统版本为 iOS 15、watchOS 8、macOS 12、tvOS 15 和 visionOS 1。

## 安装

在 Xcode 的 **File → Add Package Dependencies** 中输入 `https://github.com/FallPine-iOS/QSAesEncrypt-SPM.git`，选择从 `1.0.0` 起的兼容版本，将产品 `QSAesEncrypt` 添加到需要的 Target。本地开发可通过 **Add Local** 选择包含此 README 的目录。

在其他 Swift 包中使用时，将以下声明分别加入包和目标的依赖列表。

```swift
// Package.dependencies
.package(url: "https://github.com/FallPine-iOS/QSAesEncrypt-SPM.git", from: "1.0.0")

// Target.dependencies
.product(name: "QSAesEncrypt", package: "QSAesEncrypt-SPM")
```

## 从原 QSAesEncrypt 迁移

先移除原仓库依赖，再添加新包，避免重复引入同名模块。`import QSAesEncrypt` 和加密方法的参数保持不变。原来的 `encrypt` 失败时返回空字符串，新接口通过 `throws` 报错，调用方需要加 `try` 并处理异常。原有合法密文可直接使用相同的密钥和 IV 解密。

## 加密与解密

以下固定密钥与 IV 仅用于复现测试结果。

```swift
import QSAesEncrypt

let key = "1234567890123456"
let iv = "abcdefghijklmnop"

do {
    let encrypted = try QSAesEncrypt.encrypt(
        secretKey: key, iv: iv, content: "需要加密的内容"
    )
    // Dgl/3OGfAvGxM+hH9kkiWx0Fa2v/2+JUhuBo1P3xSQk=
    let original = try QSAesEncrypt.decrypt(
        secretKey: key, iv: iv, ciphertext: encrypted
    )
    assert(original == "需要加密的内容")
} catch QSAesEncryptError.invalidKeyLength {
    print("请检查密钥的 UTF-8 字节数")
} catch {
    print(error.localizedDescription)
}
```

| 参数 | 规则 |
| --- | --- |
| `secretKey` | 原始 UTF-8 长度为 16、24 或 32 字节，分别对应 AES-128、AES-192、AES-256 |
| `iv` | 由调用方传入，原始 UTF-8 长度为 16 字节。密文中没有附加 IV |
| `content` | 非空明文，保留空格、换行、中文和 Emoji |
| `ciphertext` | 非空、无换行的标准 Base64 字符串。解码后长度为 16 字节的正整数倍 |

密钥和 IV 不做十六进制或 Base64 解码，可使用 `value.utf8.count` 检查字节数。两个方法均同步执行，处理大文本时请避免阻塞主线程。

## 错误处理

两种方法都抛出 [QSAesEncryptError](Sources/QSAesEncrypt/QSAesEncryptError.swift)。插件不会记录密钥、IV、明文或密文。

| 错误 | 含义 |
| --- | --- |
| `invalidKeyLength`、`invalidIVLength` | 密钥或 IV 字节数无效 |
| `emptyContent`、`emptyCiphertext` | 明文或密文为空，解密后得到空明文也会抛出 `emptyContent` |
| `invalidBase64`、`invalidCiphertextLength` | Base64 编码无效，或解码后不满足 AES 块长度要求 |
| `invalidPadding`、`invalidUTF8` | 明文填充无效，或无法按 UTF-8 解码 |
| `encryptionFailed(status:)`、`decryptionFailed(status:)` | CommonCrypto 调用失败，关联值为系统错误码 |

## 使用边界

每次加密都应使用新的、不可预测的 IV，并确保解密方能取得它。参见 [NIST SP 800-38A](https://nvlpubs.nist.gov/nistpubs/Legacy/SP/nistspecialpublication800-38a.pdf) 附录 C。

CBC 本身不验证消息完整性。错误的 IV、密钥或被修改的密文有时也能解出字符串，不能以解密成功判断数据可信。处理外部输入时，请在协议层验证消息真实性，避免向外部调用方暴露详细的解密失败原因。参见 [OWASP 加密存储指南](https://cheatsheetseries.owasp.org/cheatsheets/Cryptographic_Storage_Cheat_Sheet.html#cipher-modes)。

## 测试和许可

在本插件目录执行 `swift test`，运行 [XCTest 用例](Tests/QSAesEncryptTests/QSAesEncryptTests.swift)。本项目采用 [MIT 许可证](LICENSE)。
