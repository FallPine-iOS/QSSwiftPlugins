import Foundation
import StoreKit
import XCTest
@testable import QSInAppPurchase

@available(macOS 14, *)
final class QSDirectPurchaseTests: XCTestCase {
    /// Custom Funcs

    func testDelayedPurchaseSurvivesRestartUntilAcknowledgement() async throws {
        let url = directory()
        let token = try await QSDirectPurchaseStore(directory: url).begin(productID: "week", context: ["kind": "first"])
        let second = QSDirectPurchaseStore(directory: url)
        let tx = purchase(id: 100, token: token)
        let result = try await second.resolve(purchase: tx, reason: .purchase, ownership: .purchased, active: true)
        let event = try XCTUnwrap(result)
        XCTAssertEqual(event.context["kind"], "first")
        XCTAssertEqual(event.productID, tx.productID)
        XCTAssertEqual(event.productType, tx.productType)
        XCTAssertEqual(event.transactionID, tx.transactionID)
        XCTAssertEqual(event.transactionIDString, tx.transactionIDString)
        XCTAssertEqual(event.originalTransactionID, tx.originalTransactionID)
        XCTAssertEqual(event.originalTransactionIDString, tx.originalTransactionIDString)
        XCTAssertEqual(event.purchaseDate, tx.purchaseDate)
        XCTAssertEqual(event.purchaseTimestampMs, tx.purchaseTimestampMs)
        XCTAssertEqual(event.originalPurchaseDate, tx.originalPurchaseDate)
        XCTAssertEqual(event.originalPurchaseTimestampMs, tx.originalPurchaseTimestampMs)
        XCTAssertEqual(event.expirationDate, tx.expirationDate)
        XCTAssertEqual(event.revocationDate, tx.revocationDate)
        XCTAssertEqual(event.isRevoked, tx.isRevoked)
        XCTAssertEqual(event.isUpgraded, tx.isUpgraded)
        XCTAssertEqual(event.price, tx.price)
        XCTAssertEqual(event.priceString, tx.priceString)
        XCTAssertEqual(event.currencyCode, tx.currencyCode)
        XCTAssertEqual(event.isFreeTrial, tx.isFreeTrial)
        XCTAssertEqual(event.appAccountToken, token)
        let data = try Data(contentsOf: url.appendingPathComponent("direct-purchases.json"))
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains(tx.jwsRepresentation))
        let restarted = QSDirectPurchaseStore(directory: url)
        let pending = try await restarted.pending()
        XCTAssertEqual(pending, [event])
        let replay = try await restarted.resolve(purchase: tx, reason: .purchase, ownership: .purchased, active: true)
        XCTAssertNil(replay)
        try await restarted.acknowledge(transactionID: 100)
        try await restarted.acknowledge(transactionID: 100)
        let final = QSDirectPurchaseStore(directory: url)
        let remaining = try await final.pending()
        XCTAssertTrue(remaining.isEmpty)
        let restored = try await final.resolve(purchase: tx, reason: .purchase, ownership: .purchased, active: true)
        XCTAssertNil(restored)
    }

    func testLegacyAndNewSuccessesCanBeReplayedAndAcknowledgedIndependently() async throws {
        let url = directory()
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let legacy = """
        {"requests":[],"pending":[{"productID":"week","transactionID":77,"purchaseDate":123,
        "context":{"kind":"legacy"}}]}
        """
        try Data(legacy.utf8).write(to: url.appendingPathComponent("direct-purchases.json"))
        let store = QSDirectPurchaseStore(directory: url)
        let token = try await store.begin(productID: "week", context: ["kind": "new"])
        let result = try await store.resolve(purchase: purchase(id: 78, token: token), reason: .purchase,
                                             ownership: .purchased, active: true)
        let event = try XCTUnwrap(result)
        let restarted = QSDirectPurchaseStore(directory: url)
        let pending = try await restarted.pending()
        XCTAssertEqual(pending.map(\.transactionID), [77, 78])
        let old = try XCTUnwrap(pending.first)
        XCTAssertEqual(old.context["kind"], "legacy")
        XCTAssertEqual(old.purchaseDate, Date(timeIntervalSinceReferenceDate: 123))
        XCTAssertNil(old.productType)
        XCTAssertNil(old.originalTransactionID)
        XCTAssertNil(old.originalTransactionIDString)
        XCTAssertNil(old.originalPurchaseDate)
        XCTAssertNil(old.originalPurchaseTimestampMs)
        XCTAssertNil(old.isFreeTrial)
        XCTAssertNil(old.appAccountToken)
        try await restarted.acknowledge(transactionID: old.transactionID)
        let remaining = try await QSDirectPurchaseStore(directory: url).pending()
        XCTAssertEqual(remaining, [event])
    }

    func testRenewalSharedUnknownAndWrongProductCannotClaimAnIntent() async throws {
        let store = QSDirectPurchaseStore(directory: directory())
        let token = try await store.begin(productID: "week", context: [:])
        for (order, reason, owner) in [
            (purchase(id: 1, token: token), Transaction.Reason.renewal, Transaction.OwnershipType.purchased),
            (purchase(id: 2, token: token), .purchase, .familyShared),
            (purchase(id: 3, token: nil), .purchase, .purchased),
            (purchase(id: 4, token: UUID()), .purchase, .purchased),
            (purchase(id: 5, token: token, product: "year"), .purchase, .purchased)
        ] {
            let result = try await store.resolve(purchase: order, reason: reason, ownership: owner, active: true)
            XCTAssertNil(result)
        }
        let real = try await store.resolve(purchase: purchase(id: 6, token: token), reason: .purchase,
                                           ownership: .purchased, active: true)
        XCTAssertEqual(real?.transactionID, 6)
    }

    func testConcurrentDeliveryAndSameProductRequests() async throws {
        let store = QSDirectPurchaseStore(directory: directory())
        let first = try await store.begin(productID: "week", context: ["kind": "first"])
        let second = try await store.begin(productID: "week", context: ["kind": "returning"])
        let order = purchase(id: 3, token: second)
        let count = try await withThrowingTaskGroup(of: Bool.self) { group in
            for _ in 0..<50 {
                group.addTask {
                    try await store.resolve(purchase: order, reason: .purchase, ownership: .purchased, active: true) != nil
                }
            }
            var accepted = 0
            for try await success in group where success { accepted += 1 }
            return accepted
        }
        XCTAssertEqual(count, 1)
        _ = try await store.resolve(purchase: purchase(id: 4, token: first), reason: .purchase,
                                    ownership: .purchased, active: true)
        let events = try await store.pending()
        XCTAssertEqual(events.map { $0.context["kind"] }, ["returning", "first"])
    }

    func testCancelledAndEndedRequestsDoNotReplay() async throws {
        let url = directory()
        let store = QSDirectPurchaseStore(directory: url)
        let cancelled = try await store.begin(productID: "week", context: [:])
        let ended = try await store.begin(productID: "week", context: [:])
        try await store.cancel(token: cancelled)
        let result = try await store.resolve(purchase: purchase(id: 10, token: ended), reason: .purchase,
                                             ownership: .purchased, active: false)
        XCTAssertNil(result)
        let recovered = QSDirectPurchaseStore(directory: url)
        for token in [ended, cancelled] {
            let replay = try await recovered.resolve(purchase: purchase(id: 10, token: token), reason: .purchase,
                                                     ownership: .purchased, active: true)
            XCTAssertNil(replay)
        }
    }

    private func directory() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    private func purchase(id: UInt64, token: UUID?, product: String = "week") -> QSPurchaseTransaction {
        let date = Date(timeIntervalSince1970: 1000)
        return QSPurchaseTransaction(
            productID: product, productType: .autoRenewable, transactionID: id, originalTransactionID: 1,
            purchaseDate: date, originalPurchaseDate: date.addingTimeInterval(-100.25),
            expirationDate: date.addingTimeInterval(604800), revocationDate: nil,
            isUpgraded: false, price: 9.99, currencyCode: "USD", isFreeTrial: false, jwsRepresentation: "test-jws",
            appAccountToken: token
        )
    }
}
