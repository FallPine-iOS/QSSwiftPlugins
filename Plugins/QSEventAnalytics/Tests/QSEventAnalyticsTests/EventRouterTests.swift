import XCTest
@testable import QSEventAnalytics

final class EventRouterTests: XCTestCase {
    func testPreInitializationSnapshotsAndSessionAndAppVersion() async {
        let router = EventRouter(journal: makeJournal())
        var stream = router.commands.makeAsyncIterator()
        let original = router.sessionId
        router.add(code: "app_launch", name: "App冷启动", type: .appLaunch, belongPage: nil, timestamp: 123,
                   extra: ["event_id": "manual"])
        router.updateSessionId()
        router.configure(config: DeliveryConfiguration(api: nil, firebase: .waiting), systemVersion: "OS")
        router.add(code: "click_save", name: "保存", type: .click, belongPage: nil, timestamp: 456,
                   extra: nil)
        router.add(code: "click_custom_ver", name: "自定义版本", type: .click, belongPage: nil, timestamp: 789,
                   extra: ["app_version": "9.9.9"])
        guard case .submit(let first, _) = await stream.next(), case .configure(let config, _) = await stream.next(),
              case .submit(let next, _) = await stream.next(),
              case .submit(let custom, _) = await stream.next() else { return XCTFail() }
        XCTAssertEqual(config.firebase, .waiting)
        XCTAssertEqual(first.event.timestamp, 123)
        XCTAssertEqual(first.event.extra?["event_id"], .string(first.id.uuidString))
        XCTAssertEqual(first.event.extra?["app_version"], .string(first.appVersion))
        XCTAssertNotEqual(first.id, next.id)
        XCTAssertEqual(first.event.sessionId, original)
        XCTAssertNotEqual(original, next.event.sessionId)
        XCTAssertEqual(next.event.sessionId, router.sessionId)
        XCTAssertEqual(next.event.extra?["app_version"], .string(next.appVersion))
        XCTAssertEqual(custom.event.extra?["app_version"], "9.9.9")
    }

    func testManualPageExitAndAutomaticExitRules() async {
        let router = EventRouter(journal: makeJournal())
        var stream = router.commands.makeAsyncIterator()
        let api = QSApiConfig(api: "https://example.invalid", parameterNameModel: ExampleEvent.names())
        router.configure(config: DeliveryConfiguration(api: api, firebase: .ready), systemVersion: "os")
        guard case .configure = await stream.next() else { return XCTFail() }

        router.add(code: "home", name: "首页", type: .pageIn, belongPage: nil, timestamp: 1000,
                   extra: nil, pageInstanceId: "home")
        router.add(code: "home", name: "首页", type: .pageOut, belongPage: nil, timestamp: 2000,
                   extra: nil, pageInstanceId: "home")
        router.add(code: "works", name: "作品", type: .pageIn, belongPage: nil, timestamp: 3000,
                   extra: nil, pageInstanceId: "works")
        router.add(code: "detail", name: "详情", type: .pageIn, belongPage: nil, timestamp: 4000,
                   extra: nil, pageInstanceId: "detail")

        var ids = Set<UUID>()
        let expected: [(code: String, type: QSApiEventType, ts: Int64, targets: DeliveryTargets, apiOnly: Bool?)] = [
            ("home", .pageIn, 1000, [.api, .firebase], nil),
            ("home", .pageOut, 2000, [.api, .firebase], nil),
            ("works", .pageIn, 3000, [.api, .firebase], nil),
            ("works", .pageOut, 3999, .api, true),
            ("detail", .pageIn, 4000, [.api, .firebase], nil)
        ]
        for item in expected {
            guard case .submit(let record, let targets) = await stream.next() else { return XCTFail() }
            XCTAssertEqual(record.event.code, item.code)
            XCTAssertEqual(record.event.type, item.type)
            XCTAssertEqual(record.event.timestamp, item.ts)
            XCTAssertEqual(targets, item.targets)
            XCTAssertEqual(record.apiOnly, item.apiOnly)
            XCTAssertEqual(record.event.extra?["app_version"], .string(record.appVersion))
            XCTAssertTrue(ids.insert(record.id).inserted)
            if record.event.type == .pageOut { XCTAssertNotNil(record.event.extra?["duration_ms"]) }
        }
        XCTAssertEqual(router.currentPage?.code, "detail")
    }

    func testAutomaticPageOutSkippedInFirebaseOnlyModeAndUnboundResolution() async throws {
        let journal = makeJournal()
        let router = EventRouter(journal: journal)
        var stream = router.commands.makeAsyncIterator()

        // 1. Firebase-only 模式下：自动 pageOut 不发送，显式 pageOut 照常发 Firebase
        router.configure(config: DeliveryConfiguration(api: nil, firebase: .waiting), systemVersion: "os")
        guard case .configure = await stream.next() else { return XCTFail() }
        router.navigate(action: .push(QSPageData(pageInstanceId: "a", code: "home", name: "首页")), timestamp: 100)
        router.navigate(action: .push(QSPageData(pageInstanceId: "b", code: "detail", name: "详情")), timestamp: 200)
        router.navigate(action: .exit("b"), timestamp: 300)

        guard case .submit(let first, let t1) = await stream.next(),
              case .submit(let second, let t2) = await stream.next(),
              case .submit(let third, let t3) = await stream.next() else { return XCTFail() }
        XCTAssertTrue((first.event.code, first.event.type, t1) == ("home", .pageIn, .firebase))
        XCTAssertTrue((second.event.code, second.event.type, t2) == ("detail", .pageIn, .firebase))
        XCTAssertTrue((third.event.code, third.event.type, t3) == ("detail", .pageOut, .firebase))

        // 2. 初始化前暂存的自动 pageOut，在仅初始化 Firebase 时不绑定 Firebase 渠道
        let preJournal = makeJournal()
        let preRouter = EventRouter(journal: preJournal)
        let manager = AnalyticsManager(journal: preJournal)
        var preStream = preRouter.commands.makeAsyncIterator()
        preRouter.navigate(action: .push(QSPageData(pageInstanceId: "1", code: "home", name: "首页")), timestamp: 100)
        preRouter.navigate(action: .push(QSPageData(pageInstanceId: "2", code: "detail", name: "详情")), timestamp: 200)
        for _ in 0..<3 {
            guard let command = await preStream.next() else { return XCTFail() }
            await manager.handle(command: command)
        }
        try await manager.configure(config: DeliveryConfiguration(api: nil, firebase: .waiting))
        let db = try EventDatabase.open(directory: preJournal.directory)
        let pendingFirebase = try db.pending(at: 0, target: .firebase)
        XCTAssertEqual(pendingFirebase.map(\.record.event.code), ["home", "detail"])
        XCTAssertEqual(pendingFirebase.map(\.record.event.type), [.pageIn, .pageIn])
    }

    func testFortyCharPageCodeIsAccepted() {
        let code40 = String(repeating: "a", count: 40)
        let code41 = String(repeating: "a", count: 41)
        XCTAssertTrue(QSPageData(pageInstanceId: "1", code: code40, name: "长页面").isValid)
        XCTAssertFalse(QSPageData(pageInstanceId: "2", code: code41, name: "超长页面").isValid)
    }

    func testConcurrentSubmission() async {
        let router = EventRouter(journal: makeJournal())
        await withTaskGroup(of: Void.self) { group in
            for number in 0..<100 {
                group.addTask {
                    router.add(code: "event_\(number)", name: "测试", type: .click, belongPage: nil,
                               timestamp: nil, extra: nil)
                }
            }
        }
        var commands = router.commands.makeAsyncIterator()
        var received = Set<UUID>()
        for _ in 0..<100 {
            guard case .submit(let record, _) = await commands.next() else { return XCTFail() }
            received.insert(record.id)
        }
        XCTAssertEqual(received.count, 100)
    }

    func testLaunchOnlyOnceEvenAfterStopAndReinitialize() async throws {
        let journal = makeJournal()
        let router = EventRouter(journal: journal)
        var stream = router.commands.makeAsyncIterator()
        func launch(code: String) {
            router.add(code: code, name: "App冷启动", type: .appLaunch, belongPage: nil, timestamp: nil, extra: nil)
        }
        launch(code: "bad code")
        launch(code: "app_launch")
        router.updateSessionId()
        launch(code: "app_launch")
        router.stop()
        launch(code: "app_launch")
        router.navigate(action: .push(QSPageData(pageInstanceId: "home", code: "home", name: "首页")))
        XCTAssertNil(router.currentPage)
        guard case .submit(let event, _) = await stream.next(), event.event.code == "app_launch",
              case .stop(let sequence) = await stream.next() else { return XCTFail() }
        await AnalyticsManager(journal: journal).stop(sequence: sequence)
        router.configure(config: DeliveryConfiguration(api: nil, firebase: .waiting), systemVersion: "os")
        launch(code: "app_launch")
        router.add(code: "click_save", name: "保存", type: .click, belongPage: nil, timestamp: nil, extra: nil)
        guard case .configure = await stream.next(),
              case .submit(let last, _) = await stream.next() else { return XCTFail() }
        XCTAssertEqual(last.event.code, "click_save")
    }

    func testReconfigureInvalidatesOnlyChangedChannelAndStopInvalidatesBoth() async {
        let router = EventRouter(journal: makeJournal())
        var stream = router.commands.makeAsyncIterator()
        let api = QSApiConfig(api: "https://example.invalid", parameterNameModel: ExampleEvent.names())
        router.configure(config: DeliveryConfiguration(api: api, firebase: .ready), systemVersion: "os")
        guard case .configure(let first, _) = await stream.next() else { return XCTFail() }
        router.configure(config: DeliveryConfiguration(api: api, firebase: .disabled), systemVersion: "os")
        guard case .configure(let next, _) = await stream.next() else { return XCTFail() }
        XCTAssertTrue(first.apiVersion === next.apiVersion)
        XCTAssertTrue(first.apiVersion.isActive)
        XCTAssertFalse(first.firebaseVersion.isActive)
        router.stop()
        XCTAssertFalse(next.apiVersion.isActive)
        XCTAssertFalse(next.firebaseVersion.isActive)
    }

    func testInvalidFieldsDoNotBreakNavigationOrOverrideSource() async {
        let router = EventRouter(journal: makeJournal())
        var commands = router.commands.makeAsyncIterator()
        router.navigate(action: .push(.init(pageInstanceId: "a", code: "home", name: "首页",
                                          extra: ["price": .double(.nan), "   ": "bad", "source_page": "static", "level": 2])),
                        timestamp: 100)
        router.navigate(action: .push(.init(pageInstanceId: "b", code: "detail", name: "详情",
                                          extra: ["bad": .double(.infinity), "is_vip": false])),
                        timestamp: 200)
        router.navigate(action: .back(current: "b", target: nil), timestamp: 300)
        router.add(code: "click_save", name: "保存", type: .click, belongPage: nil, timestamp: 400,
                   extra: ["": 2, "bad": .double(-.infinity)])
        router.configure(config: .init(api: nil, firebase: .waiting), systemVersion: "end")
        var events: [QSApiEventModel] = []
        while case .submit(let row, _) = await commands.next() { events.append(row.event) }
        XCTAssertEqual(events.map(\.code), ["home", "home", "detail", "detail", "home", "click_save"])
        XCTAssertEqual(events.map(\.type), [.pageIn, .pageOut, .pageIn, .pageOut, .pageIn, .click])
        XCTAssertEqual(events.map(\.timestamp), [100, 199, 200, 299, 300, 400])
        guard events.count == 6 else { return }
        for event in events {
            for key in ["price", "bad", "   ", ""] { XCTAssertNil(event.extra?[key]) }
            XCTAssertNotNil(event.extra?["app_version"])
        }
        XCTAssertEqual(events[0].extra?["level"], 2)
        XCTAssertEqual(events[0].extra?["source_page"], "static")
        XCTAssertEqual(events[2].extra?["source_page"], "home")
        XCTAssertEqual(events[4].extra?["source_page"], "detail")
        XCTAssertEqual(events[5].belongPage, "home")
    }

    private func makeJournal() -> CleanupJournal {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock {
            UserDefaults.standard.removeObject(forKey: "QSEventAnalytics.cleanup.v2." + directory.lastPathComponent)
            try? FileManager.default.removeItem(at: directory)
        }
        return CleanupJournal(directory: directory)
    }

    #if os(iOS) || os(macOS) || os(tvOS)
    @MainActor
    func testMissingFirebasePlistThrows() async throws {
        try XCTSkipIf(Bundle.main.url(forResource: "GoogleService-Info", withExtension: "plist") != nil)
        XCTAssertThrowsError(try FirebaseEventReporter.configure()) { error in
            XCTAssertEqual(error as? QSEventAnalyticsError, .invalidFirebaseConfiguration)
        }
    }
    #endif
}
