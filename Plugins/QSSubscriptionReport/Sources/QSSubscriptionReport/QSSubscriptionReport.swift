import Foundation

/// 由宿主提交已验证的订阅交易。两种调用按提交顺序异步处理。
public enum QSSubscriptionReport {
    /// Custom Funcs

    /// 配置后自动恢复匹配的未完成任务，进行中的任务继续使用原配置。
    public static func configure(
        apiUrl: String,
        apiParameterNameModel: QSSubscriptionReportApiParameterNameModel,
        aesSecretKey: String,
        aesIv: String,
        aesSctToken: String
    ) {
        commands.yield(.configure(SubscriptionReportConfig(
            apiUrl: apiUrl, names: apiParameterNameModel, aesSecretKey: aesSecretKey,
            aesIv: aesIv, aesSctToken: aesSctToken
        )))
    }

    /// 兼容原调用，按原始交易 ID 去重。
    public static func reportSubscriptionInfo(
        fcmId: String, originTransactionId: String, originalPurchaseDateMs: Int64, locale: String
    ) {
        reportSubscriptionInfo(fcmId: fcmId, originTransactionId: originTransactionId,
                               originalPurchaseDateMs: originalPurchaseDateMs, locale: locale, transactionId: nil)
    }

    /// transactionId 只用于本地逐笔去重，服务端仍接收原始交易 ID 和首次购买时间。
    public static func reportSubscriptionInfo(
        fcmId: String, originTransactionId: String, originalPurchaseDateMs: Int64, locale: String,
        transactionId: String?
    ) {
        commands.yield(.report(SubscriptionReportInput(
            fcmId: fcmId, originTransactionId: originTransactionId,
            originalPurchaseDateMs: originalPurchaseDateMs, locale: locale, transactionId: transactionId
        )))
    }

    /// Properties

    private enum Command: Sendable {
        case configure(SubscriptionReportConfig)
        case report(SubscriptionReportInput)
    }

    private static let commands: AsyncStream<Command>.Continuation = {
        let (stream, continuation) = AsyncStream<Command>.makeStream()
        Task(priority: .utility) {
            let manager = SubscriptionReportManager()
            for await command in stream {
                let jobs: [SubscriptionReportManager.Job]
                switch command {
                case .configure(let config):
                    jobs = await manager.configure(config: config)
                case .report(let input):
                    guard let job = await manager.enqueue(input: input) else { continue }
                    jobs = [job]
                }
                for job in jobs {
                    Task {
                        await manager.run(job: job) { input in
                            try await job.request.prepare(input: input)
                        }
                    }
                }
            }
        }
        return continuation
    }()
}
