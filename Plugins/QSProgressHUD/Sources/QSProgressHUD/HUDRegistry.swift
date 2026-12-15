import SwiftUI

#if os(watchOS)
/// watchOS 没有 UIKit 窗口，使用根视图持有的标识指定目标。
public final class HUDContainer {
    public init() {}
}
#elseif os(macOS)
public typealias HUDContainer = NSView
#else
public typealias HUDContainer = UIView
#endif

/// 由挂载视图持有，注册表不延长窗口或任务的生命周期。
@MainActor
final class HUDMount: ObservableObject {
    let store = HUDStore()
    private(set) weak var container: HUDContainer?
    @Published private(set) var blocksInteraction = false

    init() {
        store.onMaskChange = { [weak self] mask in
            guard let self, self.blocksInteraction != (mask != .none) else { return }
            self.blocksInteraction = mask != .none
        }
    }

    func attach(to container: HUDContainer?) {
        guard self.container !== container else { return }
        if self.container != nil { detach() }
        self.container = container
        if container != nil { HUDRegistry.register(self) }
    }

    func detach() {
        HUDRegistry.unregister(self)
        container = nil
        store.dismissAll(animated: false, reason: .containerRemoved)
    }

    deinit {
        let store = store
        Task { @MainActor in store.dismissAll(animated: false, reason: .containerRemoved) }
    }
}

@MainActor
enum HUDRegistry {
    private static let mounts = NSHashTable<HUDMount>.weakObjects()

    static func register(_ mount: HUDMount) { mounts.add(mount) }
    static func unregister(_ mount: HUDMount) { mounts.remove(mount) }

    static func dismissAll(animated: Bool) {
        for mount in mounts.allObjects { mount.store.dismissAll(animated: animated) }
    }

    static func resolve(_ container: HUDContainer?, create: Bool) -> HUDStore? {
        guard let target = container ?? activeContainer() else { return nil }
        let matches = mounts.allObjects.filter { $0.container === target }
        guard matches.isEmpty else { return matches.count == 1 ? matches[0].store : nil }
        #if os(watchOS)
        return nil
        #else
        guard create else { return nil }
        return HUDHost.install(in: target)
        #endif
    }

    private static func activeContainer() -> HUDContainer? {
        #if os(watchOS)
        let roots = mounts.allObjects.compactMap(\.container)
        return roots.count == 1 ? roots.first : nil
        #elseif os(macOS)
        guard let app = NSApp, app.isActive else { return nil }
        return (app.keyWindow ?? app.mainWindow)?.contentView
        #else
        let windows = UIApplication.shared.connectedScenes.compactMap { scene -> UIWindow? in
            guard scene.activationState == .foregroundActive else { return nil }
            return (scene as? UIWindowScene)?.keyWindow
        }
        return windows.count == 1 ? windows.first : nil
        #endif
    }
}
