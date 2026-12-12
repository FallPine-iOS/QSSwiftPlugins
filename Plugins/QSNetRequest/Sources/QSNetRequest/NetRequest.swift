import Foundation
import Alamofire
import QSJSONParser
import QSModelConvert

/// 异步 HTTP 请求。使用调用方的 Task 取消请求。
public enum NetRequest {
    /// Custom Funcs

    /// 配置超时秒数和调试日志，不影响公共请求头及已经发出的请求。
    public static func configure(
        requestTimeout: TimeInterval = 30,
        transferTimeout: TimeInterval = 120,
        debugLogging: Bool = false
    ) throws {
        try settings.configure(requestTimeout: requestTimeout, transferTimeout: transferTimeout, debugLogging: debugLogging)
    }

    /// 按完整主机名更新公共请求头。值为 nil 时移除对应字段，未指定的字段保持不变。
    public static func updateGlobalHeaders(headers: [String: String?], forHosts hosts: [String]) {
        settings.update(headers: headers, forHosts: hosts)
    }

    /// 请求原始数据，HEAD、204 和 205 允许返回空 Data。
    public static func requestData(
        url: String,
        method: NetMethod = .get,
        parameters: [String: any Sendable]? = nil,
        encoding: NetEncoding = .url,
        headers: [String: String] = [:],
        timeout: TimeInterval? = nil
    ) async throws -> NetResponse<Data> {
        try await request(
            url: url, method: method, parameters: parameters, encoding: encoding, headers: headers, timeout: timeout
        ) { $0 }
    }

    /// 按 QSJSONParser 的默认规则解析，支持顶层基础值和 NSNull。
    public static func requestJSON(
        url: String,
        method: NetMethod = .get,
        parameters: [String: any Sendable]? = nil,
        encoding: NetEncoding = .url,
        headers: [String: String] = [:],
        timeout: TimeInterval? = nil
    ) async throws -> sending NetResponse<Any> {
        try await request(
            url: url, method: method, parameters: parameters, encoding: encoding, headers: headers, timeout: timeout
        ) { response in
            try response.decoded(onFailure: NetRequestError.jsonParsingFailed) { data in
                try JSONParser.object(from: data)
            }
        }
    }

    /// 直接从响应数据解码模型或模型数组，不经过中间 JSON 对象。
    public static func requestModel<T: Decodable>(
        url: String,
        type: T.Type,
        method: NetMethod = .get,
        parameters: [String: any Sendable]? = nil,
        encoding: NetEncoding = .url,
        headers: [String: String] = [:],
        timeout: TimeInterval? = nil,
        decoder: JSONDecoder = JSONDecoder()
    ) async throws -> NetResponse<T> {
        try await request(
            url: url, method: method, parameters: parameters, encoding: encoding, headers: headers, timeout: timeout
        ) { response in
            try response.decoded(onFailure: NetRequestError.modelDecodingFailed) { data in
                try ModelConvert.decode(type: type, from: data, decoder: decoder)
            }
        }
    }

    private static func request<Value>(
        url: String, method: NetMethod, parameters: [String: any Sendable]?, encoding: NetEncoding,
        headers: [String: String], timeout: TimeInterval?,
        transform: (NetResponse<Data>) throws -> NetResponse<Value>
    ) async throws -> NetResponse<Value> {
        try await perform(url: url, method: method, headers: headers, timeout: timeout) { request in
            let encoded = try encode(request: request, parameters: parameters, encoding: encoding)
            let response = try await receive(request: session.request(encoded))
            return try transform(response)
        }
    }

    private static func encode(
        request: URLRequest, parameters: [String: any Sendable]?, encoding: NetEncoding
    ) throws -> URLRequest {
        var request = request
        let contentType: String
        switch encoding {
        case .url:
            return try URLEncoding.default.encode(request, with: parameters)
        case .json:
            return try JSONEncoding.default.encode(request, with: parameters)
        case .text(let text):
            request.httpBody = Data(text.utf8)
            contentType = "text/plain; charset=utf-8"
        case .data(let data, let mimeType):
            request.httpBody = data
            contentType = mimeType
        }
        guard parameters?.isEmpty != false else { throw NetRequestError.invalidParameters }
        if request.value(forHTTPHeaderField: "Content-Type") == nil {
            request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        }
        return request
    }

    /// Properties

    static let settings = NetSettings()
}
