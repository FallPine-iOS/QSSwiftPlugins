import Foundation

/// 栈内只保留路由上下文。Tab 根页面独立登记，只有可见实例参与计时。
struct PageTracker {
    /// Custom Funcs

    mutating func setBackground(value: Bool, now: TimeInterval) {
        guard background != value else { return }
        if value { elapsed += interval(now: now) }
        background = value
        started = value || current == nil ? nil : now
    }

    mutating func clear() {
        let wasBackground = background
        self = PageTracker()
        background = wasBackground
    }

    /// 回调晚于页面注册时，一并清除历史页面中首次识别出的动态值。
    mutating func removeDynamicValues(keys: Set<String>) {
        func cleaned(page: QSPageData) -> QSPageData {
            var result = page
            result.extra = page.extra?.filter { !keys.contains($0.key) }
            return result
        }
        current = current.map(cleaned)
        roots = roots.mapValues(cleaned)
        stacks = stacks.mapValues { $0.map(cleaned) }
    }

    mutating func transition(
        action: PageAction, now: TimeInterval, dynamicKeys: Set<String> = []
    ) -> (exit: QSPageData?, enter: QSPageData?) {
        let previous = current
        guard apply(action: action.excluding(keys: dynamicKeys)) else { return (nil, nil) }
        let next: QSPageData?
        if case .exit = action { next = nil } else { next = stacks[active]?.last }
        guard previous?.pageInstanceId != next?.pageInstanceId else { return (nil, nil) }

        var exit = previous
        exit?.extra?["duration_ms"] = .integer(Int((elapsed + interval(now: now)) * 1000))
        var enter = next
        if let source = previous?.code ?? lastExit {
            enter?.inferredSource = source
            enter?.extra?["source_page"] = .string(source)
        }
        lastExit = enter == nil ? previous?.code : nil
        current = enter
        elapsed = 0
        started = background || enter == nil ? nil : now
        return (exit, enter)
    }

    /// 先验证整个操作，拒绝过期通知时不改变栈、可见实例或计时。
    private mutating func apply(action: PageAction) -> Bool {
        switch action {
        case .push(let page):
            guard page.isValid, current?.pageInstanceId != page.pageInstanceId else { return false }
            if current == nil, stacks[active]?.last?.pageInstanceId == page.pageInstanceId { return true }
            guard !contains(id: page.pageInstanceId) else { return false }
            stacks[active, default: []].append(page)
        case .replace(let id, let page):
            guard current?.pageInstanceId == id, page.isValid, id != page.pageInstanceId else { return false }
            guard !contains(id: page.pageInstanceId) else {
                AnalyticsLog.error(.duplicatePageInstance)
                return false
            }
            _ = stacks[active]?.popLast()
            stacks[active, default: []].append(page)
        case .reset(let page):
            guard page.isValid else { return false }
            roots.removeAll()
            active = ""
            stacks = [active: [page]]
        case .back(let id, let target):
            guard current?.pageInstanceId == id, var stack = stacks[active],
                  stack.last?.pageInstanceId == id, stack.count > 1 else { return false }
            if let target {
                guard let index = stack.dropLast().firstIndex(where: { $0.pageInstanceId == target }) else { return false }
                stack.removeSubrange((index + 1)...)
            } else {
                stack.removeLast()
            }
            stacks[active] = stack
        case .exit(let id):
            guard current?.pageInstanceId == id else { return false }
            _ = stacks[active]?.popLast()
        case .tab(let root, let reset):
            guard root.isValid else { return false }
            // 全局重置到首页后允许用同一实例登记 Tab，保留已建立的栈和计时。
            if active.isEmpty, let first = stacks[active]?.first,
               first.pageInstanceId == root.pageInstanceId, first.code == root.code {
                let existing = stacks.removeValue(forKey: active)
                active = root.code
                roots[active] = first
                stacks[active] = reset ? [first] : existing
                return true
            }
            if let registered = roots[root.code], registered.pageInstanceId != root.pageInstanceId {
                AnalyticsLog.error(.staleTabRoot)
                return false
            }
            if roots[root.code] == nil, contains(id: root.pageInstanceId) { return false }
            if active.isEmpty { stacks.removeValue(forKey: active) }
            active = root.code
            if reset || stacks[active]?.isEmpty != false {
                roots[active] = root
                stacks[active] = [root]
            }
        case .resetTab(let code, let newRootId):
            guard var root = roots[code] else { return false }
            if let newRootId, newRootId != root.pageInstanceId {
                guard !contains(id: newRootId) else { return false }
                root = QSPageData(pageInstanceId: newRootId, code: code, name: root.name, extra: root.extra)
                guard root.isValid else { return false }
                roots[code] = root
            }
            stacks[code] = [root]
            return active == code
        }
        return true
    }

    private func contains(id: String) -> Bool {
        roots.values.contains { $0.pageInstanceId == id } ||
            stacks.values.contains { stack in stack.contains { $0.pageInstanceId == id } }
    }

    private func interval(now: TimeInterval) -> TimeInterval {
        guard let started else { return 0 }
        return max(0, now - started)
    }

    /// Properties

    private(set) var current: QSPageData?
    private var roots: [String: QSPageData] = [:]
    private var stacks: [String: [QSPageData]] = [:]
    private var active = ""
    private var lastExit: String?
    private var started: TimeInterval?
    private var elapsed: TimeInterval = 0
    private var background = false
}
