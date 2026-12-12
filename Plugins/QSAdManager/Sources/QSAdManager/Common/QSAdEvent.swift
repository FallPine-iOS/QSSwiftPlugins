import Foundation

public enum QSAdEvent {
    case ready, loaded, showing, impression, clicked, dismissed, canceled
    case paid(QSAdRevenue)
    case failed(QSAdError)
}
