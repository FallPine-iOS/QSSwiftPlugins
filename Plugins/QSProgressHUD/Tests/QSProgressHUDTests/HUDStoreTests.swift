import XCTest
@testable import QSProgressHUD

final class HUDStoreTests: XCTestCase {
    private func item(_ kind: HUDItem.Kind, title: String = "A", delay: Double = 0,
                      minimum: Double = 0, mask: HUDMask = .clear,
                      onDismiss: HUDCompletion? = nil) -> HUDItem {
        var style = HUDConfiguration()
        style.loadingDelay = delay
        style.minimumDisplayDuration = minimum
        style.animationEnabled = false
        style.hapticEnabled = false
        style.loadingMask = mask
        return HUDItem(kind, title: title, style: style, completion: onDismiss)
    }

    @MainActor
    func testQuickRequestOnlyBlocksDuringDelay() async throws {
        let store = HUDStore()
        var reasons = [HUDDismissReason]()
        let loading = item(.loading, delay: 0.03) { reasons.append($0) }
        store.show(loading)
        XCTAssertNil(store.presentation.item)
        XCTAssertEqual(store.presentation.mask, .clear)
        store.dismiss(id: loading.id, animated: true)
        XCTAssertEqual(store.presentation.mask, .none)
        try await Task.sleep(nanoseconds: 80_000_000)
        XCTAssertNil(store.presentation.item)
        XCTAssertEqual(reasons, [.dismissed])
    }

    @MainActor
    func testNewTaskDoesNotRestartDelay() async throws {
        let store = HUDStore()
        store.show(item(.loading, delay: 0.02, mask: .none))
        store.show(item(.loading, title: "B", delay: 10, mask: .none))
        XCTAssertNil(store.presentation.item)
        XCTAssertEqual(store.presentation.mask, .none)
        try await Task.sleep(nanoseconds: 80_000_000)
        XCTAssertEqual(store.presentation.item?.title, "B")
    }

    @MainActor
    func testMinimumTimeAndRepeatedDismiss() async throws {
        let store = HUDStore()
        var reasons = [HUDDismissReason]()
        let loading = item(.loading, minimum: 0.05) { reasons.append($0) }
        store.show(loading)
        let task = HUDTask(store: store, id: loading.id)
        task.dismiss()
        task.dismiss()
        XCTAssertNotNil(store.presentation.item)
        XCTAssertTrue(reasons.isEmpty)
        try await Task.sleep(nanoseconds: 120_000_000)
        XCTAssertNil(store.presentation.item)
        XCTAssertEqual(reasons, [.dismissed])
    }

    @MainActor
    func testResultBypassesMinimumAndOldTimerCannotDismissNewItem() async throws {
        let store = HUDStore()
        let loading = item(.loading, minimum: 0.05)
        store.show(loading)
        store.dismiss(id: loading.id, animated: true)
        let result = item(.success)
        store.show(result)
        XCTAssertEqual(store.presentation.item?.id, result.id)
        XCTAssertEqual(store.presentation.mask, .none)
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(store.presentation.item?.id, result.id)
    }

    @MainActor
    func testConcurrentTasksUpdateInPlaceAndRestoreByCreationOrder() async {
        let store = HUDStore()
        let a = item(.loading)
        let b = item(.progress(0.5), title: "B")
        store.show(a)
        store.show(b)
        let first = HUDTask(store: store, id: a.id)
        let second = HUDTask(store: store, id: b.id)
        first.update(progress: 1.1, title: "A2")
        XCTAssertEqual(store.presentation.item?.id, b.id)
        second.dismiss()
        XCTAssertEqual(store.presentation.item?.title, "A2")
        guard case .progress(1) = store.presentation.item?.kind else { return XCTFail("进度应限制为 1") }
        second.dismiss()
        first.update(progress: .nan)
        guard case .progress(0) = store.presentation.item?.kind else { return XCTFail("非法进度应归零") }
        first.showLoading("A3")
        XCTAssertTrue(store.presentation.item?.kind.isLoading == true)
        first.dismiss()
        XCTAssertNil(store.presentation.item)
    }

    @MainActor
    func testHiddenTaskEndsDuringNotice() async throws {
        let store = HUDStore()
        var reasons = [HUDDismissReason]()
        let a = item(.loading, mask: .dimmed)
        let b = item(.loading) { reasons.append($0) }
        store.show(a)
        store.show(b)
        store.show(item(.info, title: "C"), duration: 0.03)
        XCTAssertEqual(store.presentation.item?.title, "C")
        XCTAssertEqual(store.presentation.mask, .clear)
        XCTAssertTrue(reasons.isEmpty)
        store.dismiss(id: b.id, animated: true)
        XCTAssertEqual(store.presentation.mask, .dimmed)
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(store.presentation.item?.id, a.id)
        XCTAssertEqual(reasons, [.dismissed])
    }

    @MainActor
    func testAllTasksFinishDuringNotice() async throws {
        let store = HUDStore()
        let a = item(.loading)
        store.show(a)
        store.show(item(.success), duration: 0.03)
        store.dismiss(id: a.id, animated: false)
        XCTAssertEqual(store.presentation.mask, .none)
        try await Task.sleep(nanoseconds: 80_000_000)
        XCTAssertNil(store.presentation.item)
    }

    @MainActor
    func testTemporaryNoticeReplacementAndTimeout() async throws {
        let store = HUDStore()
        var reasons = [HUDDismissReason]()
        store.show(item(.text) { reasons.append($0) }, duration: 0.02)
        store.show(item(.warning) { reasons.append($0) }, duration: 0.04)
        XCTAssertEqual(reasons, [.replaced])
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(reasons, [.replaced, .timeout])
        XCTAssertNil(store.presentation.item)
    }

    @MainActor
    func testOldTokenCannotModifyOrDismissNextTask() async {
        let store = HUDStore()
        let old = item(.loading)
        store.show(old)
        let stale = HUDTask(store: store, id: old.id)
        store.dismissAll(animated: false)
        let current = item(.loading)
        store.show(current)
        stale.update(title: "旧任务")
        stale.dismiss()
        XCTAssertEqual(store.presentation.item?.id, current.id)
        XCTAssertEqual(store.presentation.item?.title, current.title)
    }

    @MainActor
    func testProgressCancelsPendingLoadingDelay() async {
        let store = HUDStore()
        let loading = item(.loading, delay: 5)
        store.show(loading)
        HUDTask(store: store, id: loading.id).update(progress: -1)
        guard case .progress(0) = store.presentation.item?.kind else { return XCTFail("应立即显示进度") }
    }

    @MainActor
    func testRestoringHiddenProgressDoesNotWaitForLoadingDelay() async {
        let store = HUDStore()
        let older = item(.loading, delay: 30)
        let newer = item(.loading, delay: 30)
        store.show(older)
        store.show(newer)
        store.update(id: older.id, kind: .progress(0.5), title: "下载")
        XCTAssertNil(store.presentation.item)
        store.dismiss(id: newer.id, animated: false)
        XCTAssertEqual(store.presentation.item?.title, "下载")
    }

    @MainActor
    func testDelayedCallbackIsIndependentOfReplacement() async throws {
        let store = HUDStore()
        var style = HUDConfiguration()
        style.hapticEnabled = false
        var reasons = [HUDDismissReason]()
        let old = HUDItem(.info, title: nil, style: style) { reasons.append($0) }
        store.show(old)
        store.dismissAll()
        let next = item(.text)
        store.show(next)
        XCTAssertTrue(reasons.isEmpty)
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(reasons, [.dismissed])
        XCTAssertEqual(store.presentation.item?.id, next.id)
    }

    @MainActor
    func testCallbacksCanCreateANewTask() async {
        let store = HUDStore()
        let next = item(.progress(0))
        store.show(item(.loading) { _ in store.show(next) })
        store.dismissAll(animated: false)
        XCTAssertEqual(store.presentation.item?.id, next.id)
    }
}
