public enum QSApiEventType: String, Codable, Sendable, CaseIterable {
    case appLaunch, appOut, pageIn, pageOut, dialogShow, dialogClose, expose, click, valueChange
    case gesture, taskStart, taskSuccess, taskFailure, taskCancel, stateChange, error

    /// Custom Funcs

    public func eventName(name: String) -> String {
        switch self {
        case .appLaunch, .appOut: name
        case .pageIn: "进入-【\(name)】"
        case .pageOut: "离开-【\(name)】"
        case .dialogShow: "显示-【\(name)】"
        case .dialogClose: "关闭-【\(name)】"
        case .expose: "元素曝光-\(name)"
        case .click: "点击-\(name)"
        case .valueChange: "值改变-\(name)"
        case .gesture: "手势操作-\(name)"
        case .taskStart: "任务开始-\(name)"
        case .taskSuccess: "任务成功-\(name)"
        case .taskFailure: "任务失败-\(name)"
        case .taskCancel: "任务取消-\(name)"
        case .stateChange: "状态-\(name)"
        case .error: "错误-\(name)"
        }
    }

    /// Properties

    public var typeCode: String {
        switch self {
        case .appLaunch, .pageIn, .dialogShow: "in"
        case .appOut, .pageOut, .dialogClose: "out"
        case .click, .valueChange: "click"
        case .error: "error"
        default: "load"
        }
    }
}
