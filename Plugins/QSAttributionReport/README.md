# QSAttributionReport

在 iOS、macOS 和 visionOS 应用中获取 Apple Ads（ASA）归因 Token，连同其他 13 个业务字段加密上报到宿主指定的业务接口。仅支持 Swift Package Manager，支持 iOS 15、macOS 12、visionOS 1 及以上版本。包清单使用 Swift tools 5.9，QSNetRequest 需要 Swift 6.0 或更新的工具链。

## 安装

在 Xcode 的 **File → Add Package Dependencies → Add Local** 选择本目录，给应用 Target 添加同名产品。本地开发使用相邻的 QSAsaAttributionInfo，独立分发需要 QSAsaAttributionInfo 1.0.1 或更高版本。远程接入可使用 `https://github.com/FallPine-iOS/QSAttributionReport-SPM.git` 安装 1.0.4 或更高版本。

SPM 会解析 QSAsaAttributionInfo、QSDeviceInfo、QSIpLocation、QSJSONParser、QSAesEncrypt、QSNetRequest 和 QSLog，业务代码只需导入 QSAttributionReport。

## 接入

每次启动先配置接口，再由宿主调用上报。示例中的密钥、IV 和请求凭据由宿主按服务端协议提供。

从 1.0.2 或更早版本升级时，请从字段名配置中删除 `attribution` 参数，保留 `attributionToken`。如果旧代码调用 `reportAttributionInfo` 时传入了 `userId`，还需移除该调用参数，保留字段名映射中的 `userId`。

```swift
import QSAttributionReport

func configureAttribution(secretKey: String, iv: String, token: String) {
    QSAttributionReport.configure(
        apiUrl: "https://example.com/attribution",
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

func reportAttribution(fcmId: String, locale: String, pushState: Bool) {
    QSAttributionReport.reportAttributionInfo(
        fcmId: fcmId, locale: locale, pushState: pushState
    )
}
```

两个方法均立即返回，无需等待或传回调。顺序调用时按提交顺序处理。未配置时调用上报只记录错误，配置成功后需要重新调用上报。日志通过 QSLog 输出，不记录用户 ID、凭据、归因内容或请求体。

- `apiUrl` 填写完整接口地址，生产环境建议使用 HTTPS。`aesSecretKey` 的 UTF-8 长度为 16、24 或 32 字节，`aesIv` 为 16 字节。`aesSctToken` 用于请求头 `sct`，不能包含换行。
- `QSAttributionReportApiParameterNameModel` 的 14 个字符串全部必填、非空且互不重复。示例中的 `devicePlatform` 沿用 Flutter 旧接口字段名。映射只影响加密前的业务键名。
- 插件通过 QSDeviceInfo 1.0.3 及以上兼容版本的 `getUserId()` 获取设备标识。若原标识从 64 位哈希变为 UUID，插件会按新标识重新上报一次。暂不可用时依次等待 2、5、10、20、40、60 秒，此后每 60 秒重试，直到获取成功。`fcmId` 和 `locale` 可以传空字符串，`pushState` 使用布尔值。插件不主动请求推送权限。
- 重新配置只影响新任务。配置校验失败会清空当前配置，避免新用户数据发往旧接口。已有任务继续使用首次调用时的参数、字段名和凭据。

## 数据和协议

QSDeviceInfo 提供 App 版本、设备类型、硬件型号和系统版本。QSIpLocation 根据出口 IP 查询国家、省市、时区和 IP 地址，缺失值使用空字符串。该依赖会访问外部 IP 查询服务，并可缓存结果 24 小时。

插件仅调用 `QSAsaAttributionInfo.getAttributionToken()` 获取归因 Token，通过 `attributionToken` 字段上报，供业务服务器查询归因。客户端不查询或上传 Apple 原始归因字典。系统明确返回 `platformNotSupported` 时停止本次上报，不记录成功。其他获取错误由该依赖持续重试。

QSJSONParser 将参数序列化成 UTF-8 JSON，QSAesEncrypt 按 AES-CBC、PKCS#7 和标准 Base64 编码。QSNetRequest 发送 JSON POST 请求，正文为 `{"data":"<密文>"}`，请求头包含 `sct`。仅 HTTP 成功并且响应 JSON 对象中的 `code` 为数字 0 时记录成功。字符串 `"0"` 和布尔值 `false` 均按失败处理。

## 去重与补报

- 正在等待设备标识时只保留首次提交。获取标识后，按标识对归因、上传和重试任务去重。切换登录账号不会改变同一 App 的设备标识。
- 成功标记保存在当前 App 的 UserDefaults 中，键名使用用户 ID 的 SHA-256 摘要。更换接口、更新配置或重启 App 后仍按设备用户标识去重。若旧版传入的 ID 与当前设备标识相同，继续沿用成功标记。若两者不同，会为新标识上报一次。没有公开的查询和重置接口。Flutter 旧版的全局成功标记无法区分用户，因此不读取它。
- 请求异常或服务端失败后，依次等待 2、5、10、20、40、60 秒，此后每 60 秒用同一份密文重试。JSON 编码和 AES 加密失败结束任务，可由业务重新发起。
- 失败任务仅保留在进程内存中，App 挂起时不保证继续执行。进程结束后不会自动恢复，下一次启动需重新配置并调用上报。若服务端已收到请求但响应丢失，仍可能重复提交，服务端可按用户做幂等处理。

## 隐私与验证

[隐私清单](Sources/QSAttributionReport/PrivacyInfo.xcprivacy) 按自有服务端进行与用户关联的归因分析、无跨公司跟踪的用途声明，并列出 UserDefaults 使用原因。接入方应核对实际服务端用途、数据共享和留存方式。参见 Apple 的[数据使用声明说明](https://developer.apple.com/documentation/bundleresources/describing-data-use-in-privacy-manifests)。

在本目录运行以下命令。测试通过隔离的 UserDefaults 和本机回环 HTTP 服务验证设备标识获取重试、去重、配置更新、字段映射、加密、请求协议与补报。真实 Apple 归因和业务接口联调需要在各平台宿主应用中完成。

```bash
swift test
xcodebuild -scheme QSAttributionReport -configuration Release \
  -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```

本插件采用 [MIT 许可证](LICENSE)。
