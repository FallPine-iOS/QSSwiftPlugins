struct PageTracker {
    /// 只从 API 通道调用。补出的离开事件不再进入统一分发入口。
    mutating func record(event: QSApiEventModel) -> QSApiEventModel? {
        if event.type == .pageOut, current?.code == event.code { current = nil }
        guard event.type == .pageIn, let name = event.name else { return nil }
        let previous = current
        current = QSPageData(code: event.code, name: name, extra: event.extra)
        guard let previous else { return nil }
        return QSApiEventModel(
            sessionId: event.sessionId, code: previous.code, name: previous.name, type: .pageOut,
            belongPage: previous.code, timestamp: event.timestamp == .min ? .min : event.timestamp - 1,
            extra: previous.extra
        )
    }

    private(set) var current: QSPageData?
}
