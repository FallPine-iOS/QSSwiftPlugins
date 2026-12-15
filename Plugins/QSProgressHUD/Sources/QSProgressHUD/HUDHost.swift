import SwiftUI

#if !os(watchOS)
/// 仅在非 SwiftUI 容器需要展示时创建，最后一次消失动画结束后移除。
@MainActor
final class HUDHost: HUDContainer {
    private let mount = HUDMount()
    #if os(macOS)
    private var blocking = false

    override func hitTest(_ point: NSPoint) -> NSView? {
        blocking && frame.contains(point) ? self : nil
    }
    #else
    private var controller: UIHostingController<HUDLayer>?
    #endif

    static func install(in parent: HUDContainer) -> HUDStore {
        let host = HUDHost(frame: parent.bounds)
        let store = host.mount.store
        host.mount.attach(to: parent)
        let layer = HUDLayer(store: store)
        #if os(macOS)
        let overlay = NSHostingView(rootView: layer)
        store.onMaskChange = { [weak host] mask in host?.blocking = mask != .none }
        #else
        let controller = UIHostingController(rootView: layer)
        host.controller = controller
        let overlay: UIView = controller.view
        overlay.backgroundColor = .clear
        host.isUserInteractionEnabled = false
        store.onMaskChange = { [weak host] mask in host?.isUserInteractionEnabled = mask != .none }
        #endif
        store.onIdle = { [weak host] in host?.removeFromSuperview() }
        pin(host, to: parent)
        pin(overlay, to: host)
        return store
    }

    private static func pin(_ child: HUDContainer, to parent: HUDContainer) {
        child.translatesAutoresizingMaskIntoConstraints = false
        parent.addSubview(child)
        NSLayoutConstraint.activate([
            child.leadingAnchor.constraint(equalTo: parent.leadingAnchor),
            child.trailingAnchor.constraint(equalTo: parent.trailingAnchor),
            child.topAnchor.constraint(equalTo: parent.topAnchor),
            child.bottomAnchor.constraint(equalTo: parent.bottomAnchor)
        ])
    }
}

#if os(macOS)
struct HUDNativeContent: NSViewRepresentable {
    let view: NSView
    func makeNSView(context: Context) -> NSView { view }
    func updateNSView(_ nsView: NSView, context: Context) {}
}
#else
struct HUDNativeContent: UIViewRepresentable {
    let view: UIView
    func makeUIView(context: Context) -> UIView { view }
    func updateUIView(_ uiView: UIView, context: Context) {}
}
#endif
#endif
