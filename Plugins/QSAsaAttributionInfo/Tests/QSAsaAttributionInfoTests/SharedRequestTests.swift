import XCTest
@testable import QSAsaAttributionInfo

final class SharedRequestTests: XCTestCase {
    /// Custom Funcs

    func testConcurrentCallersShareWorkAndNextCallStartsFresh() async {
        let shared = SharedRequest<String>()
        let script = AttributionScript()
        await withTaskGroup(of: String?.self) { group in
            for _ in 0..<10 {
                group.addTask {
                    await shared.value {
                        try? await Task.sleep(nanoseconds: 100_000_000)
                        return script.issueToken()
                    }
                }
            }
            for await token in group { XCTAssertEqual(token, "token-1") }
        }
        let next = await shared.value { script.issueToken() }
        XCTAssertEqual(next, "token-2")
    }

    func testOneCancellationLeavesOtherWaiterRunning() async {
        let shared = SharedRequest<String>()
        let started = expectation(description: "共享请求开始")
        let cancelled = expectation(description: "已取消的调用方独立返回")
        let gate = AsyncStream<Void>.makeStream()
        let first = Task {
            let value = await shared.value {
                started.fulfill()
                for await _ in gate.stream { break }
                return "result"
            }
            XCTAssertNil(value)
            cancelled.fulfill()
        }
        await fulfillment(of: [started], timeout: 2)
        let second = Task { await shared.value { "unexpected" } }
        try? await Task.sleep(nanoseconds: 50_000_000)
        first.cancel()
        await fulfillment(of: [cancelled], timeout: 2)
        gate.continuation.finish()
        let value = await second.value
        XCTAssertEqual(value, "result")
    }

    @available(macOS 12, *)
    func testLastCancellationStopsRetryAndAllowsNewRequest() async {
        let shared = SharedRequest<String>()
        let started = expectation(description: "首次尝试")
        let ended = expectation(description: "重试已取消")
        let task = Task {
            await shared.value {
                var request = AttributionRequest(session: .shared) {
                    started.fulfill()
                    return ""
                }
                let value = await request.getToken()
                ended.fulfill()
                return value
            }
        }
        await fulfillment(of: [started], timeout: 2)
        task.cancel()
        await fulfillment(of: [ended], timeout: 2)
        let result = await task.value
        XCTAssertNil(result)
        let next = await shared.value { "fresh" }
        XCTAssertEqual(next, "fresh")
    }
}
