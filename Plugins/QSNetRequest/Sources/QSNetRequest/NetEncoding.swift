import Foundation

/// URL 和 JSON 编码使用 parameters，纯文本与二进制编码直接携带请求体。
public enum NetEncoding: Sendable {
    case url
    case json
    case text(String)
    case data(Data, contentType: String = "application/octet-stream")
}
