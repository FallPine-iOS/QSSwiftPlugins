# QSSharedPreferences

使用 Swift 和 Foundation 的 `UserDefaults` 保存轻量偏好设置，支持当前应用的私有空间和 App Group 共享空间。仅支持 Swift Package Manager，无第三方依赖。密码、令牌和密钥请使用 Keychain，例如 QSSecureStorage。

Swift tools 5.9，最低系统版本为 iOS 15、watchOS 8、macOS 12、tvOS 15 和 visionOS 1。

## 安装

在 Xcode 中选择 **File → Add Package Dependencies**，输入 `https://github.com/FallPine-iOS/QSSharedPreferences-SPM.git`，选择从 `1.0.0` 起的兼容版本，将 `QSSharedPreferences` 产品添加到需要使用的 Target。

在其他 Swift 包中使用时，将以下声明分别加入包和目标的依赖列表。

```swift
// Package.dependencies
.package(url: "https://github.com/FallPine-iOS/QSSharedPreferences-SPM.git", from: "1.0.0")

// Target.dependencies
.product(name: "QSSharedPreferences", package: "QSSharedPreferences-SPM")
```

### 本地接入

在 Xcode 中选择 **File → Add Package Dependencies → Add Local**，选择包含此 README 的目录，并把 `QSSharedPreferences` 产品添加到需要使用的 Target。

其他 Swift 包可按相对路径接入。以下示例假定两个包位于同一父目录。

```swift
// Package.dependencies
.package(path: "../QSSharedPreferences")

// Target.dependencies
.product(name: "QSSharedPreferences", package: "QSSharedPreferences")
```

## 私有存储

静态方法使用 `UserDefaults.standard`，无需初始化。基础类型同步读写。写入和删除返回 `Void`，系统在后台持久化变更，方法返回时不保证已经写入磁盘。参见 [Apple UserDefaults 文档](https://developer.apple.com/documentation/foundation/userdefaults)。

```swift
import Foundation
import QSSharedPreferences

QSSharedPreferences.setBool(key: "isFirstLaunch", value: false)
QSSharedPreferences.setInt(key: "launchCount", value: 10)
QSSharedPreferences.setDouble(key: "volume", value: 0.8)
QSSharedPreferences.setString(key: "theme", value: "dark")
QSSharedPreferences.setStringList(key: "tags", value: ["Swift", "iOS"])
QSSharedPreferences.setData(key: "bytes", value: Data([1, 2, 3]))
QSSharedPreferences.setDate(key: "lastLaunch", value: Date())

let firstLaunch = QSSharedPreferences.getBool(key: "isFirstLaunch") ?? true
let count = QSSharedPreferences.getInt(key: "launchCount") ?? 0
let theme = QSSharedPreferences.getString(key: "theme")
```

| 类型 | 写入 | 读取及返回类型 |
| --- | --- | --- |
| 布尔值 | `setBool(key:value:)` | `getBool(key:) -> Bool?` |
| 整数 | `setInt(key:value:)` | `getInt(key:) -> Int?` |
| 浮点数 | `setDouble(key:value:)` | `getDouble(key:) -> Double?` |
| 字符串 | `setString(key:value:)` | `getString(key:) -> String?` |
| 字符串数组 | `setStringList(key:value:)` | `getStringList(key:) -> [String]?` |
| 二进制数据 | `setData(key:value:)` | `getData(key:) -> Data?` |
| 日期 | `setDate(key:value:)` | `getDate(key:) -> Date?` |

- 键不存在或基础类型不匹配时返回 `nil`。布尔值、整数和浮点数分别读取，`false`、`0`、`0.0` 均有效。
- 空键或仅含空白和换行的键会被忽略。读取返回 `nil`，存在性判断返回 `false`，写入和删除不生效。有效键保留首尾空格。
- 允许空字符串、空数组和空 Data。同一键再次写入会覆盖原值，可以更换类型。

## 对象与对象数组

调用 `setObject(key:value:)` 需要 `Encodable & Sendable`，调用 `getObject(key:type:)` 需要 `Decodable & Sendable`。每次调用独立创建 JSON 编解码器，在后台处理模型。数组沿用相同方法。

```swift
import QSSharedPreferences

struct User: Codable, Sendable {
    let name: String
    let age: Int
}

func saveUsers() async throws {
    let user = User(name: "Song", age: 25)
    try await QSSharedPreferences.setObject(key: "user", value: user)
    try await QSSharedPreferences.setObject(key: "users", value: [user])
}

func loadUsers() async throws -> [User] {
    try await QSSharedPreferences.getObject(key: "users", type: [User].self) ?? []
}
```

对象保存为 JSON Data，`getData` 可以读取原始字节。键不存在或已保存值不是 Data 时，`getObject` 返回 `nil`。若 Data 无法解码为指定模型，方法会抛出错误。编码失败会保留原值。

## App Group 共享存储

1. 在参与共享的每个 Target 中打开 **Signing & Capabilities → App Groups**，选择同一个已授权的组。参见 [Apple App Groups 配置](https://developer.apple.com/documentation/xcode/configuring-app-groups)。
2. 使用完整标识调用 `shared(appGroup:)`。每个实例固定对应一个组，支持与私有静态方法相同的读写和管理方法。

```swift
import QSSharedPreferences

func updateWidgetTheme() throws {
    let shared = try QSSharedPreferences.shared(appGroup: "group.com.example.app")
    shared.setString(key: "theme", value: "dark")
}

func widgetTheme() throws -> String? {
    let shared = try QSSharedPreferences.shared(appGroup: "group.com.example.app")
    return shared.getString(key: "theme")
}
```

共享实例使用 `UserDefaults(suiteName:)`。初始化会检查标识、共享容器和存储实例。macOS 还支持团队 ID 前缀，并检查容器路径的读写权限，因为[系统可能对无效的组返回预期路径](https://developer.apple.com/documentation/foundation/filemanager/containerurl%28forsecurityapplicationgroupidentifier%3A%29)。初始化失败时不会回退到私有存储。初始化成功仅代表通过当前系统可执行的检查，仍需使用已签名的 App 与扩展验证实际共享。

## 数据管理

插件会在键前添加 `QSSharedPreferences.`，例如业务键 `theme` 对应 `QSSharedPreferences.theme`。请将该前缀保留给插件，避免宿主或其他库直接写入同名前缀。插件不会自动迁移 Flutter 历史数据。

| 方法 | 行为 |
| --- | --- |
| `contains(key:)` | 判断键是否存在 |
| `getAllKeys()` | 返回当前空间去除插件前缀的所有业务键，顺序不固定 |
| `remove(key:)` | 删除指定键，可重复调用 |
| `removeAll()` | 仅清除当前空间内带插件前缀的有效键 |

**调用共享实例的 `removeAll()` 会影响使用该组的全部应用和扩展。** 静态 `removeAll()` 只清理私有空间。两者均保留其他前缀的数据。

同一进程内通过插件执行的写入与删除互斥。读取、修改、再写入等多次调用不构成事务。异步编码结束后才写入，若依赖写入顺序，请依次 `await`。跨进程读写不提供原子性保证。

## 错误处理

共享初始化与对象编解码抛出 [QSSharedPreferencesError](Sources/QSSharedPreferences/QSSharedPreferencesError.swift)。

| 错误 | 含义 |
| --- | --- |
| `invalidAppGroup` | App Group 标识格式无效或与当前应用的 Bundle Identifier 相同 |
| `appGroupUnavailable` | 系统无法提供可用的共享容器或存储实例 |
| `encodingFailed(Error)` | JSON 编码失败，关联值为原始错误 |
| `decodingFailed(Error)` | JSON 解码失败，关联值为原始错误 |

## 测试与隐私

在此目录运行 `swift test`。私有存储测试使用唯一键，批量清空和隔离测试使用临时 UserDefaults 域。真实跨应用共享需在配置了相同 App Group 的签名目标中验证。

[隐私清单](Sources/QSSharedPreferences/PrivacyInfo.xcprivacy) 随 SPM 资源打包，声明应用私有偏好和同组共享偏好的访问用途（`CA92.1`、`1C8F.1`）。插件不执行网络请求或追踪。参见 [Apple API 使用原因说明](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitype)。

本插件采用 [MIT 许可证](LICENSE)。
