import Foundation

actor QSIpLocationService {
    /// System Funcs

    init(session: URLSession, cache: QSIpLocationCache) {
        self.session = session
        self.cache = cache
    }

    /// Custom Funcs

    func getIpLocation() async -> QSIpLocationModel? {
        if let pending { return await pending.value }

        // 由共享任务在返回前清空引用，避免等待方结束时误清理下一次查询。
        let task = Task {
            defer { pending = nil }
            return await loadLocation()
        }
        pending = task
        return await task.value
    }

    private func loadLocation() async -> QSIpLocationModel? {
        cache.clearLegacyKeys()
        if let model = cache.read() { return model }

        for address in Self.providers {
            guard let url = URL(string: address) else { continue }
            // 只使用插件管理的缓存，避免 URLCache 再次返回过期的出口地址。
            let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
            guard let (data, response) = try? await session.data(for: request),
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  let model = QSIpLocationModel.validated(data: data) else { continue }
            cache.write(model: model)
            return model
        }
        return nil
    }

    /// Properties

    private let session: URLSession
    private let cache: QSIpLocationCache
    private var pending: Task<QSIpLocationModel?, Never>?

    private static let providers = [
        "https://free.freeipapi.com/api/json/",
        "https://ipinfo.io/json",
        "https://ipv4-check-perf.radar.cloudflare.com/api/info",
        "https://ipapi.co/json/",
        "http://ip-api.com/json/"
    ]
}
