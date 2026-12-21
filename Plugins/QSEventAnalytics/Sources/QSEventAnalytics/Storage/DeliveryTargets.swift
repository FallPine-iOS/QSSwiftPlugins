/// 数据库中的待处理渠道位。初始化前只标记 unbound，首次配置后原行绑定渠道。
struct DeliveryTargets: OptionSet, Sendable {
    let rawValue: Int
    static let api = DeliveryTargets(rawValue: 1)
    static let firebase = DeliveryTargets(rawValue: 2)
    static let unbound = DeliveryTargets(rawValue: 4)
    static let all: DeliveryTargets = [.api, .firebase, .unbound]
}
