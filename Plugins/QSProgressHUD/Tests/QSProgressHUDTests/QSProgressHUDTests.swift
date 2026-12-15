import SwiftUI
import XCTest
@testable import QSProgressHUD

final class QSProgressHUDTests: XCTestCase {
    @MainActor
    private func withMount(_ body: (HUDContainer, HUDStore) -> Void) {
        let mount = HUDMount()
        let container = HUDContainer()
        mount.attach(to: container)
        QSProgressHUD.configure {
            $0.loadingDelay = 0
            $0.minimumDisplayDuration = 0
            $0.hapticEnabled = false
            $0.animationEnabled = false
        }
        defer {
            mount.detach()
            QSProgressHUD.resetConfiguration()
        }
        body(container, mount.store)
    }

    @MainActor
    func testConfigurationIsCopiedAndOverridable() async {
        withMount { container, store in
            QSProgressHUD.configure { $0.cornerRadius = 28 }
            let task = QSProgressHUD.showLoading(in: container, mask: .none, style: .init { $0.cornerRadius = 14 })
            XCTAssertEqual(store.presentation.item?.style.cornerRadius, 14)
            XCTAssertEqual(store.presentation.mask, .none)
            QSProgressHUD.showText("完成", in: container)
            QSProgressHUD.resetConfiguration()
            XCTAssertEqual(store.presentation.item?.style.cornerRadius, 28)
            XCTAssertEqual(store.presentation.item?.position, .bottom)
            XCTAssertEqual(QSProgressHUD.configuration.cornerRadius, 20)
            task.dismiss()
        }
    }

    @MainActor
    func testPublicNoticesAndCustomView() async {
        withMount { container, store in
            var reasons = [HUDDismissReason]()
            QSProgressHUD.showSuccess("成功", in: container, position: .top) { reasons.append($0) }
            XCTAssertEqual(store.presentation.item?.position, .top)
            QSProgressHUD.showError("失败", in: container)
            QSProgressHUD.showWarning("警告", in: container)
            QSProgressHUD.showInfo("信息", in: container)
            QSProgressHUD.showImage(.system("star.fill"), title: "收藏", in: container)
            QSProgressHUD.showImage(.image(Image("logo")), in: container)
            QSProgressHUD.showCustom(title: "动画", in: container, onDismiss: { reasons.append($0) }) {
                ProgressView()
            }
            XCTAssertEqual(store.presentation.item?.title, "动画")
            QSProgressHUD.dismiss(in: container)
            XCTAssertEqual(reasons, [.replaced, .dismissed])
            XCTAssertNil(store.presentation.item)
        }
    }

    @MainActor
    func testIndependentContainersAndGlobalDismiss() async {
        withMount { first, store in
            let second = HUDContainer()
            let mount = HUDMount()
            mount.attach(to: second)
            defer { mount.detach() }
            let a = QSProgressHUD.showLoading("A", in: first)
            let b = QSProgressHUD.showProgress(0.5, title: "B", in: second)
            QSProgressHUD.dismiss(in: first)
            XCTAssertNil(store.presentation.item)
            XCTAssertEqual(mount.store.presentation.item?.title, "B")
            QSProgressHUD.dismissAll()
            XCTAssertNil(mount.store.presentation.item)
            a.dismiss()
            b.dismiss()
        }
    }

    @MainActor
    func testDetachEndsAllItemsExactlyOnce() async {
        withMount { container, store in
            let removed = HUDContainer()
            let mount = HUDMount()
            mount.attach(to: removed)
            var reasons = [HUDDismissReason]()
            let token = QSProgressHUD.showLoading(in: removed, onDismiss: { reasons.append($0) })
            QSProgressHUD.showText("消息", in: removed, onDismiss: { reasons.append($0) })
            QSProgressHUD.showText("保留", in: container)
            mount.detach()
            token.dismiss()
            XCTAssertEqual(reasons, [.containerRemoved, .containerRemoved])
            XCTAssertEqual(store.presentation.item?.title, "保留")
        }
    }

    @MainActor
    func testConfiguredDurationAndPersistentOverride() async throws {
        let container = HUDContainer()
        let mount = HUDMount()
        mount.attach(to: container)
        defer {
            mount.detach()
            QSProgressHUD.resetConfiguration()
        }
        QSProgressHUD.configure {
            $0.animationEnabled = false
            $0.textDuration = 0.02
        }
        var reasons = [HUDDismissReason]()
        QSProgressHUD.showText("自动", in: container, onDismiss: { reasons.append($0) })
        try await Task.sleep(nanoseconds: 80_000_000)
        XCTAssertEqual(reasons, [.timeout])
        QSProgressHUD.showText("持续", in: container, duration: nil)
        try await Task.sleep(nanoseconds: 80_000_000)
        XCTAssertEqual(mount.store.presentation.item?.title, "持续")
    }

    #if os(macOS)
    @MainActor
    func testNativeViewHostIsRemovedWhenIdle() async throws {
        let parent = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 480))
        let task = QSProgressHUD.showProgress(0.3, in: parent)
        XCTAssertEqual(parent.subviews.count, 1)
        QSProgressHUD.showCustom(view: NSView(), in: parent, duration: nil)
        XCTAssertEqual(parent.subviews.count, 1)
        task.dismiss()
        QSProgressHUD.dismiss(in: parent, animated: false)
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertTrue(parent.subviews.isEmpty)
    }
    #endif
}
