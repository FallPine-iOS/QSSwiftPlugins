# QSProgressHUD

用 SwiftUI 展示加载、进度、操作结果和短消息，支持 UIKit 与 AppKit 容器。仅使用 Swift Package Manager，无第三方依赖。

Swift tools 5.9。最低版本为 iOS / iPadOS 15、macOS 12、watchOS 9、tvOS 15 和 visionOS 1。

## 安装与挂载

在 Xcode 中选择 **File → Add Package Dependencies**，输入 `https://github.com/FallPine-iOS/QSProgressHUD-SPM.git`，选择从 `1.0.0` 起的兼容版本，将 `QSProgressHUD` 产品添加到 App Target。

本地开发时，选择 **Add Local** 并指定 `Plugins/QSProgressHUD` 目录。所有展示、更新、关闭和配置操作均在 `@MainActor` 上执行。

SwiftUI 在每个窗口的根视图挂载一次。根视图应占满需要覆盖的区域。

```swift
import SwiftUI
import QSProgressHUD

struct RootView: View {
    var body: some View {
        Button("保存") { QSProgressHUD.showSuccess("已保存") }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .qsProgressHUD()
    }
}
```

UIKit 和 AppKit 无需挂载修饰器，可以直接指定已有的 `UIView` 或 `NSView`。

```swift
QSProgressHUD.showText("已复制", in: view)
QSProgressHUD.showInfo("当前已是最新版本", in: view, position: .top)
```

省略 `in:` 时，UIKit 使用唯一前台活跃场景的主窗口，AppKit 使用活跃应用的关键窗口或主窗口内容视图。多个前台场景同时有主窗口时，请显式传入容器。watchOS 自动选择唯一挂载点，也可以持有 `HUDContainer()` 并在 `.qsProgressHUD(in:)` 和调用时传入同一实例。找不到唯一目标时不会跨窗口展示，回调收到 `.containerRemoved`。

每个容器独立管理任务和提示。SwiftUI 浮层受所在视图层级限制，如需在单独的模态视图之上展示，可以指定该视图的原生容器。

## 加载与进度

**每次调用 `showLoading` 或 `showProgress`，都要对返回的凭证调用一次 `dismiss()`。** 两者均无超时机制。忽略返回值会触发编译警告，释放凭证不会自动关闭提示。

```swift
@MainActor
func save(_ operation: () async throws -> Void) async throws {
    let task = QSProgressHUD.showLoading("正在保存…")
    defer { task.dismiss() }
    try await operation()
    QSProgressHUD.showSuccess("保存成功")
}
```

同一任务可以修改标题、切换进度或恢复加载。进度值限定在 0 到 1 之间，显示整数百分比。到达 100% 后仍需主动关闭。

```swift
let download = QSProgressHUD.showProgress(0, title: "下载中…")
download.update(progress: 0.65)
download.update(progress: 1, title: "下载完成")
download.showLoading("正在解压…")
download.update(title: "正在校验…")
download.dismiss()
```

- 同一容器优先显示最近创建且未结束的任务。更新不改变顺序，重复关闭和已失效凭证的更新均无效。
- 加载默认延迟 0.2 秒显示，期间立即拦截触摸。短请求完成后不会闪现。连续创建加载任务不重置延迟。进度立即显示。
- 最后一个可见加载任务结束时，补足 0.4 秒最短展示时间。切换结果提示无需等待。
- 普通提示临时覆盖任务，原任务的交互拦截继续生效。提示结束时恢复最近的未完成任务。如果全部任务都已结束，浮层随提示一起消失。
- `QSProgressHUD.dismiss(in: view)` 关闭指定容器的所有任务及提示，省略容器时使用当前目标。`QSProgressHUD.dismissAll()` 关闭所有容器。可传 `animated: false` 取消关闭动画。并发请求结束时请使用各自的凭证。

## 普通提示

| 接口 | 默认位置 | 默认显示时间 |
| --- | --- | --- |
| `showSuccess` | 居中 | 1.5 秒 |
| `showError`、`showWarning`、`showInfo` | 居中 | 2 秒 |
| `showText` | 底部 | 2 秒 |
| `showImage` | 居中 | 2 秒 |
| `showCustom` | 居中 | 手动关闭 |

新的普通提示会替换上一条。省略 `duration` 或传负值时使用当前配置，传入 `nil` 持续显示，正数以秒为单位。普通提示默认不拦截底层触摸。

```swift
QSProgressHUD.showError("保存失败", duration: 3)
QSProgressHUD.showWarning("空间不足")
QSProgressHUD.showText("已复制", position: .bottom)
QSProgressHUD.showImage(.system("heart.fill"), title: "已收藏")
QSProgressHUD.showImage(.image(Image("Logo")))
QSProgressHUD.showCustom(title: "准备中", duration: 2) {
    ProgressView()
}
```

原生图片使用 `.native(image)` 传入 `UIImage` 或 `NSImage`。原生视图通过 `showCustom(view: animationView, title: "准备中")` 展示，请传入未挂载且具有明确尺寸的视图。自定义视图用于展示，不接收点击。GIF 等动画由宿主提供，插件不下载或缓存图片。

## 全局配置与单次覆盖

```swift
QSProgressHUD.configure {
    $0.cornerRadius = 20
    $0.titleFont = .body
    $0.successIcon = .system("checkmark")
    $0.successColor = .green
    $0.loadingDelay = 0.2
    $0.minimumDisplayDuration = 0.4
    $0.successDuration = 1.5
    $0.loadingMask = .clear
    $0.hapticEnabled = true
}

QSProgressHUD.showSuccess("完成", position: .top, style: .init {
    $0.offset = CGSize(width: 0, height: 12)
    $0.background = .color(.indigo)
    $0.titleColor = .white
    $0.successColor = .white
    $0.animationEnabled = false
})

QSProgressHUD.resetConfiguration()
```

新提示复制全局配置后应用单次样式，显式的位置、遮罩和时长优先。修改或重置全局配置不影响已有任务。全部配置项见 [HUDConfiguration.swift](Sources/QSProgressHUD/HUDConfiguration.swift)。

- `position` 支持 `.top`、`.center`、`.bottom`。纯文字的全局位置由 `textPosition` 指定。
- `mask` 可选 `.automatic`（按配置）、`.none`（允许触摸）、`.clear`（透明拦截）、`.dimmed`（带颜色拦截）。`maskColor` 控制遮罩颜色。加载与进度默认使用 `loadingMask`。
- 默认采用系统玻璃材质，visionOS 使用原生玻璃背景，旧系统回退到毛玻璃。watchOS 9 使用实色背景。开启降低透明度时，自动材质改用不透明背景。开启减少动态效果时，弹性和位移动画改为淡入淡出。
- 在支持的平台上，成功、失败、警告使用原生触觉反馈。实际效果取决于设备和系统设置。

## 消失回调

```swift
QSProgressHUD.showSuccess("保存成功") { reason in
    guard reason == .timeout else { return }
    // 在提示正常展示结束后继续业务流程。
}
```

每个回调最多执行一次。正常到时为 `.timeout`，主动关闭为 `.dismissed`，被新提示永久替换为 `.replaced`，目标容器移除或不可用为 `.containerRemoved`。任务临时被遮盖时不会触发回调。开启动画时可见提示的回调按 0.2 秒退出过渡时长延后执行。

## 从 CocoaPods 版迁移

宿主移除旧的 `QSProgressHud` 依赖后改为 `import QSProgressHUD`。原来的 `shared.qs_showProgress` 对应 `showLoading`，新版 `showProgress` 专用于百分比进度。原来的 `qs_showSuccess`、`qs_showError`、`qs_showText` 改为同名静态方法并去掉 `qs_` 前缀。原来的 `qs_showGif` 改由宿主自定义视图实现。

## 验证

在插件目录下运行 `swift test` 和 `swift test -c release`。测试覆盖任务顺序、延迟及最短时间、遮罩、临时提示、配置快照、消失回调和容器隔离。各设备的触摸、键盘、动画、VoiceOver 和触觉效果需在宿主中验证。

本插件采用 [MIT 许可证](LICENSE)。
