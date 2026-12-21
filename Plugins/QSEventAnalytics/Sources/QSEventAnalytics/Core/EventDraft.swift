import Foundation

/// 先固定本次提交的事实，随后才能读取宿主动态参数。
struct EventDraft {
    /// Custom Funcs

    func model(session: String, common: [String: QSEventValue], dynamicKeys: Set<String>) -> QSApiEventModel {
        var values = history.filter { !dynamicKeys.contains($0.key) }
        values.merge(extra) { _, current in current }
        values.merge(common) { _, dynamic in dynamic }
        if let source { values["source_page"] = .string(source) }
        if type == .pageIn || type == .pageOut { values["duration_ms"] = duration }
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
}
