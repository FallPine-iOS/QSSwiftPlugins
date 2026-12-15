import Darwin
import Foundation

/// 锁同时保护起点和当前时刻的采样，避免并发重置导致时间差下溢。
final class QSLaunchShowTimer: @unchecked Sendable {
    /// Custom Funcs

    func restart() {
        lock.lock()
        defer { lock.unlock() }
        startTicks = mach_continuous_time()
    }

    func elapsedSeconds() -> TimeInterval? {
        lock.lock()
        defer { lock.unlock() }
        guard let startTicks else { return nil }
        // 先计算 tick 差，再按设备时基换算，避免整数乘法溢出。
        let ticks = mach_continuous_time() - startTicks
        return Double(ticks) * Double(timebase.numer) / Double(timebase.denom) / 1_000_000_000
    }

    /// Properties

    private let lock = NSLock()
    private var startTicks: UInt64?
    private let timebase: mach_timebase_info_data_t = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return info
    }()
}
