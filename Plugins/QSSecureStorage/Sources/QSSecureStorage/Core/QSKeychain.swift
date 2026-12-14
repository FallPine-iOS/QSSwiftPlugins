import Foundation
import Security

struct QSKeychain: Sendable {
    /// System Funcs

    init(bundle: Bundle) throws {
        guard let bundleIdentifier = bundle.bundleIdentifier, Self.isIdentifier(bundleIdentifier) else {
            throw QSSecureStorageError.invalidBundleIdentifier
        }
        guard var prefix = bundle.infoDictionary?["QSSecureStorageAppIdentifierPrefix"] as? String else {
            throw QSSecureStorageError.invalidAppIdentifierPrefix
        }
        // Xcode 展开的 AppIdentifierPrefix 可能自带末尾的点。
        if prefix.hasSuffix(".") { prefix.removeLast() }
        guard Self.isPrefix(prefix) else { throw QSSecureStorageError.invalidAppIdentifierPrefix }
        accessGroup = prefix + "." + bundleIdentifier
        service = bundleIdentifier + ".QSSecureStorage"
        #if os(iOS)
        supportsFlutter = true
        #endif
    }

    init(accessGroup: String) throws {
        guard let separator = accessGroup.firstIndex(of: "."),
              Self.isPrefix(accessGroup[..<separator]) || accessGroup[..<separator] == "group",
              Self.isIdentifier(accessGroup[accessGroup.index(after: separator)...]) else {
            throw QSSecureStorageError.invalidAccessGroup
        }
        self.accessGroup = accessGroup
        service = accessGroup + ".QSSecureStorage"
        #if os(iOS)
        supportsFlutter = false
        #endif
    }

    /// Custom Funcs

    private static func isPrefix(_ value: some StringProtocol) -> Bool {
        value.utf8.count == 10 && value.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
    }

    private static func isIdentifier(_ value: some StringProtocol) -> Bool {
        !value.isEmpty && !value.hasPrefix(".") && !value.hasSuffix(".") && !value.contains("..")
            && value.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == ".") }
    }

    func write(key: String, value: Data) async throws {
        try await perform {
            let query = attributes(key: key)
            let changes = valueAttributes(value: value)
            var status = SecItemUpdate(query as CFDictionary, changes as CFDictionary)
            if status == errSecItemNotFound {
                let item = query.merging(changes) { _, new in new }
                status = SecItemAdd(item as CFDictionary, nil)
                // 其他进程可能在查询与新增之间写入同一条记录。
                if status == errSecDuplicateItem {
                    status = SecItemUpdate(query as CFDictionary, changes as CFDictionary)
                }
            }
            try check(status: status)
        }
    }

    func read(key: String) async throws -> Data? {
        try await perform {
            let query = attributes(key: key)
            if let data = try readData(query: query) { return data }
            #if os(iOS)
            if supportsFlutter { return try migrateFlutterValue(key: key, destination: query) }
            #endif
            return nil
        }
    }

    func contains(key: String) async throws -> Bool {
        try await perform {
            if try exists(query: attributes(key: key)) { return true }
            #if os(iOS)
            if supportsFlutter, let query = try flutterQuery(key: key) {
                return try exists(query: query)
            }
            #endif
            return false
        }
    }

    func delete(key: String?) async throws {
        try await perform {
            #if os(iOS)
            // 先阻止回退，再删新值。中途失败时仍优先读取尚未删除的新值。
            if supportsFlutter { try blockFlutterImportIfNeeded(key: key) }
            #endif
            try remove(query: attributes(key: key))
        }
    }

    #if os(iOS)
    // 仅从当前私有访问组迁移旧版 qs_secure_storage 的默认字符串记录。
    private func migrateFlutterValue(key: String, destination: [CFString: Any]) throws -> Data? {
        guard let source = try flutterQuery(key: key), let data = try readData(query: source) else {
            return nil
        }
        // 旧版允许空字符串。保留其可读性，同时遵守新存储禁止写入空值的约定。
        if data.isEmpty { return data }
        guard String(data: data, encoding: .utf8) != nil else { throw QSSecureStorageError.invalidUTF8 }

        // 迁移只新增，不能覆盖其他进程在此期间写入的值。
        let item = destination.merging(valueAttributes(value: data)) { _, new in new }
        let status = SecItemAdd(item as CFDictionary, nil)
        if status == errSecDuplicateItem { return try readData(query: destination) }
        try check(status: status)
        guard try readData(query: destination) == data else {
            throw QSSecureStorageError.migrationVerificationFailed
        }
        // 旧模块仍在写入时，保留已经变化的旧记录。
        if try readData(query: source) == data {
            try remove(query: source)
        }
        return data
    }

    private func flutterQuery(key: String?) throws -> [CFString: Any]? {
        if try exists(query: marker(key: nil)) { return nil }
        if let key, try exists(query: marker(key: key)) { return nil }
        var query = attributes(key: key, service: Self.flutterService)
        query[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlocked
        return query
    }

    private func blockFlutterImportIfNeeded(key: String?) throws {
        guard let source = try flutterQuery(key: key), try exists(query: source) else { return }
        let item = marker(key: key).merging(valueAttributes(value: Data([1]))) { _, new in new }
        let status = SecItemAdd(item as CFDictionary, nil)
        if status != errSecDuplicateItem { try check(status: status) }
    }

    // 标记使用单独的 Service，避免 deleteAll 清空标记后再次导入旧凭证。
    private func marker(key: String?) -> [CFString: Any] {
        attributes(key: key.map { "key." + $0 } ?? "all", service: service + ".FlutterMigration")
    }
    #endif

    private func readData(query: [CFString: Any]) throws -> Data? {
        var query = query
        query[kSecMatchLimit] = kSecMatchLimitOne
        query[kSecReturnData] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        try check(status: status)
        guard let data = result as? Data else { throw QSSecureStorageError.unexpectedData }
        return data
    }

    private func exists(query: [CFString: Any]) throws -> Bool {
        let status = SecItemCopyMatching(query as CFDictionary, nil)
        if status == errSecItemNotFound { return false }
        try check(status: status)
        return true
    }

    private func remove(query: [CFString: Any]) throws {
        let status = SecItemDelete(query as CFDictionary)
        if status != errSecItemNotFound { try check(status: status) }
    }

    private func valueAttributes(value: Data) -> [CFString: Any] {
        [
            kSecValueData: value,
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
    }

    private func attributes(key: String?, service: String? = nil) -> [CFString: Any] {
        var query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrAccessGroup: accessGroup,
            kSecAttrService: service ?? self.service,
            kSecAttrSynchronizable: false
        ]
        if let key { query[kSecAttrAccount] = key }
        #if os(macOS)
        query[kSecUseDataProtectionKeychain] = true
        #endif
        return query
    }

    private func check(status: OSStatus) throws {
        guard status == errSecSuccess else { throw QSSecureStorageError.keychainError(status: status) }
    }

    // 将整次读写操作放在同一后台串行队列中，避免阻塞主线程或交错执行更新与新增。
    private func perform<T: Sendable>(operation: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            Self.queue.async {
                continuation.resume(with: Result { try operation() })
            }
        }
    }

    /// Properties

    private let accessGroup: String
    private let service: String
    #if os(iOS)
    private let supportsFlutter: Bool
    private static let flutterService = "flutter_secure_storage_service"
    #endif
    private static let queue = DispatchQueue(label: "QSSecureStorage.keychain", qos: .utility)
}
