import Foundation

/// 静态方法访问当前应用的私有钥匙串，shared(accessGroup:) 创建共享存储实例。
public struct QSSecureStorage: Sendable {
    /// System Funcs

    private init(keychain: QSKeychain) {
        self.keychain = keychain
    }

    /// Custom Funcs

    /// 使用完整访问组创建共享空间。此处仅检查格式，访问权限由系统在操作时校验。
    public static func shared(accessGroup: String) throws -> QSSecureStorage {
        try QSSecureStorage(keychain: QSKeychain(accessGroup: accessGroup))
    }

    /// 在私有空间保存非空字符串，覆盖同名数据。
    public static func setString(key: String, value: String) async throws {
        try await privateStorage.setString(key: key, value: value)
    }

    /// 从私有空间读取 UTF-8 字符串。iOS 缺少新值时自动迁移同名 Flutter 旧值。
    public static func getString(key: String) async throws -> String? {
        try await privateStorage.getString(key: key)
    }

    /// 在私有空间保存非空数据，覆盖同名数据。
    public static func setData(key: String, value: Data) async throws {
        try await privateStorage.setData(key: key, value: value)
    }

    /// 从私有空间读取数据。iOS 缺少新值时自动迁移同名 Flutter 字符串的 UTF-8 数据。
    public static func getData(key: String) async throws -> Data? {
        try await privateStorage.getData(key: key)
    }

    /// 判断私有空间中是否存在指定键，包含可迁移的 Flutter 旧记录，不触发迁移。
    public static func contains(key: String) async throws -> Bool {
        try await privateStorage.contains(key: key)
    }

    /// 删除私有键并阻止同名 Flutter 旧数据再次导入。键不存在时也视为成功。
    public static func delete(key: String) async throws {
        try await privateStorage.delete(key: key)
    }

    /// 清空私有空间并阻止剩余 Flutter 旧数据再次导入，不清空旧版 Service。
    public static func deleteAll() async throws {
        try await privateStorage.deleteAll()
    }

    /// 将非空字符串按 UTF-8 保存，同名数据会被覆盖。
    public func setString(key: String, value: String) async throws {
        try await setData(key: key, value: Data(value.utf8))
    }

    /// 键不存在时返回 nil。值不是有效的 UTF-8 时抛出错误。
    public func getString(key: String) async throws -> String? {
        guard let data = try await getData(key: key) else { return nil }
        guard let value = String(data: data, encoding: .utf8) else {
            throw QSSecureStorageError.invalidUTF8
        }
        return value
    }

    /// 保存非空数据，同名数据会被覆盖。
    public func setData(key: String, value: Data) async throws {
        try Self.validate(key: key)
        guard !value.isEmpty else { throw QSSecureStorageError.emptyValue }
        try await keychain.write(key: key, value: value)
    }

    /// 键不存在时返回 nil。
    public func getData(key: String) async throws -> Data? {
        try Self.validate(key: key)
        return try await keychain.read(key: key)
    }

    /// 仅查询记录是否存在，不读取内容。
    public func contains(key: String) async throws -> Bool {
        try Self.validate(key: key)
        return try await keychain.contains(key: key)
    }

    /// 删除指定键。键不存在时也视为成功。
    public func delete(key: String) async throws {
        try Self.validate(key: key)
        try await keychain.delete(key: key)
    }

    /// 仅清空当前共享空间，所有使用该空间的应用都会受到影响。
    public func deleteAll() async throws {
        try await keychain.delete(key: nil)
    }

    private static func validate(key: String) throws {
        guard !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw QSSecureStorageError.emptyKey
        }
    }

    /// Properties

    private static var privateStorage: QSSecureStorage {
        get throws {
            try QSSecureStorage(keychain: QSKeychain(bundle: .main))
        }
    }

    private let keychain: QSKeychain
}
