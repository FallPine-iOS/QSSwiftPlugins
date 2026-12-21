enum PageAction: Sendable {
    case push(QSPageData)
    case replace(current: String, page: QSPageData)
    case reset(QSPageData)
    case back(current: String, target: String?)
    case exit(String)
    case tab(QSPageData, reset: Bool)
    case resetTab(code: String, newRootId: String?)
}

extension PageAction {
    /// 页面栈不保留由动态回调提供的字段。
    func excluding(keys: Set<String>) -> PageAction {
        guard !keys.isEmpty else { return self }
        func filtered(page: QSPageData) -> QSPageData {
            var value = page
            value.extra = page.extra?.filter { !keys.contains($0.key) }
            return value
        }
        switch self {
        case .push(let page): return .push(filtered(page: page))
        case .replace(let id, let page): return .replace(current: id, page: filtered(page: page))
        case .reset(let page): return .reset(filtered(page: page))
        case .tab(let root, let reset): return .tab(filtered(page: root), reset: reset)
        default: return self
        }
    }
}
