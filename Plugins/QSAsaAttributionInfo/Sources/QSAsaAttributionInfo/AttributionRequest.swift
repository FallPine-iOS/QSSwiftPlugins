import AdServices
import Foundation

/// 一轮查询独享 Token 和重试次数，结束时一起释放。
@available(macOS 12, *)
struct AttributionRequest {
    /// System Funcs

    init(session: URLSession, tokenProvider: @escaping @Sendable () async throws -> String) {
        self.session = session
        self.tokenProvider = tokenProvider
    }

    /// Custom Funcs

    mutating func getToken() async -> String? {
        while !Task.isCancelled {
            do {
                let token = try await tokenProvider()
                guard !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    await retry(reason: "Token 为空")
                    continue
                }
                return Task.isCancelled ? nil : token
            } catch AAAttributionError.platformNotSupported {
                return nil
            } catch {
                await retry(reason: "获取 Token 失败，错误码 \((error as NSError).code)")
            }
        }
        return nil
    }

    mutating func getData() async -> Data? {
        var token: String?
        var issuedAt = Date.distantPast
        while !Task.isCancelled {
            if token == nil || Self.isExpired(issuedAt: issuedAt, now: Date()) {
                token = await getToken()
                issuedAt = Date()
            }
            guard let tokenValue = token, !Task.isCancelled else { return nil }
            var request = URLRequest(url: Self.endpoint, cachePolicy: .reloadIgnoringLocalCacheData)
            request.httpMethod = "POST"
            request.setValue("text/plain", forHTTPHeaderField: "Content-Type")
            request.httpBody = Data(tokenValue.utf8)

            do {
                let (data, response) = try await session.data(for: request)
                guard let status = (response as? HTTPURLResponse)?.statusCode else {
                    await retry(reason: "无效 HTTP 响应")
                    continue
                }
                guard status == 200 else {
                    if status == 400 { token = nil }
                    await retry(reason: "HTTP \(status)")
                    continue
                }
                guard Self.dictionary(data: data) != nil else {
                    await retry(reason: "HTTP 200，归因数据无效")
                    continue
                }
                #if DEBUG
                print("[QSAsaAttributionInfo] HTTP 200，归因请求完成")
                #endif
                return data
            } catch {
                await retry(reason: "网络请求失败，错误码 \((error as NSError).code)")
            }
        }
        return nil
    }

    static func isExpired(issuedAt: Date, now: Date) -> Bool {
        let age = now.timeIntervalSince(issuedAt)
        return age < 0 || age >= 24 * 60 * 60
    }

    static func dictionary(data: Data) -> [String: Any]? {
        guard let result = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let flag = result["attribution"] as? NSNumber,
              CFGetTypeID(flag) == CFBooleanGetTypeID() else { return nil }
        return result
    }

    static func delaySeconds(retryCount: Int) -> UInt64 {
        let delays: [UInt64] = [5, 10, 20, 40, 60]
        return delays[min(retryCount, delays.count - 1)]
    }

    private mutating func retry(reason: @autoclosure () -> String) async {
        guard !Task.isCancelled else { return }
        let delay = Self.delaySeconds(retryCount: retryCount)
        retryCount += 1
        #if DEBUG
        print("[QSAsaAttributionInfo] \(reason())，第 \(retryCount) 次重试将在 \(delay) 秒后开始")
        #endif
        try? await Task.sleep(nanoseconds: delay * 1_000_000_000)
    }

    /// Properties

    private static let endpoint = URL(string: "https://api-adservices.apple.com/api/v1/")!
    private let session: URLSession
    private let tokenProvider: @Sendable () async throws -> String
    private var retryCount = 0
}
