# QSSwiftPlugins

在 `Plugins/` 中集中开发，每个目录都是独立的 Swift Package，使用各自的依赖、版本和发布仓库。仅安装 JSON 插件时无需解析 Google 广告依赖。

| 插件与用法 | 支持平台 | 依赖 | SPM 地址 |
| --- | --- | --- | --- |
| [QSJSONParser](Plugins/QSJSONParser/README.md) | iOS 15、watchOS 8、macOS 12、tvOS 15、visionOS 1 及以上 | Foundation | `https://github.com/FallPine-iOS/QSJSONParser-SPM.git` |
| [QSModelConvert](Plugins/QSModelConvert/README.md) | iOS 15、watchOS 8、macOS 12、tvOS 15、visionOS 1 及以上 | Foundation、QSJSONParser | `https://github.com/FallPine-iOS/QSModelConvert-SPM.git` |
| [QSNetRequest](Plugins/QSNetRequest/README.md) | iOS 15、watchOS 8、macOS 12、tvOS 15、visionOS 1 及以上 | Alamofire、QSJSONParser、QSModelConvert | `https://github.com/FallPine-iOS/QSNetRequest-SPM.git` |
| [QSInAppPurchase](Plugins/QSInAppPurchase/README.md) | iOS 17、watchOS 10 及以上 | Foundation、StoreKit、UIKit（仅 iOS） | `https://github.com/FallPine-iOS/QSInAppPurchase-SPM.git`（2.0.0，升级前请阅读黑名单迁移说明） |
| [QSAdManager](Plugins/QSAdManager/README.md) | iOS 15 及以上 | UIKit、Google Mobile Ads、UMP | `https://github.com/FallPine-iOS/QSAdManager-SPM.git` |
| [QSAesEncrypt](Plugins/QSAesEncrypt/README.md) | iOS 15、watchOS 8、macOS 12、tvOS 15、visionOS 1 及以上 | CommonCrypto、Foundation | `https://github.com/FallPine-iOS/QSAesEncrypt-SPM.git` |
| [QSSecureStorage](Plugins/QSSecureStorage/README.md) | iOS 15、watchOS 8、macOS 12、tvOS 15、visionOS 1 及以上 | Foundation、Security | `https://github.com/FallPine-iOS/QSSecureStorage-SPM.git` |
| [QSSharedPreferences](Plugins/QSSharedPreferences/README.md) | iOS 15、watchOS 8、macOS 12、tvOS 15、visionOS 1 及以上 | Foundation | `https://github.com/FallPine-iOS/QSSharedPreferences-SPM.git` |
| [QSIpLocation](Plugins/QSIpLocation/README.md) | iOS 15、watchOS 8、macOS 12、tvOS 15、visionOS 1 及以上 | Foundation、Darwin | `https://github.com/FallPine-iOS/QSIpLocation-SPM.git`（1.0.1） |
| [QSAsaAttributionInfo](Plugins/QSAsaAttributionInfo/README.md) | iOS 15、macOS 12、visionOS 1 及以上 | Foundation、AdServices | `https://github.com/FallPine-iOS/QSAsaAttributionInfo-SPM.git`（1.0.1） |
| [QSLog](Plugins/QSLog/README.md) | iOS 15、watchOS 8、macOS 12、tvOS 15、visionOS 1 及以上 | Foundation | `https://github.com/FallPine-iOS/QSLog-SPM.git`（首次发布前请本地接入） |
| [QSDeviceInfo](Plugins/QSDeviceInfo/README.md) | iOS 15、watchOS 8、macOS 12、tvOS 15、visionOS 1 及以上 | Foundation、Security、CryptoKit 及各平台系统框架 | `https://github.com/FallPine-iOS/QSDeviceInfo-SPM.git`（五平台支持从 1.0.1 开始） |
| [QSEventAnalytics](Plugins/QSEventAnalytics/README.md) | iOS 15、watchOS 8、macOS 12、tvOS 15、visionOS 1 及以上 | QSDeviceInfo、QSNetRequest、QSIpLocation、QSLog、CryptoKit、SQLite3、Network、Firebase（iOS、macOS、tvOS） | `https://github.com/FallPine-iOS/QSEventAnalytics-SPM.git`（1.0.5，升级前请阅读接口迁移说明） |
| [QSAttributionReport](Plugins/QSAttributionReport/README.md) | iOS 15、macOS 12、visionOS 1 及以上 | QSAsaAttributionInfo、QSDeviceInfo、QSIpLocation、QSJSONParser、QSAesEncrypt、QSNetRequest、QSLog | `https://github.com/FallPine-iOS/QSAttributionReport-SPM.git`（1.0.4） |
| [QSSubscriptionReport](Plugins/QSSubscriptionReport/README.md) | iOS 15、macOS 12、visionOS 1、watchOS 9、tvOS 15 及以上 | QSDeviceInfo、QSIpLocation、QSAsaAttributionInfo、QSJSONParser、QSAesEncrypt、QSNetRequest、QSSharedPreferences、QSLog、CryptoKit | `https://github.com/FallPine-iOS/QSSubscriptionReport-SPM.git`（1.0.3） |
| [QSUserRegister](Plugins/QSUserRegister/README.md) | iOS 15、macOS 12、visionOS 1、watchOS 9、tvOS 15 及以上 | QSDeviceInfo、QSIpLocation、QSAsaAttributionInfo、QSJSONParser、QSAesEncrypt、QSNetRequest、QSSharedPreferences、QSLog、CryptoKit | `https://github.com/FallPine-iOS/QSUserRegister-SPM.git`（1.0.1） |
| [QSLaunchShowManager](Plugins/QSLaunchShowManager/README.md) | iOS 15、watchOS 8、macOS 12、tvOS 15、visionOS 1 及以上 | Foundation、Darwin | `https://github.com/FallPine-iOS/QSLaunchShowManager-SPM.git`（1.0.0） |
| [QSProgressHUD](Plugins/QSProgressHUD/README.md) | iOS / iPadOS 15、watchOS 9、macOS 12、tvOS 15、visionOS 1 及以上 | SwiftUI、UIKit / AppKit、WatchKit，无第三方依赖 | `https://github.com/FallPine-iOS/QSProgressHUD-SPM.git`（1.0.0） |

## 安装与开发

- 本地使用时，在 Xcode 的 **File → Add Package Dependencies → Add Local** 中选择 `Plugins/` 下的插件目录，例如 `Plugins/QSAesEncrypt`。仓库根目录只管理源码和脚本。
- 远程安装时，使用上表中对应的独立仓库地址，选择已经发布的版本并添加同名产品。Swift 中按插件名称导入，例如 `import QSAesEncrypt`。
- 各插件的清单版本为 Swift tools 5.9。QSNetRequest、QSAttributionReport、QSSubscriptionReport 和 QSUserRegister 需要 Swift 6.0 或更新的工具链。构建广告插件时还要满足所选 Google SDK 的 Xcode 要求。
- 在根目录执行 `swift test --package-path Plugins/QSModelConvert` 运行模型转换测试。将目录名替换为 `QSJSONParser`、`QSNetRequest`、`QSInAppPurchase`、`QSAesEncrypt`、`QSSharedPreferences`、`QSIpLocation`、`QSAsaAttributionInfo`、`QSLog`、`QSDeviceInfo`、`QSEventAnalytics`、`QSAttributionReport`、`QSSubscriptionReport`、`QSUserRegister`、`QSLaunchShowManager` 或 `QSProgressHUD` 可运行对应插件的测试。每个插件目录下的 README 均可独立阅读。

- QSAttributionReport、QSSubscriptionReport 和 QSUserRegister 在主仓库内使用相邻的 QSAsaAttributionInfo 源码。仅 iOS、macOS 和 visionOS 尝试获取 ASA Token。watchOS 和 tvOS 的注册及订阅上报不链接 ASA 模块。

## 发布

安装 Xcode、Git 和 [GitHub CLI](https://cli.github.com/)，并配置 Git 提交身份和 GitHub HTTPS 推送权限。首次使用可执行 `gh auth login`，需要用该登录凭据推送时执行 `gh auth setup-git`。账号需要有权向 FallPine-iOS 推送，并在首次发布时创建公开仓库。

独立分发时，先发布 QSAsaAttributionInfo 1.0.1，再发布依赖它的三个插件。

在主仓库提交目标插件的修改后，执行对应命令。以下版本号仅为示例，**执行命令会向 GitHub 公开发布插件**。

```bash
./Scripts/publish.sh QSJSONParser 1.0.0
./Scripts/publish.sh QSModelConvert 1.0.0
./Scripts/publish.sh QSNetRequest 1.0.0
./Scripts/publish.sh QSInAppPurchase 2.0.0
./Scripts/publish.sh QSAdManager 1.0.0
./Scripts/publish.sh QSAesEncrypt 1.0.0
./Scripts/publish.sh QSSecureStorage 1.0.1
./Scripts/publish.sh QSSharedPreferences 1.0.0
./Scripts/publish.sh QSIpLocation 1.0.1
./Scripts/publish.sh QSAsaAttributionInfo 1.0.1
./Scripts/publish.sh QSLog 1.0.0
./Scripts/publish.sh QSDeviceInfo 1.0.1
./Scripts/publish.sh QSEventAnalytics 1.0.5
./Scripts/publish.sh QSAttributionReport 1.0.4
./Scripts/publish.sh QSSubscriptionReport 1.0.3
./Scripts/publish.sh QSUserRegister 1.0.1
./Scripts/publish.sh QSLaunchShowManager 1.0.0
./Scripts/publish.sh QSProgressHUD 1.0.0
```

[发布脚本](Scripts/publish.sh) 仅检查目标插件目录，包括暂存、未暂存及未跟踪的文件。其他插件的修改不影响发布。版本使用三段数字，不带 `v`。若远程已存在该版本，脚本会停止并根据最新版本建议下一个修订号。

脚本从本地 HEAD 提取该插件的快照，使用同名 Scheme 对通用 iOS 真机目标执行免签名 Release 编译。QSAsaAttributionInfo 和 QSAttributionReport 还会编译 macOS、visionOS，QSSubscriptionReport 和 QSUserRegister 会编译全部五个平台。构建成功后，若发布仓库不存在，脚本会创建公开仓库 `FallPine-iOS/<插件名>-SPM`。随后将插件快照作为发布仓库的完整内容，保留提交历史，并一次性推送默认分支和版本标签。推送失败不会覆盖已有标签。

发布仓库只用于分发。请在本仓库修改源码、README 和许可证，单独维护在发布仓库中的文件可能在下次同步时被移除。
