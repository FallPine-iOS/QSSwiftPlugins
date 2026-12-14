import Foundation
import Network
import QSJSONParser
import XCTest

/// 只在回环地址接收请求。第一次返回业务失败，第二次返回成功。
final class ReportTestServer {
    /// System Funcs

    init(expectedData: String) throws {
        self.expectedData = expectedData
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
            XCTAssertTrue(headers.components(separatedBy: "\r\n").contains("sct: sct-value"))
            XCTAssertTrue(headers.contains("content-type: application/json"))
            let json = try? JSONParser.dictionary(from: Data(data[boundary.upperBound...]))
            XCTAssertEqual(json as? [String: String], ["data": expectedData])
            count += 1
            let body = count == 1 ? #"{"code":7}"# : #"{"code":0}"#
            let head = "HTTP/1.1 200 OK\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n"
            connection.send(content: Data((head + body).utf8), completion: .contentProcessed { _ in
                connection.cancel()
            })
        }
    }

    /// Properties

    var url: String { "http://127.0.0.1:\(listener.port!.rawValue)/report" }
    var requestCount: Int { queue.sync { count } }

    private let listener: NWListener
    private let queue = DispatchQueue(label: "QSSubscriptionReportTests.server")
    private let expectedData: String
    private var count = 0
}
