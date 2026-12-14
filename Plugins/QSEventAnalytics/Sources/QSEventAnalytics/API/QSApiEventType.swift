public enum QSApiEventType: String, Codable, Sendable, CaseIterable {
    case appIn, appOut, pageIn, pageOut, click, valueChange, load, show, close, state, error

    public func eventName(name: String) -> String {
        switch self {
        case .appIn, .appOut: name
        case .pageIn: "进入-【\(name)】"
        case .pageOut: "离开-【\(name)】"
        case .click: "点击-\(name)"
        case .valueChange: "值改变-\(name)"
        case .load: "加载-\(name)"
        case .show: "显示-【\(name)】"
        case .close: "关闭-【\(name)】"
        case .state: "状态-\(name)"
        case .error: "错误-\(name)"
        }
    }

    public var typeCode: String {
        switch self {
        case .appIn, .pageIn, .show: "in"
        case .appOut, .pageOut, .close: "out"
        case .click, .valueChange: "click"
        case .load, .state: "load"
        case .error: "error"
        }
    }
}
