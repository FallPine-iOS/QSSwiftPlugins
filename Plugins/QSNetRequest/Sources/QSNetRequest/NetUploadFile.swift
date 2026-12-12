import Foundation

/// 同一表单可重复使用相同的字段名。
public enum NetUploadFile: Sendable {
    case file(name: String, url: URL, fileName: String? = nil, mimeType: String? = nil)
    case data(name: String, data: Data, fileName: String, mimeType: String = "application/octet-stream")
}
