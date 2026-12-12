import Foundation
import Network

/// 仅监听回环地址，每次响应后关闭连接。
final class HTTPTestServer {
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
        listener.newConnectionHandler = { connection in
            connection.start(queue: .global())
            Self.read(connection: connection, buffer: Data())
        }
        listener.start(queue: .global())
        guard ready.wait(timeout: .now() + 5) == .success, let port = listener.port else {
            listener.cancel()
            throw URLError(.cannotConnectToHost)
        }
        baseURL = "http://127.0.0.1:\(port.rawValue)"
    }

    deinit {
        listener.cancel()
    }

    /// Custom Funcs

    private static func read(connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { bytes, _, complete, error in
            guard let bytes, error == nil else {
                connection.cancel()
                return
            }
            let data = buffer + bytes
            if let reply = response(data: data) {
                connection.send(content: reply, completion: .contentProcessed { _ in connection.cancel() })
            } else if complete {
                connection.cancel()
            } else {
                read(connection: connection, buffer: data)
            }
        }
    }

    private static func response(data: Data) -> Data? {
        guard let boundary = data.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let lines = String(decoding: data[..<boundary.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
        let firstLine = lines[0].components(separatedBy: " ")
        guard firstLine.count >= 2 else { return nil }
        var headers = [String: String]()
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        let body = data[boundary.upperBound...]
        guard body.count >= (Int(headers["content-length"] ?? "0") ?? 0) else { return nil }
        let path = firstLine[1]
        var status = "200 OK"
        var extra = ""
        var content = Data("download".utf8)
        switch path {
        case "/redirect":
            guard let port = headers["host"]?.split(separator: ":").last else { return nil }
            status = "302 Found"
            extra = "Location: http://localhost:\(port)/echo\r\n"
        case "/error":
            status = "422 Unprocessable Entity"
            content = Data(#"{"code":42}"#.utf8)
        case "/no-content":
            status = "204 No Content"
            content = Data()
        case "/empty":
            content = Data()
        case "/body":
            content = Data(body)
        case "/users":
            content = Data(#"[{"user_id":7}]"#.utf8)
        case "/value":
            content = Data("false".utf8)
        case "/null":
            content = Data("null".utf8)
        case "/slow":
            Thread.sleep(forTimeInterval: 1.5)
        case _ where path.hasPrefix("/echo"):
            content = (try? JSONSerialization.data(withJSONObject: [
                "method": firstLine[0], "path": path, "headers": headers, "body": String(decoding: body, as: UTF8.self)
            ])) ?? Data()
        default:
            break
        }
        if firstLine[0] == "HEAD" { content = Data() }
        let head = "HTTP/1.1 \(status)\r\n\(extra)X-Test: local\r\nCache-Control: no-store\r\nContent-Length: \(content.count)\r\nConnection: close\r\n\r\n"
        return Data(head.utf8) + content
    }

    /// Properties

    let baseURL: String
    private let listener: NWListener
}
