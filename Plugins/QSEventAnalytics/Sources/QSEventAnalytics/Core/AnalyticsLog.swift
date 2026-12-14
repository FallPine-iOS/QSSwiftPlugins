import QSLog

enum AnalyticsLog {
    static func debug(_ message: String) {
        #if DEBUG
        QSLog.debug(message: message, tag: "QSEventAnalytics")
        #endif
    }

    static func error(_ error: QSEventAnalyticsError) {
        QSLog.error(message: error.localizedDescription, tag: "QSEventAnalytics")
    }

    static func warning() {
        QSLog.warning(message: "埋点数据库已超过 100 MB，请检查上报情况。", tag: "QSEventAnalytics")
    }
}
