import XCTest
@testable import QSIpLocation

final class QSIpLocationTests: XCTestCase {
    /// System Funcs

    override func setUpWithError() throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [LocationURLProtocol.self]
        session = URLSession(configuration: configuration)
        guard let defaults = UserDefaults(suiteName: suite) else { throw CocoaError(.fileWriteUnknown) }
        service = QSIpLocationService(session: session, cache: QSIpLocationCache(defaults: defaults))
    }

    override func tearDown() {
        session.invalidateAndCancel()
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
    }

    /// Custom Funcs

    func testOnly200AndValidJSONWithIPStopFallback() async {
        LocationURLProtocol.script.reset(replies: [
            .http(201, #"{"ip":"8.8.8.8"}"#),
            .http(200, "{"),
            .http(200, "[]"),
            .http(200, #"{"ip":"invalid"}"#),
            .http(200, #"{"query":"2001:db8::1"}"#)
        ])
        let result = await service.getIpLocation()
        XCTAssertEqual(result?.ip, "2001:db8::1")
        XCTAssertNil(result?.countryName)
        XCTAssertEqual(LocationURLProtocol.script.urls, providers)
    }

    func testTimeoutAdvancesAndSuccessIsCached() async {
        LocationURLProtocol.script.reset(replies: [
            .failure(.timedOut), .http(200, #"{"ip":"8.8.8.8"}"#)
        ])
        let first = await service.getIpLocation()
        let second = await service.getIpLocation()
        XCTAssertEqual(first?.ip, "8.8.8.8")
        XCTAssertEqual(second?.ip, first?.ip)
        XCTAssertEqual(LocationURLProtocol.script.urls, Array(providers.prefix(2)))
    }

    func testConcurrentCallsReplaceInvalidCacheWithOneSuccessfulLookup() async {
        let storage = UserDefaults(suiteName: suite)
        storage?.set(#"{"ip":"bad"}"#, forKey: "kQSIpLocationModelKey")
        storage?.set(Int64(Date().timeIntervalSince1970 * 1000), forKey: "kQSIpLocationModelLoadTimeKey")
        LocationURLProtocol.script.reset(replies: [.http(200, #"{"ipAddress":"8.8.8.8"}"#)])
        let lookup = service!
        await withTaskGroup(of: QSIpLocationModel?.self) { group in
            for _ in 0..<10 {
                group.addTask { await lookup.getIpLocation() }
            }
            for await result in group { XCTAssertEqual(result?.ip, "8.8.8.8") }
        }
        XCTAssertEqual(LocationURLProtocol.script.urls, [providers[0]])
    }

    func testConcurrentFailureIsSharedAndNextCallRetries() async {
        LocationURLProtocol.script.reset(replies: Array(repeating: .failure(.notConnectedToInternet), count: 10))
        let lookup = service!
        await withTaskGroup(of: QSIpLocationModel?.self) { group in
            for _ in 0..<10 {
                group.addTask { await lookup.getIpLocation() }
            }
            for await result in group { XCTAssertNil(result) }
        }
        XCTAssertEqual(LocationURLProtocol.script.urls, providers)
        let retry = await lookup.getIpLocation()
        XCTAssertNil(retry)
        XCTAssertEqual(LocationURLProtocol.script.urls, providers + providers)
    }

    func testFailedWritePreservesNetworkResultWithoutRefreshingStaleCache() async throws {
        let storage = UserDefaults(suiteName: suite)
        storage?.set(#"{"ip":"192.0.2.1"}"#, forKey: "kQSIpLocationModelKey")
        storage?.set(1, forKey: "kQSIpLocationModelLoadTimeKey")
        guard let defaults = FailingLocationDefaults(suiteName: suite) else { throw CocoaError(.fileWriteUnknown) }
        let lookup = QSIpLocationService(session: session, cache: QSIpLocationCache(defaults: defaults))
        LocationURLProtocol.script.reset(replies: [
            .http(200, #"{"ipAddress":"8.8.8.8"}"#), .http(200, #"{"ipAddress":"1.1.1.1"}"#)
        ])
        let first = await lookup.getIpLocation()
        let second = await lookup.getIpLocation()
        XCTAssertEqual(first?.ip, "8.8.8.8")
        XCTAssertEqual(second?.ip, "1.1.1.1")
        XCTAssertEqual(storage?.integer(forKey: "kQSIpLocationModelLoadTimeKey"), 0)
        XCTAssertEqual(LocationURLProtocol.script.urls, [providers[0], providers[0]])
    }

    /// Properties

    private let suite = "QSIpLocationTests." + UUID().uuidString
    private var session: URLSession!
    private var service: QSIpLocationService!
    private let providers = [
        "https://free.freeipapi.com/api/json/",
        "https://ipinfo.io/json",
        "https://ipv4-check-perf.radar.cloudflare.com/api/info",
        "https://ipapi.co/json/",
        "http://ip-api.com/json/"
    ]
}
