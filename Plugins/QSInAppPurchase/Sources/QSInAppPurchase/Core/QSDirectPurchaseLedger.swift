import Foundation

/// 一次请求只能产生一笔主动购买成功记录。消费请求和保存结果使用同一份快照。
struct QSDirectPurchaseLedger: Codable, Sendable {
    private struct Request: Codable, Sendable {
        let productID: String
        let context: [String: String]
    }

    /// Custom Funcs

    mutating func begin(productID: String, context: [String: String]) -> UUID {
        let token = UUID()
        requests[token] = Request(productID: productID, context: context)
        return token
    }

    func matches(token: UUID, productID: String) -> Bool {
        requests[token]?.productID == productID
    }

    mutating func cancel(token: UUID) {
        requests[token] = nil
    }

    mutating func resolve(token: UUID, productID: String, transactionID: UInt64, purchaseDate: Date,
                          active: Bool) -> QSPurchaseSuccess? {
        guard let request = requests[token], request.productID == productID else { return nil }
        requests[token] = nil
        guard active, !pending.contains(where: { $0.transactionID == transactionID }) else { return nil }
        let event = QSPurchaseSuccess(productID: productID, transactionID: transactionID,
                                      purchaseDate: purchaseDate, context: request.context)
        pending.append(event)
        return event
    }

    mutating func acknowledge(transactionID: UInt64) {
        pending.removeAll { $0.transactionID == transactionID }
    }

    /// Properties

    private var requests: [UUID: Request] = [:]
    private(set) var pending: [QSPurchaseSuccess] = []
}
