import Foundation

/// 测试会话和 Token 提供方从不同线程访问同一轮请求记录。
final class AttributionScript: @unchecked Sendable {
    /// Custom Funcs

    func reset() {
        lock.withLock {
            issued = 0
            bodies.removeAll()
        }
    }

    func issueToken() -> String {
        lock.withLock {
            issued += 1
            return "token-\(issued)"
        }
    }

    func status(body: String) -> Int {
        lock.withLock {
            bodies.append(body)
            switch bodies.count {
            case 1: return 404
            case 2: return 400
            default: return 200
            }
        }
    }

    /// Properties

    var tokens: [String] { lock.withLock { bodies } }
    private let lock = NSLock()
    private var issued = 0
    private var bodies: [String] = []
}
