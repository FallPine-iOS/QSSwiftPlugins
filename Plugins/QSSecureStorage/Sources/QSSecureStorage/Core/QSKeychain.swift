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
    }

    init(accessGroup: String) throws {
        guard let separator = accessGroup.firstIndex(of: "."),
              Self.isPrefix(accessGroup[..<separator]) || accessGroup[..<separator] == "group",
              Self.isIdentifier(accessGroup[accessGroup.index(after: separator)...]) else {
            throw QSSecureStorageError.invalidAccessGroup
        }
        self.accessGroup = accessGroup
        service = accessGroup + ".QSSecureStorage"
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
            let changes: [CFString: Any] = [
                kSecValueData: value,
                kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            ]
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
            var query = attributes(key: key)
            query[kSecMatchLimit] = kSecMatchLimitOne
            query[kSecReturnData] = true
            var result: CFTypeRef?
            let status = SecItemCopyMatching(query as CFDictionary, &result)
            if status == errSecItemNotFound { return nil }
            try check(status: status)
            guard let data = result as? Data else { throw QSSecureStorageError.unexpectedData }
            return data
        }
    }

    func contains(key: String) async throws -> Bool {
        try await perform {
            let query = attributes(key: key)
            let status = SecItemCopyMatching(query as CFDictionary, nil)
            if status == errSecItemNotFound { return false }
            try check(status: status)
            return true
        }
    }

    func delete(key: String?) async throws {
        try await perform {
            let status = SecItemDelete(attributes(key: key) as CFDictionary)
            if status != errSecItemNotFound { try check(status: status) }
        }
    }

    private func attributes(key: String?) -> [CFString: Any] {
        var query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrAccessGroup: accessGroup,
            kSecAttrService: service,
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
    private static let queue = DispatchQueue(label: "QSSecureStorage.keychain", qos: .utility)
}
