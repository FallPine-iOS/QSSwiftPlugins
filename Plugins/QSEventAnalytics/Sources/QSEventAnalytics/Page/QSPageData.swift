import Foundation

public struct QSPageData: Sendable {
    /// System Funcs

    init(pageInstanceId: String, code: String, name: String, extra: [String: QSEventValue]? = nil) {
        self.pageInstanceId = pageInstanceId
        self.code = code
        self.name = name
        self.extra = extra?.validFields() ?? [:]
        self.extra?["duration_ms"] = nil
        self.extra?["event_id"] = nil
    }

    /// Properties

    var inferredSource: String?
    public let pageInstanceId: String
    public let code: String
    public let name: String
    public internal(set) var extra: [String: QSEventValue]?

    var isValid: Bool {
        !pageInstanceId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            QSApiEventModel.validCode(code: "page_out_" + code) && !code.isEmpty &&
            !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            extra?.values.allSatisfy(\.isValid) != false
    }
}
