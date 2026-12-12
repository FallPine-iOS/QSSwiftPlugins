import Foundation

/// 同步解析和序列化 JSON。显式传入的选项会完全替代默认选项。
public enum JSONParser {
    /// Custom Funcs

    // MARK: - 解析

    /// 解析 JSON 文本，默认允许顶层为字符串、数字、布尔值或 null。
    public static func object(
        from string: String,
        options: JSONSerialization.ReadingOptions = [.fragmentsAllowed]
    ) throws -> Any {
        try object(from: Data(string.utf8), options: options)
    }

    /// 解析 JSON 数据，JSON 的 null 对应 NSNull。
    public static func object(
        from data: Data,
        options: JSONSerialization.ReadingOptions = [.fragmentsAllowed]
    ) throws -> Any {
        do {
            return try JSONSerialization.jsonObject(with: data, options: options)
        } catch {
            throw JSONParserError.decodingFailed(underlying: error)
        }
    }

    /// 解析顶层为字典的 JSON 文本。
    public static func dictionary(
        from string: String,
        options: JSONSerialization.ReadingOptions = [.fragmentsAllowed]
    ) throws -> [String: Any] {
        try dictionary(from: Data(string.utf8), options: options)
    }

    /// 解析顶层为字典的 JSON 数据。
    public static func dictionary(
        from data: Data,
        options: JSONSerialization.ReadingOptions = [.fragmentsAllowed]
    ) throws -> [String: Any] {
        try decode(from: data, options: options)
    }

    /// 解析顶层为数组的 JSON 文本。
    public static func array(
        from string: String,
        options: JSONSerialization.ReadingOptions = [.fragmentsAllowed]
    ) throws -> [Any] {
        try array(from: Data(string.utf8), options: options)
    }

    /// 解析顶层为数组的 JSON 数据。
    public static func array(
        from data: Data,
        options: JSONSerialization.ReadingOptions = [.fragmentsAllowed]
    ) throws -> [Any] {
        try decode(from: data, options: options)
    }

    private static func decode<Value>(
        from data: Data,
        options: JSONSerialization.ReadingOptions
    ) throws -> Value {
        let object = try object(from: data, options: options)
        guard let value = object as? Value else {
            throw JSONParserError.typeMismatch(expected: Value.self, actual: jsonType(of: object))
        }
        return value
    }

    // 统一 Foundation 私有子类的类型名，避免错误信息依赖系统实现。
    private static func jsonType(of object: Any) -> Any.Type {
        switch object {
        case is NSDictionary:
            return [String: Any].self
        case is NSArray:
            return [Any].self
        case is NSString:
            return String.self
        case let number as NSNumber:
            return CFGetTypeID(number) == CFBooleanGetTypeID() ? Bool.self : NSNumber.self
        default:
            return type(of: object)
        }
    }

    // MARK: - 序列化

    /// 将对象写入 UTF-8 JSON 数据，默认使用紧凑格式。
    public static func data(
        from object: Any,
        options: JSONSerialization.WritingOptions = [.fragmentsAllowed]
    ) throws -> Data {
        // 非法对象可能触发 Objective-C 异常，Swift 的 catch 无法捕获。
        guard isValidJSONObject(object: object, options: options) else {
            throw JSONParserError.invalidJSONObject
        }
        do {
            return try JSONSerialization.data(withJSONObject: object, options: options)
        } catch {
            throw JSONParserError.encodingFailed(underlying: error)
        }
    }

    /// 将对象写成 JSON 字符串，默认使用紧凑格式。
    public static func string(
        from object: Any,
        options: JSONSerialization.WritingOptions = [.fragmentsAllowed]
    ) throws -> String {
        let data = try data(from: object, options: options)
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: - 校验

    /// 检查字符串的内容能否按给定选项解析为 JSON。
    public static func isValidJSON(
        string: String,
        options: JSONSerialization.ReadingOptions = [.fragmentsAllowed]
    ) -> Bool {
        isValidJSON(data: Data(string.utf8), options: options)
    }

    /// 检查数据能否按给定选项解析为 JSON。
    public static func isValidJSON(
        data: Data,
        options: JSONSerialization.ReadingOptions = [.fragmentsAllowed]
    ) -> Bool {
        (try? object(from: data, options: options)) != nil
    }

    /// 检查 Swift 对象是否可按给定选项序列化为 JSON。
    public static func isValidJSONObject(
        object: Any,
        options: JSONSerialization.WritingOptions = [.fragmentsAllowed]
    ) -> Bool {
        // 系统校验仅接受顶层容器，用单元素数组校验基础类型及非有限数值。
        if options.contains(.fragmentsAllowed),
           object is NSString || object is NSNumber || object is NSNull {
            return JSONSerialization.isValidJSONObject([object])
        }
        return JSONSerialization.isValidJSONObject(object)
    }
}
