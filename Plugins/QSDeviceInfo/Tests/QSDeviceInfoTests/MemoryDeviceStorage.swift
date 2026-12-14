import Foundation
@testable import QSDeviceInfo

actor MemoryDeviceStorage: QSDeviceStorage {
    /// System Funcs

    init(value: String? = nil) {
        self.value = value
    }

    /// Custom Funcs

    func read() throws -> String? {
        reads += 1
        if failRead {
            failRead = false
            throw CocoaError(.fileReadNoPermission)
        }
        return value
    }

    func insert(value: String) throws -> Bool {
        writes += 1
        if failWrite {
            failWrite = false
            throw CocoaError(.fileWriteNoPermission)
        }
        if let competingValue { self.value = competingValue }
        guard self.value == nil else { return false }
        self.value = value
        return true
    }

    func failNextRead() { failRead = true }

    func failNextWrite() { failWrite = true }

    func simulateConcurrentInsert(value: String) { competingValue = value }

    /// Properties

    private(set) var reads = 0
    private(set) var writes = 0
    private var value: String?
    private var competingValue: String?
    private var failRead = false
    private var failWrite = false
}
