import Foundation

/// 固定本次提交的事件事实。
struct EventDraft {
    /// Custom Funcs

    func model(session: String, appVersion: String) -> QSApiEventModel {
        var values = history
        values.merge(extra) { _, current in current }
        if let source { values["source_page"] = .string(source) }
        if type == .pageIn || type == .pageOut { values["duration_ms"] = duration }
        if values["app_version"] == nil { values["app_version"] = .string(appVersion) }
        values["event_id"] = .string(reliableID ?? id.uuidString)
        values["session_id"] = nil
        return QSApiEventModel(sessionId: session, code: code, name: name, type: type,
                               belongPage: page, timestamp: time, extra: values)
    }

    /// Properties

    let id = UUID()
    let code: String
    let name: String
    let type: QSApiEventType
    let page: String?
    let time: Int64
    var history: [String: QSEventValue] = [:]
    var extra: [String: QSEventValue] = [:]
    var source: String?
    var duration: QSEventValue?
    var reliableID: String?
    var apiOnly = false
}
