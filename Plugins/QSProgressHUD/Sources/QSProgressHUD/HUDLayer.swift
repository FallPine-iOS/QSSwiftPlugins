import SwiftUI

struct HUDLayer: View {
    @ObservedObject var store: HUDStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let state = store.presentation
        ZStack {
            if state.mask != .none {
                (state.mask == .dimmed ? state.maskColor : Color.clear)
                    .contentShape(Rectangle())
                    .ignoresSafeArea()
                    .accessibilityHidden(true)
            }
            ZStack {
                if let item = state.item {
                    HUDCard(item: item, animated: state.animated)
                        .offset(item.style.offset)
                        .padding()
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment(item.position))
                        .transition(transition(item.position))
                        .allowsHitTesting(false)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(state.animated ? animation(showing: state.item != nil) : nil, value: state.item != nil)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(state.mask != .none)
    }

    private func alignment(_ position: HUDPosition) -> Alignment {
        switch position {
        case .top: return .top
        case .center: return .center
        case .bottom: return .bottom
        }
    }

    private func animation(showing: Bool) -> Animation {
        if !showing { return .easeIn(duration: HUDStore.fadeDuration) }
        return reduceMotion ? .easeOut(duration: 0.25) : .spring(response: 0.25, dampingFraction: 0.86)
    }

    private func transition(_ position: HUDPosition) -> AnyTransition {
        if reduceMotion { return .opacity }
        switch position {
        case .center:
            return .asymmetric(insertion: .scale(scale: 0.9), removal: .scale(scale: 0.95)).combined(with: .opacity)
        case .top, .bottom:
            return .offset(y: position == .top ? -12 : 12).combined(with: .opacity)
        }
    }
}
