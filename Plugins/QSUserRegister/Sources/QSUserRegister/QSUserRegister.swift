import Foundation
import QSDeviceInfo

/// 由宿主主动调用。每个设备用户标识成功注册一次。
public enum QSUserRegister {
    /// Custom Funcs

    /// 替换后续注册使用的配置，已开始的任务保留原配置。
    public static func configure(
        apiUrl: String,
        apiParameterNameModel: QSUserRegisterApiParameterNameModel,
        aesSecretKey: String,
        aesIv: String,
        aesSctToken: String
    ) {
        commands.yield(.configure(UserRegisterConfig(
            apiUrl: apiUrl, names: apiParameterNameModel, aesSecretKey: aesSecretKey,
            aesIv: aesIv, aesSctToken: aesSctToken
        )))
    }

    /// 提交后立即返回。插件自动获取设备用户标识，暂时无法获取时持续重试。
    public static func register(fcmId: String, locale: String, pushState: Bool) {
        commands.yield(.register(fcmId: fcmId, locale: locale, pushState: pushState))
    }

    /// Properties

    private enum Command: Sendable {
        case configure(UserRegisterConfig)
        case register(fcmId: String, locale: String, pushState: Bool)
    }

    // 两个同步入口共享一个有序队列，避免分别创建 Task 导致初始化、注册和重新配置乱序。
    private static let commands: AsyncStream<Command>.Continuation = {
        let (stream, continuation) = AsyncStream<Command>.makeStream()
        Task(priority: .utility) {
            let manager = UserRegisterManager()
            for await command in stream {
                switch command {
                case .configure(let config):
                    await manager.configure(config: config)
                case let .register(fcmId, locale, pushState):
                    guard await manager.beginLookup() else { continue }
                    Task {
                        let userId = await UserRegisterRetry.resolveUserId {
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
