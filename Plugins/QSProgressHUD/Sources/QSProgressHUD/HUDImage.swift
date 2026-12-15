import SwiftUI

public enum HUDImage {
    case system(String)
    case image(Image)
    #if os(macOS)
    case native(NSImage)
    #elseif canImport(UIKit) && !os(watchOS)
    case native(UIImage)
    #endif

    var image: Image {
        switch self {
        case .system(let symbol): return Image(systemName: symbol)
        case .image(let image): return image
        #if os(macOS)
        case .native(let image): return Image(nsImage: image)
        #elseif canImport(UIKit) && !os(watchOS)
        case .native(let image): return Image(uiImage: image)
        #endif
        }
    }
}
