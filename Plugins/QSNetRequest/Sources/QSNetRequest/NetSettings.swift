import Foundation
import Alamofire

/// 所有读写均在同一把锁内完成。离开锁后使用值类型快照，不锁住网络或文件操作。
final class NetSettings: @unchecked Sendable {
    /// Custom Funcs

    func configure(requestTimeout: TimeInterval, transferTimeout: TimeInterval, debugLogging: Bool) throws {
        guard requestTimeout.isFinite, requestTimeout > 0, transferTimeout.isFinite, transferTimeout > 0 else {
            throw NetRequestError.invalidParameters
        }
        lock.withLock {
            self.requestTimeout = requestTimeout
            self.transferTimeout = transferTimeout
            self.debugLogging = debugLogging
        }
    }

    func update(headers: [String: String?], forHosts hosts: [String]) {
        lock.withLock {
            for host in hosts {
                let key = host.lowercased()
                var fields = headersByHost[key] ?? HTTPHeaders()
                for (name, value) in headers {
                    fields[name] = value
                }
                headersByHost[key] = fields.isEmpty ? nil : fields
            }
        }
    }

    func snapshot(host: String, isTransfer: Bool) -> (timeout: TimeInterval, headers: HTTPHeaders, debug: Bool) {
        lock.withLock {
            (isTransfer ? transferTimeout : requestTimeout, headersByHost[host.lowercased()] ?? HTTPHeaders(), debugLogging)
        }
    }

    /// Properties

    private let lock = NSLock()
    private var requestTimeout: TimeInterval = 30
    private var transferTimeout: TimeInterval = 120
    private var debugLogging = false
    private var headersByHost: [String: HTTPHeaders] = [:]
}
