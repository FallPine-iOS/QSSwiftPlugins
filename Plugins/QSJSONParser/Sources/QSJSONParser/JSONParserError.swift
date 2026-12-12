import Foundation

/// JSON 解析与序列化错误。
public enum JSONParserError: LocalizedError {
    /// 对象包含非法值，或当前写入选项不允许该顶层类型。
    case invalidJSONObject
    /// Foundation 无法解析输入的 JSON。
    case decodingFailed(underlying: Error)
    /// Foundation 无法将对象写入 JSON。
    case encodingFailed(underlying: Error)
    /// JSON 的顶层类型与请求的类型不一致。
    case typeMismatch(expected: Any.Type, actual: Any.Type)

    /// Properties

    public var errorDescription: String? {
        switch self {
        case .invalidJSONObject:
            return "当前写入选项不支持该对象，请检查顶层类型、字典键和嵌套值。"
        case .decodingFailed(let underlying):
            return "JSON 解析失败。\(underlying.localizedDescription)"
        case .encodingFailed(let underlying):
            return "JSON 序列化失败。\(underlying.localizedDescription)"
        case let .typeMismatch(expected, actual):
            return "JSON 顶层类型不匹配，期望 \(expected)，实际为 \(actual)。"
        }
    }
}
