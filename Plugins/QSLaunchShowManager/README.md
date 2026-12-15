# QSLaunchShowManager

判断 App 从后台返回前台时是否需要重新进入引导页。默认间隔为 12 小时，从**上次进入引导页**开始计算。整个进程共用一条内存记录。

仅支持 Swift Package Manager，无外部依赖。Swift tools 5.9，包清单声明的最低版本为 iOS 15、watchOS 8、macOS 12、tvOS 15 和 visionOS 1。

Xcode 27.2 的 watchOS 部署目标从 9.0 起。使用该版本构建宿主应用时需选择 watchOS 9 或更高版本。插件与调用方已通过 Swift 编译器单独指定 watchOS 8.0 的编译和链接验证。

## 安装

在 Xcode 中选择 **File → Add Package Dependencies**，输入 `https://github.com/FallPine-iOS/QSLaunchShowManager-SPM.git`，选择从 `1.0.0` 起的兼容版本，将 `QSLaunchShowManager` 产品添加到 App Target。

### 本地接入

在 Xcode 中选择 **File → Add Package Dependencies → Add Local**，选择 `Plugins/QSLaunchShowManager` 目录，将 `QSLaunchShowManager` 产品添加到 App Target。

## 调用时机

1. 冷启动由 App 执行原有启动流程。每次实际进入引导页时调用一次 `markShown()`，包括冷启动展示和后续重新展示。
2. App 确认从后台返回前台后，调用 `needShow()`。返回 `true` 时，由 App 决定何时跳转并防止重复展示。
3. 只有再次进入引导页才重新计时。跳转取消或失败时，保留之前的记录。

```swift
import QSLaunchShowManager

func didEnterGuide() {
    QSLaunchShowManager.markShown()
}

func didReturnFromBackground() {
    guard QSLaunchShowManager.needShow() else { return }
    // 由 App 发起引导页跳转，实际进入页面后调用 didEnterGuide()。
}
```

`needShow()` 不会修改记录。未记录时返回 `false`，达到或超过指定间隔后持续返回 `true`，直到下次调用 `markShown()`。两个方法均可安全地并发调用。多个调用方可能同时得到 `true`，多窗口应用也共用同一条记录。

## 自定义间隔

每次查询可传入不同的间隔，支持小数。一天按连续 24 小时计算。

```swift
let after30Seconds = QSLaunchShowManager.needShow(interval: .seconds(30))
let after30Minutes = QSLaunchShowManager.needShow(interval: .minutes(30))
let after12Hours = QSLaunchShowManager.needShow(interval: .hours(12))
let afterTwoDays = QSLaunchShowManager.needShow(interval: .days(2))
```

间隔必须为正数且换算为秒后为有限值。零、负数、NaN、无穷大或换算溢出会在默认 Debug 构建中触发断言并中断执行，在默认 Release 构建中返回 `false`。调用方无需 `try`。

## 计时和迁移

计时使用 `mach_continuous_time()`，包含前台、后台和设备休眠时间，不受系统日期调整影响。插件不监听生命周期，也不运行后台定时器。连续停留在前台超过 12 小时不会自动触发展示。

从原 CocoaPods 版本迁移时，移除旧依赖，改用本包。将旧的 `setNextShowTime` 调用改为进入引导页时调用 `markShown()`，将间隔传给 `needShow(interval:)`。进程结束后记录自动消失，插件不会读写或删除旧版 `UserDefaults` 中的 `LaunchShowExpireTime`。

## 测试

在本目录执行 `swift test` 和 `swift test -c release`。非法间隔的返回值仅在 Release 测试中校验，以免 Debug 断言中断测试进程。

本插件采用 [MIT 许可证](LICENSE)。
