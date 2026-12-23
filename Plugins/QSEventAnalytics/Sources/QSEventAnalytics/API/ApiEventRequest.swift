import Foundation
import QSNetRequest

enum ApiEventRequest {
    static func makeBody(
        record: StoredEvent, userId: String, ip: String, country: String, city: String
    ) throws -> Data {
        let event = record.event
        guard let name = event.name, let type = event.type else { throw QSEventAnalyticsError.invalidEvent }
        guard let keys = record.names else { throw QSEventAnalyticsError.invalidParameterNames }
        var extra = event.extra ?? [:]
        if extra["app_version"] == nil { extra["app_version"] = .string(record.appVersion) }
        extra["event_id"] = .string(record.eventID)
        let values = try extra.mapValues { try $0.value }
        let data = try JSONSerialization.data(withJSONObject: values, options: .sortedKeys)
        let content = String(decoding: data, as: UTF8.self)
        let fields: [String: Any] = [
            keys.sessionId: event.sessionId, keys.uuid: userId, keys.eventCode: event.code,
            keys.eventName: type.eventName(name: name), keys.eventType: type.typeCode,
            keys.eventTime: event.timestamp, keys.userIp: ip, keys.countryCode: country, keys.cityCode: city,
            keys.systemVersion: record.systemVersion, keys.appVersion: record.appVersion,
            keys.attrPage: event.belongPage ?? "", keys.eventContent: content, keys.env: record.environment
        ]
        return try JSONSerialization.data(withJSONObject: fields)
    }

    static func upload(api: String, body: Data, token: ChannelVersion) async throws {
        guard token.isActive, !Task.isCancelled else { throw CancellationError() }
        do {
            let response = try await NetRequest.requestData(
                url: api, method: .post, encoding: .data(body, contentType: "application/json")
            )
            try validate(status: response.statusCode, data: response.value)
        } catch let error as QSEventAnalyticsError {
            throw error
        } catch let error as NetRequestError {
            if case .invalidURL = error { throw QSEventAnalyticsError.invalidURL }
            if case .invalidParameters = error { throw QSEventAnalyticsError.invalidEvent }
            if let status = error.statusCode, status != 200 { throw QSEventAnalyticsError.httpStatus(status) }
            if case .emptyResponse = error { throw QSEventAnalyticsError.invalidResponse }
            throw QSEventAnalyticsError.network
        } catch {
            throw QSEventAnalyticsError.network
        }
    }

    static func validate(status: Int, data: Data) throws {
        guard status == 200 else { throw QSEventAnalyticsError.httpStatus(status) }
        struct Response: Decodable { let code: Int }
        guard let response = try? JSONDecoder().decode(Response.self, from: data) else {
            throw QSEventAnalyticsError.invalidResponse
        }
        guard response.code == 0 else { throw QSEventAnalyticsError.businessCode(response.code) }
    }
}
