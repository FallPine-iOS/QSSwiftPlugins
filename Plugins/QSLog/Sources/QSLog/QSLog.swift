/// 同步输出到控制台。被过滤的消息不会求值。
public enum QSLog {
    /// Custom Funcs

    public static func debug(
        message: @autoclosure () -> Any?, tag: String? = nil,
        file: String = #fileID, function: String = #function, line: UInt = #line
    ) {
        log(level: .debug, message: message, tag: tag, file: file, function: function, line: line)
    }

    public static func info(
        message: @autoclosure () -> Any?, tag: String? = nil,
        file: String = #fileID, function: String = #function, line: UInt = #line
    ) {
        log(level: .info, message: message, tag: tag, file: file, function: function, line: line)
    }

    public static func warning(
        message: @autoclosure () -> Any?, tag: String? = nil,
        file: String = #fileID, function: String = #function, line: UInt = #line
    ) {
        log(level: .warning, message: message, tag: tag, file: file, function: function, line: line)
    }

    public static func error(
        message: @autoclosure () -> Any?, tag: String? = nil,
        file: String = #fileID, function: String = #function, line: UInt = #line
    ) {
        log(level: .error, message: message, tag: tag, file: file, function: function, line: line)
    }

    private static func log(
        level: QSLogLevel, message: () -> Any?, tag: String?,
        file: String, function: String, line: UInt
    ) {
        guard configuration.shouldLog(level: level) else { return }
        let entry = QSLogFormatter.format(
            level: level, message: message(), tag: tag, file: file, function: function, line: line
        )
        print(entry)
    }

    /// Properties

    /// Debug 默认开启，Release 默认关闭。两种构建均可手动切换。
    public static var isEnabled: Bool {
        get { configuration.isEnabled }
        set { configuration.isEnabled = newValue }
    }

    /// 只打印大于或等于此级别的日志，默认 .debug。
    public static var minimumLevel: QSLogLevel {
        get { configuration.minimumLevel }
        set { configuration.minimumLevel = newValue }
    }

    private static let configuration = QSLogConfiguration()
}
