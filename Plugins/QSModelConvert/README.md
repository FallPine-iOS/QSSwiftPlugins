# QSModelConvert

在 Swift 模型与 JSON 文本、`Data`、字典和数组之间转换。解码只要求模型遵循 `Decodable`，编码只要求 `Encodable`，双向转换可使用 `Codable`。

## 安装

仅通过 Swift Package Manager 分发。支持 Swift tools 5.9 及以上，最低系统版本为 iOS 15、watchOS 8、macOS 12、tvOS 15 和 visionOS 1。

在 Xcode 的 **File → Add Package Dependencies → Add Local** 中选择包含此 README 的目录。首次发布后，可在 **Add Package Dependencies** 中输入 `https://github.com/FallPine-iOS/QSModelConvert-SPM.git`，选择已发布版本并将 `QSModelConvert` 产品加入目标。

在其他 Swift 包中使用时，将以下两行分别加入包和目标的依赖列表。示例以已发布 `1.0.0` 为前提。

```swift
// Package.dependencies
.package(url: "https://github.com/FallPine-iOS/QSModelConvert-SPM.git", from: "1.0.0")

// Target.dependencies
.product(name: "QSModelConvert", package: "QSModelConvert-SPM")
```

SwiftPM 会自动解析 [QSJSONParser](https://github.com/FallPine-iOS/QSJSONParser-SPM) 1.0.0 起的兼容版本。使用 `ModelConvert` 只需导入 `QSModelConvert`。

## 模型转换

```swift
import Foundation
import QSModelConvert

struct User: Codable, Equatable {
    let userName: String
    let age: Int
}

let text = #"{"userName":"小松","age":18}"#
let user = try ModelConvert.decode(type: User.self, from: text)
let data = try ModelConvert.data(from: user)
let fromData = try ModelConvert.decode(type: User.self, from: data)

let dictionary = try ModelConvert.dictionary(from: user)
let fromDictionary = try ModelConvert.decode(type: User.self, fromJSONObject: dictionary)
let array = try ModelConvert.array(from: [user])
let users = try ModelConvert.decode(type: [User].self, fromJSONObject: array)
let json = try ModelConvert.string(from: users)

assert(user == fromData && user == fromDictionary && users == [user])
```

处理原始 JSON 文本或 `Data` 时，直接传给 `from:` 即可。处理已解析的字典、数组、数字、布尔值、字符串或 `NSNull` 时使用 `fromJSONObject:`。例如，下面两次调用对同一个 Swift 字符串有不同的解释。

```swift
let number = try ModelConvert.decode(type: Int.self, from: "123")               // 123
let value = try ModelConvert.decode(type: String.self, fromJSONObject: "123")  // "123"
let missing = try ModelConvert.decode(type: Int?.self, from: "null")           // nil
```

`dictionary(from:)` 要求编码结果的顶层为对象，返回 `[String: Any]`。`array(from:)` 要求顶层为数组，返回 `[Any]`。保存或发送 JSON 时可直接调用 `string(from:)` 或 `data(from:)`，省去中间的字典转换。

## 自定义编解码策略

每次调用默认创建独立的编解码器。所有解码方法都接受 `decoder:`，所有编码方法都接受 `encoder:`。以下示例沿用上面的 `User` 模型。

```swift
let decoder = JSONDecoder()
decoder.keyDecodingStrategy = .convertFromSnakeCase
let profile = try ModelConvert.decode(
    type: User.self, from: #"{"user_name":"小松","age":18}"#, decoder: decoder
)

let encoder = JSONEncoder()
encoder.keyEncodingStrategy = .convertToSnakeCase
encoder.outputFormatting = .sortedKeys
let output = try ModelConvert.string(from: profile, encoder: encoder)
assert(output == #"{"age":18,"user_name":"小松"}"#)
```

所有方法同步执行。处理大数据时请在后台调用。并发使用自定义编解码器时，避免在转换过程中修改共享配置。

## 错误处理

转换失败会直接抛出原始错误，插件不打印日志。可通过 `DecodingError` 的 `codingPath` 定位字段，也可以用 `try?` 在失败时取得 `nil`。

| 错误 | 典型原因 |
| --- | --- |
| `DecodingError` | JSON 文本或数据无效、缺失字段、字段类型不匹配 |
| `EncodingError` | 默认策略下编码了 NaN 或无穷大 |
| `JSONParserError.invalidJSONObject` | `fromJSONObject:` 收到不合法的 JSON 对象，如包含 `Date` 的字典 |
| `JSONParserError.typeMismatch` | 请求字典或数组时，编码结果的顶层类型不匹配 |

若调用方需要按 `JSONParserError` 的具体枚举值处理错误，请在对应目标中直接添加 `QSJSONParser` 产品并导入该模块。

## 从 CocoaPods 版迁移

移除旧版依赖后添加同名 SPM 产品，保留 `import QSModelConvert`。新版不保留旧方法。下表用 `try?` 延续失败返回 `nil` 的调用方式，需要诊断错误时改用 `try`。

| 旧版 | SPM 版 |
| --- | --- |
| `ModelConvert.jsonToModel(object, modelType: User.self)` | `try? ModelConvert.decode(type: User.self, fromJSONObject: object)` |
| `ModelConvert.stringToModel(text, modelType: User.self)` | `try? ModelConvert.decode(type: User.self, from: text)` |
| `ModelConvert.dataToModel(data, modelType: User.self)` | `try? ModelConvert.decode(type: User.self, from: data)` |
| `ModelConvert.modelToJSON(user)` | `try? ModelConvert.dictionary(from: user)` |

旧版的字符串和 JSON 对象入口要求顶层为字典或数组。新版三个解码入口均支持顶层基础值。解码 `null` 时使用可选目标类型，若要区分合法的 `null` 和解码失败，请使用 `try` 和 `do/catch`。

## 测试与许可

在插件目录执行 `swift test` 运行 [XCTest 用例](Tests/QSModelConvertTests/ModelConvertTests.swift)。本项目采用 [MIT 许可证](LICENSE)。
