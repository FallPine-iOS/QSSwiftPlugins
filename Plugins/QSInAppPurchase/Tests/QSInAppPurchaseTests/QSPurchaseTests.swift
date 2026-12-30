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
            nonRenewableDurations: ["vip": .infinity, "bad": -1, "zero": 0, "invalid": .nan]
        )
        XCTAssertEqual(configuration.nonRenewableExpirationPolicy, .stackDurations)
        XCTAssertTrue(configuration.enableRenewalEventPersistence)
        XCTAssertTrue(configuration.allowsCachedVipHint)
        for id in ["vip", "bad", "zero", "invalid", "missing"] {
            XCTAssertNil(configuration.duration(for: id))
        }
    }

    func testPurchaseLockIsGlobalAndReusable() throws {
        let configuration = QSPurchaseConfiguration()
        var gate = QSPurchaseGate()
        try gate.begin(productID: "weekly", configuration: configuration)
        for other in ["weekly", "forever"] {
            XCTAssertThrowsError(try gate.begin(productID: other, configuration: configuration)) { error in
                XCTAssertEqual(error as? QSPurchaseError, .purchaseInProgress(productID: "weekly"))
            }
        }
        gate.end()
        try gate.begin(productID: "forever", configuration: configuration)
    }

    func testLegacyMembershipNeedsNoProductList() throws {
        let configuration = QSPurchaseConfiguration()
        XCTAssertTrue(configuration.excludedProductIDs.isEmpty)
        try configuration.validate(productID: "legacy.weekly", productType: .autoRenewable)
        try configuration.validate(productID: "legacy.forever", productType: .nonConsumable)
        XCTAssertThrowsError(try configuration.validate(productID: "coins", productType: .consumable)) { error in
            XCTAssertEqual(error as? QSPurchaseError, .unsupportedProductType(productID: "coins", productType: .consumable))
        }
        XCTAssertThrowsError(try configuration.validate(productID: "month", productType: .nonRenewable)) { error in
            XCTAssertEqual(error as? QSPurchaseError, .missingNonRenewableDuration(productID: "month"))
        }
    }

    func testExclusionsApplyBeforeLookupAndAgainBeforePayment() throws {
        var gate = QSPurchaseGate()
        var configuration = QSPurchaseConfiguration(excludedProductIDs: ["theme"], nonRenewableDurations: ["month": 60])
        XCTAssertThrowsError(try gate.begin(productID: "theme", configuration: configuration)) { error in
            XCTAssertEqual(error as? QSPurchaseError, .excludedProduct(productID: "theme"))
        }
        try gate.begin(productID: "month", configuration: configuration)
        try configuration.validate(productID: "month", productType: .nonRenewable)
        configuration.excludedProductIDs.insert("month")
        for type: Product.ProductType in [.nonConsumable, .autoRenewable, .nonRenewable] {
            XCTAssertThrowsError(try configuration.validate(productID: "month", productType: type)) { error in
                XCTAssertEqual(error as? QSPurchaseError, .excludedProduct(productID: "month"))
            }
        }
        configuration.excludedProductIDs.removeAll()
        try configuration.validate(productID: "month", productType: .nonRenewable)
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
