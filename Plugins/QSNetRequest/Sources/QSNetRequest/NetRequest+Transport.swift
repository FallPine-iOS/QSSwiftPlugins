import Foundation
import Alamofire

extension NetRequest {
    /// Custom Funcs

    static func perform<Value>(
        url: String, method: NetMethod, headers: [String: String], timeout: TimeInterval?,
        isTransfer: Bool = false, operation: (URLRequest) async throws -> NetResponse<Value>
    ) async throws -> NetResponse<Value> {
        guard !Task.isCancelled else { throw NetRequestError.cancelled }
        guard let url = URL(string: url), let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme), let host = url.host, !host.isEmpty else {
            throw NetRequestError.invalidURL
        }
        let config = settings.snapshot(host: host, isTransfer: isTransfer)
        let interval = timeout ?? config.timeout
        guard interval.isFinite, interval > 0 else { throw NetRequestError.invalidParameters }
        var request = URLRequest(url: url, timeoutInterval: interval)
        request.httpMethod = method.rawValue
        request.allHTTPHeaderFields = config.headers.dictionary
        for (name, value) in headers {
            request.setValue(value, forHTTPHeaderField: name)
        }

        #if DEBUG
        let start = ProcessInfo.processInfo.systemUptime
        var status: Int?
        var failure: NetRequestError?
        defer {
            if config.debug {
                let elapsed = ProcessInfo.processInfo.systemUptime - start
                let message = logMessage(method: method, url: url, status: status, elapsed: elapsed, error: failure)
                print(message)
            }
        }
        #endif
        do {
            let response = try await operation(request)
            #if DEBUG
            status = response.statusCode
            #endif
            return response
        } catch {
            let failureReason = error as? NetRequestError
                ?? .requestFailed(underlying: error, statusCode: nil, responseData: nil)
            #if DEBUG
            failure = failureReason
            status = failureReason.statusCode
            #endif
            throw failureReason
        }
    }

    static func receive(request: DataRequest) async throws -> NetResponse<Data> {
        let result = await request.serializingData(automaticallyCancelling: true).response
        let response = try validate(response: result.response, error: result.error, data: result.data)
        return NetResponse(value: try result.result.get(), statusCode: response.statusCode, headers: response.headers.dictionary)
    }

    static func validate(response: HTTPURLResponse?, error: AFError?, data: @autoclosure () -> Data?) throws -> HTTPURLResponse {
        if Task.isCancelled || error?.isExplicitlyCancelledError == true { throw NetRequestError.cancelled }
        if let code = response?.statusCode, !(200..<300).contains(code) {
            throw NetRequestError.httpStatus(code: code, data: data())
        }
        if let error {
            if case .responseSerializationFailed(reason: .inputDataNilOrZeroLength) = error, let response {
                throw NetRequestError.emptyResponse(statusCode: response.statusCode)
            }
            if error.isDownloadedFileMoveError || error.isMultipartEncodingError {
                throw NetRequestError.fileError(underlying: error, statusCode: response?.statusCode)
            }
            throw NetRequestError.requestFailed(underlying: error, statusCode: response?.statusCode, responseData: data())
        }
        guard let response else {
            throw NetRequestError.requestFailed(underlying: URLError(.badServerResponse), statusCode: nil, responseData: data())
        }
        return response
    }

    #if DEBUG
    /// 仅记录来源，不拼接路径、参数、凭据、正文或底层错误文本。
    static func logMessage(method: NetMethod, url: URL, status: Int?, elapsed: TimeInterval, error: NetRequestError?) -> String {
        let origin = "\(url.scheme ?? "")://\(url.host ?? "")" + (url.port.map { ":\($0)" } ?? "")
        let code = status.map(String.init) ?? "-"
        return "[QSNetRequest] \(method.rawValue) \(origin)/… HTTP \(code) \(Int(elapsed * 1000))ms \(error?.errorDescription ?? "")"
    }
    #endif

    /// Properties

    // 跨主机或协议跳转时，不向新地址转发初始请求携带的凭据与自定义字段。
    static let session = Session(redirectHandler: Redirector.modify { task, request, response in
        var redirected = request
        if response.url?.host?.lowercased() != request.url?.host?.lowercased() ||
            response.url?.scheme?.lowercased() != request.url?.scheme?.lowercased() {
            for (name, _) in task.originalRequest?.allHTTPHeaderFields ?? [:] {
                redirected.setValue(nil, forHTTPHeaderField: name)
            }
        }
        return redirected
    })
}
