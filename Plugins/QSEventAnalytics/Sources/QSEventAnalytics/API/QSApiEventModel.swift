import Foundation

/// 事件产生时固定的参数快照。
public struct QSApiEventModel: Codable, Sendable, Equatable {
    /// Custom Funcs

    static func validCode(code: String) -> Bool {
        guard let first = code.utf8.first, (97...122).contains(first), code.utf8.count <= 40 else { return false }
        return code.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 95 }
    }

    static func validIdentity(code: String, name: String, type: QSApiEventType) -> Bool {
        validCode(code: code) && !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            ((code == "app_launch") == (type == .appLaunch))
    }

    /// Properties

    public let sessionId: String
    public let code: String
    public let name: String?
    public let type: QSApiEventType?
    public let belongPage: String?
    public let timestamp: Int64
    public let extra: [String: QSEventValue]?

    var isValid: Bool {
        guard let name, let type else { return false }
        return Self.validIdentity(code: code, name: name, type: type) && extra?.values.allSatisfy(\.isValid) != false
    }
}
