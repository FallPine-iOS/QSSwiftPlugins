# QSLog

使用 Swift 的 `print` 在控制台输出分级日志。仅依赖 Foundation，支持 iOS 15、watchOS 8、macOS 12、tvOS 15、visionOS 1 及以上。Swift tools 5.9。

## 接入与使用

在 Xcode 的 **File → Add Package Dependencies → Add Local** 中选择本目录，将 `QSLog` 产品添加到应用 Target。

```swift
import QSLog

QSLog.debug(message: ["name": "张三", "age": 18], tag: "Network")
QSLog.info(message: "登录成功")
QSLog.warning(message: "网络连接不稳定")
QSLog.error(message: "请求失败", tag: "Network")
```

第一条日志的输出示例

```text
┌──────────────────────────────────────────
│ 🐛 DEBUG [Network]
│ 🕐 2026-12-14 11:30:25.368
│ 📄 HomeViewController.swift:86
│ 📌 requestUserInfo()
│ 🧵 Main Thread
├──────────────────────────────────────────
│ {
│   "age" : 18,
│   "name" : "张三"
│ }
└──────────────────────────────────────────
```

- `tag` 可选。省略、传入空字符串或仅含空白时隐藏标签。
- 显示本地时间、文件名、行号、函数名和主线程或后台线程标识。只记录直接调用位置。
- JSON 对象和数组字符串、可序列化的字典和数组、`Encodable` 模型及模型数组会按 JSON 缩进显示。普通文本和无效 JSON 字符串保留原文。
- 可选值自动解包，空值显示 `nil`。错误优先显示 `LocalizedError.errorDescription`。其他无法格式化的值使用字符串描述。

## 控制输出

`QSLog` 目标定义了 `DEBUG` 时默认开启，Release 默认关闭。两种构建都可以在运行时修改。配置只作用于通过 `QSLog` 发出的日志。

```swift
QSLog.isEnabled = true
QSLog.minimumLevel = .warning
```

级别从低到高为 `.debug`、`.info`、`.warning`、`.error`。默认最低级别为 `.debug`。上例仅输出警告和错误。设置 `QSLog.isEnabled = false` 可关闭所有级别。

消息表达式只在通过过滤后求值，避免把必须执行的业务操作写在 `message` 中。配置读写受锁保护，格式化与打印在调用线程同步完成。插件不写日志文件、不上传日志，也不自动脱敏，请避免传入令牌、密码或个人信息。

## 验证

在插件目录分别运行 `swift test` 和 `swift test -c release`。
