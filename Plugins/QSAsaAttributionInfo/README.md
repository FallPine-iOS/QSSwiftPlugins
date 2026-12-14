# QSAsaAttributionInfo

在 iOS、macOS 和 visionOS 应用中获取 Apple Ads（ASA）归因 Token 或完整的归因字典。仅支持 Swift Package Manager，支持iOS 15、macOS 12、visionOS 1 及以上版本，Swift tools 5.9。使用 Foundation 和 AdServices，无第三方依赖。

## 安装

在 Xcode 的 **File → Add Package Dependencies → Add Local** 中选择本目录，给应用 Target 添加 `QSAsaAttributionInfo` 产品。远程接入可通过 `https://github.com/FallPine-iOS/QSAsaAttributionInfo-SPM.git` 安装 1.0.1 或更高版本。

## 获取归因信息

`getAttributionInfo()` 自动获取 Token，向 `https://api-adservices.apple.com/api/v1/` 发送 POST 请求，使用 `text/plain` 请求体传递 Token。无需提前调用 `getAttributionToken()`。

**两个接口在系统明确返回 `platformNotSupported` 时结束并返回 `nil`，其余失败持续重试。** 请单独启动任务，保留任务引用，在不再需要结果时调用 `cancel()`。避免让登录、注册或首屏展示等待归因结果。

```swift
import QSAsaAttributionInfo

let lookup = Task {
    guard let info = await QSAsaAttributionInfo.getAttributionInfo() else { return }
    if info["attribution"] as? Bool == true {
        // 已归因，可按需读取 info["campaignId"] 等字段。
    } else {
        // Apple 未返回匹配的归因记录。
    }
}

// 在页面关闭或业务流程结束时调用 lookup.cancel()
```

返回类型为 `[String: Any]?`，保留 Apple 返回的全部字段。HTTP 200 且 JSON 对象中的 `attribution` 为布尔值时结束查询。`false` 是正常结果，其他字段可能缺失。取消等待返回 `nil`。

## 仅获取 Token

如果业务服务器负责查询归因，可单独获取 `String?` 类型的 Token。插件不会将其上传到业务服务器，也不请求 ATT 授权或读取 IDFA。

```swift
import QSAsaAttributionInfo

func loadToken() async -> String? {
    await QSAsaAttributionInfo.getAttributionToken()
}
```

## 重试和取消

- Token 获取失败或为空、网络错误、HTTP 非 200、归因数据无效时，依次等待 5、10、20、40 秒，之后每次等待 60 秒。除平台不支持和调用方取消外，重试没有次数上限。
- 同一轮归因查询复用 Token。HTTP 400 表示 Token 无效，下次尝试重新获取。获取满 24 小时后也会更新。HTTP 404 在有效期内复用原 Token。[Apple 归因接口文档](https://developer.apple.com/documentation/adservices/aaattribution/attributiontoken%28%29) 说明了状态码和有效期。插件采用上述自定义重试策略。
- 两个接口分别管理任务。同一方法的并发调用共享进行中的请求和重试。取消一位调用方只结束其等待，最后一位取消时停止共享任务。已经进入系统同步接口的 Token 获取可能稍后才结束，返回值会被丢弃。
- 每轮结束后释放结果，后续调用重新获取。插件不持久化 Token 或归因数据，不提供后台保活。
- 仅 Debug 构建输出请求状态、失败原因、重试次数和等待秒数，不打印 Token 或归因内容。

## 验证

在本目录执行 `swift test` 运行离线测试。测试使用本地响应，不访问 Apple。真实 Token 和归因结果需在各平台真机上验证，编译通过不保证 Apple 一定提供 Token。

本插件使用 [MIT 许可证](LICENSE)。
