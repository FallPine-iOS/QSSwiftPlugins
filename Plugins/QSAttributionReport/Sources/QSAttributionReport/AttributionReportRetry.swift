import Foundation
import QSLog

struct AttributionReportRetry {
    /// Custom Funcs

    static func resolveUserId(lookup: () async -> String?) async -> String? {
        var retry = Self()
        while !Task.isCancelled {
            if let id = await lookup(), !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return id
            }
            let seconds = retry.nextDelay()
            QSLog.warning(message: "设备用户标识暂不可用，\(seconds) 秒后重试。", tag: "QSAttributionReport")
            do {
                try await Task.sleep(nanoseconds: seconds * 1_000_000_000)
            } catch {
                return nil
            }
        }
        return nil
    }

    mutating func nextDelay() -> UInt64 {
        let seconds = Self.delays[index]
        index = min(index + 1, Self.delays.count - 1)
        return seconds
    }

    /// Properties

    private static let delays: [UInt64] = [2, 5, 10, 20, 40, 60]
    private var index = 0
}
