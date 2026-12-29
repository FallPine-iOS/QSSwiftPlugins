# QSAdjust

iOS 15+ 的 Swift Package，封装 Adjust 5.8.0 和 Google ODM。使用 Xcode 16 或更新版本。通过 SPM 添加 https://github.com/FallPine-iOS/QSAdjust-SPM.git，从 1.0.0 开始，应用只链接 QSAdjust。

## 接入

先配置 QSDeviceInfo 的身份来源，在主线程调用初始化。示例字段名需要按服务端协议替换，所有 20 个名称必填且不得重复。业务端负责 ATT 授权和应用隐私披露。

```swift
import QSAdjust

@MainActor
func startAdjust(appToken: String, storeID: String, url: String,
                 key: String, iv: String, sct: String, previouslyReported: Bool) {
    let names = QSAdjustApiParameterNameModel(
        iosAppId: "iosAppId",
        packageName: "packageName",
        userId: "userId",
        adjustAdid: "adjustAdid",
        trackerToken: "trackerToken",
        trackerName: "trackerName",
        network: "network",
        campaign: "campaign",
        campaignId: "campaignId",
        adgroup: "adgroup",
        adgroupId: "adgroupId",
        creative: "creative",
        creativeId: "creativeId",
        clickLabel: "clickLabel",
        costType: "costType",
        costAmount: "costAmount",
        costCurrency: "costCurrency",
        platform: "platform",
        appVersion: "appVersion",
        rawData: "rawData"
    )
    let report = QSAdjustReportConfig(
        iosAppId: storeID, apiUrl: url, apiParameterNameModel: names,
        aesSecretKey: key, aesIv: iv, aesSctToken: sct
    )
    QSAdjust.initialize(config: .init(
        appToken: appToken, skipAsaCheck: false, reportConfig: report,
        hasReportedAttribution: previouslyReported
    ))
}
```

在对应业务动作发生时调用 `QSAdjust.trackEvent(eventToken: token)`。购买可传 `transactionID: transaction.id`，类型为 UInt64，用于 SDK 去重。提交事件给 SDK 不保证服务端计数。

## 行为

- 每个进程只启动一次。Debug 使用 Sandbox 和详细日志，Release 使用 Production 和静默日志。ATT 等待时间为 30 秒。调试日志可能包含标识符，请勿公开分享。
- 自动读取 QSDeviceInfo 用户 ID。设置 skipAsaCheck 为 true 可跳过 ASA 检查，否则 ASA 为 true 时清空缓存并停用本次启动的 Adjust。等待期间仅按顺序在内存缓存，进程退出即丢弃。
- 成功标记按用户保存。hasReportedAttribution 默认 false，可传入已确认的历史上报结果。任一成功标记只阻止业务归因上传。请勿在同一进程切换身份或重复配置不同应用。
- 归因采用 AES 加密，POST JSON 的 data 字段为密文，请求头为 sct。仅 HTTP 200 且 code 为数字 0 才保存成功标记。ID、ASA、归因暂不可用或网络请求失败时按 2、5、10、20、40、60 秒重试，之后每 60 秒重试。响应丢失时服务端应按用户幂等处理。
