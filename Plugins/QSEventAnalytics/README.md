# QSEventAnalytics

原生 Swift 事件埋点库。普通埋点使用 `addEvent`，API 和 Firebase 可单独启用，也可同时启用。1.0.3 新增 `addReliableEvent`、分组顺序上报和 API 回执查询。1.0.4 新增 API 打点结果日志，支持按事件编码和名称排查失败原因。

## 从 1.0.4 升级到 1.0.5

**1.0.5 包含不兼容的接口变更。** 使用公共参数回调的项目请先迁移，暂未迁移时可将依赖固定在 1.0.4。

- 移除 `CommonParameters`、`setCommonParameters(provider:)` 和初始化时的 `commonParameters` 参数。改用 `try await QSEventAnalytics.initialize(category:)`，业务参数在提交时通过 `extra` 传入。
- API 和 Firebase 对缺失的 `app_version` 自动补齐。Firebase 会收到符合规则的扩展参数，不包含 `event_id`。升级前请核对授权范围并在业务层完成脱敏。
- 页面进出使用原始页面编码。导航自动生成的离开事件只发往 API，时间戳比进入事件早 1 毫秒。显式离开仍按启用的渠道派发。依赖原页面前缀的报表需要同步调整。
- 新增 `.appOut` 和 `.error`。请核对事件类型表中的中文名称、后台类型码及宿主的枚举分支。

## 从 1.0.1 及更早版本升级到 1.0.2

**1.0.2 包含不兼容的接口变更。** 尚未迁移调用方的项目可先将版本固定在 1.0.1。

初始化已改为 `async throws`，调用方使用 `try await`。数据库版本 2 保留版本 1 的有效缓存并增加清理版本字段。无版本号的旧库只在首次升级时清空。首次遇到旧版清理标记文件时，先将未完成的清理要求迁入 UserDefaults，确认写入后移除旧文件。请同步迁移页面接口并移除事件提交的成功、失败回调，业务流程不要依赖打点结果。

## 接入

在 Xcode 的 **File → Add Package Dependencies → Add Local** 选择 `Plugins/QSEventAnalytics`，给 App target 添加同名产品。在 QSSwiftPlugins 中会使用相邻的 QSDeviceInfo 源码。远程接入时，在 Xcode 添加 `https://github.com/FallPine-iOS/QSEventAnalytics-SPM.git`，选择 1.0.5。当前包要求 QSDeviceInfo-SPM 1.0.3 及以上兼容版本。用户标识和单次事件标识分别存放，不能互换。

| 平台 | 清单最低版本 | 支持模式 |
| --- | --- | --- |
| iOS | 15 | api、firebase、all |
| watchOS | 8 | api、all（仅 API） |
| macOS | 12 | api、firebase、all |
| tvOS | 15 | api、firebase、all |
| visionOS | 1 | api、all（仅 API） |

清单使用 Swift tools 5.9，构建请使用满足依赖要求的 Xcode。当前解析的 Firebase 12.19.3 使用 Swift tools 6.1。Xcode 27.2 与当前 Alamofire 清单在 watchOS 上从 9 开始支持。支持 Firebase 的平台即使选择纯 API 模式也会链接相关依赖。macOS 沙盒 App 需要允许出站网络连接。

## 初始化

在主执行器上异步调用。以下 14 个字段名需要按服务端约定全部填写，不允许空白或重复。用户标识、系统和应用版本由 QSDeviceInfo 获取。

```swift
import QSEventAnalytics

@MainActor
func configureEvents(launchTime: Int64) async throws {
    let names = QSApiParameterNameModel(
        sessionId: "sessionId", uuid: "uuid", eventCode: "eventCode", eventName: "eventName",
        eventType: "eventType", eventTime: "eventTime", userIp: "userIp", countryCode: "countryCode",
        cityCode: "cityCode", systemVersion: "systemVersion", appVersion: "appVersion",
        attrPage: "attrPage", eventContent: "eventContent", env: "env"
    )
    let config = QSApiConfig(
        api: "https://example.com/event/report",
        parameterNameModel: names,
        ignoreFailedEventCodes: ["start_ad_loading"]
    )
    try await QSEventAnalytics.initialize(category: .all(apiConfig: config))
    QSEventAnalytics.addEvent(
        code: "app_launch", name: "App冷启动", type: .appLaunch, timestamp: launchTime
    )
}
```

在获得采集授权后才调用事件和页面接口，包括初始化前的调用。宿主管理 Firebase 的自动采集与授权，插件不推断授权状态。仅 API 使用 `.api(config: config)`。仅 Firebase 使用 `.firebase`，在 watchOS 和 visionOS 上编译期不可用。Firebase 复用默认 App，未初始化时读取主工程的 GoogleService-Info.plist。使用 FirebaseAnalyticsCore，不引入广告 ID 采集产品。

- `launchTime` 传实际冷启动的毫秒时间戳。把初始化放进独立任务，首屏无需等待。成功返回时，必要清理已完成，至少一个目标能立即接收事件。无需等待网络请求、历史补报、Firebase 接收或其他渠道重试。全局清理未完成或所有所需渠道清理均失败时抛出 `.cleanupFailed`。配置被后续操作取代时可能抛出 `.configurationSuperseded`。
- API 和 Firebase 各自判断是否可用。混合模式中一个渠道配置错误不影响另一个渠道。没有就绪渠道时初始化抛错。配置缺失、内容错误、平台不支持时不为该渠道新增暂存，下次显式初始化或重启再判断。
- 初次配置前提交的普通事件先异步写入 SQLite。初始化后按原顺序派发。API 初始化仅校验本地配置，Firebase 配置文件暂不可读等临时或未知异常会在 5、10、30、60、120 秒后重试。耗尽次数后保留待发记录。显式初始化会取消旧的初始化重试任务。
- 每次进程首次使用时自动生成 `sessionId`。调用 `QSEventAnalytics.updateSessionId()` 更新会话，读取 `QSEventAnalytics.sessionId` 获取当前值。前后台切换和重复初始化不更新会话。跨会话任务使用结果发生时的会话，补报保持原会话。

## 停止采集

用户撤销授权时在主线程调用 `QSEventAnalytics.stop()`。插件立即拒绝新打点，清空页面及计时，作废旧渠道版本，后台停止网络监听、定时器和重试任务，清理 SQLite 并尽可能取消在途请求。已送达的请求或已经提交给 SDK 的事件无法撤回。宿主负责保存授权选择并管理 SDK 自身的采集。重新获得授权后显式初始化即可。停止和重新初始化不会重置本进程的启动防重标记。

清理标记保存在独立于 SQLite 的 UserDefaults，只含版本信息，不含事件及用户数据。全局授权清理优先。停止时先登记全局标记，后台清库，成功后才移除对应标记。标记写入异常或全局清理未完成时禁止采集和直发。下次启动先恢复未完成的清理。宿主仍须持久化授权选择，全部存储不可写时不能保证撤销状态跨进程保存。

## 提交事件

```swift
QSEventAnalytics.addEvent(
    code: "click_subscribe_btn",
    name: "订阅按钮",
    type: .click,
    belongPage: "onboarding_sub",
    extra: ["product_id": "year_vip", "price": 29.99, "is_blocked": false]
)
```

- 业务层传完整事件编码和中文对象名。编码以英文小写字母开头，仅使用英文小写字母、数字、下划线，最长 40 个字符，超长不截断。所有模式的 `addEvent` 都必须传入 `code`、`name` 和 `type`，初始化前后同样校验。插件拼接中文前缀。未传 `belongPage` 时默认归属当前页，跨页面任务需显式传原页面。
- API 顶层保持 14 个字段。`uuid` 是 QSDeviceInfo 提供的用户标识。每次普通事件生成一个 UUID 作为数据库主键及 `eventContent` 中的 `event_id`，调用方同名值会被覆盖。所有事件（含未传 `extra` 时）若未显式传入 `app_version`，会自动补齐当前应用版本号（来自 `QSDeviceInfo.getAppVersion()`）；业务显式传入 `app_version` 时优先保留业务值。API 使用 POST JSON，只有 HTTP 200 且响应中数字 code 等于 0 才算成功。
- 扩展参数接受字符串、整数、浮点数、布尔值和字符串数组。动态变量可使用 `.string(text)`、`.integer(count)`、`.double(price)`、`.bool(isVIP)`、`.strings(ids)`。布尔值转换成 1 或 0，数组转换成 JSON 字符串。不要在业务层预转义。未知值省略。
- 可选业务参数逐字段校验，空白字段名、NaN 和正负无穷会被剔除并输出脱敏诊断。即使全部可选字段均无效，也会保留合法事件和页面进出计时。必填项错误仍拒绝事件。
- 时间戳使用 Int64 毫秒。无所属页时传空字符串。countryCode 和 cityCode 沿用后台的国家名称和城市名称约定。IP 查询失败时三项为空字符串。Debug 发送 dev，Release 发送 prd。
- Firebase 调用 `Analytics.logEvent(code, parameters: ...)`，将有效业务扩展参数及自动补齐的 `app_version` 一并透传（不含 `event_id`），布尔值转 `1`/`0`，字符串数组转 JSON 字符串，不符合 Firebase 参数键规范的字段会被过滤。纯 Firebase 使用相同的三个必填参数。保留名称和前缀会被该渠道跳过。SDK 自动采集信息由宿主管理。
- 普通事件同步提交，后台落库和派发。普通接口没有上报结果回调，通过脱敏日志定位问题。App 在冷启动时主动调用 `addEvent(code: "app_launch", name: "App冷启动", type: .appLaunch)`。`app_launch` 与 `.appLaunch` 必须双向匹配，错配或空名称不占用启动名额。每个进程仅接受第一次有效的启动类型提交，重试走原记录。弹窗、曝光、点击、手势、任务、交易结果等由 App 按真实业务事实去重。

| 事件类型 | 枚举 | 后台编码 | 中文名示例 |
|---|---|---|---|
| 启动 | appLaunch | in | App冷启动 |
| 退后台/退出 | appOut | out | App退后台 |
| 页面进入 | pageIn | in | 进入-【首页】 |
| 页面离开 | pageOut | out | 离开-【首页】 |
| 弹窗显示 | dialogShow | in | 显示-【删除确认】 |
| 弹窗关闭 | dialogClose | out | 关闭-【删除确认】 |
| 元素曝光 | expose | load | 元素曝光-订阅商品 |
| 点击 | click | click | 点击-订阅按钮 |
| 值改变 | valueChange | click | 值改变-分辨率 |
| 手势操作 | gesture | load | 手势操作-视频长按 |
| 任务开始 | taskStart | load | 任务开始-视频导出 |
| 任务成功 | taskSuccess | load | 任务成功-视频导出 |
| 任务失败 | taskFailure | load | 任务失败-视频导出 |
| 任务取消 | taskCancel | load | 任务取消-视频导出 |
| 状态改变 | stateChange | load | 状态-会员权益 |
| 错误 | error | error | 错误-网络超时 |

## 可靠业务事件（1.0.3）

在 `.api` 或 `.all` 初始化成功后使用。适合需要跨启动去重、等待业务服务器回执的事件。冷启动与页面进出仍使用原接口。数据库升级到版本 3，保留 1.0.2 已有的待发记录、请求体、渠道和重试时间。无版本号的旧库维持原处理方式。

```swift
import QSEventAnalytics

func submitCancellation(eventID: String, subscriptionKey: String, observedAtMs: Int64) async throws -> Bool {
    let receipt = try await QSEventAnalytics.addReliableEvent(
        code: "iap_cancel_auto_renew", name: "取消自动续订", type: .stateChange,
        eventID: eventID, sequenceKey: subscriptionKey, timestamp: observedAtMs,
        extra: ["eventID": .string(eventID)]
    )
    return receipt.status == .confirmed
}

func confirmed(eventID: String) async throws -> Bool {
    try await QSEventAnalytics.reliableEventStatus(eventID: eventID) == .confirmed
}
```

- 宿主应在首次提交前保存稳定的非空 `eventID`，重试和重启后沿用。同一 API 地址和事件 ID 只接受首份事件，重复提交返回已保存状态。省略 ID 时自动生成 UUID，可从返回的 `receipt.eventID` 读取。业务 ID 写入 `eventContent.event_id`，插件另用内部 UUID 标识数据库行。额外的 `eventID` 业务字段按服务端协议选传。
- `.pending` 表示已落库待确认。`.confirmed` 表示收到 HTTP 200 和数字业务码 0，且回执已经持久化。只有此状态可确认上游业务任务。`.rejected` 表示不可恢复错误，结束本次 API 发送并释放分组，宿主可据此排查。查询返回 `nil` 表示当前地址无记录。提交或查询抛错时保留上游任务。数据库不可用时可靠事件不会降级直发。
- 可在初始化前监听 `NotificationCenter.default` 的 `QSEventAnalytics.apiConfirmed`，通知的 `object` 为事件 ID 字符串。通知在回执写入后发布，宿主自行切换到所需执行器。通知不重放，收到通知、启动恢复或重复提交时可查询持久化状态。回执仅保留地址和 ID 的组合摘要及结果，停止采集时随全局清理删除。
- 同一 `sequenceKey` 只允许队首进入 API 发送批次，前一条退避期间不阻塞其他组和普通事件。按实际入队顺序处理，宿主应按业务发生顺序依次等待入队。分组标识仅在本地保存摘要，不上传。省略时不分组。可靠事件始终对可恢复错误执行退避重试，即使编码已列在普通事件的 `ignoreFailedEventCodes` 中。
- Firebase 按入队顺序独立派发。API 成功时无需等待 Firebase，临时未就绪的 Firebase 任务仍保留。Firebase 已提交后只重试未完成的 API。所有请求的渠道处理完成后清除事件正文。服务端仍应根据 `event_id` 去重，SDK 调用与本地写回之间若进程中断，Firebase 仍可能重放。

## 页面栈和 Tab

在导航成功、实际展示发生变化时通知一次。由宿主调用 `makePageInstanceId()` 为每个路由实例生成标识，并保存到实例销毁。重建视图、刷新、返回和 Tab 切换均沿用原标识。不同实例即使页面编码相同，也要使用不同标识。此标识仅供本地栈使用，不上传。页面接口传业务编码，如 `home`，最长 40 个字符，页面进出事件直接使用该原始编码，不再拼接 `page_in_` / `page_out_` 前缀。

```swift
let home = QSEventAnalytics.makePageInstanceId()
let works = QSEventAnalytics.makePageInstanceId()
let first = QSEventAnalytics.makePageInstanceId()
let second = QSEventAnalytics.makePageInstanceId()

QSEventAnalytics.switchTab(pageInstanceId: home, code: "home", name: "首页")
QSEventAnalytics.pageIn(pageInstanceId: first, code: "detail", name: "视频详情页",
                        extra: ["entry_source": "banner"])
QSEventAnalytics.pageIn(pageInstanceId: second, code: "detail", name: "视频详情页")
QSEventAnalytics.switchTab(pageInstanceId: works, code: "works", name: "作品")
QSEventAnalytics.switchTab(pageInstanceId: home, code: "home", name: "首页") // 恢复 second
QSEventAnalytics.pageBack(pageInstanceId: second) // 返回 first
QSEventAnalytics.pageBack(pageInstanceId: first, toPageInstanceId: home)
```

- 普通返回传离开实例，多级返回另传目标实例。插件忽略当前栈顶不匹配、目标无效和栈内重复通知。App 负责过滤同一实例前一次展示的旧回调，页面销毁时取消延迟通知，避免已销毁实例重新入栈。返回时只记录真实展示的目标页面。
- `replacePage(currentPageInstanceId:pageInstanceId:code:name:extra:)` 校验原栈顶和新实例。禁止重复入栈。替换同编码的不同实例时照常先离开再进入，分别计时。
- `switchTab(pageInstanceId:code:name:resetToRoot:extra:)` 传该 Tab 的根实例，默认恢复栈顶。根页独立登记，替换栈顶不覆盖登记。普通切换不允许改变根实例，标识不匹配时忽略并记录诊断，即使 `resetToRoot` 为 true 也一样。根页面重建后必须先用 `resetTab(code:newRootPageInstanceId:)` 登记新标识，再用新标识切换。仅重置原根页时省略第二个参数。隐藏 Tab 重置不曝光。重选当前 Tab 且展示未变时不重复曝光。
- `resetPages(pageInstanceId:code:name:extra:)` 清空全部栈和根页登记，建立新的页面栈。单独结束展示且没有下一页时使用 `pageOut(pageInstanceId:)`。经 `addEvent` 传入页面类型时同样必须提供 `pageInstanceId`，请勿重复通知。可读取 `currentPageCode`、`currentPageData`。预加载、手势取消、导航失败与弹窗覆盖不调用页面接口。
- 自动进出分别生成独立事件标识。导航切换自动生成的 `pageOut` 时间戳为新事件时间戳减 1 毫秒，且仅走 API 通道，不发 Firebase；宿主显式调用 `pageOut(pageInstanceId:)` 使用当次时间戳并按已启用渠道正常派发。直接来源写入 `source_page`，离开附带 `duration_ms`。页面按单调时钟计时，进入后台暂停，回前台继续。弹窗展示不暂停页面，弹窗自身计时由业务层处理。

Tab 根页面首次登记、切换及手动离开后的恢复一律使用 `switchTab()`，不要用 `pageIn()`。例如首页手动离开后重新展示，沿用原根实例。若根页面确已销毁，再执行下面的重建步骤。

```swift
QSEventAnalytics.pageOut(pageInstanceId: home)
QSEventAnalytics.switchTab(pageInstanceId: home, code: "home", name: "首页")

// 仅在根实例销毁并重建时执行
let newHome = QSEventAnalytics.makePageInstanceId()
QSEventAnalytics.resetTab(code: "home", newRootPageInstanceId: newHome)
QSEventAnalytics.switchTab(pageInstanceId: newHome, code: "home", name: "首页")
```

## 缓存与防重复

- API 首次上报、重试和兜底直发每次请求各记录一条结果日志。结果使用 `QSEventAnalytics` 标签，包含事件编码和带类型前缀的事件名称。成功使用 `info`，失败使用 `error` 并附上原因。输出遵循 `QSLog.isEnabled` 和 `QSLog.minimumLevel`，默认 Debug 开启、Release 关闭。请避免在事件名称中包含敏感信息。
- 每个事件共用一条 SQLite 记录。API 串行取批，网络恢复、定时器及回前台不会并发发送同一事件。Firebase 先提交 SDK，再清除对应待发状态。所有目标都处理完毕后才删除整行。
- 初始化及清理命令按调用顺序处理。配置过期会阻止发送，已确定的清理仍会执行。API 地址或字段映射变更会取消旧任务、清除旧 API 待发位，不迁移旧记录，不影响 Firebase。仅修改 `ignoreFailedEventCodes`、只切换 Firebase 或重复相同配置会保留原 API 待发记录。
- API、Firebase 各自登记清理版本，完成后分别移除该版本的标记。仅清除对应版本之前的历史记录。旧任务无法清掉较新的标记。局部清理失败只阻断对应渠道及其直发，标记保留并等待恢复，不影响其他可用渠道。
- 提交时固定事件标识、时间、会话、页面、来源、业务参数、目标及其配置版本。首次初始化前产生的事件等待绑定。API 首次构建请求时异步读取用户标识和 IP，完整请求体持久化后复用。各渠道独立检查配置版本。临时初始化失败和重试耗尽时保留待发状态。配置错误、平台不支持或主动关闭渠道时清除相应待发状态，不影响其余渠道。重新启用后不会恢复已清除记录。全部配置均不可用时清除未绑定暂存，停止新增无目标事件。
- 普通事件在数据库无法打开且没有对应清理限制时，已就绪渠道可直接发送。数据库恢复后继续正常缓存和补报。首次写库失败且确认未入库时，沿用原 `event_id` 向就绪渠道直接尝试一次。主键已存在或无法确认写入结果时不重复直发。API 兜底直发最多并发 3 个，超出上限直接放弃，任务完成释放名额，不排队、不重试。数据库故障和并发超限的重复提示限频，接口请求结果不受此限制。未就绪或直发失败可能丢失事件，Firebase 和正常缓存队列不受此上限影响。
- 已有请求体按原字段映射解析其 JSON 对象和 `eventContent` 中的 JSON 对象。SQLite 主键必须匹配记录 UUID。扩展参数及请求体中的 `event_id` 须与该 UUID 或可靠事件的业务 ID 一致。解码失败、字段缺失、格式非法或标识不一致时删除整条损坏记录，包括其他待发渠道，不重建请求或标识，不记录原始内容。没有生成过请求体的事件仍正常组装，已校验的请求体原样补发。整批损坏时继续读取后续批次。数据库查询或删除失败会暂停当轮处理。
- 仅取到期记录，首次使用入队时间，失败后使用下次重试时间。按可发送时间、入库顺序排序，每批最多 50 条。网络异常、HTTP 408、429、5xx、标识暂不可用、响应格式错误、业务 code 非零等继续重试。HTTP 400、401、403、404、422 和本地参数或编码错误结束该渠道处理。`ignoreFailedEventCodes` 中的普通事件首次 API 失败后不补报。
- 上报重试间隔从 5 秒翻倍至 30 分钟。无次数、容量、有效期上限，不区分业务优先级。超过 100 MiB 时每小时最多警告一次。长期失败的不同事件可能持续占用磁盘。系统挂起、离线时不保证准时派发。
- 业务层重复提交普通事件会产生新的事件标识。API 已落库但响应丢失时，需要服务端解析 `eventContent.event_id` 去重。Firebase 无接收回执，SDK 接收后至写回数据库前异常退出仍可能重放。落库前退出、存储故障、卸载或 tvOS 清理 Caches 可能丢失事件。
- SQLite 保存事件与请求数据，业务层须在提交前脱敏，勿传凭据、收据、输入原文等敏感信息。宿主应核对隐私清单、数据用途与用户授权。

## 验证

在包目录执行 `swift test` 和 `swift test -c release`。各平台可使用 `xcodebuild -scheme QSEventAnalytics -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build`，按需替换平台。真实 Firebase 事件、Keychain、网络切换和应用生命周期需在配置正确的宿主中验证。

[MIT 许可证](LICENSE)
