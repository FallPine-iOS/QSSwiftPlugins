public enum QSApiEventType: String, Codable, Sendable, CaseIterable {
    case appLaunch, pageIn, pageOut, dialogShow, dialogClose, expose, click, valueChange
    case gesture, taskStart, taskSuccess, taskFailure, taskCancel, stateChange

    /// Custom Funcs

    public func eventName(name: String) -> String { "\(title)-\(name)" }

    /// Properties

    public var typeCode: String {
        switch self {
        case .appLaunch, .pageIn, .dialogShow: "in"
        case .pageOut, .dialogClose: "out"
        case .click, .valueChange: "click"
        default: "load"
        }
    }

    private var title: String {
        switch self {
        case .appLaunch: "启动"
        case .pageIn: "页面进入"
        case .pageOut: "页面离开"
        case .dialogShow: "弹窗显示"
        case .dialogClose: "弹窗关闭"
        case .expose: "元素曝光"
        case .click: "点击"
        case .valueChange: "值改变"
        case .gesture: "手势操作"
        case .taskStart: "任务开始"
        case .taskSuccess: "任务成功"
        case .taskFailure: "任务失败"
        case .taskCancel: "任务取消"
        case .stateChange: "状态改变"
        }
    }
}
