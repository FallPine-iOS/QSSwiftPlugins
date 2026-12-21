import Foundation
import Network
import XCTest

/// 只在回环地址接收请求。首次取消失败、模拟永久拒绝和正常成功。
final class EventTestServer {
    /// System Funcs

    init() throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: parameters)
        let ready = DispatchSemaphore(value: 0)
        listener.stateUpdateHandler = { state in
            switch state {
            case .ready, .failed: ready.signal()
            default: break
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            guard let self else { connection.cancel(); return }
            connection.start(queue: queue)
            receive(connection: connection, buffer: Data())
        }
        listener.start(queue: queue)
        guard ready.wait(timeout: .now() + 5) == .success, listener.port != nil else {
            listener.cancel()
            throw URLError(.cannotConnectToHost)
        }
    }

    deinit {
        listener.cancel()
    }

    /// Custom Funcs

    private func receive(connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] bytes, _, done, error in
            guard let self, let bytes, error == nil else { connection.cancel(); return }
            let data = buffer + bytes
            guard let boundary = data.range(of: Data("\r\n\r\n".utf8)),
                  let headers = String(data: data[..<boundary.lowerBound], encoding: .utf8)?.lowercased(),
                  let lengthLine = headers.components(separatedBy: "\r\n").first(where: { $0.hasPrefix("content-length:") }),
                  let length = Int(lengthLine.dropFirst(15).trimmingCharacters(in: .whitespaces)),
                  data.count - boundary.upperBound >= length else {
                if done { connection.cancel(); return }
                receive(connection: connection, buffer: data)
                return
            }
            XCTAssertTrue(headers.hasPrefix("post /report http/"))
            guard let json = try? JSONSerialization.jsonObject(with: Data(data[boundary.upperBound...])) as? [String: Any],
                  let text = json["content"] as? String,
                  let content = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any],
                  let id = content["event_id"] as? String else {
                XCTFail("请求中缺少事件 ID")
                connection.cancel()
                return
            }
            let fail = id == "cancel" && !received.contains(id)
            received.append(id)
            let body = fail ? #"{"code":7}"# : #"{"code":0}"#
            let status = id == "reject" ? "422 Unprocessable Entity" : "200 OK"
            let head = "HTTP/1.1 \(status)\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n"
            connection.send(content: Data((head + body).utf8), completion: .contentProcessed { _ in
                connection.cancel()
            })
        }
    }

    /// Properties

    var url: String { "http://127.0.0.1:\(listener.port!.rawValue)/report" }
    var eventIDs: [String] { queue.sync { received } }

    private let listener: NWListener
    private let queue = DispatchQueue(label: "QSEventAnalyticsTests.server")
    private var received: [String] = []
}
