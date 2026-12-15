import SwiftUI

struct HUDCard: View {
    let item: HUDItem
    var animated = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var iconSize: CGFloat = 36

    private var style: HUDConfiguration { item.style }
    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: style.cornerRadius, style: .continuous)
    }
    private var animation: Animation? {
        animated && style.animationEnabled ? .easeInOut(duration: HUDStore.fadeDuration) : nil
    }

    var body: some View {
        VStack(spacing: 10) {
            indicator
            if let title = item.title, !title.isEmpty {
                Text(title)
                    .font(style.titleFont)
                    .foregroundStyle(style.titleColor)
                    .multilineTextAlignment(.center)
                    .id(title)
            }
        }
        .id(item.id)
        .padding(.horizontal, 20)
        .padding(.vertical, isText ? 12 : 18)
        .frame(minWidth: isText ? nil : 96)
        .modifier(HUDSurface(background: style.background, shape: shape))
        .frame(maxWidth: 360)
        .animation(animation, value: item.id)
        .animation(animation, value: item.title)
        .accessibilityElement(children: .combine)
    }

    private var isText: Bool {
        if case .text = item.kind { return true }
        return false
    }

    @ViewBuilder
    private var indicator: some View {
        switch item.kind {
        case .loading:
            if let image = style.loadingIcon {
                icon(image, color: style.loadingColor)
            } else {
                ProgressView().progressViewStyle(.circular).tint(style.loadingColor)
                    .frame(width: iconSize, height: iconSize)
            }
        case .progress(let value):
            ZStack {
                Circle().stroke(style.progressColor.opacity(0.18), lineWidth: 4)
                Circle().trim(from: 0, to: value)
                    .stroke(style.progressColor, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(reduceMotion ? nil : animation, value: value)
                Text(value, format: .percent.precision(.fractionLength(0)))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(style.titleColor)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    .padding(5)
            }
            .frame(width: iconSize * 1.65, height: iconSize * 1.65)
        case .success: icon(style.successIcon, color: style.successColor)
        case .error: icon(style.errorIcon, color: style.errorColor)
        case .warning: icon(style.warningIcon, color: style.warningColor)
        case .info: icon(style.infoIcon, color: style.infoColor)
        case .text: EmptyView()
        case .image(let image): icon(image, color: style.imageColor)
        case .custom(let view): view
        }
    }

    private func icon(_ source: HUDImage, color: Color) -> some View {
        source.image.resizable().scaledToFit()
            .frame(width: iconSize, height: iconSize)
            .foregroundStyle(color)
    }
}

private struct HUDSurface: ViewModifier {
    let background: HUDBackground
    let shape: RoundedRectangle
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        if case .color(let color) = background {
            content.background(color, in: shape)
        } else if reduceTransparency {
            content.background(scheme == .dark ? Color(white: 0.14) : .white, in: shape)
        } else if case .material(let material) = background {
            content.background(material, in: shape)
        } else {
            #if os(visionOS)
            content.glassBackgroundEffect(in: shape)
            #elseif compiler(>=6.2)
            if #available(iOS 26, macOS 26, tvOS 26, watchOS 26, *) {
                content.glassEffect(.regular, in: shape)
            } else {
                fallback(content)
            }
            #else
            fallback(content)
            #endif
        }
    }

    @ViewBuilder
    private func fallback(_ content: Content) -> some View {
        if #available(watchOS 10, *) {
            content.background(.regularMaterial, in: shape)
        } else {
            content.background(Color(white: 0.16), in: shape)
        }
    }
}
