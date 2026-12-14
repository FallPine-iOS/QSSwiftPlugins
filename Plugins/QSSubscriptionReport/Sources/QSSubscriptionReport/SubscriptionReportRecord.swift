import Foundation

struct SubscriptionReportRecord: Codable, Sendable {
    enum Stage: Codable, Sendable {
        case preparing(SubscriptionReportInput)
        case uploading(String)
    }

    /// Custom Funcs

    mutating func scheduleRetry() {
        let seconds = Self.delays[min(failureCount, Self.delays.count - 1)]
        failureCount += 1
        nextRetry = Date().addingTimeInterval(seconds)
    }

    func waitForRetry() async throws {
        guard let nextRetry else { return }
        let seconds = min(nextRetry.timeIntervalSinceNow, 60)
        if seconds > 0 {
            try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
        }
    }

    /// Properties

    let stage: Stage
    private(set) var failureCount = 0
    private(set) var nextRetry: Date?
    private static let delays: [TimeInterval] = [2, 5, 10, 20, 40, 60]
}
