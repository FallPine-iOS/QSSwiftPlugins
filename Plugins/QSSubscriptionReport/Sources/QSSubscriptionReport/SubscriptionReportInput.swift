import Foundation

struct SubscriptionReportInput: Codable, Sendable {
    /// Properties

    let fcmId: String
    let originTransactionId: String
    let originalPurchaseDateMs: Int64
    let locale: String

    var transactionId: String? = nil

    var orderID: String {
        let current = transactionId?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return current.isEmpty ? originTransactionId : current
    }

    var isValid: Bool {
        !originTransactionId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            originalPurchaseDateMs > 0
    }
}
