import Foundation

/// 在取标识和 IP 之前即可持久化。请求体一旦生成就直接复用，不从当前配置重新组装。
struct StoredEvent: Codable, Sendable {
    let id: UUID
    let api: String
    let names: QSApiParameterNameModel
    let event: QSApiEventModel
    let systemVersion: String
    let appVersion: String
    let environment: String
    var body: Data?
}
