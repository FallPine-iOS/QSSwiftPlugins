# QSNetRequest

通过 `async/await` 请求 Data、JSON 和模型，支持 Multipart 上传、内存下载和磁盘下载。成功时返回 `NetResponse<Value>`，包含 `value`、`statusCode` 和 `headers`。失败时抛出 `NetRequestError`。

## 安装

仅支持 Swift Package Manager。包清单声明的最低系统版本为 iOS 15、watchOS 8、macOS 12、tvOS 15 和 visionOS 1。清单采用 Swift tools 5.9，构建需要 Swift 6.0 或更高版本的工具链。

如需部署到 watchOS 8，请选用仍支持该版本的 Xcode 及对应的依赖版本。Xcode 27.2 的 watchOS SDK 和 Alamofire 5.12.2 的 Swift 6.4 清单均从 watchOS 9 开始支持。

在 Xcode 的 **File → Add Package Dependencies → Add Local** 中选择本目录。首次发布后，可通过 `https://github.com/FallPine-iOS/QSNetRequest-SPM.git` 选择已发布版本并添加 `QSNetRequest` 产品。

在其他 Swift 包中使用时，以下示例假设已发布 `1.0.0`。

```swift
// Package.dependencies
.package(url: "https://github.com/FallPine-iOS/QSNetRequest-SPM.git", from: "1.0.0")

// Target.dependencies
.product(name: "QSNetRequest", package: "QSNetRequest-SPM")
```

SPM 自动解析 Alamofire 5.11.2、QSJSONParser 1.0.0、QSModelConvert 1.0.0 起的兼容版本。业务代码无需导入这些依赖。

## 请求

以下示例中的地址和凭据均为占位值。将异步调用放在 `async throws` 函数内。

```swift
import Foundation
import QSNetRequest

struct User: Decodable {
    let id: Int
    let name: String
}

func loadUsers() async throws -> [User] {
    let response = try await NetRequest.requestModel(
        url: "https://api.example.com/users",
        type: [User].self,
        parameters: ["page": 1],
        headers: ["Accept": "application/json"],
        timeout: 15
    )
    print(response.statusCode)
    return response.value
}
```

| 方法 | `response.value` | 用法 |
| --- | --- | --- |
| `requestData` | `Data` | 读取原始响应 |
| `requestJSON` | `Any` | 使用 QSJSONParser 解析字典、数组、字符串、数字、布尔值或 `NSNull` |
| `requestModel` | `T: Decodable` | QSModelConvert 直接解码原始 Data，支持模型、模型数组和自定义 `decoder` |
| `download` | `Data` | 小文件下载到内存 |
| `downloadFile` | `URL` | 大文件直接保存到磁盘 |
| `upload` | `Data` | POST 上传表单和文件，返回服务端响应 |

普通请求默认使用 `.get` 和 `.url`。`parameters` 的类型是 `[String: any Sendable]?`。`.url` 对 GET、HEAD、DELETE 使用查询参数，其他方法使用表单请求体。`.json` 将参数编码为 JSON 对象。`.text` 和 `.data` 自带完整请求体，不能同时传入非空 `parameters`。

```swift
let json = try await NetRequest.requestJSON(
    url: "https://api.example.com/login",
    method: .post,
    parameters: ["name": "example", "remember": true],
    encoding: .json
)
print(json.statusCode)

let text = try await NetRequest.requestData(
    url: "https://api.example.com/token",
    method: .post,
    encoding: .text("example-token"),
    headers: ["Content-Type": "text/plain"]
)
print(text.value.count)

let raw = try await NetRequest.requestData(
    url: "https://api.example.com/binary",
    method: .put,
    encoding: .data(Data([1, 2, 3]), contentType: "application/octet-stream")
)
print(raw.statusCode)
```

## 全局配置与公共请求头

```swift
try NetRequest.configure(requestTimeout: 30, transferTimeout: 120, debugLogging: false)

let hosts = ["api.example.com"]
NetRequest.updateGlobalHeaders(
    headers: ["Authorization": "Bearer example-token", "Accept-Language": "zh-CN"],
    forHosts: hosts
)
NetRequest.updateGlobalHeaders(headers: ["Authorization": nil], forHosts: hosts)
```

- 超时单位为秒，普通请求默认 30，上传和下载默认 120。每次 `configure` 都会按传入值和默认值重新设置超时与日志开关。单次请求的 `timeout` 优先。超时作用于等待网络数据的间隔。
- `forHosts` 只填写主机名，忽略大小写，精确匹配，不包含子域名。可用同一方法更新或移除字段。单次请求的同名字段优先。每次请求读取独立的配置快照，更新不会改动进行中的请求。
- 跨主机或协议重定向时移除初始请求携带的字段，避免将业务凭据转发到其他服务。
- 日志默认关闭，仅在 DEBUG 构建中可以开启。记录方法、协议、主机、端口、状态码、耗时和错误摘要。省略用户信息、路径、查询参数、请求头、正文和底层错误文本。

## 上传、下载与取消

进度回调可省略，在主线程执行。进度值为 0 到 1，服务端未提供文件长度时可能无法计算准确进度。以 `await` 返回结果判断是否成功。

```swift
func transfer(input: URL, destination: URL) async throws {
    let upload = try await NetRequest.upload(
        url: "https://api.example.com/files",
        files: [
            .file(name: "files", url: input, fileName: "photo.jpg", mimeType: "image/jpeg"),
            .data(name: "files", data: Data("备注".utf8), fileName: "note.txt", mimeType: "text/plain")
        ],
        fields: ["album": "travel"]
    ) { progress in
        print(progress)
    }
    print(upload.statusCode)

    let image = try await NetRequest.download(url: "https://cdn.example.com/image.jpg")
    print(image.value.count)

    let file = try await NetRequest.downloadFile(
        url: "https://cdn.example.com/archive.zip",
        destination: destination,
        overwrite: true
    ) { progress in
        print(progress)
    }
    print(file.value)
}
```

`destination` 是包含文件名的本地 URL。缺少的父目录会自动创建。默认 `overwrite: false`，同名文件已存在时抛出 `fileAlreadyExists`。开启覆盖后，临时文件在下载和 HTTP 校验成功后才原子替换目标文件。取消或失败会保留原文件。

所有请求都支持原生 `Task.cancel()`，取消会传递到底层请求。再次下载会从头开始。

```swift
let task = Task {
    try await NetRequest.download(url: "https://cdn.example.com/image.jpg")
}
// 例如在页面离开时取消
task.cancel()
```

## 错误处理

```swift
do {
    let response = try await NetRequest.requestJSON(url: "https://api.example.com/profile")
    print(response.statusCode)
} catch NetRequestError.cancelled {
    // 页面已关闭时无需提示
} catch let error as NetRequestError {
    print(error.localizedDescription)
    if let status = error.statusCode {
        print(status)
    }
}
```

- 仅 HTTP 200 到 299 为成功。其他状态码抛出 `httpStatus`，可以通过 `statusCode` 和 `responseData` 读取状态码和错误正文。调用方自行判断业务字段。
- HEAD、204、205 可以返回空 Data。JSON 和模型解码要求非空响应，空正文抛出 `emptyResponse`。JSON 字面量 `null` 是合法内容。
- `jsonParsingFailed`、`modelDecodingFailed` 保留状态码、原始数据和 `underlyingError`。网络、参数、地址和文件错误分别由 `requestFailed`、`invalidParameters`、`invalidURL`、`fileError` 或 `fileAlreadyExists` 表示。

## 从 CocoaPods 版迁移

移除旧版依赖并添加同名 SPM 产品，保留 `import QSNetRequest`。新版没有旧回调接口。

| 旧版 | SPM 版 |
| --- | --- |
| `requestJson` | `requestJSON` |
| `urlString`、`methodType`、`paraDict` | `url`、`method`、`parameters` |
| `URLEncoding.default`、`JSONEncoding.default` | `.url`、`.json` |
| 自定义纯文本编码器 | `.text(token)`，可用 `headers` 指定精确的 Content-Type |
| 上传文件字典 | `files: [NetUploadFile]`，普通字段传 `fields` |
| `onSuccess`、`onError` | `try await`、`response.value` 和 `catch` |

## 测试与许可

在本目录运行 `swift test`。网络用例使用本机回环地址和临时目录，无需外部业务接口。采用 [MIT 许可证](LICENSE)。
