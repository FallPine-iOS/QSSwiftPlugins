/// 只在当前进程内记录引导页的进入时间。由宿主负责监听前后台切换和防止重复跳转。
public enum QSLaunchShowManager {
    /// Custom Funcs

    /// 每次实际进入引导页时调用，重新开始计时。
    public static func markShown() {
        timer.restart()
    }

    /// 未记录时返回 false。达到间隔后持续返回 true，直到再次调用 markShown()。
    public static func needShow(interval: QSLaunchShowInterval = .hours(12)) -> Bool {
        interval.isDue(after: timer.elapsedSeconds())
    }

    /// Properties

    private static let timer = QSLaunchShowTimer()
}
