import Foundation
@testable import QSEventAnalytics

enum ExampleEvent {
    static func names(first: String = "sid") -> QSApiParameterNameModel {
        QSApiParameterNameModel(
            sessionId: first, uuid: "uid", eventCode: "code", eventName: "name", eventType: "type",
            eventTime: "ts", userIp: "ip", countryCode: "country", cityCode: "city", systemVersion: "os",
            appVersion: "app", attrPage: "page", eventContent: "content", env: "environment"
        )
    }

    static func model(
        code: String = "home", type: QSApiEventType? = .click,
        extra: [String: QSEventValue]? = nil, timestamp: Int64 = 1234
    ) -> QSApiEventModel {
        QSApiEventModel(sessionId: "original", code: code, name: "首页", type: type,
                        belongPage: nil, timestamp: timestamp, extra: extra)
    }

    static func record(extra: [String: QSEventValue]? = nil) -> StoredEvent {
        let id = UUID()
        var values = extra ?? [:]
        if values["event_id"] == nil { values["event_id"] = .string(id.uuidString) }
        return StoredEvent(id: id, api: "https://example.invalid/events", names: names(), event: model(extra: values),
                    systemVersion: "iOS 15", appVersion: "1.0", environment: "dev")
    }
}
