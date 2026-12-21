import Foundation

/// 每个范围单独记录最近一次清理边界。只有完成对应版本后才能解除该范围的阻断。
final class CleanupJournal: @unchecked Sendable {
    /// System Funcs

    init(directory: URL, defaults: UserDefaults = .standard) {
        self.directory = directory
        self.defaults = defaults
        key = "QSEventAnalytics.cleanup.v2." + directory.lastPathComponent
        if let saved = defaults.object(forKey: key) {
            if let values = saved as? [String: NSNumber], let last = values["revision"],
               last.int64Value >= 0, last.int64Value < Int64.max,
               values.allSatisfy({ $0.key == "revision" ||
                   (["global", "api", "firebase"].contains($0.key) && $0.value.int64Value > 0 &&
                    $0.value.uint64Value <= last.uint64Value) }) {
                versions = values.mapValues(\.uint64Value)
            } else {
                // 无法判断旧授权状态时，先完成全局清理。
                versions = ["revision": 1, "global": 1]
            }
        }
        // 仅迁移上版未执行完的标记，不再向旧文件写入。
        let legacy = directory.appendingPathComponent("pending-cleanup")
        do {
            let data = try Data(contentsOf: legacy)
            let mask = data.count == 1 ? Int(data[0]) : 0
            let targets = (1...3).contains(mask) ? DeliveryTargets(rawValue: mask) : .all
            _ = request(targets: targets)
            if !writeFailed { try FileManager.default.removeItem(at: legacy) }
        } catch CocoaError.fileReadNoSuchFile {
            // 首次安装或已经迁移。
        } catch {
            _ = request(targets: .all)
            AnalyticsLog.error(.database)
        }
    }

    /// Custom Funcs

    @discardableResult
    func request(targets: DeliveryTargets) -> UInt64 {
        lock.withLock {
            let previous = versions["revision"] ?? 0
            guard !targets.isEmpty else {
                if writeFailed { persist() }
                return previous
            }
            let next = previous + 1
            versions["revision"] = next
            if targets == .all {
                versions["global"] = next
            } else {
                if targets.contains(.api) { versions["api"] = next }
                if targets.contains(.firebase) { versions["firebase"] = next }
            }
            persist()
            return next
        }
    }

    func pending(through sequence: UInt64) -> [(target: DeliveryTargets, version: UInt64)] {
        lock.withLock {
            let scopes: [(String, DeliveryTargets)] = [("global", .all), ("api", .api), ("firebase", .firebase)]
            return scopes.compactMap { name, target in
                guard let version = versions[name], version <= sequence else { return nil }
                return (target, version)
            }
        }
    }

    func finish(target: DeliveryTargets, version: UInt64) throws {
        try lock.withLock {
            guard !writeFailed else { throw QSEventAnalyticsError.cleanupFailed }
            let name = target == .all ? "global" : (target == .api ? "api" : "firebase")
            guard versions[name] == version else { return }
            let before = versions
            versions[name] = nil
            if target == .all {
                for channel in ["api", "firebase"] where (versions[channel] ?? 0) <= version {
                    versions[channel] = nil
                }
            }
            persist()
            if writeFailed {
                versions = before
                throw QSEventAnalyticsError.cleanupFailed
            }
        }
    }

    private func persist() {
        let values = versions.mapValues { NSNumber(value: $0) }
        defaults.set(values, forKey: key)
        writeFailed = !defaults.synchronize() || (defaults.dictionary(forKey: key) as? [String: NSNumber]) != values
        if writeFailed { AnalyticsLog.error(.cleanupFailed) }
    }

    /// Properties

    let directory: URL
    var revision: UInt64 { lock.withLock { versions["revision"] ?? 0 } }
    var blockedTargets: DeliveryTargets {
        lock.withLock {
            if writeFailed || versions["global"] != nil { return .all }
            var targets: DeliveryTargets = []
            if versions["api"] != nil { targets.insert(.api) }
            if versions["firebase"] != nil { targets.insert(.firebase) }
            return targets
        }
    }
    var blocksCollection: Bool { blockedTargets == .all }
    private let defaults: UserDefaults
    private let key: String
    private let lock = NSLock()
    private var versions: [String: UInt64] = [:]
    private var writeFailed = false
}
