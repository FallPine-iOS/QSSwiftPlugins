import XCTest
@testable import QSEventAnalytics

final class EventRouterTests: XCTestCase {
    func testBothChannelsAndGeneratedExit() async throws {
        let router = EventRouter()
        let api = QSApiConfig(api: "https://example.invalid/v1", parameterNameModel: ExampleEvent.names(),
                              ignoreFailedEventCodes: ["home"])
        router.configure(api: api, firebase: true, systemVersion: "first", appVersion: "1")
        router.add(code: "home", name: "首页", type: .pageIn, belongPage: "home", timestamp: 1,
                   extra: ["from": "app"], callbacks: EventCallbacks())
        let session = router.sessionId
        XCTAssertEqual(router.currentPage?.code, "home")
        router.updateSessionId()
        router.add(code: "next", name: "下一页", type: .pageIn, belongPage: "next", timestamp: 10,
                   extra: nil, callbacks: EventCallbacks())
        XCTAssertNotEqual(router.sessionId, session)
        var commands = router.commands.makeAsyncIterator()
        guard case .configure(true) = await commands.next(),
              case .firebase("home", let parameters) = await commands.next(),
              case .submit(let first, false, _) = await commands.next(),
              case .firebase("next", nil) = await commands.next(),
              case .submit(let exit, false, _) = await commands.next(),
              case .submit(let next, true, _) = await commands.next() else {
            return XCTFail("分发顺序、忽略列表或页面自动退出行为错误")
        }
        XCTAssertEqual(parameters, ["from": "app"])
        XCTAssertEqual(first.event.sessionId, session)
        XCTAssertEqual(exit.event.type, .pageOut)
        XCTAssertEqual(exit.event.extra, first.event.extra)
        XCTAssertEqual(exit.event.timestamp, 9)
        XCTAssertEqual(next.event.sessionId, router.sessionId)
        XCTAssertEqual(next.event.type, .pageIn)
    }

    func testReconfigurePreservesSnapshotsAndSession() async {
        let router = EventRouter()
        let original = router.sessionId
        for version in ["1", "2"] {
            let config = QSApiConfig(api: "https://example.invalid/\(version)", parameterNameModel: ExampleEvent.names())
            router.configure(api: config, firebase: false, systemVersion: "os", appVersion: version)
            router.add(code: "tap", name: "点击", type: .click, belongPage: nil, timestamp: nil,
                       extra: nil, callbacks: EventCallbacks())
        }
        router.configure(api: nil, firebase: true, systemVersion: "os", appVersion: "3")
        router.add(code: "test", name: nil, type: nil, belongPage: nil, timestamp: nil, extra: nil, callbacks: EventCallbacks())
        var commands = router.commands.makeAsyncIterator()
        for version in ["1", "2"] {
            guard case .configure(true) = await commands.next(),
                  case .submit(let record, true, _) = await commands.next() else { return XCTFail() }
            XCTAssertEqual(record.event.sessionId, original)
            XCTAssertEqual(record.api, "https://example.invalid/\(version)")
            XCTAssertEqual(record.appVersion, version)
        }
        guard case .configure(false) = await commands.next(),
              case .firebase("test", nil) = await commands.next() else { return XCTFail() }
    }

    func testConcurrentSubmission() async {
        let router = EventRouter()
        let api = QSApiConfig(api: "https://example.invalid", parameterNameModel: ExampleEvent.names())
        router.configure(api: api, firebase: false, systemVersion: "os", appVersion: "1")
        await withTaskGroup(of: Void.self) { group in
            for number in 0..<100 {
                group.addTask {
                    router.add(code: "event_\(number)", name: "测试", type: .click, belongPage: nil,
                               timestamp: nil, extra: nil, callbacks: EventCallbacks())
                }
            }
        }
        var commands = router.commands.makeAsyncIterator()
        _ = await commands.next()
        var received = Set<String>()
        for _ in 0..<100 {
            guard case .submit(let record, true, _) = await commands.next() else { return XCTFail() }
            received.insert(record.event.code)
        }
        XCTAssertEqual(received.count, 100)
    }

    #if !DEBUG
    func testInvalidAPIParametersDoNotBlockFirebase() async {
        let router = EventRouter()
        let api = QSApiConfig(api: "https://example.invalid", parameterNameModel: ExampleEvent.names())
        router.configure(api: api, firebase: true, systemVersion: "os", appVersion: "1")
        let failure = expectation(description: "参数错误")
        router.add(code: "tap", name: nil, type: nil, belongPage: nil, timestamp: nil, extra: nil,
                   callbacks: EventCallbacks(failure: { error, event in
                       XCTAssertEqual(error, .invalidEvent)
                       XCTAssertEqual(event.code, "tap")
                       failure.fulfill()
                   }))
        var commands = router.commands.makeAsyncIterator()
        _ = await commands.next()
        guard case .firebase("tap", nil) = await commands.next() else { return XCTFail() }
        await fulfillment(of: [failure], timeout: 3)
    }
    #endif

    #if os(iOS) || os(macOS) || os(tvOS)
    @MainActor
    func testMissingFirebasePlistThrows() async throws {
        try XCTSkipIf(Bundle.main.url(forResource: "GoogleService-Info", withExtension: "plist") != nil)
        XCTAssertThrowsError(try QSEventAnalytics.initialize(category: .firebase)) { error in
            XCTAssertEqual(error as? QSEventAnalyticsError, .invalidFirebaseConfiguration)
        }
    }
    #endif

    #if !DEBUG
    func testInvalidFirebaseCodePreservesAPI() async {
        let router = EventRouter()
        let api = QSApiConfig(api: "https://example.invalid", parameterNameModel: ExampleEvent.names())
        router.configure(api: api, firebase: true, systemVersion: "os", appVersion: "1")
        router.add(code: "has space", name: "测试", type: .click, belongPage: nil, timestamp: nil,
                   extra: nil, callbacks: EventCallbacks())
        var commands = router.commands.makeAsyncIterator()
        _ = await commands.next()
        guard case .submit(let record, true, _) = await commands.next() else { return XCTFail() }
        XCTAssertEqual(record.event.code, "has space")
    }
    #endif
}
