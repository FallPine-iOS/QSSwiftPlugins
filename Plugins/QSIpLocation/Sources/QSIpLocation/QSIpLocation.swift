import Foundation

/// 查询当前网络出口的公网 IP 和大致地理位置。
public enum QSIpLocation {
    /// Custom Funcs

    /// 24 小时内优先返回有效缓存。全部服务均失败时返回 nil。
    public static func getIpLocation() async -> QSIpLocationModel? {
        await service.getIpLocation()
    }

    /// Properties

    private static let service = QSIpLocationService(
        session: URLSession(configuration: .ephemeral),
        cache: QSIpLocationCache(defaults: .standard)
    )
}
