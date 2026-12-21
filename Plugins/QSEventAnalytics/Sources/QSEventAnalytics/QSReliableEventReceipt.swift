/// 入队结果。仅 confirmed 表示业务服务端已确认。
public struct QSReliableEventReceipt: Sendable, Equatable {
    public enum Status: Int, Sendable {
        case pending = 0
        case confirmed = 1
        case rejected = 2
    }

    public let eventID: String
    public let status: Status
}
