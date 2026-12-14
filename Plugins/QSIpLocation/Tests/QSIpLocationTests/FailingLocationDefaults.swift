import Foundation

/// 模拟时间戳可写，但位置数据写入失败。
final class FailingLocationDefaults: UserDefaults {
    /// System Funcs

    override func set(_ value: Any?, forKey defaultName: String) {
        if defaultName != "kQSIpLocationModelKey" {
            super.set(value, forKey: defaultName)
        }
    }
}
