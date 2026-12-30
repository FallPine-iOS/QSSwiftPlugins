import Foundation
import StoreKit
import XCTest
@testable import QSInAppPurchase

@available(macOS 14, *)
final class QSEntitlementTests: XCTestCase {
    /// Custom Funcs

    func testStackAcrossProductsAndMatchEveryContributingOrder() {
        let monthly = order(id: 1)
        let quarterly = order(id: 2, product: "90d", bought: 20)
        let snapshot = scan(orders: [quarterly, monthly, quarterly], now: 20)
        XCTAssertEqual(snapshot.entitlements.map(\.transactionID), [2])
        XCTAssertEqual(snapshot.entitlements.first?.expirationDate, day(value: 120))
        XCTAssertEqual(snapshot.nextRecheck, day(value: 120))
        for order in [monthly, quarterly] {
            guard case let .active(delivered) = snapshot.delivery(for: order, now: day(value: 20)) else {
                return XCTFail("累加期间的每一笔均已交付")
            }
            XCTAssertEqual(delivered.transactionID, order.transactionID)
            XCTAssertEqual(delivered.expirationDate, day(value: 120))
        }
    }

    func testRefundRebuildsDurationAndDuplicatesCannotRestoreRevokedOrder() {
        let old = order(id: 1)
        let refund = order(id: 1, revoked: true)
        let valid = order(id: 2, product: "90d", bought: 20)
        let snapshot = scan(orders: [refund, valid, old], now: 21)
        XCTAssertEqual(snapshot.entitlements.first?.expirationDate, day(value: 110))
        XCTAssertEqual(snapshot.delivery(for: refund, now: day(value: 21)), .ended(refund))
        XCTAssertNotEqual(old.deliveryFingerprint, refund.deliveryFingerprint)
    }

    func testSameProductStackAndLatestHaveDifferentExpirations() {
        let orders = [order(id: 1), order(id: 2, bought: 20)]
        XCTAssertEqual(scan(orders: orders, now: 21).nextRecheck, day(value: 60))
        XCTAssertEqual(scan(orders: orders, now: 21, policy: .fromLatestPurchase).nextRecheck, day(value: 50))
        XCTAssertTrue(scan(orders: orders, now: 50, policy: .fromLatestPurchase).entitlements.isEmpty)
        XCTAssertTrue(scan(orders: orders, now: 60).entitlements.isEmpty)
    }

    func testLatestKeepsEachProductsMostRecentUnrevokedOrder() {
        let orders = [order(id: 1), order(id: 2, product: "90d", bought: 10),
                      order(id: 3, bought: 20, revoked: true)]
        let snapshot = scan(orders: orders, now: 21, policy: .fromLatestPurchase)
        XCTAssertEqual(Set(snapshot.entitlements.map(\.transactionID)), [1, 2])
        XCTAssertEqual(snapshot.nextRecheck, day(value: 30))
    }

    func testGapAndFiltering() {
        let previous = order(id: 1)
        let orders = [previous, order(id: 2, bought: 40), order(id: 3, product: "other"),
                      order(id: 4, type: .consumable), order(id: 5, upgraded: true)]
        let snapshot = scan(orders: orders, now: 41)
        XCTAssertEqual(snapshot.entitlements.first?.transactionID, 2)
        XCTAssertEqual(snapshot.nextRecheck, day(value: 70))
        guard case .ended = snapshot.delivery(for: previous, now: day(value: 41)) else {
            return XCTFail("间断前的订单应该已经过期")
        }
    }

    func testExcludedOrdersCannotExtendOrGrantMembership() {
        let excluded = order(id: 2, product: "other", bought: 10)
        for policy: QSNonRenewableExpirationPolicy in [.stackDurations, .fromLatestPurchase] {
            XCTAssertTrue(scan(orders: [excluded], now: 10, policy: policy).entitlements.isEmpty)
            let snapshot = scan(orders: [order(id: 1), excluded], now: 10, policy: policy)
            XCTAssertEqual(snapshot.entitlements.map(\.transactionID), [1])
            XCTAssertEqual(snapshot.nextRecheck, day(value: 30))
            XCTAssertEqual(snapshot.delivery(for: excluded, now: day(value: 10)), .waiting(excluded))
        }
    }

    func testExistingMembershipDoesNotProveAnotherPurchase() {
        var snapshot = scan(orders: [order(id: 1)], now: 10)
        snapshot.entitlements.append(order(id: 2, product: "forever", type: .nonConsumable))
        let newOrder = order(id: 3, bought: 10)
        let another = order(id: 4, product: "monthly", type: .autoRenewable)
        XCTAssertEqual(snapshot.delivery(for: newOrder, now: day(value: 10)), .waiting(newOrder))
        XCTAssertEqual(snapshot.delivery(for: another, now: day(value: 10)), .waiting(another))
        snapshot.unverified["monthly"] = "无法验证"
        XCTAssertNotNil(snapshot.verificationError)
        XCTAssertEqual(snapshot.delivery(for: another, now: day(value: 10)), .waiting(another))
    }

    func testRefundWaitsForStaleEntitlementToDisappear() {
        var snapshot = QSEntitlementSnapshot()
        let valid = order(id: 1, type: .nonConsumable)
        let refund = order(id: 1, type: .nonConsumable, revoked: true)
        snapshot.entitlements = [valid]
        XCTAssertEqual(snapshot.delivery(for: refund, now: day(value: 2)), .waiting(refund))
        snapshot.entitlements = []
        XCTAssertEqual(snapshot.delivery(for: refund, now: day(value: 2)), .ended(refund))
    }

    func testExpiredSubscriptionAndGracePeriod() {
        var snapshot = QSEntitlementSnapshot()
        var subscription = order(id: 1, type: .autoRenewable)
        subscription.expirationDate = day(value: 10)
        var grace = subscription
        grace.expirationDate = day(value: 17)
        snapshot.entitlements = [grace]
        XCTAssertEqual(snapshot.delivery(for: subscription, now: day(value: 12)), .active(grace))
        snapshot.entitlements = []
        snapshot.unverified[subscription.productID] = "签名无效"
        XCTAssertEqual(snapshot.delivery(for: subscription, now: day(value: 12)), .waiting(subscription))
        snapshot.unverified = [:]
        XCTAssertEqual(snapshot.delivery(for: subscription, now: day(value: 18)), .ended(subscription))
    }

    func testFailedVerificationOnlyRetainsSameUnexpiredProduct() {
        var snapshot = QSEntitlementSnapshot()
        let unrelated = order(id: 1, product: "forever", type: .nonConsumable)
        var subscription = order(id: 2, product: "monthly", type: .autoRenewable)
        subscription.expirationDate = day(value: 30)
        snapshot.unverified["monthly"] = "不能验证"
        let previous = [unrelated, subscription]
        XCTAssertEqual(snapshot.retainedEntitlements(previous: previous, now: day(value: 29)), [subscription])
        XCTAssertTrue(snapshot.retainedEntitlements(previous: previous, now: day(value: 30)).isEmpty)
        snapshot.endedSubscriptions.insert(subscription.transactionID)
        XCTAssertTrue(snapshot.retainedEntitlements(previous: previous, now: day(value: 29)).isEmpty)
    }

    func testRebuildAfterRefundInMiddleOfStack() {
        let first = order(id: 1)
        let second = order(id: 2, product: "90d", bought: 10, revoked: true)
        let third = order(id: 3, bought: 40)
        let snapshot = scan(orders: [third, second, first], now: 45)
        XCTAssertEqual(snapshot.entitlements.map(\.transactionID), [3])
        XCTAssertEqual(snapshot.nextRecheck, day(value: 70))
        XCTAssertEqual(snapshot.delivery(for: second, now: day(value: 45)), .ended(second))
    }

    private func scan(
        orders: [QSPurchaseTransaction],
        now: Int,
        policy: QSNonRenewableExpirationPolicy = .stackDurations
    ) -> QSEntitlementSnapshot {
        let configuration = QSPurchaseConfiguration(
            excludedProductIDs: ["other"],
            nonRenewableDurations: ["30d": 30 * 86400, "90d": 90 * 86400, "other": 86400],
            nonRenewableExpirationPolicy: policy
        )
        var snapshot = QSEntitlementSnapshot()
        snapshot.applyNonRenewables(transactions: orders, configuration: configuration, now: day(value: now))
        return snapshot
    }

    private func day(value: Int) -> Date {
        Date(timeIntervalSince1970: Double(value) * 86400)
    }

    private func order(
        id: UInt64, product: String = "30d", type: Product.ProductType = .nonRenewable,
        bought: Int = 0, revoked: Bool = false, upgraded: Bool = false
    ) -> QSPurchaseTransaction {
        QSPurchaseTransaction(
            productID: product, productType: type, transactionID: id, originalTransactionID: id,
            purchaseDate: day(value: bought), originalPurchaseDate: day(value: bought), expirationDate: nil,
            revocationDate: revoked ? day(value: 21) : nil, isUpgraded: upgraded, price: nil, currencyCode: nil,
            isFreeTrial: false, jwsRepresentation: "", appAccountToken: nil
        )
    }
}
