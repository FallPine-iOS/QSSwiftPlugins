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
        let event = try await second.resolve(purchase: tx, reason: .purchase, ownership: .purchased, active: true)
        XCTAssertEqual(event?.context["kind"], "first")
        XCTAssertEqual(event?.transactionID, 100)
        XCTAssertEqual(event?.purchaseDate, tx.purchaseDate)
        let restarted = QSDirectPurchaseStore(directory: url)
        let pending = try await restarted.pending()
        XCTAssertEqual(pending, [try XCTUnwrap(event)])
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
            purchaseDate: date, originalPurchaseDate: date, expirationDate: nil, revocationDate: nil,
            isUpgraded: false, price: nil, currencyCode: nil, isFreeTrial: false, jwsRepresentation: "",
            appAccountToken: token
        )
    }
}
