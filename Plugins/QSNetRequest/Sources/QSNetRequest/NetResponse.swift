import Foundation

/// 成功响应。headers 保留系统返回的字段名。
public struct NetResponse<Value> {
    /// Custom Funcs

    func decoded<T>(
        onFailure: (Error, Int, Data) -> NetRequestError,
        decode: (Data) throws -> T
    ) throws -> NetResponse<T> where Value == Data {
        guard !value.isEmpty else { throw NetRequestError.emptyResponse(statusCode: statusCode) }
        let decoded: T
        do {
            decoded = try decode(value)
        } catch {
            throw onFailure(error, statusCode, value)
        }
        guard !Task.isCancelled else { throw NetRequestError.cancelled }
        return NetResponse<T>(value: decoded, statusCode: statusCode, headers: headers)
    }

    /// Properties

    public let value: Value
    public let statusCode: Int
    public let headers: [String: String]
}

extension NetResponse: Sendable where Value: Sendable {}
