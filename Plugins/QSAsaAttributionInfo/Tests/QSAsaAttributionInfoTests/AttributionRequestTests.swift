import AdServices
import XCTest
@testable import QSAsaAttributionInfo

@available(macOS 12, *)
final class AttributionRequestTests: XCTestCase {
    /// Custom Funcs

    func testAcceptsBothFlagsAndKeepsUnknownFields() {
        for flag in [true, false] {
            let json = #"{"attribution":\#(flag),"extra":{"id":42}}"#
            let result = AttributionRequest.dictionary(data: Data(json.utf8))
            XCTAssertEqual(result?["attribution"] as? Bool, flag)
            XCTAssertEqual(result?["extra"] as? [String: Int], ["id": 42])
        }
    }

    func testRejectsMissingOrMalformedFlag() {
        for body in ["", "{", "[]", "{}", #"{"attribution":null}"#, #"{"attribution":0}"#,
                     #"{"attribution":1}"#, #"{"attribution":"false"}"#] {
            XCTAssertNil(AttributionRequest.dictionary(data: Data(body.utf8)), body)
        }
    }

    func testRetryScheduleAndTokenLifetime() {
        XCTAssertEqual((0...7).map { AttributionRequest.delaySeconds(retryCount: $0) },
                       [5, 10, 20, 40, 60, 60, 60, 60])
        let start = Date()
        XCTAssertFalse(AttributionRequest.isExpired(issuedAt: start, now: start.addingTimeInterval(86_399)))
        XCTAssertTrue(AttributionRequest.isExpired(issuedAt: start, now: start.addingTimeInterval(86_400)))
        XCTAssertTrue(AttributionRequest.isExpired(issuedAt: start, now: start.addingTimeInterval(-1)))
    }

    func testReusesTokenFor404AndRefreshesFor400() async {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [AttributionURLProtocol.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let script = AttributionURLProtocol.script
        script.reset()
        let task = Task {
            var request = AttributionRequest(session: session) { script.issueToken() }
            return await request.getData()
        }
        let timeout = Task {
            try await Task.sleep(nanoseconds: 25_000_000_000)
            task.cancel()
        }
        defer { timeout.cancel() }
        let data = await task.value
        XCTAssertEqual(data, Data(#"{"attribution":false}"#.utf8))
        XCTAssertEqual(script.tokens, ["token-1", "token-1", "token-2"])
    }

    func testUnsupportedPlatformStopsBothLookups() async {
        let script = AttributionScript()
        let task = Task {
            var request = AttributionRequest(session: .shared) {
                _ = script.issueToken()
                throw NSError(domain: AAAttributionErrorDomain,
                              code: AAAttributionError.Code.platformNotSupported.rawValue)
            }
            let token = await request.getToken()
            let data = await request.getData()
            XCTAssertNil(token)
            XCTAssertNil(data)
        }
        let timeout = Task {
            try await Task.sleep(nanoseconds: 2_000_000_000)
            task.cancel()
        }
        defer { timeout.cancel() }
        await task.value
        XCTAssertFalse(task.isCancelled)
        XCTAssertEqual(script.issueToken(), "token-3")
    }

    func testTokenRetriesAfterError() async {
        let script = AttributionScript()
        var request = AttributionRequest(session: .shared) {
            let value = script.issueToken()
            if value == "token-1" { throw URLError(.notConnectedToInternet) }
            return value
        }
        let token = await request.getToken()
        XCTAssertEqual(token, "token-2")
    }
}
