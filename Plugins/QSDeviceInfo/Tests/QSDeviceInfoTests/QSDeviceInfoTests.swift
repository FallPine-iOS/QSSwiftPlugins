import XCTest
import QSDeviceInfo

final class QSDeviceInfoTests: XCTestCase {
    @MainActor
    func testAppAndPlatform() async {
        XCTAssertEqual(QSDeviceInfo.getBundleId(), Bundle.main.bundleIdentifier ?? "")
        XCTAssertEqual(QSDeviceInfo.getAppVersion(), Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
        XCTAssertFalse(QSDeviceInfo.getDeviceModel().isEmpty)
        XCTAssertFalse(QSDeviceInfo.getDeviceOSVersion().isEmpty)
        #if os(macOS)
        XCTAssertEqual(QSDeviceInfo.getDeviceType(), "macos")
        XCTAssertTrue(QSDeviceInfo.getDeviceOSVersion().hasPrefix("macOS "))
        XCTAssertNotEqual(QSDeviceInfo.getDeviceModel(), "unknown")
        #endif
    }
}
