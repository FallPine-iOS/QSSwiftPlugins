import XCTest
import StoreKit
@testable import QSInAppPurchase

@available(macOS 14, *)
final class QSPurchaseTests: XCTestCase {
    /// Custom Funcs

    func testStoreCancellationIsRecognizedBeforeFormatting() {
        let cancelled = NSError(domain: SKErrorDomain, code: SKError.Code.paymentCancelled.rawValue)
        let wrapped = NSError(domain: "Store", code: 1, userInfo: [NSUnderlyingErrorKey: cancelled])
        for error: Error in [
            CancellationError(), StoreKitError.userCancelled, cancelled, StoreKitError.systemError(wrapped),
            CocoaError(.userCancelled), StoreKitError.networkError(URLError(.userCancelledAuthentication)),
        ] {
            XCTAssertTrue(QSPurchaseError.isCancellation(error), String(describing: error))
        }
    }

    func testStoreFailuresAreNotCancellation() {
        for error: Error in [
            StoreKitError.unknown, StoreKitError.networkError(URLError(.notConnectedToInternet)),
            SKError(.paymentNotAllowed), NSError(domain: "Store", code: 2,
                userInfo: [NSLocalizedDescriptionKey: "User cancelled"]),
        ] {
            XCTAssertFalse(QSPurchaseError.isCancellation(error), String(describing: error))
        }
    }

    func testDefaultsAndInvalidDurations() {
        let configuration = QSPurchaseConfiguration(
            vipProductIDs: ["vip"], nonRenewableDurations: ["vip": .infinity, "bad": -1, "zero": 0, "invalid": .nan]
        )
        XCTAssertEqual(configuration.nonRenewableExpirationPolicy, .stackDurations)
        XCTAssertTrue(configuration.enableRenewalEventPersistence)
        XCTAssertTrue(configuration.allowsCachedVipHint)
        for id in ["vip", "bad", "zero", "invalid", "missing"] {
            XCTAssertNil(configuration.duration(for: id))
        }
    }

    func testPurchaseLockIsGlobalAndReusable() throws {
        let configuration = QSPurchaseConfiguration(vipProductIDs: ["weekly", "forever"])
        var gate = QSPurchaseGate()
        try gate.begin(productID: "weekly", configuration: configuration)
        try gate.validate(productType: .autoRenewable, configuration: configuration)
        for other in ["weekly", "forever"] {
            XCTAssertThrowsError(try gate.begin(productID: other, configuration: configuration)) { error in
                XCTAssertEqual(error as? QSPurchaseError, .purchaseInProgress(productID: "weekly"))
            }
        }
        gate.end()
        try gate.begin(productID: "forever", configuration: configuration)
        try gate.validate(productType: .nonConsumable, configuration: configuration)
    }

    func testUnownedAndInvalidProductsCannotStartPayment() throws {
        var gate = QSPurchaseGate()
        let configuration = QSPurchaseConfiguration(vipProductIDs: ["month"])
        XCTAssertThrowsError(try gate.begin(productID: "unknown", configuration: configuration))
        try gate.begin(productID: "month", configuration: configuration)
        XCTAssertThrowsError(try gate.validate(productType: .consumable, configuration: configuration))
        XCTAssertThrowsError(try gate.validate(productType: .nonRenewable, configuration: configuration))
        let updated = QSPurchaseConfiguration(vipProductIDs: ["month"], nonRenewableDurations: ["month": 60])
        try gate.validate(productType: .nonRenewable, configuration: updated)
        let removed = QSPurchaseConfiguration(vipProductIDs: [])
        XCTAssertThrowsError(try gate.validate(productType: .autoRenewable, configuration: removed))
    }

    @MainActor
    func testObservationCancellationAndRelease() async {
        let observers = QSPurchaseObservers<Int>()
        var first: [Int] = []
        var second: [Int] = []
        let token = observers.add { first.append($0) }
        var other: QSPurchaseObservation? = observers.add { second.append($0) }
        XCTAssertNotNil(other)
        observers.send(value: 1)
        token.cancel()
        token.cancel()
        observers.send(value: 2)
        other = nil
        observers.send(value: 3)
        XCTAssertEqual(first, [1])
        XCTAssertEqual(second, [1, 2])
    }
}
