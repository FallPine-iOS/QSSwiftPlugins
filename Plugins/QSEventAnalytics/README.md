# QSEventAnalytics

原生 Swift 事件埋点库，提供一个 SPM 产品和统一的 `addEvent` 入口。API 和 Firebase 可单独启用，也可同时启用。首版为 1.0.0，不迁移旧版数据库。

## 接入

在 Xcode 的 **File → Add Package Dependencies → Add Local** 选择 `Plugins/QSEventAnalytics`，给 App target 添加同名产品。在 QSSwiftPlugins 中会使用相邻的 QSDeviceInfo 源码。远程接入时，在 Xcode 添加 `https://github.com/FallPine-iOS/QSEventAnalytics-SPM.git`，选择 1.0.1 或更高版本。当前包要求 QSDeviceInfo-SPM 1.0.3 及以上兼容版本。新生成的 API 请求使用 UUID，升级前已缓存的完整请求体在补发时保留原标识。

| 平台 | 清单最低版本 | 支持模式 |
| --- | --- | --- |
| iOS | 15 | api、firebase、all |
| watchOS | 8 | api、all（仅 API） |
| macOS | 12 | api、firebase、all |
| tvOS | 15 | api、firebase、all |
| visionOS | 1 | api、all（仅 API） |

清单使用 Swift tools 5.9，构建请使用满足依赖要求的 Xcode。当前解析的 Firebase 12.19.3 使用 Swift tools 6.1。Xcode 27.2 与当前 Alamofire 清单在 watchOS 上从 9 开始支持。支持 Firebase 的平台即使选择纯 API 模式也会链接相关依赖。macOS 沙盒 App 需要允许出站网络连接。

## 初始化

在主线程调用。以下 14 个字段名需要按服务端约定全部填写，不允许空白或重复。用户标识、系统和应用版本由 QSDeviceInfo 获取。

```swift
import QSEventAnalytics

@MainActor
func configureEvents() throws {
    let names = QSApiParameterNameModel(
        sessionId: "sessionId", uuid: "uuid", eventCode: "eventCode", eventName: "eventName",
        eventType: "eventType", eventTime: "eventTime", userIp: "userIp", countryCode: "countryCode",
        cityCode: "cityCode", systemVersion: "systemVersion", appVersion: "appVersion",
        attrPage: "attrPage", eventContent: "eventContent", env: "env"
    )
    let config = QSApiConfig(
        api: "https://example.com/event/report",
        parameterNameModel: names,
        ignoreFailedEventCodes: ["ad_loading"]
    )
    try QSEventAnalytics.initialize(category: .all(apiConfig: config))
}
```

仅 API 使用 `.api(config: config)`。仅 Firebase 使用 `.firebase`，在 watchOS 和 visionOS 上编译期不可用。Firebase 复用默认 App，未初始化时读取主工程的 GoogleService-Info.plist。文件缺失或校验失败时，纯 Firebase 模式抛错，all 模式降级为 API。插件使用 FirebaseAnalyticsCore，不引入广告 ID 采集产品。模式只决定插件如何分发事件，宿主负责管理 Firebase SDK 的自动采集与授权。

重复初始化保留 Session。已提交的事件继续使用原配置。切换为纯 Firebase 会暂停历史 API 补发，重启 API 后恢复。初始化失败不会覆盖当前有效配置。

## 提交事件

```swift
QSEventAnalytics.addEvent(
    code: "subscription_click",
    name: "订阅按钮",
    type: .click,
    belongPage: "home",
    extra: ["productId": "year_vip", "price": 29.99, "count": 1],
    onSuccess: {
        // 首次 API 上报成功
    },
    onError: { error, event in
        // 首次 API 失败，可根据 error 和原始事件处理业务状态
    }
)
```

同步提交，后台处理。API 的首次结果在主线程最多回调一次。补发及 Firebase 均不回调。纯 Firebase 可只传 `code` 和可选的 `extra`。动态变量使用 `.string(text)`、`.integer(count)` 或 `.double(price)`。

- Firebase 使用原始 code 和 extra。事件名由字母开头，最长 40 个字符，仅含字母、数字和下划线，不能使用保留名或保留前缀。最多 25 个参数，字符串按标准属性限制为 100 字符。
- API 要求非空 code、name 和 type。时间戳使用 Int64 毫秒。extra 序列化为 JSON 字符串，缺失时传 JSON null。无页面时传空字符串。countryCode 和 cityCode 沿用后台的国家名称和城市名称约定。IP 查询失败时三项均为空字符串。Debug 发送 dev，Release 发送 prd。
- 未初始化、API 必需参数缺失或 Firebase 参数非法时 Debug 触发断言。Release 忽略未初始化的事件，非法 API 参数触发失败回调且不入库，非法 Firebase 事件跳过该通道。合法的另一通道照常处理。
- API 使用 QSNetRequest 发送 POST JSON。只有 HTTP 200 且响应中数字 code 等于 0 才算成功。请保证服务端遵循该约定。

| 事件类型 | 后台编码 | 名称示例 |
| --- | --- | --- |
| appIn / appOut | in / out | 原名称 |
| pageIn / pageOut | in / out | 进入-【首页】 / 离开-【首页】 |
| click / valueChange | click | 点击-保存 / 值改变-字号 |
| load / state | load | 加载-广告 / 状态-成功 |
| show / close | in / out | 显示-【提示】 / 关闭-【提示】 |
| error | error | 错误-请求 |

## 页面与会话

```swift
QSEventAnalytics.addEvent(code: "home", name: "首页", type: .pageIn, belongPage: "home")
let home = QSEventAnalytics.currentPageData
QSEventAnalytics.addEvent(code: "settings", name: "设置", type: .pageIn, belongPage: "settings")
QSEventAnalytics.returnToPage(home)
```

API 只维护一个当前页面，业务层负责路由与生命周期埋点。新页面的 pageIn 会先为上一页生成仅发往 API 的 pageOut，复用原 extra，时间为新事件前 1 毫秒。手动 pageOut 仅清空编码匹配的当前页面。可读取 currentPageCode 和 currentPageData。网络到达顺序可能与事件时间不同。

每次进程启动首次使用时生成 sessionId。调用 `QSEventAnalytics.updateSessionId()` 手动更新。前后台切换不会重置会话。

## 缓存与重试

- 普通 API 事件先存 SQLite 快照，再取用户标识和 IP，组装完整请求体后保存以供重试。接口、字段名、事件时间、Session、版本与环境沿用原快照。用户标识暂不可用时立即回调失败，后续尝试补齐。数据库写入失败仍尝试联网，无法保证失败后补发。
- ignoreFailedEventCodes 默认为空集合。忽略列表内的事件不入库、不补发，取不到用户标识时直接失败。
- 初始化、网络恢复、进入前台或计时器到期会检查可补发事件。每页最多 50 条，串行补发，间隔由 5 秒逐次翻倍，封顶 30 分钟。系统挂起或离线时不保证准时执行。
- 不主动限制记录数量、保存时间和重试次数。成功后删除。超过 100 MiB 时使用 QSLog 输出警告，每小时最多一次。长期失败会持续占用磁盘。tvOS 的 Caches 目录可能被系统清理。卸载、存储故障、异步提交后进程在落库前终止也可能导致事件丢失。
- 每条记录使用本地 UUID，服务端只收到原有 14 个字段。如果服务端已经保存但客户端未收到成功响应，补发可能导致重复统计。
- SQLite 文件包含事件与请求数据。请勿在 extra 中放入凭据或敏感信息。宿主应核对隐私清单、数据用途与用户授权。调试日志不输出原始请求、用户标识、IP 或完整扩展参数。Release 遵循 QSLog 全局开关，默认关闭，开启后仅记录错误及容量警告。

## 验证

在包目录执行 `swift test` 和 `swift test -c release`。各平台可使用 `xcodebuild -scheme QSEventAnalytics -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build`，按需替换平台。真实 Firebase 事件、Keychain、网络切换和应用生命周期需在配置正确的宿主中验证。

[MIT 许可证](LICENSE)
