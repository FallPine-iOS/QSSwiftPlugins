import Foundation
import QSJSONParser

/// 在 Swift 模型和 JSON 之间同步转换。默认每次调用使用独立的编解码器。
public enum ModelConvert {
    /// Custom Funcs

    // MARK: - 解码

    /// 解码字典、数组或基础值。此处的 String 代表字符串值，JSON 文本请用 from 参数。
    public static func decode<T: Decodable>(
        type: T.Type,
        fromJSONObject object: Any,
        decoder: JSONDecoder = JSONDecoder()
    ) throws -> T {
        try decode(type: type, from: JSONParser.data(from: object), decoder: decoder)
    }

    /// 将 JSON 文本按 UTF-8 编码后直接解码为目标类型。
    public static func decode<T: Decodable>(
        type: T.Type,
        from string: String,
        decoder: JSONDecoder = JSONDecoder()
    ) throws -> T {
        try decode(type: type, from: Data(string.utf8), decoder: decoder)
    }

    /// 从 JSON 数据解码模型、模型数组或基础值。
    public static func decode<T: Decodable>(
        type: T.Type,
        from data: Data,
        decoder: JSONDecoder = JSONDecoder()
    ) throws -> T {
        try decoder.decode(type, from: data)
    }

    // MARK: - 编码

    /// 将模型转换为字典，顶层类型不匹配时抛出 JSONParserError.typeMismatch。
    public static func dictionary<T: Encodable>(
        from model: T,
        encoder: JSONEncoder = JSONEncoder()
    ) throws -> [String: Any] {
        try JSONParser.dictionary(from: data(from: model, encoder: encoder))
    }

    /// 将模型转换为数组，顶层类型不匹配时抛出 JSONParserError.typeMismatch。
    public static func array<T: Encodable>(
        from model: T,
        encoder: JSONEncoder = JSONEncoder()
    ) throws -> [Any] {
        try JSONParser.array(from: data(from: model, encoder: encoder))
    }

    /// 将模型编码为 JSON 数据。
    public static func data<T: Encodable>(
        from model: T,
        encoder: JSONEncoder = JSONEncoder()
    ) throws -> Data {
        try encoder.encode(model)
    }

    /// 将模型编码为 UTF-8 JSON 文本。
    public static func string<T: Encodable>(
        from model: T,
        encoder: JSONEncoder = JSONEncoder()
    ) throws -> String {
        String(decoding: try data(from: model, encoder: encoder), as: UTF8.self)
    }
}
