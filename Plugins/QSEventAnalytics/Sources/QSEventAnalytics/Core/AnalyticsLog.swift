import QSLog

enum AnalyticsLog {
    static func apiResult(event: QSApiEventModel, error: QSEventAnalyticsError?) {
        if let error {
            QSLog.error(
                message: "接口打点失败 | \(eventDescription(event: event)) | \(error.localizedDescription)",
                tag: "QSEventAnalytics"
            )
        } else {
            QSLog.info(message: "接口打点成功 | \(eventDescription(event: event))", tag: "QSEventAnalytics")
        }
    }

    private static func eventDescription(event: QSApiEventModel) -> String {
        let name = event.name ?? ""
        return "\(event.code) | \(event.type?.eventName(name: name) ?? name)"
    }

    static func error(_ error: QSEventAnalyticsError) {
        QSLog.error(message: error.localizedDescription, tag: "QSEventAnalytics")
    }

    static func warning() {
        QSLog.warning(message: "埋点数据库已超过 100 MB，请检查上报情况。", tag: "QSEventAnalytics")
    }
}
