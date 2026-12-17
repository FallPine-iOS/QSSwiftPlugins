# QSDeviceInfo

获取 Apple 平台的设备信息、应用版本、窗口尺寸和按 App 区分的设备标识。仅通过 Swift Package Manager 集成，支持 iOS 15、watchOS 8、macOS 12、tvOS 15、visionOS 1 及以上，Swift tools 5.9，无第三方依赖。

## 安装

在 Xcode 的 **File → Add Package Dependencies → Add Local** 中选择本目录，给应用 Target 添加 `QSDeviceInfo` 产品。远程安装地址为 `https://github.com/FallPine-iOS/QSDeviceInfo-SPM.git`。从 1.0.1 起支持五个平台，从 1.0.3 起 `getUserId()` 统一返回 UUID 格式。

## 调用示例

```swift
import QSDeviceInfo

@MainActor
func loadDeviceInfo() async {
    let version = QSDeviceInfo.getAppVersion()
    let build = QSDeviceInfo.getBuildNumber()
    let name = QSDeviceInfo.getAppName()
    let size = QSDeviceInfo.getScreenInfo()
    print("\(name) \(version) (\(build)) \(size)")

    guard let userId = await QSDeviceInfo.getUserId() else {
        // 本次没有可用的持久化标识，可以稍后重试。
        return
    }
    // 在这里使用 userId，避免将设备标识写入日志。
    _ = userId
}
```

## 接口

以下均为 `QSDeviceInfo` 的静态方法。标有 `@MainActor` 的方法在主线程隔离的上下文中可同步使用，从其他并发上下文调用时需要 `await`。

| 方法 | 返回类型 | 说明 |
| --- | --- | --- |
| `getUserId()` | `async -> String?` | 当前 App 的设备标识，成功时返回 36 个字符的 UUID 字符串 |
| `getIDFV()` | `String?` | `@MainActor`，除 macOS 外提供系统原始 IDFV，暂不可用时返回 nil |
| `isPad()` | `Bool` | `@MainActor`，仅 iOS，按设备的界面类型判断是否为 iPad |
| `getDeviceModel()` | `String` | 硬件型号，例如 `iPhone16,2`，读取失败返回 `unknown` |
| `getDeviceOSVersion()` | `String` | `@MainActor`，系统名称与版本，例如 `iOS 18.0` |
| `getDeviceType()` | `String` | 返回 `ios`、`watchos`、`macos`、`tvos` 或 `visionos` |
| `getScreenInfo()` | `String` | `@MainActor`，宽高分别四舍五入，例如 `390x844`，无可用尺寸时返回空字符串 |
| `getScreenSize()` | `CGSize` | `@MainActor`，窗口逻辑尺寸，单位 pt，无可用窗口时返回 `.zero` |
| `getAppVersion()` | `String` | `CFBundleShortVersionString`，例如 `1.0.0` |
| `getBuildNumber()` | `String` | `CFBundleVersion`，例如 `100` |
| `getBundleId()` | `String` | 宿主应用 Bundle ID，例如 `com.example.app` |
| `getAppName()` | `String` | 优先使用本地化的 `CFBundleDisplayName`，缺失时读取 `CFBundleName` |

应用信息缺失时返回空字符串。尺寸接口仅供主应用使用，建议在窗口显示后调用。watchOS 返回手表屏幕尺寸，macOS 返回键窗口或主窗口的内容尺寸。其余平台优先读取活跃前台场景的主窗口，其次读取非活跃前台场景的主窗口。iPad 分屏、旋转后重新调用可获得当前窗口尺寸。若多个场景同时活跃，返回其中一个主窗口的尺寸。

## 标识与存储

- 同一设备上的同一 Vendor 可能有多个 App 共用[原始 IDFV](https://developer.apple.com/documentation/uikit/uidevice/identifierforvendor)。`getUserId()` 首次生成时将宿主 Bundle ID、英文冒号和 IDFV 的 `uuidString` 依次拼接，按 UTF-8 编码计算 SHA-256。相同的 IDFV 配合不同 Bundle ID 会生成不同标识。
- Keychain 仍保存完整的 64 位小写十六进制哈希。新旧记录均取哈希的前 128 位，按 [RFC 9562 附录 B.2](https://www.rfc-editor.org/rfc/rfc9562.html#appendix-B.2) 设置版本和变体位，返回大写 UUIDv8。同一条记录始终得到同一个 UUID，无需改写已保存的哈希。
- 无登录场景下，同一设备上的同一 App 优先复用已有记录，即使系统 IDFV 发生变化。若记录丢失，只有原先使用 IDFV 生成且 Bundle ID 和 IDFV 均未改变时，才可重新算出相同的 UUID。不同设备产生相同 UUID 的概率极低，无法保证绝对唯一。
- **升级影响** 如果服务端使用旧哈希匹配用户，切换后可能把同一设备识别为新用户。需要关联历史数据时，可在服务端按上述规则建立旧哈希与 UUID 的映射。
- macOS 没有 IDFV。如果运行于 macOS 或其他平台的 IDFV 为 nil，本次用随机 UUID 代替 IDFV 参与计算。写入成功后沿用此结果，即使 IDFV 恢复也不替换。该标识只用于区分 App 中的设备，不能用来验证登录身份。
- 同一进程的并发请求共享首次读取或生成任务。内存未命中时在后台读取 Keychain，仅当记录不存在时尝试新增。若其他进程已先写入，则重新读取已保存的值。缺少 Bundle ID、记录损坏或读写失败时返回 nil，不覆盖已有记录，不缓存失败结果。
- Keychain 使用宿主 Bundle ID 作为 service，account 为 `QSDeviceInfo.userId.v1`。默认不读取或迁移 Flutter 的 `_deviceIdKey`。存储使用 `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`，关闭 iCloud 钥匙串同步，不随备份迁移到其他设备。卸载重装后无法保证标识不变。
- 普通应用默认使用自己的私有 Keychain 组。若宿主启用了 Keychain Sharing，请将应用私有组 `$(AppIdentifierPrefix)$(PRODUCT_BUNDLE_IDENTIFIER)` 放在 [Keychain Access Groups](https://developer.apple.com/documentation/security/ksecattraccessgroup) 首位，避免新增记录进入共享组。

## iOS 旧用户兼容（1.0.2）

默认关闭。使用原 FlutterSecureStorage 默认私有组、service `flutter_secure_storage_service`、键 `_deviceIdKey` 存储 IDFV 或 UUID 的应用可启用。把 `$(AppIdentifierPrefix)` 作为字符串写入宿主 Info.plist（下例键名为 AppIdentifierPrefix）。保证签名前缀及原访问组不变。

```swift
func prepareIdentity(isUpgrade: Bool) async -> Bool {
    guard let prefix = Bundle.main.object(forInfoDictionaryKey: "AppIdentifierPrefix") as? String else { return false }
    return await QSDeviceInfo.enableFlutterCompatibility(appIdentifierPrefix: prefix, requireExisting: isUpgrade)
}
```

宿主在首次获取 ID、启动统计或注册插件前只调用一次，配置返回 false 时不要继续初始化依赖身份的服务。旧身份优先于新格式记录，只读，原样返回 UUID 字符串，保留大小写。锁屏读失败或内容异常时 getUserId 返回 nil，可稍后重试。requireExisting 为 true 时，旧记录不存在也会返回 nil，不回退或生成新身份。由宿主在升级前判断是否要求旧记录。确认新安装时传 false，缺少旧记录才走默认逻辑。

## 验证

在本目录执行 `swift test`，使用内存存储验证标识计算、并发、故障重试和写入冲突。执行以下命令验证 iOS 免签名 Release 编译。

```bash
xcodebuild -scheme QSDeviceInfo -configuration Release \
  -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```

真实 IDFV、Keychain 权限、窗口切换与重装行为需要在各平台已签名的应用中验证。

本插件使用 [MIT 许可证](LICENSE)。
