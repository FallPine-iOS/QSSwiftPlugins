import Foundation
import XCTest
@testable import QSInAppPurchase

final class QSRenewalLedgerTests: XCTestCase {
    /// Custom Funcs

    func testFirstDisabledStateOnlyEstablishesBaseline() throws {
        var ledger = QSRenewalLedger()
        XCTAssertTrue(ledger.record(states: [state(enabled: false)], persistEvents: true).isEmpty)
        ledger = try restarted(ledger: ledger)
        XCTAssertTrue(ledger.record(states: [state(enabled: false)], persistEvents: true).isEmpty)
        XCTAssertTrue(ledger.pending.isEmpty)
    }

    func testTrialCancellationEmitsTwoEventsAndReplaysOnlyUnacknowledged() throws {
        var ledger = QSRenewalLedger()
        let enabled = state(enabled: true)
        let disabled = state(enabled: false)
        XCTAssertTrue(ledger.record(states: [enabled], persistEvents: true).isEmpty)
        let first = ledger.record(states: [disabled], persistEvents: true)
        XCTAssertEqual(first.map(\.kind), [.autoRenewCancelled, .freeTrialCancelled])
        XCTAssertEqual(Set(first.map(\.eventID)).count, 2)
        XCTAssertTrue(ledger.record(states: [disabled], persistEvents: true).isEmpty)
        ledger = try restarted(ledger: ledger)
        XCTAssertEqual(ledger.pending, first)
        let id = try XCTUnwrap(first.first?.eventID)
        ledger.acknowledge(id: id)
        ledger.acknowledge(id: id)
        ledger = try restarted(ledger: ledger)
        XCTAssertEqual(ledger.pending, Array(first.dropFirst()))
        XCTAssertEqual(ledger.record(states: [enabled], persistEvents: true).map(\.kind), [.autoRenewResumed])
        let second = ledger.record(states: [disabled], persistEvents: true)
        XCTAssertEqual(second.map(\.kind), first.map(\.kind))
        XCTAssertTrue(Set(first.map(\.eventID)).isDisjoint(with: second.map(\.eventID)))
    }

    func testPersistenceOffStillRecordsChangesAndPreservesEarlierEvents() throws {
        var ledger = QSRenewalLedger()
        _ = ledger.record(states: [state(enabled: true)], persistEvents: true)
        let before = ledger.record(states: [state(enabled: false, trial: false)], persistEvents: true)
        XCTAssertEqual(before.map(\.kind), [.autoRenewCancelled])
        let live = ledger.record(states: [state(enabled: true)], persistEvents: false)
        XCTAssertEqual(live.map(\.kind), [.autoRenewResumed])
        ledger = try restarted(ledger: ledger)
        XCTAssertEqual(ledger.pending, before)
        XCTAssertTrue(ledger.record(states: [state(enabled: true)], persistEvents: true).isEmpty)
    }

    func testSubscriptionContinuityAndDifferentChains() {
        var ledger = QSRenewalLedger()
        _ = ledger.record(states: [state(enabled: true)], persistEvents: true)
        let changed = state(enabled: false, trial: nil, id: 100, original: 1)
        let independent = state(enabled: false, id: 101, original: 101)
        let events = ledger.record(states: [changed, independent], persistEvents: false)
        XCTAssertEqual(events.map(\.kind), [.autoRenewCancelled])
        XCTAssertEqual(events.first?.transactionID, 100)
        XCTAssertEqual(events.first?.originalTransactionID, 1)
        XCTAssertTrue(ledger.pending.isEmpty)
    }

    func testLegacyPendingEventsAndNewCyclesShareLedger() throws {
        var ledger = QSRenewalLedger()
        _ = ledger.record(states: [state(enabled: true)], persistEvents: true)
        let old = ledger.record(states: [state(enabled: false, trial: false)], persistEvents: true)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(ledger)) as? [String: Any])
        var rows = try XCTUnwrap(json["pending"] as? [[String: Any]])
        rows[0]["originalTransactionID"] = nil
        json["pending"] = rows
        ledger = try JSONDecoder().decode(QSRenewalLedger.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(ledger.pending.first?.eventID, old.first?.eventID)
        XCTAssertNil(ledger.pending.first?.originalTransactionID)
        _ = ledger.record(states: [state(enabled: true, id: 2)], persistEvents: true)
        _ = ledger.record(states: [state(enabled: false, id: 3)], persistEvents: true)
        ledger = try restarted(ledger: ledger)
        XCTAssertEqual(ledger.pending.map(\.transactionID), [1, 2, 3, 3])
        XCTAssertEqual(ledger.pending.map(\.originalTransactionID), [nil, 1, 1, 1])
    }

    func testOldestBaselineEvictedByInsertionOrder() {
        var ledger = QSRenewalLedger()
        for i: UInt64 in 2...502 {
            _ = ledger.record(states: [state(enabled: true, id: i, original: i)], persistEvents: true)
        }
        XCTAssertEqual(ledger.baseline.count, 500)
        XCTAssertNil(ledger.baseline["2"])
        XCTAssertNotNil(ledger.baseline["100"])
    }

    private func restarted(ledger: QSRenewalLedger) throws -> QSRenewalLedger {
        try JSONDecoder().decode(QSRenewalLedger.self, from: JSONEncoder().encode(ledger))
    }

    private func state(enabled: Bool, trial: Bool? = true, id: UInt64 = 1, original: UInt64 = 1) -> QSRenewalState {
        QSRenewalState(
            productID: "weekly", transactionID: id, originalTransactionID: original,
            willAutoRenew: enabled, expirationDate: nil, isFreeTrial: trial
        )
    }
}
