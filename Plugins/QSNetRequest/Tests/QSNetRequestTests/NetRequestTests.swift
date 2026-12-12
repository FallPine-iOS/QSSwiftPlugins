import XCTest
@testable import QSNetRequest

final class NetRequestTests: XCTestCase {
    /// System Funcs

    override func setUpWithError() throws {
        server = try HTTPTestServer()
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    override func tearDownWithError() throws {
        server = nil
        if let directory { try? FileManager.default.removeItem(at: directory) }
        try NetRequest.configure()
        NetRequest.updateGlobalHeaders(headers: ["X-Token": nil, "Authorization": nil], forHosts: ["127.0.0.1"])
    }

    /// Custom Funcs

    func testRequestEncodingAndMetadata() async throws {
        let response = try await NetRequest.requestModel(
            url: baseURL + "/echo?keep=1", type: Echo.self, parameters: ["id": 7]
        )
        XCTAssertEqual(response.statusCode, 200)
        XCTAssertEqual(response.headers.first { $0.key.lowercased() == "x-test" }?.value, "local")
        XCTAssertEqual(response.value.method, "GET")
        XCTAssertEqual(response.value.path, "/echo?keep=1&id=7")

        let form = try await NetRequest.requestModel(
            url: baseURL + "/echo", type: Echo.self, method: .post, parameters: ["id": 7]
        )
        XCTAssertEqual(form.value.body, "id=7")
        let json = try await NetRequest.requestJSON(
            url: baseURL + "/body", method: .post, parameters: ["id": 7], encoding: .json
        )
        XCTAssertEqual(json.value as? [String: Int], ["id": 7])
        let text = try await NetRequest.requestModel(
            url: baseURL + "/echo", type: Echo.self, method: .post, encoding: .text("测试")
        )
        XCTAssertEqual(text.value.body, "测试")
        XCTAssertTrue(text.value.headers["content-type"]?.hasPrefix("text/plain") == true)
        let bytes = Data([0, 250, 255])
        let raw = try await NetRequest.requestData(url: baseURL + "/body", method: .put, encoding: .data(bytes))
        XCTAssertEqual(raw.value, bytes)
    }

    @MainActor
    func testJSONFragmentsAndModelArray() async throws {
        let fragment = try await NetRequest.requestJSON(url: baseURL + "/value")
        XCTAssertEqual(fragment.value as? Bool, false)
        let null = try await NetRequest.requestJSON(url: baseURL + "/null")
        XCTAssertTrue(null.value is NSNull)
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let users = try await NetRequest.requestModel(url: baseURL + "/users", type: [TestUser].self, decoder: decoder)
        XCTAssertEqual(users.value.map(\.userId), [7])
    }

    func testHostScopeOverrideRemovalAndRedirect() async throws {
        let hosts = ["127.0.0.1"]
        NetRequest.updateGlobalHeaders(headers: ["X-Token": "private", "Authorization": "secret"], forHosts: hosts)
        let first = try await NetRequest.requestModel(
            url: baseURL + "/echo", type: Echo.self, headers: ["x-token": "overridden"]
        )
        XCTAssertEqual(first.value.headers["x-token"], "overridden")
        XCTAssertEqual(first.value.headers["authorization"], "secret")
        let other = baseURL.replacingOccurrences(of: "127.0.0.1", with: "localhost")
        for url in [other + "/echo", baseURL + "/redirect"] {
            let echo = try await NetRequest.requestModel(url: url, type: Echo.self)
            XCTAssertNil(echo.value.headers["x-token"])
            XCTAssertNil(echo.value.headers["authorization"])
        }
        NetRequest.updateGlobalHeaders(headers: ["x-token": nil, "authorization": "new"], forHosts: hosts)
        let last = try await NetRequest.requestModel(url: baseURL + "/echo", type: Echo.self)
        XCTAssertNil(last.value.headers["x-token"])
        XCTAssertEqual(last.value.headers["authorization"], "new")
    }

    func testHTTPAndDecodingErrorsKeepResponse() async throws {
        let http = try await failure { try await NetRequest.requestJSON(url: baseURL + "/error") }
        guard case .httpStatus = http else { return XCTFail("HTTP 状态码应优先于解析结果") }
        XCTAssertEqual(http.statusCode, 422)
        XCTAssertEqual(http.responseData, Data(#"{"code":42}"#.utf8))
        let json = try await failure { try await NetRequest.requestJSON(url: baseURL + "/file") }
        guard case .jsonParsingFailed = json else { return XCTFail("预期 JSON 解析错误") }
        XCTAssertEqual(json.statusCode, 200)
        XCTAssertEqual(json.responseData, Data("download".utf8))
        XCTAssertNotNil(json.underlyingError)
        let model = try await failure { try await NetRequest.requestModel(url: baseURL + "/users", type: TestUser.self) }
        guard case .modelDecodingFailed = model else { return XCTFail("预期模型解码错误") }
        XCTAssertTrue(model.underlyingError is DecodingError)
        XCTAssertEqual(model.statusCode, 200)
        XCTAssertNotNil(model.responseData)
    }

    func testEmptyResponse() async throws {
        let head = try await NetRequest.requestData(url: baseURL + "/file", method: .head)
        let noContent = try await NetRequest.requestData(url: baseURL + "/no-content")
        XCTAssertTrue(head.value.isEmpty && noContent.value.isEmpty)
        let empty = try await failure { try await NetRequest.requestData(url: baseURL + "/empty") }
        let json = try await failure { try await NetRequest.requestJSON(url: baseURL + "/no-content") }
        guard case .emptyResponse(200) = empty, case .emptyResponse(204) = json else {
            return XCTFail("预期空响应错误")
        }
    }

    func testInputAndTimeouts() async throws {
        for invalid in ["", "/relative", "file:///tmp/a", "https://"] {
            let error = try await failure { try await NetRequest.requestData(url: invalid) }
            guard case .invalidURL = error else { return XCTFail("无效地址未被拦截") }
        }
        XCTAssertThrowsError(try NetRequest.configure(requestTimeout: -.infinity))
        let conflict = try await failure {
            try await NetRequest.requestData(url: baseURL, method: .post, parameters: ["id": 1], encoding: .text("x"))
        }
        guard case .invalidParameters = conflict else { return XCTFail("预期参数冲突") }
        try NetRequest.configure(requestTimeout: 0.1, transferTimeout: 0.1)
        let timedOut = try await failure { try await NetRequest.requestData(url: baseURL + "/slow") }
        guard case .requestFailed = timedOut else { return XCTFail("预期超时错误") }
        let transfer = try await failure { try await NetRequest.download(url: baseURL + "/slow") }
        guard case .requestFailed = transfer else { return XCTFail("预期传输超时错误") }
        let response = try await NetRequest.requestData(url: baseURL + "/slow", timeout: 4)
        XCTAssertEqual(response.statusCode, 200)
    }

    func testTaskCancellation() async throws {
        let url = baseURL + "/slow"
        let task = Task { try await NetRequest.requestData(url: url) }
        try await Task.sleep(nanoseconds: 80_000_000)
        task.cancel()
        let error = try await failure { try await task.value }
        guard case .cancelled = error else { return XCTFail("预期取消错误") }
    }

    func testMultipartAndProgress() async throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("input.txt")
        try Data("from-file".utf8).write(to: file)
        let completed = expectation(description: "上传进度完成")
        completed.assertForOverFulfill = false
        let response = try await NetRequest.upload(
            url: baseURL + "/echo",
            files: [
                .file(name: "files", url: file, fileName: "message.txt", mimeType: "text/plain"),
                .data(name: "files", data: Data("from-memory".utf8), fileName: "memory.bin")
            ],
            fields: ["title": "示例"]
        ) { fraction in
            XCTAssertTrue(Thread.isMainThread)
            if fraction == 1 { completed.fulfill() }
        }
        let echo = try JSONDecoder().decode(Echo.self, from: response.value)
        XCTAssertEqual(echo.method, "POST")
        XCTAssertTrue(echo.headers["content-type"]?.hasPrefix("multipart/form-data; boundary=") == true)
        for part in ["name=\"title\"", "示例", "filename=\"message.txt\"", "text/plain", "from-file",
                     "filename=\"memory.bin\"", "application/octet-stream", "from-memory"] {
            XCTAssertTrue(echo.body.contains(part), "缺少 \(part)")
        }
        await fulfillment(of: [completed], timeout: 2)
    }

    func testMissingUploadFileAndHTTPFailure() async throws {
        let missing = try await failure {
            try await NetRequest.upload(url: baseURL + "/echo", files: [.file(name: "file", url: directory)])
        }
        guard case .fileError = missing else { return XCTFail("预期上传文件读取失败，实际为 \(missing)") }
        let invalid = try await failure {
            try await NetRequest.upload(url: baseURL + "/echo", files: [], fields: ["bad\r\nkey": "x"])
        }
        guard case .invalidParameters = invalid else { return XCTFail("预期无效表单字段错误") }
        let http = try await failure {
            try await NetRequest.upload(url: baseURL + "/error", files: [], fields: ["key": "x"])
        }
        XCTAssertEqual(http.statusCode, 422)
    }

    func testDownloadAndProgress() async throws {
        let memory = expectation(description: "内存下载完成")
        let disk = expectation(description: "磁盘下载完成")
        memory.assertForOverFulfill = false
        disk.assertForOverFulfill = false
        let data = try await NetRequest.download(url: baseURL + "/file") { fraction in
            XCTAssertTrue(Thread.isMainThread)
            if fraction == 1 { memory.fulfill() }
        }
        let destination = directory.appendingPathComponent("result")
        let file = try await NetRequest.downloadFile(url: baseURL + "/file", destination: destination) { fraction in
            XCTAssertTrue(Thread.isMainThread)
            if fraction == 1 { disk.fulfill() }
        }
        XCTAssertEqual(data.value, Data("download".utf8))
        XCTAssertEqual(file.value, destination)
        XCTAssertEqual(try Data(contentsOf: destination), data.value)
        await fulfillment(of: [memory, disk], timeout: 2)
    }

    func testDiskOverwriteAndFailurePreserveExistingFile() async throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = directory.appendingPathComponent("result")
        let original = Data("original".utf8)
        try original.write(to: destination)
        let existing = try await failure {
            try await NetRequest.downloadFile(url: baseURL + "/file", destination: destination)
        }
        guard case .fileAlreadyExists = existing else { return XCTFail("应默认拒绝覆盖") }
        let http = try await failure {
            try await NetRequest.downloadFile(url: baseURL + "/error", destination: destination, overwrite: true)
        }
        XCTAssertEqual(http.statusCode, 422)
        XCTAssertEqual(http.responseData, Data(#"{"code":42}"#.utf8))
        XCTAssertEqual(try Data(contentsOf: destination), original)
        let url = baseURL + "/slow"
        let task = Task { try await NetRequest.downloadFile(url: url, destination: destination, overwrite: true) }
        try await Task.sleep(nanoseconds: 60_000_000)
        task.cancel()
        let error = try await failure { try await task.value }
        guard case .cancelled = error else { return XCTFail("预期取消错误") }
        XCTAssertEqual(try Data(contentsOf: destination), original)
        _ = try await NetRequest.downloadFile(url: baseURL + "/file", destination: destination, overwrite: true)
        XCTAssertEqual(try Data(contentsOf: destination), Data("download".utf8))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), ["result"])
    }

    func testConcurrentDownloadsCommitOnlyOnce() async throws {
        let destination = directory.appendingPathComponent("result")
        let url = baseURL + "/file"
        let successes = try await withThrowingTaskGroup(of: Int.self) { group in
            for _ in 0..<6 {
                group.addTask {
                    do {
                        _ = try await NetRequest.downloadFile(url: url, destination: destination)
                        return 1
                    } catch NetRequestError.fileAlreadyExists {
                        return 0
                    }
                }
            }
            return try await group.reduce(0, +)
        }
        XCTAssertEqual(successes, 1)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), ["result"])
    }

    func testConcurrentHeaderUpdates() async throws {
        let settings = NetSettings()
        DispatchQueue.concurrentPerform(iterations: 32) { index in
            settings.update(headers: ["X-\(index)": "\(index)"], forHosts: ["API.Example.org"])
        }
        let normal = settings.snapshot(host: "api.example.org", isTransfer: false)
        let transfer = settings.snapshot(host: "sub.api.example.org", isTransfer: true)
        XCTAssertEqual(normal.timeout, 30)
        XCTAssertEqual(normal.headers.count, 32)
        XCTAssertEqual(transfer.timeout, 120)
        XCTAssertTrue(transfer.headers.isEmpty)
    }

    #if DEBUG
    func testLogRedaction() throws {
        let url = try XCTUnwrap(URL(string: "https://user:secret@example.org/secret?token=secret"))
        let message = NetRequest.logMessage(
            method: .post, url: url, status: 403, elapsed: 0.25,
            error: .httpStatus(code: 403, data: Data("secret".utf8))
        )
        XCTAssertFalse(message.contains("secret"))
        XCTAssertTrue(message.contains("POST https://example.org/… HTTP 403 250ms"))
    }
    #endif

    private func failure<T>(operation: () async throws -> T) async throws -> NetRequestError {
        do {
            _ = try await operation()
            XCTFail("预期请求失败")
            throw URLError(.unknown)
        } catch let error as NetRequestError {
            return error
        }
    }

    /// Properties

    private var server: HTTPTestServer!
    private var directory: URL!
    private var baseURL: String { server.baseURL }
}
