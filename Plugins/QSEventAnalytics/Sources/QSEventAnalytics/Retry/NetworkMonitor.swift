import Foundation
import Network
#if os(macOS)
import AppKit
#elseif os(watchOS)
import WatchKit
#else
import UIKit
#endif

final class NetworkMonitor {
    init(onChange: @escaping @Sendable (Bool) -> Void, onForeground: @escaping @Sendable () -> Void) {
        #if os(macOS)
        let notification = NSApplication.didBecomeActiveNotification
        #elseif os(watchOS)
        let notification = WKApplication.willEnterForegroundNotification
        #else
        let notification = UIApplication.willEnterForegroundNotification
        #endif
        observer = NotificationCenter.default.addObserver(forName: notification, object: nil, queue: nil) { _ in
            onForeground()
        }
        monitor.pathUpdateHandler = { path in onChange(path.status == .satisfied) }
        monitor.start(queue: DispatchQueue(label: "QSEventAnalytics.network"))
    }

    deinit {
        monitor.cancel()
        NotificationCenter.default.removeObserver(observer)
    }

    private let monitor = NWPathMonitor()
    private let observer: NSObjectProtocol
}
