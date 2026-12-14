import Foundation

/// 本地持久化使用带类型的枚举，发往两个通道时还原成原生值。
public enum QSEventValue: Codable, Sendable, Equatable,
    ExpressibleByStringLiteral, ExpressibleByIntegerLiteral, ExpressibleByFloatLiteral {
    case string(String)
    case integer(Int)
    case double(Double)

    public init(stringLiteral value: String) { self = .string(value) }
    public init(integerLiteral value: Int) { self = .integer(value) }
    public init(floatLiteral value: Double) { self = .double(value) }

    var value: Any {
        switch self {
        case .string(let value): value
        case .integer(let value): value
        case .double(let value): value
        }
    }

    var isValid: Bool {
        if case .double(let number) = self { return number.isFinite }
        return true
    }
}
