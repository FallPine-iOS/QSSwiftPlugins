import Foundation

/// 应用私有偏好使用静态方法，App Group 共享偏好使用 shared(appGroup:) 返回的实例。
/// 空白键不参与读写。基础类型读取时，键不存在或类型不匹配均返回 nil。
public struct QSSharedPreferences: Sendable {
    /// System Funcs

    init(storage: QSPreferencesStorage) {
        self.storage = storage
    }

    /// Custom Funcs

    /// 打开指定 App Group。容器不可用时抛出错误，不回退到私有空间。
    public static func shared(appGroup: String) throws -> Self {
        try Self(storage: .shared(appGroup: appGroup))
    }

    // MARK: - 应用私有存储

    public static func setBool(key: String, value: Bool) {
        privatePreferences.setBool(key: key, value: value)
    }

    public static func getBool(key: String) -> Bool? {
        privatePreferences.getBool(key: key)
    }

    public static func setInt(key: String, value: Int) {
        privatePreferences.setInt(key: key, value: value)
    }

    public static func getInt(key: String) -> Int? {
        privatePreferences.getInt(key: key)
    }

    public static func setDouble(key: String, value: Double) {
        privatePreferences.setDouble(key: key, value: value)
    }

    public static func getDouble(key: String) -> Double? {
        privatePreferences.getDouble(key: key)
    }

    public static func setString(key: String, value: String) {
        privatePreferences.setString(key: key, value: value)
    }

    public static func getString(key: String) -> String? {
        privatePreferences.getString(key: key)
    }

    public static func setStringList(key: String, value: [String]) {
        privatePreferences.setStringList(key: key, value: value)
    }

    public static func getStringList(key: String) -> [String]? {
        privatePreferences.getStringList(key: key)
    }

    public static func setData(key: String, value: Data) {
        privatePreferences.setData(key: key, value: value)
    }

    public static func getData(key: String) -> Data? {
        privatePreferences.getData(key: key)
    }

    public static func setDate(key: String, value: Date) {
        privatePreferences.setDate(key: key, value: value)
    }

    public static func getDate(key: String) -> Date? {
        privatePreferences.getDate(key: key)
    }

    /// 后台编码为 JSON Data，编码失败时保留原值。
    public static func setObject<T: Encodable & Sendable>(key: String, value: T) async throws {
        try await privatePreferences.setObject(key: key, value: value)
    }

    /// 键不存在或存储类型不是 Data 时返回 nil，JSON 解码失败时抛出错误。
    public static func getObject<T: Decodable & Sendable>(key: String, type: T.Type) async throws -> T? {
        try await privatePreferences.getObject(key: key, type: type)
    }

    public static func contains(key: String) -> Bool {
        privatePreferences.contains(key: key)
    }

    public static func remove(key: String) {
        privatePreferences.remove(key: key)
    }

    /// 仅删除私有空间中由插件管理的偏好。
    public static func removeAll() {
        privatePreferences.removeAll()
    }

    /// 返回去除插件前缀后的键，顺序不固定。
    public static func getAllKeys() -> [String] {
        privatePreferences.getAllKeys()
    }

    // MARK: - App Group 共享存储

    public func setBool(key: String, value: Bool) {
        storage.set(key: key, value: value)
    }

    public func getBool(key: String) -> Bool? {
        storage.bool(key: key)
    }

    public func setInt(key: String, value: Int) {
        storage.set(key: key, value: value)
    }

    public func getInt(key: String) -> Int? {
        storage.int(key: key)
    }

    public func setDouble(key: String, value: Double) {
        storage.set(key: key, value: value)
    }

    public func getDouble(key: String) -> Double? {
        storage.double(key: key)
    }

    public func setString(key: String, value: String) {
        storage.set(key: key, value: value)
    }

    public func getString(key: String) -> String? {
        storage.value(key: key) as? String
    }

    public func setStringList(key: String, value: [String]) {
        storage.set(key: key, value: value)
    }

    public func getStringList(key: String) -> [String]? {
        storage.value(key: key) as? [String]
    }

    public func setData(key: String, value: Data) {
        storage.set(key: key, value: value)
    }

    public func getData(key: String) -> Data? {
        storage.value(key: key) as? Data
    }

    public func setDate(key: String, value: Date) {
        storage.set(key: key, value: value)
    }

    public func getDate(key: String) -> Date? {
        storage.value(key: key) as? Date
    }

    /// 后台编码为 JSON Data，编码失败时保留原值。
    public func setObject<T: Encodable & Sendable>(key: String, value: T) async throws {
        try await storage.setObject(key: key, value: value)
    }

    /// 键不存在或存储类型不是 Data 时返回 nil，JSON 解码失败时抛出错误。
    public func getObject<T: Decodable & Sendable>(key: String, type: T.Type) async throws -> T? {
        try await storage.getObject(key: key, type: type)
    }

    public func contains(key: String) -> Bool {
        storage.value(key: key) != nil
    }

    public func remove(key: String) {
        storage.remove(key: key)
    }

    /// 仅删除该 App Group 中由插件管理的偏好。
    public func removeAll() {
        storage.removeAll()
    }

    /// 返回去除插件前缀后的键，顺序不固定。
    public func getAllKeys() -> [String] {
        storage.allKeys()
    }

    /// Properties

    private static let privatePreferences = Self(storage: QSPreferencesStorage(defaults: .standard))
    private let storage: QSPreferencesStorage
}
