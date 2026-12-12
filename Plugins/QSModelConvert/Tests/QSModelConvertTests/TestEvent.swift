import Foundation

struct TestEvent: Codable, Equatable {
    /// Properties

    let eventName: String
    let createdAt: Date
    let extra: [String: String]?
}
