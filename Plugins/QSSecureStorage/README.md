# QSSecureStorage

使用 Swift 和 Apple Security 框架将短字符串或二进制数据保存到当前 App 的私有钥匙串或指定的共享访问组，适合登录凭证、令牌和密钥等小型数据。仅支持 Swift Package Manager，无第三方依赖。

Swift tools 5.9，最低系统版本为 iOS 15、watchOS 8、macOS 12、tvOS 15 和 visionOS 1。

## 安装

在 Xcode 的 **File → Add Package Dependencies** 中输入 `https://github.com/FallPine-iOS/QSSecureStorage-SPM.git`，选择从 `1.0.0` 起的兼容版本，并将产品 `QSSecureStorage` 添加到所需 Target。本地开发可通过 **Add Local** 选择包含此 README 的目录。

在其他 Swift 包中使用时，将以下声明分别加入包和目标的依赖列表。

```swift
// Package.dependencies
.package(url: "https://github.com/FallPine-iOS/QSSecureStorage-SPM.git", from: "1.0.0")

// Target.dependencies
.product(name: "QSSecureStorage", package: "QSSecureStorage-SPM")
```

## 私有存储

静态方法使用当前 Target 的私有访问组。请在宿主 App 或扩展的 Info.plist 中添加字符串配置，将示例值替换为实际签名使用的 App ID Prefix。

```xml
<key>QSSecureStorageAppIdentifierPrefix</key>
<string>ABCDE12345</string>
```

仅填 10 位字母或数字组成的前缀，允许末尾带一个点。插件自动拼接当前 Bundle Identifier。请核对最终构建产物中的值和签名中的应用标识，历史项目的 [App ID Prefix 可能不同于 Team ID](https://developer.apple.com/library/archive/technotes/tn2311/)。缺少配置或格式无效时，私有操作抛出错误，不会回退到默认访问组。

```swift
import Foundation
import QSSecureStorage

func saveSession(token: String, secret: Data) async throws {
    try await QSSecureStorage.setString(key: "token", value: token)
    try await QSSecureStorage.setData(key: "secret", value: secret)
}

func readToken() async throws -> String? {
    try await QSSecureStorage.getString(key: "token")
}
```

## 共享存储

同一开发团队的多个 App、Widget 或扩展可以在同一设备上使用共享空间。仅使用共享存储的 Target 无需配置私有前缀。

1. 在参与共享的每个 Target 中打开 **Signing & Capabilities → Keychain Sharing**，添加相同的组名，例如 `com.example.shared`。
2. 核对各 Target 签名中的 `keychain-access-groups`，调用时传入包含前缀的完整组名，例如 `ABCDE12345.com.example.shared`。也可使用系统已授权的 `group.` 开头的 App Group 标识。参见 [Apple 钥匙串共享说明](https://developer.apple.com/documentation/security/sharing-access-to-keychain-items-among-a-collection-of-apps/)。
3. 由一个 App 写入，另一个 App 或扩展使用同一个完整组名和键读取。

```swift
import QSSecureStorage

func saveSharedToken(_ token: String) async throws {
    let shared = try QSSecureStorage.shared(accessGroup: "ABCDE12345.com.example.shared")
    try await shared.setString(key: "token", value: token)
}

func readSharedToken() async throws -> String? {
    let shared = try QSSecureStorage.shared(accessGroup: "ABCDE12345.com.example.shared")
    return try await shared.getString(key: "token")
}
```

每次调用 `shared(accessGroup:)` 返回独立的轻量实例，组名固定。创建时只检查格式，不会写入临时记录。实际权限由系统在访问时检查。无权访问时写入可能报 `-34018`，查询也可能表现为记录不存在，因此不能根据查询为空判断权限是否正确。

## 读写方法

私有静态方法和共享实例方法均使用 `async throws`。同一进程内的所有空间共用后台串行队列。不同进程之间的多步操作不具有原子性。

| 方法 | 成功时的行为 |
| --- | --- |
| `setString(key:value:)` | 使用 UTF-8 保存字符串，覆盖同名数据 |
| `getString(key:)` | 返回 `String?`，键不存在时返回 `nil` |
| `setData(key:value:)` | 保存二进制数据，覆盖同名数据 |
| `getData(key:)` | 返回 `Data?`，键不存在时返回 `nil` |
| `contains(key:)` | 返回 `Bool`，只判断记录是否存在 |
| `delete(key:)` | 删除指定键，记录不存在时也成功 |
| `deleteAll()` | 仅清空当前访问组和 Service 下的记录，重复清空也成功 |

字符串和 Data 共用同一个键。使用 `setString` 写入后，`getData` 可读取 UTF-8 字节。使用 `setData` 写入的任意字节可能无法解码为字符串。合法键和值保留原有空格与换行。

## 存储范围和数据生命周期

所有操作都使用通用密码记录，并显式限定访问组和 Service。Account 为传入的键。

| 调用方式 | Access Group | Service |
| --- | --- | --- |
| `QSSecureStorage` 静态方法 | `<App ID Prefix>.<Bundle Identifier>` | `<Bundle Identifier>.QSSecureStorage` |
| `shared` 实例方法 | 传入的完整访问组 | `<完整访问组>.QSSecureStorage` |

**清空共享空间会影响所有使用该空间的 App 和扩展。** `QSSecureStorage.deleteAll()` 只清空当前私有空间，`shared.deleteAll()` 只清空该实例对应的共享空间。

- 从早期本地版本升级时，原先已在当前私有组且 Service 相同的数据仍可读取。其他访问组或 Flutter 旧数据不会自动迁移。不要把其他 Target 授权到需要保持私有的访问组。
- 关闭 iCloud 钥匙串同步。采用 [AfterFirstUnlockThisDeviceOnly](https://developer.apple.com/documentation/security/ksecattraccessibleafterfirstunlockthisdeviceonly)，设备重启后需先解锁一次，此后锁屏时仍可访问，备份恢复到另一台设备时数据不会迁移。
- macOS 使用数据保护钥匙串。宿主需要有效的签名与钥匙串访问权限，详见 [Apple TN3137](https://developer.apple.com/documentation/technotes/tn3137-on-mac-keychains)。
- [Apple 没有保证卸载后的保留行为](https://developer.apple.com/forums/thread/36442)。退出登录时应主动删除凭证，重装后也应处理数据缺失或令牌失效的情况。

## 错误处理

操作失败时抛出 [QSSecureStorageError](Sources/QSSecureStorage/QSSecureStorageError.swift)，不记录键或值。读取失败与记录不存在含义不同，业务需要区分时请使用 `do/catch`。

| 错误 | 含义 |
| --- | --- |
| `emptyKey` | 键为空或仅包含空白字符 |
| `emptyValue` | 空字符串或零字节 Data |
| `invalidBundleIdentifier` | 宿主缺少有效的 Bundle Identifier |
| `invalidAppIdentifierPrefix` | 缺少私有前缀配置或格式无效 |
| `invalidAccessGroup` | 共享访问组为空或格式无效 |
| `invalidUTF8` | 数据无法解码为 UTF-8 字符串 |
| `unexpectedData` | Keychain 返回了意外的数据类型 |
| `keychainError(status:)` | 原始系统 OSStatus，例如缺少钥匙串权限时的 `-34018` |
