import XCTest
@testable import QSEventAnalytics

final class EventRouterTests: XCTestCase {
    func testPreInitializationSnapshotsAndSession() async {
        let router = EventRouter(journal: makeJournal())
        var stream = router.commands.makeAsyncIterator()
        let original = router.sessionId
        router.add(code: "app_launch", name: "App冷启动", type: .appLaunch, belongPage: nil, timestamp: 123,
                   extra: ["event_id": "manual"])
        router.updateSessionId()
        router.configure(config: DeliveryConfiguration(api: nil, firebase: .waiting), systemVersion: "OS")
        router.add(code: "click_save", name: "保存", type: .click, belongPage: nil, timestamp: 456,
                   extra: nil)
        guard case .submit(let first, _) = await stream.next(), case .configure(let config, _) = await stream.next(),
              case .submit(let next, _) = await stream.next() else { return XCTFail() }
        XCTAssertEqual(config.firebase, .waiting)
        XCTAssertEqual(first.event.timestamp, 123)
        XCTAssertEqual(first.event.extra?["event_id"], .string(first.id.uuidString))
        XCTAssertNotEqual(first.id, next.id)
        XCTAssertEqual(first.event.sessionId, original)
        XCTAssertNotEqual(original, next.event.sessionId)
        XCTAssertEqual(next.event.sessionId, router.sessionId)
    }

    func testManualPageExitAndAutomaticExit() async {
        let router = EventRouter(journal: makeJournal())
        var stream = router.commands.makeAsyncIterator()
        for (code, type) in [("page_in_home", QSApiEventType.pageIn), ("page_out_home", .pageOut),
                             ("page_in_works", .pageIn), ("page_in_detail", .pageIn)] {
            router.add(code: code, name: "页面", type: type, belongPage: nil, timestamp: nil,
                       extra: nil, pageInstanceId: String(code.split(separator: "_").last!))
        }
        var ids = Set<UUID>()
        for expected in ["page_in_home", "page_out_home", "page_in_works", "page_out_works", "page_in_detail"] {
            guard case .submit(let record, _) = await stream.next() else { return XCTFail() }
            XCTAssertEqual(record.event.code, expected)
            XCTAssertTrue(ids.insert(record.id).inserted)
            if record.event.type == .pageOut { XCTAssertNotNil(record.event.extra?["duration_ms"]) }
        }
        XCTAssertEqual(router.currentPage?.code, "detail")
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

    func testCommonParametersAreFreshAndNeverRetainedInPageStack() async {
        let router = EventRouter(journal: makeJournal())
        var stream = router.commands.makeAsyncIterator()
        let home = QSPageData(pageInstanceId: "a", code: "home", name: "首页",
                              extra: ["entry_source": "ad", "is_vip": false])
        router.setCommonParameters { ["is_vip": false] }
        router.navigate(action: .push(home))
        XCTAssertNil(router.currentPage?.extra?["is_vip"])
        router.navigate(action: .push(QSPageData(pageInstanceId: "b", code: "pay", name: "购买")))
        router.setCommonParameters { ["is_vip": true] }
        router.navigate(action: .back(current: "b", target: nil))
        for expected in [false, false, false, true, true] {
            guard case .submit(let row, _) = await stream.next() else { return XCTFail() }
            XCTAssertEqual(row.event.extra?["is_vip"], .bool(expected))
            if row.event.code == "page_in_home" {
                XCTAssertEqual(row.event.extra?["entry_source"], "ad")
            }
        }
        XCTAssertNil(router.currentPage?.extra?["is_vip"])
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

    func testNoCallbacksForRejectedOperationsAndOneSnapshotPerTransition() async {
        let router = EventRouter(journal: makeJournal())
        let counter = Counter()
        router.setCommonParameters { ["ordinal": .integer(counter.next())] }
        let home = QSPageData(pageInstanceId: "1", code: "home", name: "首页")
        let works = QSPageData(pageInstanceId: "2", code: "works", name: "作品")
        router.navigate(action: .tab(home, reset: false))
        router.navigate(action: .tab(home, reset: false))
        router.navigate(action: .back(current: "other", target: nil))
        router.navigate(action: .tab(works, reset: false))
        router.navigate(action: .resetTab(code: "home", newRootId: nil))
        router.navigate(action: .exit("invalid"))
        router.add(code: "app_launch", name: "错配", type: .click, belongPage: nil, timestamp: nil, extra: nil)
        router.add(code: "app_other", name: "错配", type: .appLaunch, belongPage: nil, timestamp: nil, extra: nil)
        router.add(code: "app_launch", name: " ", type: .appLaunch, belongPage: nil, timestamp: nil, extra: nil)
        for _ in 0..<2 {
            router.add(code: "app_launch", name: "冷启动", type: .appLaunch, belongPage: nil, timestamp: nil, extra: nil)
        }
        XCTAssertEqual(counter.value, 3)
        var stream = router.commands.makeAsyncIterator()
        router.configure(config: DeliveryConfiguration(api: nil, firebase: .ready), systemVersion: "os")
        var values = [QSEventValue]()
        while case .submit(let row, _) = await stream.next() {
            if let value = row.event.extra?["ordinal"] { values.append(value) }
        }
        XCTAssertEqual(values, [1, 2, 2, 3])
    }

    func testLateCommonValuesOverrideHistoryAndProtectManagedFields() async {
        let router = EventRouter(journal: makeJournal())
        let home = QSPageData(pageInstanceId: "a", code: "home", name: "首页", extra: ["is_vip": false])
        router.navigate(action: .push(home))
        router.setCommonParameters { ["is_vip": true, "event_id": "wrong", "session_id": "wrong", "duration_ms": -1] }
        router.add(code: "click_save", name: "保存", type: .click, belongPage: nil, timestamp: nil, extra: ["is_vip": false])
        router.navigate(action: .push(QSPageData(pageInstanceId: "b", code: "pay", name: "购买")))
        router.navigate(action: .back(current: "b", target: nil))
        XCTAssertNil(router.currentPage?.extra?["is_vip"])
        router.setCommonParameters(provider: nil)
        router.navigate(action: .exit("a"))
        var stream = router.commands.makeAsyncIterator()
        _ = await stream.next()
        for _ in 0..<5 {
            guard case .submit(let row, _) = await stream.next() else { return XCTFail() }
            XCTAssertEqual(row.event.extra?["is_vip"], true)
            XCTAssertEqual(row.event.extra?["event_id"], .string(row.id.uuidString))
            XCTAssertNil(row.event.extra?["session_id"])
            if row.event.type == .pageOut { XCTAssertNotEqual(row.event.extra?["duration_ms"], -1) }
        }
        guard case .submit(let last, _) = await stream.next() else { return XCTFail() }
        XCTAssertNil(last.event.extra?["is_vip"])
    }

    func testInFlightEventRetainsSessionAndOriginalIgnoreList() async {
        let router = EventRouter(journal: makeJournal())
        var commands = router.commands.makeAsyncIterator()
        let original = router.sessionId
        let api = QSApiConfig(api: "https://old.invalid", parameterNameModel: ExampleEvent.names(),
                              ignoreFailedEventCodes: ["click_save"])
        let updated = QSApiConfig(api: api.api, parameterNameModel: api.parameterNameModel)
        router.configure(config: .init(api: api, firebase: .disabled), systemVersion: "original")
        router.setCommonParameters { [weak router] in
            router?.updateSessionId()
            router?.configure(config: .init(api: updated, firebase: .ready), systemVersion: "next")
            return ["is_vip": false]
        }
        router.add(code: "click_save", name: "保存", type: .click, belongPage: "home", timestamp: 321, extra: nil)
        _ = await commands.next()
        _ = await commands.next()
        guard case .submit(let row, let targets) = await commands.next() else { return XCTFail() }
        XCTAssertEqual(targets, .api)
        XCTAssertEqual(row.systemVersion, "original")
        XCTAssertEqual(row.event.timestamp, 321)
        XCTAssertEqual(row.event.sessionId, original)
        XCTAssertNotEqual(original, router.sessionId)
        XCTAssertEqual(row.ignoreFailure, true)
        XCTAssertEqual(row.event.extra?["event_id"], .string(row.id.uuidString))
    }

    func testChangedDestinationDropsOnlyOldAPIAndStopDropsEverything() async {
        let router = EventRouter(journal: makeJournal())
        var commands = router.commands.makeAsyncIterator()
        let old = QSApiConfig(api: "https://old.invalid", parameterNameModel: ExampleEvent.names())
        let new = QSApiConfig(api: "https://new.invalid", parameterNameModel: ExampleEvent.names())
        router.configure(config: .init(api: old, firebase: .ready), systemVersion: "before")
        router.setCommonParameters { [weak router] in
            router?.configure(config: .init(api: new, firebase: .ready), systemVersion: "after")
            return [:]
        }
        router.add(code: "click_save", name: "保存", type: .click, belongPage: nil, timestamp: nil, extra: nil)
        router.setCommonParameters { [weak router] in router?.stop(); return [:] }
        router.add(code: "click_stop", name: "停止", type: .click, belongPage: nil, timestamp: nil, extra: nil)
        router.configure(config: .init(api: new, firebase: .ready), systemVersion: "end")
        _ = await commands.next()
        _ = await commands.next()
        guard case .submit(let row, let targets) = await commands.next(),
              case .stop = await commands.next(), case .configure = await commands.next() else { return XCTFail() }
        XCTAssertEqual(targets, .firebase)
        XCTAssertNil(row.api)
        XCTAssertEqual(row.event.code, "click_save")
    }

    func testInvalidFieldsDoNotBreakNavigationOrOverrideSource() async {
        let router = EventRouter(journal: makeJournal())
        var commands = router.commands.makeAsyncIterator()
        router.setCommonParameters {
            ["source_page": "dynamic", "is_vip": true, "price": .double(.nan), "   ": "bad"]
        }
        router.navigate(action: .push(.init(pageInstanceId: "a", code: "home", name: "首页",
                                          extra: ["price": 12, "source_page": "static", "level": 2])))
        router.navigate(action: .push(.init(pageInstanceId: "b", code: "detail", name: "详情",
                                          extra: ["bad": .double(.infinity), "is_vip": false])))
        router.navigate(action: .back(current: "b", target: nil))
        router.add(code: "click_save", name: "保存", type: .click, belongPage: nil, timestamp: nil,
                   extra: ["": 2, "bad": .double(-.infinity)])
        router.configure(config: .init(api: nil, firebase: .waiting), systemVersion: "end")
        var events: [QSApiEventModel] = []
        while case .submit(let row, _) = await commands.next() { events.append(row.event) }
        XCTAssertEqual(events.map(\.code), ["page_in_home", "page_out_home", "page_in_detail",
                                          "page_out_detail", "page_in_home", "click_save"])
        guard events.count == 6 else { return }
        for event in events {
            for key in ["price", "bad", "   ", ""] { XCTAssertNil(event.extra?[key]) }
            XCTAssertEqual(event.extra?["is_vip"], true)
        }
        XCTAssertEqual(events[0].extra?["level"], 2)
        XCTAssertEqual(events[0].extra?["source_page"], "dynamic")
        XCTAssertEqual(events[2].extra?["source_page"], "home")
        XCTAssertEqual(events[4].extra?["source_page"], "detail")
        XCTAssertEqual(events[5].belongPage, "home")
    }

    func testProviderResetRestoresExplicitValuesButNotPageHistory() async {
        let router = EventRouter(journal: makeJournal())
        var stream = router.commands.makeAsyncIterator()
        router.setCommonParameters { ["flag": true] }
        router.navigate(action: .push(.init(pageInstanceId: "h", code: "home", name: "首页", extra: ["flag": false])))
        router.setCommonParameters(provider: nil)
        router.add(code: "click_save", name: "保存", type: .click, belongPage: nil, timestamp: nil, extra: ["flag": false])
        router.navigate(action: .exit("h"))
        router.setCommonParameters { ["flag": false] }
        router.add(code: "click_old", name: "旧", type: .click, belongPage: nil, timestamp: nil, extra: nil)
        router.setCommonParameters { ["level": 1] }
        router.add(code: "click_new", name: "新", type: .click, belongPage: nil, timestamp: nil, extra: ["flag": true])
        for expected: QSEventValue? in [true, false, nil, false, true] {
            guard case .submit(let row, _) = await stream.next() else { return XCTFail() }
            XCTAssertEqual(row.event.extra?["flag"], expected)
        }
    }

    private func makeJournal() -> CleanupJournal {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock {
            UserDefaults.standard.removeObject(forKey: "QSEventAnalytics.cleanup.v2." + directory.lastPathComponent)
            try? FileManager.default.removeItem(at: directory)
        }
        return CleanupJournal(directory: directory)
    }

    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0
        var value: Int { lock.withLock { count } }
        func next() -> Int { lock.withLock { count += 1; return count } }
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
