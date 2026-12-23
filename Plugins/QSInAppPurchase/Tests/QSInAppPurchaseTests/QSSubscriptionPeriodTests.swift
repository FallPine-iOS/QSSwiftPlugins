import StoreKit
import XCTest
@testable import QSInAppPurchase

@available(macOS 14, *)
final class QSSubscriptionPeriodTests: XCTestCase {
    /// Custom Funcs

    func testNormalizesDayMultiplesOfSevenToWeeks() {
        XCTAssertEqual(QSSubscriptionPeriod(unit: .day, value: 7), QSSubscriptionPeriod(unit: .week, value: 1))
        XCTAssertEqual(QSSubscriptionPeriod(unit: .day, value: 14), QSSubscriptionPeriod(unit: .week, value: 2))
        XCTAssertEqual(QSSubscriptionPeriod(unit: .day, value: 28), QSSubscriptionPeriod(unit: .week, value: 4))
    }

    func testCombinesPeriodCountBeforeNormalization() {
        let weeklyTrial = QSSubscriptionPeriod(unit: .day, value: 1, periodCount: 7)
        XCTAssertEqual(weeklyTrial.unit, .week)
        XCTAssertEqual(weeklyTrial.value, 1)

        let threeDayTrial = QSSubscriptionPeriod(unit: .day, value: 3, periodCount: 1)
        XCTAssertEqual(threeDayTrial.unit, .day)
        XCTAssertEqual(threeDayTrial.value, 3)

        let sixMonthOffer = QSSubscriptionPeriod(unit: .month, value: 2, periodCount: 3)
        XCTAssertEqual(sixMonthOffer.unit, .month)
        XCTAssertEqual(sixMonthOffer.value, 6)
    }

    func testPreservesNonMultipleDaysAndOtherUnits() {
        for (unit, value) in [
            (Product.SubscriptionPeriod.Unit.day, 1),
            (.day, 3),
            (.day, 10),
            (.day, 30),
            (.week, 1),
            (.week, 2),
            (.month, 1),
            (.month, 3),
            (.year, 1),
        ] {
            let period = QSSubscriptionPeriod(unit: unit, value: value)
            XCTAssertEqual(period.unit, unit)
            XCTAssertEqual(period.value, value)
        }
    }

    func testHandlesNonPositiveValuesAndOverflowWithoutInvalidConversion() {
        let zeroDays = QSSubscriptionPeriod(unit: .day, value: 0)
        XCTAssertEqual(zeroDays.unit, .day)
        XCTAssertEqual(zeroDays.value, 0)

        let negativeDays = QSSubscriptionPeriod(unit: .day, value: -7)
        XCTAssertEqual(negativeDays.unit, .day)
        XCTAssertEqual(negativeDays.value, -7)

        let zeroCount = QSSubscriptionPeriod(unit: .day, value: 7, periodCount: 0)
        XCTAssertEqual(zeroCount.unit, .day)
        XCTAssertEqual(zeroCount.value, 0)

        let overflow = QSSubscriptionPeriod(unit: .day, value: Int.max, periodCount: 2)
        XCTAssertEqual(overflow.unit, .day)
        XCTAssertEqual(overflow.value, Int.max)
    }
}
