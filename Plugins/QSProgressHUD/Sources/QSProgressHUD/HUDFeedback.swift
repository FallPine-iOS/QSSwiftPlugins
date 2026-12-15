#if os(iOS)
import UIKit
#elseif os(watchOS)
import WatchKit
#elseif os(macOS)
import AppKit
#endif

@MainActor
enum HUDFeedback {
    static func play(_ kind: HUDItem.Kind) {
        #if os(iOS)
        let type: UINotificationFeedbackGenerator.FeedbackType
        switch kind {
        case .success: type = .success
        case .error: type = .error
        case .warning: type = .warning
        default: return
        }
        UINotificationFeedbackGenerator().notificationOccurred(type)
        #elseif os(watchOS)
        let type: WKHapticType
        switch kind {
        case .success: type = .success
        case .error: type = .failure
        case .warning: type = .notification
        default: return
        }
        WKInterfaceDevice.current().play(type)
        #elseif os(macOS)
        switch kind {
        case .success, .error, .warning:
            NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
        default: break
        }
        #endif
    }
}
