# QSUserRegister

按当前 App 的设备用户标识向业务接口注册。支持 iOS 15、macOS 12、visionOS 1、watchOS 9 和 tvOS 15 及以上版本。使用 Swift Package Manager，包清单为 Swift tools 5.9，QSNetRequest 需要 Swift 6.0 或更新的工具链。

## 接入

在 Xcode 中通过 **File → Add Package Dependencies → Add Local** 选择本目录，添加同名产品。主仓库内自动使用相邻的 QSAsaAttributionInfo。独立分发依赖 QSAsaAttributionInfo 1.0.1 或更高版本。远程接入可通过 `https://github.com/FallPine-iOS/QSUserRegister-SPM.git` 安装 1.0.1 或更高版本。

每次启动先配置，再由宿主传入推送 ID、语言和推送开关。两个方法按提交顺序异步处理，调用后立即返回。宿主无需传入用户 ID、存储键或 ASA Token。

```swift
import QSUserRegister

func configureRegistration(secretKey: String, iv: String, token: String) {
    QSUserRegister.configure(
        apiUrl: "https://example.com/register",
        apiParameterNameModel: .init(
            userId: "userId",
            fcmId: "fcmId",
            appVersion: "appVersion",
            deviceType: "deviceType",
            deviceModel: "devicePlatform",
            deviceOSVersion: "deviceOSVersion",
            timezone: "timezone",
            locale: "locale",
            ipCountry: "ipCountry",
            ipState: "ipState",
            ipCity: "ipCity",
            ipAddress: "ipAddress",
            pushState: "pushState",
            attributionToken: "attributionToken"
        ),
        aesSecretKey: secretKey,
        aesIv: iv,
        aesSctToken: token
    )
}

func registerDevice(fcmId: String, locale: String, pushState: Bool) {
    QSUserRegister.register(fcmId: fcmId, locale: locale, pushState: pushState)
}
```

- 接口填写完整的 HTTP 或 HTTPS 地址，生产环境建议使用 HTTPS。14 个字段名均须非空且互不重复。密钥的 UTF-8 长度为 16、24 或 32 字节，IV 为 16 字节。`sct` 须非空且不含换行。
- 配置无效时清空当前配置，未配置的注册请求只记录错误。请修正配置后再次注册。进行中的任务保留首次提交时的配置和参数。
- `fcmId` 和 `locale` 允许为空，`pushState` 为布尔值。插件不依赖 Firebase，不申请推送权限。若服务端需要最新的推送 ID，宿主需另行同步，首次注册成功后不会自动更新。

## 上报数据和协议

QSDeviceInfo 1.0.3 及以上兼容版本提供设备标识、应用版本、平台、型号和系统版本。若原标识从 64 位哈希变为 UUID，插件会按新标识重新注册一次。QSIpLocation 通过外部服务查询出口 IP、国家、省州、城市和时区，缓存可用时优先读取。最多等待 10 秒，缺失字段使用空字符串。超时后共享查询可能继续，迟到结果不影响本次注册。

iOS、macOS 和 visionOS 并行尝试获取 Apple Ads Token，最多等待 5 秒。超时、未获取到 Token、系统不支持时均省略该字段。watchOS 和 tvOS 直接跳过。成功注册后不会补发 Token 或完整归因字典。

QSJSONParser 生成 JSON，QSAesEncrypt 按 Flutter 协议使用 AES-CBC、PKCS#7 和标准 Base64。QSNetRequest 通过 POST 发送 JSON 正文 `{"data":"<密文>"}`，请求头为 `sct`。单次请求整体期限为 30 秒。仅当 HTTP 200 且响应 JSON 对象中的 `code` 为数字 0 时成功，字符串 `"0"` 和布尔值 `false` 均视为失败。

## 去重与重试

- 等待用户标识期间忽略重复调用。取得标识后按用户去重，同一用户的注册或重试任务只保留首次参数。不同用户可独立处理。
- QSSharedPreferences 只保存成功标记，键名由 `QSUserRegister.success.` 和用户 ID 的 SHA-256 摘要组成。不读取 Flutter 旧标记。更换接口、语言或推送参数不会重置成功标记。
- 用户标识暂不可用和接口失败分别按 2、5、10、20、40、60 秒等待，此后每 60 秒重试。请求重试复用原密文。序列化或加密失败时结束任务。
- 失败任务仅保留在内存中，App 挂起时不保证执行。下次启动须重新配置并调用注册。服务端可能已经收到未返回响应的请求，建议按用户 ID 做幂等处理。

## 隐私与验证

[隐私清单](Sources/QSUserRegister/PrivacyInfo.xcprivacy) 按自有业务服务进行注册、使用广告数据做归因分析且无跨公司跟踪的场景填写。接入方需对照实际用途、第三方服务和数据共享方式核对。QSLog 仅记录执行状态和错误类别。

在包目录运行 `swift test` 进行离线测试，覆盖字段映射、Dart 加密样本、本机回环 HTTP 请求、超时、并发去重与重试。真实设备标识、Apple Ads 和业务接口需在宿主应用中联调。

本插件采用 [MIT 许可证](LICENSE)。
