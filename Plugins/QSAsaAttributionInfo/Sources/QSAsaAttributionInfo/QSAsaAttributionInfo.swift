#if os(iOS) || os(macOS) || os(visionOS)
import AdServices
import Foundation

/// Apple Ads 广告归因。平台不支持或调用方取消时返回 nil，其他错误持续重试。
public enum QSAsaAttributionInfo {
    /// Custom Funcs

    /// 单独获取 Token，供业务服务器查询归因。
    public static func getAttributionToken() async -> String? {
        await tokenRequest.value {
            var request = makeRequest()
            return await request.getToken()
        }
    }

    #if compiler(>=6.0)
    /// 获取 Apple 原始响应字典，attribution 为 false 也是有效结果。
    public static func getAttributionInfo() async -> sending [String: Any]? {
        guard let data = await getData() else { return nil }
        return AttributionRequest.dictionary(data: data)
    }
    #else
    /// 获取 Apple 原始响应字典，attribution 为 false 也是有效结果。
    public static func getAttributionInfo() async -> [String: Any]? {
        guard let data = await getData() else { return nil }
        return AttributionRequest.dictionary(data: data)
    }
    #endif

    private static func getData() async -> Data? {
        await infoRequest.value {
            var request = makeRequest()
            return await request.getData()
        }
    }

    private static func makeRequest() -> AttributionRequest {
        AttributionRequest(session: session) {
            // 系统接口是同步的，放到后台队列，避免阻塞主线程和 Swift 并发线程池。
            try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .utility).async {
                    continuation.resume(with: Result { try AAAttribution.attributionToken() })
                }
            }
        }
    }

    /// Properties

    private static let tokenRequest = SharedRequest<String>()
    private static let infoRequest = SharedRequest<Data>()
    private static let session = URLSession(configuration: .ephemeral)
}
#endif
