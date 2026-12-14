import Foundation

@MainActor
final class QSPurchaseObservers<Value> {
    /// Custom Funcs

    func add(handler: @escaping (Value) -> Void) -> QSPurchaseObservation {
        let id = UUID()
        let token = QSPurchaseObservation { [weak self] in
            self?.handlers.removeValue(forKey: id)
        }
        handlers[id] = { [weak token] value in
            if token != nil { handler(value) }
        }
        return token
    }

    func send(value: Value) {
        for handler in handlers.values { handler(value) }
    }

    /// Properties

    private var handlers: [UUID: (Value) -> Void] = [:]
}
