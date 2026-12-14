import Foundation
import QSDeviceInfo
import QSIpLocation

/// 数据库及重试状态共享一个隔离域。首次发送可以并行，历史记录始终只由一个任务逐条补发。
actor AnalyticsManager {
    func configure(enabled: Bool) {
        guard enabled else {
            generation &+= 1
            monitor = nil
            online = false
            cancelTimer()
            return
        }
        if monitor == nil {
            let token = generation
            monitor = NetworkMonitor(onChange: { [weak self] connected in
                Task { await self?.connectionChanged(connected, token: token) }
            }, onForeground: { [weak self] in
                Task { await self?.schedule() }
            })
        }
        schedule()
    }

    func submit(record: StoredEvent, persist: Bool, callbacks: EventCallbacks) {
        var saved = false
        if persist {
            do {
                try database().insert(record)
                saved = true
                AnalyticsLog.debug("事件已写入 SQLite。")
            } catch {
                AnalyticsLog.error(.database)
            }
        }
        let stored = saved
        Task {
            let result = await send(record: record, stored: stored, retryToken: nil)
            if stored { finish(id: record.id, failures: 0, error: result) }
            callbacks.finish(event: record.event, error: result)
            if stored { schedule() }
        }
    }

    private func send(record: StoredEvent, stored: Bool, retryToken: UInt64?) async -> QSEventAnalyticsError? {
        do {
            let body: Data
            if let existing = record.body {
                body = existing
            } else {
                guard let userId = await QSDeviceInfo.getUserId(), !userId.isEmpty else {
                    throw QSEventAnalyticsError.userIdUnavailable
                }
                let location = await QSIpLocation.getIpLocation()
                body = try ApiEventRequest.makeBody(
                    record: record, userId: userId, ip: location?.ip ?? "",
                    country: location?.countryName ?? "", city: location?.cityName ?? ""
                )
                if stored {
                    var completed = record
                    completed.body = body
                    do { try database().update(completed) }
                    catch { AnalyticsLog.error(.database) }
                }
            }
            if let retryToken, !online || generation != retryToken { return .network }
            try await ApiEventRequest.upload(api: record.api, body: body)
            AnalyticsLog.debug(retryToken == nil ? "API 上报成功。" : "历史事件补发成功。")
            return nil
        } catch {
            let reason = error as? QSEventAnalyticsError ?? .encoding
            AnalyticsLog.error(reason)
            return reason
        }
    }

    private func finish(id: UUID, failures: Int, error: QSEventAnalyticsError?) {
        do {
            if error == nil {
                try database().delete(id: id)
            } else {
                let deadline = Date().timeIntervalSince1970 + RetryPolicy.delay(previousFailures: failures)
                try database().postpone(id: id, until: deadline)
                AnalyticsLog.debug("已保留事件，等待下次补发。")
            }
        } catch {
            // 写入或删除失败时不要在无延迟的循环中反复请求。
            AnalyticsLog.error(.database)
            blockedUntil = Date().timeIntervalSince1970 + 30
        }
    }

    private func database() throws -> EventDatabase {
        if let store { return store }
        let opened = try EventDatabase.open()
        store = opened
        return opened
    }

    private func connectionChanged(_ connected: Bool, token: UInt64) {
        guard generation == token else { return }
        online = connected
        if connected { schedule() }
        else { cancelTimer() }
    }

    /// 每次只等待最早的到期时间。网络恢复、回前台和初始化都会重新检查。
    private func schedule() {
        guard online, !retrying else { return }
        do {
            guard let next = try database().nextDeadline() else { return }
            armTimer(at: max(next, blockedUntil))
        } catch {
            AnalyticsLog.error(.database)
            armTimer(at: Date().timeIntervalSince1970 + 30)
        }
    }

    private func cancelTimer() {
        timer?.cancel()
        timer = nil
        deadline = nil
    }

    private func armTimer(at time: TimeInterval) {
        if let deadline, deadline <= time { return }
        cancelTimer()
        deadline = time
        let delay = max(0, min(1800, time - Date().timeIntervalSince1970))
        timer = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000)) }
            catch { return }
            await self?.retryPage()
        }
    }

    private func retryPage() async {
        guard !Task.isCancelled, online, !retrying else { return }
        timer = nil
        deadline = nil
        retrying = true
        let token = generation
        defer {
            retrying = false
            schedule()
        }
        do {
            let rows = try database().pending(at: Date().timeIntervalSince1970)
            for row in rows {
                guard online, token == generation, blockedUntil <= Date().timeIntervalSince1970 else { return }
                let result = await send(record: row.record, stored: true, retryToken: token)
                if result != nil && (!online || generation != token) { return }
                finish(id: row.record.id, failures: row.failures, error: result)
            }
        } catch {
            AnalyticsLog.error(.database)
            blockedUntil = Date().timeIntervalSince1970 + 30
        }
    }

    /// Properties

    private var store: EventDatabase?
    private var monitor: NetworkMonitor?
    private var online = false
    private var generation: UInt64 = 0
    private var retrying = false
    private var timer: Task<Void, Never>?
    private var deadline: TimeInterval?
    private var blockedUntil: TimeInterval = 0
}
