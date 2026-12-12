enum QSAdLogger {
    /// Custom Funcs

    static func log(_ error: Error) {
        #if DEBUG
        print("[QSAdManager] \(error.localizedDescription)")
        #endif
    }
}
