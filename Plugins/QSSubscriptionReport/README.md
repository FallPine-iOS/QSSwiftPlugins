# QSSubscriptionReport

将宿主已验证的订阅交易加密上报到指定业务接口，失败时自动补报。宿主决定哪些交易需要上报，负责购买、验签和权益管理。插件不监听 StoreKit，也不依赖内购或推送 SDK。

支持iOS 15、macOS 12、visionOS 1、watchOS 9、tvOS 15 及以上版本，使用 Swift Package Manager。包清单采用 Swift tools 5.9，QSNetRequest 需要 Swift 6.0 或更新的工具链。

## 安装与接入

在 Xcode 的 **File → Add Package Dependencies → Add Local** 选择本目录并添加同名产品。本地开发使用相邻的 QSAsaAttributionInfo，独立分发需要 QSAsaAttributionInfo 1.0.1 或更高版本。远程接入可通过 `https://github.com/FallPine-iOS/QSSubscriptionReport-SPM.git` 安装 1.0.3 或更高版本。SwiftPM 会解析 QSDeviceInfo、QSIpLocation、QSAsaAttributionInfo、QSJSONParser、QSAesEncrypt、QSNetRequest、QSSharedPreferences 和 QSLog。

1.0.3 新增仅用于本地去重的 `transactionId` 参数，保留原四参数接口。每次启动时先配置接口。配置成功自动恢复匹配的任务。宿主拿到交易后，调用第二个方法。

```swift
import QSSubscriptionReport

func configureSubscription(secretKey: String, iv: String, token: String) {
    QSSubscriptionReport.configure(
        apiUrl: "https://example.com/subscribe",
        apiParameterNameModel: .init(
            userId: "userId",
            fcmId: "fcmId",
            appVersion: "appVersion",
            deviceType: "deviceType",
            deviceModel: "deviceModel",
            deviceOSVersion: "deviceOsVersion",
            locale: "locale",
            timezone: "timezone",
            attributionToken: "attributionToken",
            originTransactionId: "originTransactionId",
            originalPurchaseDateMs: "originalPurchaseDateMs"
        ),
        aesSecretKey: secretKey,
        aesIv: iv,
        aesSctToken: token
    )
}

func reportSubscription(fcmId: String, currentID: String, originalID: String, purchaseTimeMs: Int64, locale: String) {
    QSSubscriptionReport.reportSubscriptionInfo(
        fcmId: fcmId,
        originTransactionId: originalID,
        originalPurchaseDateMs: purchaseTimeMs,
        locale: locale,
        transactionId: currentID
    )
}
```

- 每次自动续费要分别上报时，使用 `transaction.transactionIDString` 作为 `transactionId`。未传入、传 nil 或空白值时回退到 `originTransactionId`。当前订单 ID 不会加入请求体，原有 11 个字段不变。
- 使用 QSInAppPurchase 时，将 `transaction.originalTransactionIDString` 和 `transaction.originalPurchaseTimestampMs` 分别传给 `originTransactionId` 和 `originalPurchaseDateMs`。交易 ID 须有非空白字符，原始购买时间须为正的 Unix 毫秒数。推送 ID 和语言地区可传空字符串。
- 接口填写完整的 HTTP 或 HTTPS URL，生产环境建议使用 HTTPS。11 个业务字段名均须非空且互不重复。密钥 UTF-8 长度为 16、24 或 32 字节，IV 为 16 字节，`sct` 请求凭据须非空且不含换行。
- 两个方法按提交顺序异步执行，立即返回，无需回调。无效配置会清空当前配置，已有任务保留原配置。未配置或交易参数无效的调用会记录错误并停止，需由宿主修正后重新提交。

## 数据与协议

QSDeviceInfo 1.0.3 及以上兼容版本提供当前 App 的设备标识、版本、设备类型、型号和系统版本。新请求使用 UUID，升级前已生成的请求密文在补报时保留原标识。QSIpLocation 通过外部 IP 查询服务获取时区，查询失败使用空字符串。iOS、macOS 和 visionOS 通过 QSAsaAttributionInfo 获取 Apple Ads Token，最多等待 5 秒。超时或平台不支持时传空字符串。watchOS、tvOS 跳过查询并传空字符串。不会上传完整归因字典。

QSJSONParser 将 11 个字段序列化为 JSON，所有值均为字符串，包括原始购买时间。QSAesEncrypt 依照服务端协议使用 AES-CBC、PKCS#7 和标准 Base64。QSNetRequest 发送 JSON POST，正文为 `{"data":"<密文>"}`，请求头携带 `sct`。只有 HTTP 请求成功且响应 JSON 对象中的 `code` 为数字 0 才算成功，字符串 `"0"` 和布尔值 `false` 均按失败处理。

## 持久化与补报

1. 插件校验参数后，先通过 QSSharedPreferences 加密保存交易参数，再开始获取设备标识等信息。每笔记录按完整接口地址和本地去重 ID 的 SHA-256 摘要区分，不同地址独立去重。本地使用 CryptoKit 的 HKDF 派生存储密钥，使用带随机 nonce 的 AES-GCM 加密并校验记录。偏好设置中不保存明文业务参数、密钥、IV 或 `sct`。
2. 首次发送前，用正式请求密文替换准备阶段的记录。用户标识暂不可用或上报失败时，分别按 2、5、10、20、40、60 秒退避，此后每 60 秒重试。失败次数和下次重试时间随任务保存。已生成的请求重试时复用原密文。编码、加密或存储异常会停止本次处理并记录错误。
3. 配置成功后恢复未完成任务。接口地址、字段映射、密钥、IV 必须匹配，`sct` 使用恢复时提供的值。不匹配或损坏的记录保留。旧版待发任务在匹配配置下按原始交易 ID 的摘要迁移，已生成的密文直接复用。重复配置不会重复启动任务。不会迁移 Flutter 旧队列。
4. 同一地址下，同笔订单正在处理、等待重试或已成功时均忽略重复提交。服务器明确确认后，用成功标记原位替换待发密文。标记跨重启保留，清空本地偏好或卸载会丢失。旧版本已成功且未保存标记的交易无法追溯。服务端已收到请求但客户端未收到响应时可能重复提交，服务端应根据业务规则处理重复请求。

上报入口返回时表示请求已提交给异步队列。UserDefaults 由系统异步写盘，调用返回后立即终止进程仍有丢失风险。App 挂起或退出时不保证持续运行，下次配置可恢复已保存的任务。

## 隐私与验证

[隐私清单](Sources/QSSubscriptionReport/PrivacyInfo.xcprivacy) 按自有业务接口进行与用户关联的订阅分析、无跨公司跟踪的场景填写。接入方需核对实际数据用途、第三方服务与共享方式。插件通过 QSLog 记录处理状态，日志不包含业务参数和凭据。

在包目录执行以下命令。测试使用独立交易 ID、本机回环 HTTP 服务和重建管理器的方式验证队列恢复。真实设备标识、Apple Ads 和业务服务端需在宿主中联调。

```bash
swift test
xcodebuild -scheme QSSubscriptionReport -configuration Release \
  -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```

本插件采用 [MIT 许可证](LICENSE)。
