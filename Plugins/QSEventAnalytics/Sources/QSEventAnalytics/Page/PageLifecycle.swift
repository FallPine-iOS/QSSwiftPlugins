import Foundation
#if os(macOS)
import AppKit
#elseif os(watchOS)
import WatchKit
#else
import UIKit
#endif

final class PageLifecycle {
    /// System Funcs

    init(router: EventRouter) {
        #if os(macOS)
        let pause = NSApplication.didResignActiveNotification
        let resume = NSApplication.didBecomeActiveNotification
        #elseif os(watchOS)
        let pause = WKApplication.didEnterBackgroundNotification
        let resume = WKApplication.willEnterForegroundNotification
        #else
        let pause = UIApplication.didEnterBackgroundNotification
        let resume = UIApplication.willEnterForegroundNotification
        #endif
        for (name, background) in [(pause, true), (resume, false)] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) {
                [weak router] _ in router?.setBackground(value: background)
            })
        }
    }

    deinit {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
    }

    /// Properties

    private var observers: [NSObjectProtocol] = []
}
