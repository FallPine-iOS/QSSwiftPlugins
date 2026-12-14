import Foundation
import QSLog

actor SubscriptionReportManager {
    struct Job: Sendable {
        let id: String
        let request: SubscriptionReportRequest
        let record: SubscriptionReportRecord
    }

    /// Custom Funcs

    func configure(config: SubscriptionReportConfig) -> [Job] {
        guard config.isValid, let request = try? SubscriptionReportRequest(config: config) else {
            self.request = nil
            QSLog.error(message: "订阅上报配置无效，请检查接口、字段名和加密配置。", tag: Self.tag)
            return []
        }
        self.request = request
        var jobs: [Job] = []
        for id in SubscriptionReportStore.pendingKeys() where !active.contains(id) {
            do {
                let record = try request.store.load(id: id)
                active.insert(id)
                jobs.append(Job(id: id, request: request, record: record))
            } catch {
                QSLog.warning(message: "订阅任务与当前配置不匹配或记录损坏，保留原记录。", tag: Self.tag)
            }
        }
        return jobs
    }

    func enqueue(input: SubscriptionReportInput) -> Job? {
        guard let request, input.isValid else {
            QSLog.error(message: "请先配置订阅上报并检查原始交易 ID 和购买时间。", tag: Self.tag)
            return nil
        }
        let id = SubscriptionReportStore.storageKey(transactionId: input.originTransactionId)
        // 不覆盖其他配置留下的同一笔任务。首次保存与占位之间没有挂起点。
        guard !active.contains(id), !SubscriptionReportStore.contains(id: id) else { return nil }
        let record = SubscriptionReportRecord(stage: .preparing(input))
        do {
            try request.store.save(record: record, id: id)
            active.insert(id)
            return Job(id: id, request: request, record: record)
        } catch {
            QSLog.error(message: "订阅任务加密保存失败，未发起请求。", tag: Self.tag)
            return nil
        }
    }

    func run(
        job: Job,
        prepare: @Sendable (SubscriptionReportInput) async throws -> String?
    ) async {
        defer { active.remove(job.id) }
        var record = job.record
        do {
            while !Task.isCancelled {
                try await record.waitForRetry()
                try Task.checkCancellation()
                switch record.stage {
                case .preparing(let input):
                    if let data = try await prepare(input) {
                        // 先持久化正式密文，再发送首次请求。此后不再依赖设备和归因接口。
                        record = SubscriptionReportRecord(stage: .uploading(data))
                        try job.request.store.save(record: record, id: job.id)
                        continue
                    }
                    QSLog.warning(message: "设备用户标识暂不可用，稍后重试。", tag: Self.tag)
                case .uploading(let data):
                    if await job.request.post(data: data) {
                        SubscriptionReportStore.remove(id: job.id)
                        QSLog.info(message: "订阅数据上报成功。", tag: Self.tag)
                        return
                    }
                    QSLog.warning(message: "订阅数据上报失败，稍后重试。", tag: Self.tag)
                }
                try Task.checkCancellation()
                record.scheduleRetry()
                try job.request.store.save(record: record, id: job.id)
            }
        } catch is CancellationError {
            // 保留上次完整保存的状态，等待下次配置恢复。
        } catch {
            QSLog.error(message: "订阅数据编码、加密或保存失败，停止本次上报并保留已保存的记录。", tag: Self.tag)
        }
    }

    /// Properties

    private static let tag = "QSSubscriptionReport"
    private var request: SubscriptionReportRequest?
    private var active: Set<String> = []
}
