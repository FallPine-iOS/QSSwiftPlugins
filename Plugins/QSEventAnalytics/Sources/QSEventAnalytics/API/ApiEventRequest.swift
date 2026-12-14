import Foundation
import QSNetRequest

enum ApiEventRequest {
    static func makeBody(
        record: StoredEvent, userId: String, ip: String, country: String, city: String
    ) throws -> Data {
        let event = record.event
        guard let name = event.name, let type = event.type else { throw QSEventAnalyticsError.invalidEvent }
        let keys = record.names
        var content: Any = NSNull()
        if let extra = event.extra {
            let data = try JSONSerialization.data(withJSONObject: extra.mapValues(\.value), options: .sortedKeys)
            content = String(decoding: data, as: UTF8.self)
        }
        let fields: [String: Any] = [
            keys.sessionId: event.sessionId, keys.uuid: userId, keys.eventCode: event.code,
            keys.eventName: type.eventName(name: name), keys.eventType: type.typeCode,
            keys.eventTime: event.timestamp, keys.userIp: ip, keys.countryCode: country, keys.cityCode: city,
            keys.systemVersion: record.systemVersion, keys.appVersion: record.appVersion,
            keys.attrPage: event.belongPage ?? "", keys.eventContent: content, keys.env: record.environment
        ]
        return try JSONSerialization.data(withJSONObject: fields)
    }

    static func upload(api: String, body: Data) async throws {
        do {
            let response = try await NetRequest.requestData(
                url: api, method: .post, encoding: .data(body, contentType: "application/json")
            )
            try validate(status: response.statusCode, data: response.value)
        } catch let error as QSEventAnalyticsError {
            throw error
        } catch let error as NetRequestError {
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
