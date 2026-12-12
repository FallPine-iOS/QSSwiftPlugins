import Foundation

/// 网络、解码及文件错误。错误描述不包含请求凭据和响应正文。
public enum NetRequestError: LocalizedError {
    case invalidURL
    case invalidParameters
    case requestFailed(underlying: Error, statusCode: Int?, responseData: Data?)
    case httpStatus(code: Int, data: Data?)
    case emptyResponse(statusCode: Int)
    case jsonParsingFailed(underlying: Error, statusCode: Int, data: Data)
    case modelDecodingFailed(underlying: Error, statusCode: Int, data: Data)
    case fileAlreadyExists
    case fileError(underlying: Error, statusCode: Int? = nil)
    case cancelled

    /// Properties

    public var statusCode: Int? {
        switch self {
        case .requestFailed(_, let code, _), .fileError(_, let code):
            return code
        case .httpStatus(let code, _), .emptyResponse(let code),
             .jsonParsingFailed(_, let code, _), .modelDecodingFailed(_, let code, _):
            return code
        default:
            return nil
        }
    }

    public var underlyingError: Error? {
        switch self {
        case .requestFailed(let error, _, _), .jsonParsingFailed(let error, _, _),
             .modelDecodingFailed(let error, _, _), .fileError(let error, _):
            return error
        default:
            return nil
        }
    }

    public var responseData: Data? {
        switch self {
        case .requestFailed(_, _, let data), .httpStatus(_, let data):
            return data
        case .jsonParsingFailed(_, _, let data), .modelDecodingFailed(_, _, let data):
            return data
        default:
            return nil
        }
    }

    public var errorDescription: String? {
        switch self {
        case .invalidURL: return "请提供有效的 HTTP 或 HTTPS 地址。"
        case .invalidParameters: return "请检查请求参数、请求体或超时时间。"
        case .requestFailed: return "网络请求失败。"
        case .httpStatus(let code, _): return "服务器返回 HTTP \(code)。"
        case .emptyResponse: return "服务器未返回预期的内容。"
        case .jsonParsingFailed: return "JSON 解析失败。"
        case .modelDecodingFailed: return "模型解码失败。"
        case .fileAlreadyExists: return "目标文件已存在。"
        case .fileError: return "文件读写失败。"
        case .cancelled: return "请求已取消。"
        }
    }
}
