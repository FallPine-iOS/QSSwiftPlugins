import Foundation

/// 由查询服务串行访问。原生键与 Flutter 默认的 flutter. 前缀空间隔离。
struct QSIpLocationCache {
    /// System Funcs

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    /// Custom Funcs

    func clearLegacyKeys() {
        for key in Self.legacyKeys where defaults.object(forKey: key) != nil {
            defaults.removeObject(forKey: key)
        }
    }

    func read(now: Date = Date()) -> QSIpLocationModel? {
        let milliseconds = Int64(now.timeIntervalSince1970 * 1000)
        guard let time = defaults.object(forKey: Self.timeKey) as? Int64,
              time > 0, time <= milliseconds, milliseconds - time <= Self.duration,
              let json = defaults.object(forKey: Self.modelKey) as? String else { return nil }
        return QSIpLocationModel.validated(data: Data(json.utf8))
    }

    func write(model: QSIpLocationModel) {
        guard let data = try? JSONEncoder().encode(model) else { return }
        let json = String(decoding: data, as: UTF8.self)
        // 先使旧时间戳失效，确认模型已写入后才标记新缓存有效。
        defaults.set(0, forKey: Self.timeKey)
        guard defaults.object(forKey: Self.timeKey) as? Int64 == 0 else { return }
        defaults.set(json, forKey: Self.modelKey)
        guard defaults.string(forKey: Self.modelKey) == json else { return }
        defaults.set(Int64(Date().timeIntervalSince1970 * 1000), forKey: Self.timeKey)
    }

    /// Properties

    private let defaults: UserDefaults
    private static let duration: Int64 = 24 * 60 * 60 * 1000
    private static let modelKey = "kQSIpLocationModelKey"
    private static let timeKey = "kQSIpLocationModelLoadTimeKey"
    private static let legacyKeys = [
        "ipLoactionModelKey", "ipLoactionModelLoadTimeKey",
        "kPublicIpKey", "kPublicIpLoadTimeKey",
        "kIpLocationModelKey", "kIpLocationModelLoadTimeKey",
        "kIpLoacationKey", "kIpLoacationLoadTimeKey"
    ]
}
