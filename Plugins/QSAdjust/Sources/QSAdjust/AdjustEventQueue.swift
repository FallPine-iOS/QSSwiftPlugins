struct AdjustEventQueue {
    typealias Event = (token: String, transactionID: UInt64?)

    /// Custom Funcs
    mutating func submit(event: Event) -> Event? {
        guard !excluded else { return nil }
        if ready { return event }
        pending.append(event)
        return nil
    }

    mutating func start() -> [Event] {
        guard !excluded else { return [] }
        ready = true
        defer { pending.removeAll() }
        return pending
    }

    mutating func exclude() {
        excluded = true
        pending.removeAll()
    }

    /// Properties
    private var pending: [Event] = []
    private var ready = false
    private(set) var excluded = false
}
