import XCTest

/// URLProtocol 在会话的工作线程中执行，响应队列和请求记录由同一把锁保护。
final class LocationRequestScript: @unchecked Sendable {
    enum Reply {
        case http(Int, String)
        case failure(URLError.Code)
    }

    /// Custom Funcs

    func reset(replies: [Reply]) {
        lock.withLock {
            self.replies = replies
            requests.removeAll()
        }
    }

    func next(url: URL) -> Reply {
        lock.withLock {
            requests.append(url.absoluteString)
            guard !replies.isEmpty else {
                XCTFail("出现额外网络请求")
                return .failure(.badServerResponse)
            }
            return replies.removeFirst()
        }
    }

    /// Properties

    var urls: [String] { lock.withLock { requests } }

    private let lock = NSLock()
    private var replies: [Reply] = []
    private var requests: [String] = []
}
