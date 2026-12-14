/// 仅允许读取和首次写入，避免更新已有的设备标识。
protocol QSDeviceStorage: Sendable {
    /// Custom Funcs

    /// 仅当记录不存在时返回 nil。
    func read() async throws -> String?

    /// 若其他进程已写入同一条记录，返回 false。
    func insert(value: String) async throws -> Bool
}
