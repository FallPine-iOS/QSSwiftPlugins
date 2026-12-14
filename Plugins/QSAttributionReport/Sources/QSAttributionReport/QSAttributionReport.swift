#if os(iOS) || os(macOS) || os(visionOS)
import Foundation
import QSDeviceInfo

/// 由宿主主动调用。每个设备用户标识成功上报一次。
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

    /// 提交后立即返回。插件自动获取设备用户标识，暂时无法获取时持续重试。
    public static func reportAttributionInfo(fcmId: String, locale: String, pushState: Bool) {
        commands.yield(.report(fcmId: fcmId, locale: locale, pushState: pushState))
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
                case let .report(fcmId, locale, pushState):
                    guard await manager.beginLookup() else { continue }
                    Task {
                        let userId = await AttributionReportRetry.resolveUserId {
                            await QSDeviceInfo.getUserId()
                        }
                        guard let request = await manager.start(
                            userId: userId, fcmId: fcmId, locale: locale, pushState: pushState
                        ) else { return }
                        let success = await request.run()
                        await manager.finish(userId: request.userId, success: success)
                    }
                }
            }
        }
        return continuation
    }()
}
#endif
