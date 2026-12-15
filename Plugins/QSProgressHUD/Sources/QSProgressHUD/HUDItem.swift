import SwiftUI

struct HUDItem: Identifiable {
    enum Kind {
        case loading, progress(Double), success, error, warning, info, text
        case image(HUDImage), custom(AnyView)

        var isTask: Bool {
            switch self {
            case .loading, .progress: return true
            default: return false
            }
        }

        var isLoading: Bool {
            if case .loading = self { return true }
            return false
        }

        static func fraction(_ value: Double) -> Kind {
            .progress(value.isNaN ? 0 : min(1, max(0, value)))
        }
    }

    let id = UUID()
    var kind: Kind
    var title: String?
    let style: HUDConfiguration
    let completion: HUDCompletion?

    init(_ kind: Kind, title: String?, style: HUDConfiguration, completion: HUDCompletion?) {
        self.kind = kind
        self.title = title
        self.style = style
        self.completion = completion
    }

    var mask: HUDMask {
        let mask = kind.isTask ? style.loadingMask : style.mask
        return mask == .automatic ? (kind.isTask ? .clear : .none) : mask
    }

    var defaultDuration: TimeInterval? {
        switch kind {
        case .loading, .progress: return nil
        case .success: return style.successDuration
        case .error: return style.errorDuration
        case .warning: return style.warningDuration
        case .info: return style.infoDuration
        case .text: return style.textDuration
        case .image: return style.imageDuration
        case .custom: return style.customDuration
        }
    }

    var position: HUDPosition {
        if case .text = kind { return style.textPosition }
        return style.position
    }
}
