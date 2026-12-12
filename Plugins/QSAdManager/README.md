# QSAdManager

适用于 iOS 15+ 和 UIKit 的广告插件，支持开屏、插屏、激励和自适应 Banner。依赖范围为 Google Mobile Ads `13.1.0 ..< 14.0.0`、Google User Messaging Platform（UMP）`3.0.0 ..< 4.0.0`。包清单使用 Swift tools 5.9，Xcode 版本还需满足所选 SDK 的要求。

## 通过 Swift Package Manager 安装

在 Xcode 中选择 **File → Add Package Dependencies**，输入 `https://github.com/FallPine-iOS/QSAdManager-SPM.git`，选择已发布的版本，将 `QSAdManager` 添加到 App Target。首次发布前可通过 **Add Local** 选择包含本 README 的目录。在 Other Linker Flags 中保留 `$(inherited)` 并添加 `-ObjC`。

若宿主已引入原版 QSAdManager，请先移除旧依赖，避免同一模块重复链接。其他 Swift 包可以按如下方式引用，示例以发布 `1.0.0` 为前提。

```swift
// Package.dependencies
.package(url: "https://github.com/FallPine-iOS/QSAdManager-SPM.git", from: "1.0.0")

// Target.dependencies
.product(name: "QSAdManager", package: "QSAdManager-SPM")
```

## 宿主配置

在 Info.plist 填入自己的 AdMob 应用 ID。按 [Google iOS 接入说明](https://developers.google.com/admob/ios/quick-start) 配置 SKAdNetworkItems。需要请求 ATT 时添加符合实际用途的 NSUserTrackingUsageDescription。

```xml
<key>GADApplicationIdentifier</key>
<string>ca-app-pub-xxxxxxxxxxxxxxxx~yyyyyyyyyy</string>
<key>NSUserTrackingUsageDescription</key>
<string>用于提供更相关的广告。</string>
```

在应用启动时于主线程配置一次，首次配置生效。只需传入使用的广告位。Debug 以 Google 测试 ID 替换已配置的广告位，Release 使用传入值。自定义构建配置请检查插件目标的 DEBUG 编译条件。

```swift
import UIKit
import QSAdManager

@MainActor
func configureAds() {
    QSAdManager.configure(QSAdConfiguration(
        appOpenAdUnitID: "开屏广告位 ID",
        interstitialAdUnitID: "插屏广告位 ID",
        rewardedAdUnitID: "激励广告位 ID",
        bannerAdUnitID: "Banner 广告位 ID",
        maxInterstitialDisplays: nil,
        isUMPEnabled: true,
        isATTAuthorizationEnabled: false,
        isTaggedForUnderAgeOfConsent: false,
        debugConfiguration: QSAdDebugConfiguration(testDeviceIDs: []),
        appOpenAdTimeout: 10,
        rewardedAdTimeout: 10,
        isBannerAutoRetryEnabled: false,
        bannerRetryInterval: 30,
        maxBannerRetries: 3
    ))
}
```

`isTaggedForUnderAgeOfConsent` 默认关闭。请按用户实际情况设置。插件会在初始化广告 SDK 前配置广告请求的年龄标记，同时在启用 UMP 时向 UMP 传递相同的设置。

## 授权

首次加载或展示自动准备 SDK。建议在可见页面的 viewDidAppear 主动准备，避免首次展示等待授权。UMP 默认开启。ATT 默认由宿主处理，开启自动请求后由插件在 UMP 流程后请求。ATT 拒绝本身不会阻止广告加载。

```swift
// 在 UIViewController 的异步方法内调用
let result = await QSAdManager.prepare(from: self)
if let error = result.error { print(error.localizedDescription) }
print(result.canRequestAds, result.attStatus)
if QSAdManager.isPrivacyOptionsRequired {
    // 在设置页面显示隐私入口，用户点击时执行
    do { try await QSAdManager.requestPrivacyOptions(from: self) }
    catch { print(error.localizedDescription) }
}
```

UMP 刷新失败时按当前可用授权判断，后续请求可重试。通过 `QSAdManager.canRequestAds` 查询权限。关闭隐私选项后清理旧缓存，已挂载 Banner 重新请求。Debug 可在空闲时调用 `try QSAdManager.resetConsentInfo()` 重新验证授权。测试设备及模拟地区仅在 Debug 生效。

## 全屏广告

以下方法放在 UIViewController 中。预加载返回 `Result<Void, QSAdError>`。展示方法在提交展示或提前结束后返回，关闭、收益和奖励通过闭包通知。需要访问页面时弱引用页面。

```swift
private func handle(_ event: QSAdEvent) {
    switch event {
    case .paid(let revenue):
        print(revenue.adType, revenue.adUnitID, revenue.valueMicros,
              revenue.currencyCode, revenue.precision)
    case .failed(.timeout):
        print("等待本次展示超时，可继续页面流程")
    case .failed(let error):
        print(error.localizedDescription)
    case .dismissed, .canceled:
        print("展示流程结束")
    default:
        print(event)
    }
}

func preloadAds() async {
    await QSAdManager.loadAppOpenAd(from: self)
    await QSAdManager.loadInterstitialAd(from: self)
    await QSAdManager.loadRewardedAd(from: self)
}

func checkAvailability() {
    print(QSAdManager.isAppOpenAdReady,
          QSAdManager.isInterstitialAdReady,
          QSAdManager.isRewardedAdReady)
}

func showOpen() async {
    await QSAdManager.showAppOpenAd(from: self) { [weak self] in self?.handle($0) }
}

func leaveLaunchPage() {
    QSAdManager.cancelToShowAppOpenAd()
}

func showInterstitial() async {
    await QSAdManager.showInterstitialAd(from: self) { [weak self] in self?.handle($0) }
}

func showReward() async {
    await QSAdManager.showRewardedAd(from: self, onEvent: { [weak self] in
        self?.handle($0)
    }, onReward: { reward in
        // 在此处发放业务奖励，每次展示最多回调一次。
        print(reward.type, reward.amount)
    })
}
```

| 类型 | 无有效缓存 | 限制 |
| --- | --- | --- |
| 开屏 | 最多等待 `appOpenAdTimeout` 秒 | 缓存 4 小时，宿主决定触发时机，可取消等待 |
| 插屏 | 返回 notReady 并触发预加载 | 缓存 1 小时，按进程累计展示次数，nil 无限，0 禁用 |
| 激励 | 最多等待 `rewardedAdTimeout` 秒 | 缓存 1 小时，仅 onReward 发奖 |

- 三个就绪属性检查有效缓存、广告授权、插屏展示上限和全屏互斥状态。展示时仍会检查页面是否有效，失败返回 `invalidPresenter`。
- 两个等待时间独立设置，默认各 10 秒。仅计算本次展示等待广告加载的时间，排除 UMP、ATT 和 SDK 初始化。设为 0 时无缓存便立即超时，负值按 0 处理。预加载与已展示的广告不受该时限影响。
- 超时后立即释放展示权限，并回调 `.failed(.timeout)`。主动取消等待开屏时回调 `.canceled`。两种情况下，底层共享加载均可继续缓存，完成后不会自动弹出。
- 全屏展示从等待到关闭期间互斥，重复展示返回 `.busy`。展示期间仍可调用对应的预加载方法准备下一条。同类型请求合并，广告关闭或 SDK 展示失败后自动补充，已有缓存或加载任务时不会重复请求。

ready 表示 SDK 准备完成，loaded 表示本次有可用广告，showing 表示即将展示。曝光、点击、关闭分别对应 impression、clicked、dismissed。收益 paid 按 SDK 通知回调，valueMicros 为货币金额乘以 1,000,000，precision 为 SDK 精度枚举原始值。

## Banner

每个页面单独持有容器。约束宽度和位置，高度由 intrinsicContentSize 提供。加入窗口并获得有效宽度后自动请求，宽度改变时重新计算尺寸。

```swift
private lazy var banner = QSBannerAdView(
    rootViewController: self, position: .bottom, showsLoadingSkeleton: true
)

func installBanner() {
    banner.onEvent = { [weak self] in self?.handle($0) }
    banner.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(banner)
    let safe = view.safeAreaLayoutGuide
    NSLayoutConstraint.activate([
        banner.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
        banner.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
        banner.bottomAnchor.constraint(equalTo: safe.bottomAnchor)
    ])
}
```

普通 Banner 使用默认值 .standard。顶部或底部折叠请求使用 .top 或 .bottom，实际样式由 AdMob 决定。手动刷新调用 `banner.loadAd()`。

### 重试与占位

失败后移除加载骨架，保留广告高度。插件默认关闭自动重试。如广告位已经在 AdMob 后台配置自动刷新，建议保持关闭，避免重复请求。

将 `isBannerAutoRetryEnabled` 设为 `true` 可启用插件重试。默认每隔 `bannerRetryInterval` 秒（30 秒）重试一次，每轮最多 `maxBannerRetries` 次（3 次，不含首次请求）。间隔无效时采用 30 秒，次数设为 0 时不重试。

SDK 请求失败、页面暂不可用或忙碌时可安排重试。仅在授权允许、页面可见且处于前台时重新请求，不可见时延后检查。加载成功、离开窗口、宽度变化或手动刷新会取消旧的定时任务并重置次数。缺少配置或广告位 ID 时请修正配置。

## 从原版 QSAdManager 1.x 迁移

| 原版 1.x | QSAdManager-SPM |
| --- | --- |
| AdSystem.configure / AdConfiguration | QSAdManager.configure / QSAdConfiguration |
| AdSystem.prepare(presentingFrom:) | QSAdManager.prepare(from:) |
| InterstitialAdController.preload / present | 统一入口 loadInterstitialAd / showInterstitialAd |
| 控制器独立计数 | 全局 maxInterstitialDisplays |
| BannerAdContainerView / BannerAdOptions | QSBannerAdView 初始化参数，广告位移至全局配置 |
| BannerAdEvent / InterstitialPresentationResult | QSAdEvent 和 QSAdError |

移除宿主中旧版源码引用。检查原有 ATT 请求时机，按需显式开启插件自动请求。

## 真机验收

- 使用测试广告位验证首次 UMP、隐私选项、ATT 同意与拒绝、断网后重试。
- 加载期间取消开屏并离开页面，确认不会延迟展示。并发点击多种广告，检查互斥和关闭后补充。
- 验证插屏达到上限、激励提前关闭与完整观看、四种广告曝光及收益回调。收益回调取决于广告位配置及 SDK 返回。
- 模拟弱网下开屏和激励加载超时，确认只有一次结束事件，迟到的广告可以复用。展示中加载下一条，确认关闭时不会重复请求。
- 切换页面和横竖屏，检查多个 Banner 的尺寸、占位、折叠和释放。开启重试后验证次数上限、手动刷新和进入后台的行为。

## 许可

本项目采用 [MIT 许可证](LICENSE)。
