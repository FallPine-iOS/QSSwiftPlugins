#if os(iOS)
import Foundation

/// 由宿主主动调用。每个用户成功上报一次。
public enum QSAttributionReport {
    /// Custom Funcs

    /// 替换后续上报使用的配置，已开始的任务保留原配置。
    public static func configure(
        apiUrl: String,
        apiParameterNameModel: QSAttributionReportApiParameterNameModel,
        aesSecretKey: String,
        aesIv: String,
        aesSctToken: String
    ) {
        commands.yield(.configure(AttributionReportConfig(
            apiUrl: apiUrl, names: apiParameterNameModel, aesSecretKey: aesSecretKey,
            aesIv: aesIv, aesSctToken: aesSctToken
        )))
    }

    /// 提交后立即返回。未配置、用户 ID 为空、已成功或正在上报时忽略本次调用。
    public static func reportAttributionInfo(userId: String, fcmId: String, locale: String, pushState: Bool) {
        commands.yield(.report(userId: userId, fcmId: fcmId, locale: locale, pushState: pushState))
    }

    /// Properties

    // 两个同步入口共享一个有序队列，避免分别创建 Task 导致初始化、上报和重新配置乱序。
    private static let commands: AsyncStream<AttributionReportCommand>.Continuation = {
        let (stream, continuation) = AsyncStream<AttributionReportCommand>.makeStream()
        Task(priority: .utility) {
            let manager = AttributionReportManager(defaults: .standard)
            for await command in stream {
                switch command {
                case .configure(let config):
                    await manager.configure(config: config)
                case let .report(userId, fcmId, locale, pushState):
                    guard let request = await manager.start(
                        userId: userId, fcmId: fcmId, locale: locale, pushState: pushState
                    ) else { continue }
                    Task {
                        let success = await request.run()
                        await manager.finish(userId: userId, success: success)
                    }
                }
            }
        }
        return continuation
    }()
}
#endif
