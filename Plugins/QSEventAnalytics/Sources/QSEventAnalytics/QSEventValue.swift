import Foundation

/// 入参保留业务类型，API 统一转换为字符串或数值。
public enum QSEventValue: Codable, Sendable, Equatable,
    ExpressibleByStringLiteral, ExpressibleByIntegerLiteral, ExpressibleByFloatLiteral,
    ExpressibleByBooleanLiteral, ExpressibleByArrayLiteral {
    case string(String)
    case integer(Int)
    case double(Double)
    case bool(Bool)
    case strings([String])

    /// System Funcs

    public init(stringLiteral value: String) { self = .string(value) }
    public init(integerLiteral value: Int) { self = .integer(value) }
    public init(floatLiteral value: Double) { self = .double(value) }
    public init(booleanLiteral value: Bool) { self = .bool(value) }
    public init(arrayLiteral elements: String...) { self = .strings(elements) }

    /// Properties

    var value: Any {
        get throws {
            switch self {
            case .string(let value): return value
            case .integer(let value): return value
            case .double(let value): return value
            case .bool(let value): return value ? 1 : 0
            case .strings(let values): return String(decoding: try JSONEncoder().encode(values), as: UTF8.self)
            }
        }
    }

    var isValid: Bool {
        if case .double(let number) = self { return number.isFinite }
        return true
    }
}

extension Dictionary where Key == String, Value == QSEventValue {
    /// 可选字段异常不改变事件本身的有效性，不记录字段名和原始值。
    func validFields() -> Self {
        let valid = filter { !$0.key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.value.isValid }
        if valid.count != count { AnalyticsLog.error(.invalidExtraField) }
        return valid
    }
}
