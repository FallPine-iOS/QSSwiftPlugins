import Foundation

struct DeliveryConfiguration: Sendable {
    enum FirebaseState: Sendable {
        case disabled, waiting, ready
    }

    /// Custom Funcs

    mutating func replace(previous: DeliveryConfiguration?) {
        let sameDestination = api?.api == previous?.api?.api &&
            api?.parameterNameModel == previous?.api?.parameterNameModel
        if let previous {
            if sameDestination { apiVersion = previous.apiVersion }
            else { previous.apiVersion.invalidate() }
            if (firebase == .disabled) == (previous.firebase == .disabled) { firebaseVersion = previous.firebaseVersion }
            else { previous.firebaseVersion.invalidate() }
        }
        if api == nil && firebase == .disabled {
            removal = .all
            return
        }
        if api == nil || (previous?.api != nil && !sameDestination) { removal.insert(.api) }
        if firebase == .disabled { removal.insert(.firebase) }
        if let previous, sameDestination, firebase == previous.firebase { removal = [] }
    }

    /// Properties

    var activeTargets: DeliveryTargets {
        var targets: DeliveryTargets = []
        if api != nil, apiVersion.isActive { targets.insert(.api) }
        if firebase != .disabled, firebaseVersion.isActive { targets.insert(.firebase) }
        return targets
    }

    let id = UUID()
    let api: QSApiConfig?
    let firebase: FirebaseState
    var apiVersion = ChannelVersion()
    var firebaseVersion = ChannelVersion()
    var removal: DeliveryTargets = []
    var sequence: UInt64 = 0
}
