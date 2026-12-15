import XCTest
@testable import QSLaunchShowManager

final class QSLaunchShowManagerTests: XCTestCase {
    func testNoRecord() {
        let timer = QSLaunchShowTimer()
        XCTAssertNil(timer.elapsedSeconds())
        XCTAssertFalse(QSLaunchShowInterval.seconds(1).isDue(after: timer.elapsedSeconds()))
    }

    func testTwelveHourBoundary() {
        let interval = QSLaunchShowInterval.hours(12)
        XCTAssertFalse(interval.isDue(after: 43_200.0.nextDown))
        XCTAssertTrue(interval.isDue(after: 43_200))
        XCTAssertTrue(interval.isDue(after: 43_201))
    }

    func testIntervalUnits() {
        let cases: [(QSLaunchShowInterval, Double)] = [
            (.seconds(0.5), 0.5), (.minutes(2), 120), (.hours(1.5), 5_400), (.days(2), 172_800)
        ]
        for (interval, seconds) in cases {
            XCTAssertFalse(interval.isDue(after: seconds.nextDown))
            XCTAssertTrue(interval.isDue(after: seconds))
        }
    }

    func testPublicAPIOnlyRestartsWhenMarked() {
        QSLaunchShowManager.markShown()
        XCTAssertFalse(QSLaunchShowManager.needShow())
        let interval = QSLaunchShowInterval.seconds(0.05)
        Thread.sleep(forTimeInterval: 0.06)
        XCTAssertTrue(QSLaunchShowManager.needShow(interval: interval))
        XCTAssertTrue(QSLaunchShowManager.needShow(interval: interval))
        XCTAssertFalse(QSLaunchShowManager.needShow())
        QSLaunchShowManager.markShown()
        XCTAssertFalse(QSLaunchShowManager.needShow(interval: interval))
    }

    func testConcurrentReadsAndRestarts() {
        let timer = QSLaunchShowTimer()
        timer.restart()
        DispatchQueue.concurrentPerform(iterations: 2_000) { index in
            if index.isMultiple(of: 2) {
                timer.restart()
            } else {
                guard let elapsed = timer.elapsedSeconds(), elapsed >= 0, elapsed < 43_200 else {
                    XCTFail("并发读取的计时结果无效")
                    return
                }
            }
        }
    }

    #if !DEBUG
    func testInvalidIntervalsReturnFalseInRelease() {
        let intervals: [QSLaunchShowInterval] = [
            .seconds(0), .minutes(-1), .hours(.nan), .seconds(.infinity),
            .seconds(-.infinity), .days(.greatestFiniteMagnitude)
        ]
        for interval in intervals {
            XCTAssertFalse(interval.isDue(after: .greatestFiniteMagnitude))
            XCTAssertFalse(QSLaunchShowManager.needShow(interval: interval))
        }
    }
    #endif
}
