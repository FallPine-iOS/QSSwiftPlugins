# QSJSONParser

基于 Foundation 的 JSON 解析、序列化与校验工具。

## 安装

支持 Swift tools 5.9 及以上，最低系统版本为 iOS 15、watchOS 8、macOS 12、tvOS 15 和 visionOS 1。

在 Xcode 选择 **File → Add Package Dependencies**，输入 `https://github.com/FallPine-iOS/QSJSONParser-SPM.git`，选择已发布版本，将 `QSJSONParser` 产品加入目标。首次发布前可通过 **Add Local** 选择包含此 README 的目录。

在其他 Swift 包中使用时，将以下两行分别加入包和目标的依赖列表。示例以已发布 `1.0.0` 为前提。

```swift
// Package.dependencies
.package(url: "https://github.com/FallPine-iOS/QSJSONParser-SPM.git", from: "1.0.0")

// Target.dependencies
.product(name: "QSJSONParser", package: "QSJSONParser-SPM")
```

## 解析与序列化

```swift
import Foundation
import QSJSONParser

let input = #"{"name":"小松","scores":[8,9]}"#
let profile = try JSONParser.dictionary(from: input)
let scores = try JSONParser.array(from: Data("[8,9]".utf8))
let enabled = try JSONParser.object(from: "true") as? Bool

let data = try JSONParser.data(from: profile)
let text = try JSONParser.string(from: profile, options: [.prettyPrinted, .sortedKeys])
```

| 方法 | 输入 | 返回值 |
| --- | --- | --- |
| `object(from:options:)` | `String` 或 `Data` | `Any`，JSON 的 `null` 表示为 `NSNull` |
| `dictionary(from:options:)` | `String` 或 `Data` | `[String: Any]` |
| `array(from:options:)` | `String` 或 `Data` | `[Any]` |
| `data(from:options:)` | 可序列化的对象 | UTF-8 `Data` |
| `string(from:options:)` | 可序列化的对象 | JSON `String` |

解析使用 `JSONSerialization.ReadingOptions`，序列化使用 `JSONSerialization.WritingOptions`。默认均为 `[.fragmentsAllowed]`，允许顶层为字符串、数字、布尔值或 `null`，写入时默认紧凑输出。

**显式传入的选项会完全覆盖默认值。** 例如，`options: []` 要求顶层为数组或字典。需要在解析基础类型时启用 JSON5，请同时传入 `[.json5Allowed, .fragmentsAllowed]`。

## 合法性校验

```swift
_ = JSONParser.isValidJSON(string: "Hello")                    // false，缺少 JSON 字符串的引号
_ = JSONParser.isValidJSON(string: #""Hello""#)                // true
_ = JSONParser.isValidJSON(data: Data("123".utf8), options: []) // false，不允许顶层数字
_ = JSONParser.isValidJSONObject(object: "Hello")              // true，Swift 字符串可以序列化
_ = JSONParser.isValidJSONObject(object: ["x": Double.nan])    // false
```

校验方法返回 `Bool`，选项规则与相应的读写方法一致。需要解析结果时直接调用解析方法，避免先校验再重复解析。所有方法同步执行，处理大数据时由调用方安排后台执行。

## 错误处理

```swift
do {
    let items = try JSONParser.array(from: input)
    print(items)
} catch let JSONParserError.typeMismatch(expected, actual) {
    print("期望 \(expected)，实际为 \(actual)")
} catch {
    print(error.localizedDescription)
}
```

`JSONParserError` 遵循 `LocalizedError`。`typeMismatch` 表示顶层类型不匹配，`invalidJSONObject` 表示对象未通过写入校验。解析或序列化时若 Foundation 抛出错误，可分别通过 `decodingFailed(underlying:)`、`encodingFailed(underlying:)` 取得原始错误。

## 从旧版 QSJsonParser 迁移

移除旧依赖，添加 `QSJSONParser-SPM` 中的 `QSJSONParser` 产品，将 `import QSJsonParser` 改为 `import QSJSONParser`。新版仅通过 SPM 分发，不包含旧接口。下面的示例使用 `try?` 保留失败返回 `nil` 的调用方式。

| QSJsonParser 1.x | QSJSONParser |
| --- | --- |
| `JsonParser.dataToJsonObject(data: data)` | `try? JSONParser.object(from: data, options: [.mutableContainers])` |
| `JsonParser.jsonStringToDictionary(with: text)` | `try? JSONParser.dictionary(from: text)` |
| `JsonParser.jsonStringToArray(with: text)` | `try? JSONParser.array(from: text)` |
| `JsonParser.objectToData(with: object)` | `try? JSONParser.data(from: object, options: [.prettyPrinted])` |
| `JsonParser.objectToString(with: object)` | `try? JSONParser.string(from: object, options: [.prettyPrinted])` |

表中的 `.mutableContainers` 和 `.prettyPrinted` 用于保留旧版的可变容器及格式化输出行为。使用新版默认行为时可以省略 `options`。

## 测试与许可

在本插件目录执行 `swift test --filter JSONParserTests` 运行 [XCTest 用例](Tests/QSJSONParserTests/JSONParserTests.swift)。

本项目采用 [MIT 许可证](LICENSE)。
