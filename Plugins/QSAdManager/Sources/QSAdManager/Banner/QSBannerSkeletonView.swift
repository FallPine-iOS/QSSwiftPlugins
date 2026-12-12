import UIKit

final class QSBannerSkeletonView: UIView {
    /// System Funcs

    override func didMoveToWindow() {
        super.didMoveToWindow()
        layer.removeAnimation(forKey: "shimmer")
        guard window != nil, let gradient = layer as? CAGradientLayer else { return }
        let base = UIColor.systemGray5.cgColor
        gradient.colors = [base, UIColor.systemGray6.cgColor, base]
        gradient.startPoint = CGPoint(x: 0, y: 0.5)
        gradient.endPoint = CGPoint(x: 1, y: 0.5)
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        let animation = CABasicAnimation(keyPath: "locations")
        animation.fromValue = [-1, -0.5, 0]
        animation.toValue = [1, 1.5, 2]
        animation.duration = 1.3
        animation.repeatCount = .infinity
        gradient.add(animation, forKey: "shimmer")
    }

    /// Properties

    override class var layerClass: AnyClass { CAGradientLayer.self }
}
