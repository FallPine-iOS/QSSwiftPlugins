import SwiftUI

extension View {
    /// 每个 WindowGroup 的根视图挂载一次。
    @MainActor
    public func qsProgressHUD() -> some View {
        modifier(HUDModifier())
    }

    #if os(watchOS)
    @MainActor
    public func qsProgressHUD(in container: HUDContainer) -> some View {
        modifier(HUDModifier(container: container))
    }
    #endif
}

@MainActor
private struct HUDModifier: ViewModifier {
    @StateObject private var mount = HUDMount()
    #if os(watchOS)
    @State private var root = HUDContainer()
    var container: HUDContainer?
    #endif

    func body(content: Content) -> some View {
        content
            .allowsHitTesting(!mount.blocksInteraction)
            .accessibilityHidden(mount.blocksInteraction)
            .overlay { HUDLayer(store: mount.store) }
            #if os(watchOS)
            .onAppear { mount.attach(to: container ?? root) }
            .onDisappear { mount.detach() }
            #else
            .background(HUDWindowReader(mount: mount).allowsHitTesting(false))
            #endif
    }
}

#if !os(watchOS)
/// 用实际所在窗口关联根视图，避免在多场景应用中猜测目标。
private final class WindowProbe: HUDContainer {
    weak var mount: HUDMount?
    #if os(macOS)
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        mount?.attach(to: window?.contentView)
    }
    #else
    override func didMoveToWindow() {
        super.didMoveToWindow()
        mount?.attach(to: window)
    }
    #endif
}

#if os(macOS)
private struct HUDWindowReader: NSViewRepresentable {
    let mount: HUDMount
    func makeNSView(context: Context) -> WindowProbe {
        let view = WindowProbe(frame: .zero)
        view.mount = mount
        return view
    }
    func updateNSView(_ nsView: WindowProbe, context: Context) {}
}
#else
private struct HUDWindowReader: UIViewRepresentable {
    let mount: HUDMount
    func makeUIView(context: Context) -> WindowProbe {
        let view = WindowProbe(frame: .zero)
        view.mount = mount
        return view
    }
    func updateUIView(_ uiView: WindowProbe, context: Context) {}
}
#endif
#endif
