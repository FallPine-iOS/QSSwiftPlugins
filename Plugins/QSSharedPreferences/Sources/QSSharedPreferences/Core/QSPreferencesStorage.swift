import Foundation

// UserDefaults 支持多线程访问。实例固定使用同一存储空间，所有实例的修改操作共用一把锁。
struct QSPreferencesStorage: @unchecked Sendable {
    /// System Funcs

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    /// Custom Funcs

    static func shared(appGroup: String) throws -> Self {
        guard isValidGroup(identifier: appGroup), appGroup != Bundle.main.bundleIdentifier else {
            throw QSSharedPreferencesError.invalidAppGroup
        }

        let manager = FileManager.default
        guard let url = manager.containerURL(forSecurityApplicationGroupIdentifier: appGroup) else {
            throw QSSharedPreferencesError.appGroupUnavailable
        }
        #if os(macOS)
        // macOS 即使没有可用容器也可能返回预期路径。
        guard manager.isReadableFile(atPath: url.path), manager.isWritableFile(atPath: url.path) else {
            throw QSSharedPreferencesError.appGroupUnavailable
        }
        #endif
        guard let defaults = UserDefaults(suiteName: appGroup) else {
            throw QSSharedPreferencesError.appGroupUnavailable
        }
        return Self(defaults: defaults)
    }

    private static func isValidGroup(identifier: String) -> Bool {
        let parts = identifier.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 2, parts.allSatisfy({ part in
            !part.isEmpty && part.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
        }) else { return false }

        if parts[0] == "group" { return true }
        #if os(macOS)
        // macOS 还支持以开发团队标识开头的 App Group。
        return parts[0].count == 10 && parts[0].allSatisfy { $0.isUppercase || $0.isNumber }
        #else
        return false
        #endif
    }

    private func isValid(key: String) -> Bool {
        !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func set(key: String, value: Any) {
        guard isValid(key: key) else { return }
        Self.writeLock.withLock {
            defaults.set(value, forKey: Self.prefix + key)
        }
    }

    func value(key: String) -> Any? {
        guard isValid(key: key) else { return nil }
        return defaults.object(forKey: Self.prefix + key)
    }

    // NSNumber 可以在 Bool、Int、Double 之间自动转换，需要先判断原始类型。
    func bool(key: String) -> Bool? {
        guard let number = value(key: key) as? NSNumber,
              CFGetTypeID(number) == CFBooleanGetTypeID() else { return nil }
        return number.boolValue
    }

    private func number(key: String) -> NSNumber? {
        guard let number = value(key: key) as? NSNumber,
              CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        return number
    }

    func int(key: String) -> Int? {
        guard let number = number(key: key), !CFNumberIsFloatType(number) else { return nil }
        return Int(exactly: number)
    }

    func double(key: String) -> Double? {
        guard let number = number(key: key), CFNumberIsFloatType(number) else { return nil }
        return number.doubleValue
    }

    func setObject<T: Encodable & Sendable>(key: String, value: T) async throws {
        guard isValid(key: key) else { return }
        do {
            let data = try await Task.detached { try JSONEncoder().encode(value) }.value
            set(key: key, value: data)
        } catch {
            throw QSSharedPreferencesError.encodingFailed(error)
        }
    }

    func getObject<T: Decodable & Sendable>(key: String, type: T.Type) async throws -> T? {
        guard let data = value(key: key) as? Data else { return nil }
        do {
            return try await Task.detached { try JSONDecoder().decode(T.self, from: data) }.value
        } catch {
            throw QSSharedPreferencesError.decodingFailed(error)
        }
    }

    func remove(key: String) {
        guard isValid(key: key) else { return }
        Self.writeLock.withLock {
            defaults.removeObject(forKey: Self.prefix + key)
        }
    }

    func allKeys() -> [String] {
        defaults.dictionaryRepresentation().keys.compactMap { name in
            // 按字节移除 ASCII 前缀，避免键开头的组合符与前缀末尾的句点合并。
            guard name.utf8.starts(with: Self.prefix.utf8) else { return nil }
            let key = String(decoding: name.utf8.dropFirst(Self.prefix.utf8.count), as: UTF8.self)
            return isValid(key: key) ? key : nil
        }
    }

    func removeAll() {
        Self.writeLock.withLock {
            for key in allKeys() {
                defaults.removeObject(forKey: Self.prefix + key)
            }
        }
    }

    /// Properties

    private static let prefix = "QSSharedPreferences."
    // UserDefaults 的变更通知可能在写入线程同步回调，再次进入插件。
    private static let writeLock = NSRecursiveLock()
    private let defaults: UserDefaults
}
