import Foundation

struct SubscriptionReportInput: Codable, Sendable {
    /// Properties

    let fcmId: String
    let originTransactionId: String
    let originalPurchaseDateMs: Int64
    let locale: String

    var isValid: Bool {
        !originTransactionId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            originalPurchaseDateMs > 0
    }
}
