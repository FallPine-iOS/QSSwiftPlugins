import GoogleMobileAds
import UIKit

@MainActor
public final class QSBannerAdView: UIView, BannerViewDelegate {
    /// System Funcs

    public init(rootViewController: UIViewController, position: QSBannerAdPosition = .standard,
                showsLoadingSkeleton: Bool = true) {
        controller = rootViewController
        self.position = position
        skeleton = showsLoadingSkeleton ? QSBannerSkeletonView() : nil
        super.init(frame: .zero)
        NotificationCenter.default.addObserver(self, selector: #selector(loadAd),
                                               name: QSAdConsentManager.invalidated, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(refreshIfNeeded),
                                               name: UIScene.didActivateNotification, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    public override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: height)
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { clear() }
        else { setNeedsLayout() }
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        refreshIfNeeded()
        skeleton?.frame = bounds
    }

    public func bannerViewDidReceiveAd(_ bannerView: BannerView) {
        guard banner === bannerView else { return }
        cancelRetry()
        retryCount = 0
        skeleton?.removeFromSuperview()
        onEvent?(.loaded)
    }

    public func bannerView(_ bannerView: BannerView, didFailToReceiveAdWithError error: Error) {
        if banner === bannerView { fail(.sdk(error)) }
    }

    public func bannerViewDidRecordImpression(_ bannerView: BannerView) {
        if banner === bannerView { onEvent?(.impression) }
    }

    public func bannerViewDidRecordClick(_ bannerView: BannerView) {
        if banner === bannerView { onEvent?(.clicked) }
    }

    /// Custom Funcs

    @objc public func loadAd() {
        clear()
        setNeedsLayout()
    }

    private func clear() {
        cancelRetry()
        retryCount = 0
        requestID = UUID()
        requestedWidth = 0
        banner?.delegate = nil
        banner?.paidEventHandler = nil
        banner?.removeFromSuperview()
        banner = nil
        skeleton?.removeFromSuperview()
    }

    @objc private func refreshIfNeeded() {
        let width = floor(bounds.width)
        guard width != requestedWidth else { return }
        startRequest(width: width, retries: 0)
    }

    private func startRequest(width: CGFloat, retries: Int) {
        clear()
        guard width > 0, window?.windowScene?.activationState == .foregroundActive else { return }
        retryCount = retries
        requestedWidth = width
        let size = largeAnchoredAdaptiveBanner(width: width)
        height = size.size.height
        invalidateIntrinsicContentSize()
        if let skeleton {
            skeleton.frame = bounds
            addSubview(skeleton)
        }
        let token = requestID
        Task { [weak self] in
            guard self?.requestID == token else { return }
            guard let controller = self?.controller else {
                self?.fail(.invalidPresenter)
                return
            }
            let consent = QSAdManager.consent
            do {
                guard let config = consent.configuration else { throw QSAdError.notConfigured }
                let id = try config.id(for: .banner)
                try await consent.requireReady(from: controller)
                guard let self, self.requestID == token else { return }
                self.onEvent?(.ready)
                guard self.requestID == token else { return }
                guard consent.allowed else { throw QSAdError.consentRequired }
                self.request(size: size, id: id, controller: controller)
            } catch {
                if self?.requestID == token { self?.fail(.wrap(error)) }
            }
        }
    }

    private func request(size: AdSize, id: String, controller: UIViewController) {
        let view = BannerView(adSize: size)
        banner = view
        view.adUnitID = id
        view.rootViewController = controller
        view.delegate = self
        view.paidEventHandler = { [weak self, weak view] value in
            guard let self, let view, self.banner === view else { return }
            self.onEvent?(.paid(QSAdRevenue(type: .banner, id: id, value: value)))
        }
        view.translatesAutoresizingMaskIntoConstraints = false
        insertSubview(view, at: 0)
        NSLayoutConstraint.activate([
            view.centerXAnchor.constraint(equalTo: centerXAnchor),
            view.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
        let request = Request()
        if position != .standard {
            let extras = Extras()
            extras.additionalParameters = ["collapsible": position.rawValue]
            request.register(extras)
        }
        view.load(request)
    }

    private func fail(_ error: QSAdError) {
        skeleton?.removeFromSuperview()
        switch error {
        case .sdk, .invalidPresenter, .busy:
            scheduleRetry()
        default:
            break
        }
        onEvent?(.failed(error))
    }

    private func cancelRetry() {
        retryWorkItem?.cancel()
        retryWorkItem = nil
    }

    private func scheduleRetry() {
        guard let config = QSAdManager.consent.configuration,
              config.isBannerAutoRetryEnabled, retryCount < config.maxBannerRetries,
              retryWorkItem == nil, window != nil, controller != nil else { return }

        let token = requestID
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.requestID == token else { return }
            self.retryWorkItem = nil
            guard QSAdManager.consent.allowed else { return }
            guard self.isVisibleForRetry else {
                // 不可见时只延后检查，不发送广告请求，也不占用重试次数。
                self.scheduleRetry()
                return
            }
            self.startRequest(width: floor(self.bounds.width), retries: self.retryCount + 1)
        }
        retryWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + config.bannerRetryInterval, execute: work)
    }

    /// Properties

    private var isVisibleForRetry: Bool {
        guard let window, window.windowScene?.activationState == .foregroundActive,
              controller?.qsCanPresent == true, !bounds.isEmpty else { return false }
        var visible = bounds
        var current: UIView? = self
        while let view = current {
            guard !view.isHidden, view.alpha > 0.01 else { return false }
            if view.clipsToBounds || view === window {
                visible = visible.intersection(view.bounds)
                guard !visible.isEmpty else { return false }
            }
            current = view.superview
            visible = view.convert(visible, to: current)
        }
        return true
    }

    public var onEvent: ((QSAdEvent) -> Void)?
    private weak var controller: UIViewController?
    private let position: QSBannerAdPosition
    private let skeleton: QSBannerSkeletonView?
    private var banner: BannerView?
    private var requestedWidth: CGFloat = 0
    private var height: CGFloat = 50
    private var requestID = UUID()
    private var retryCount = 0
    private var retryWorkItem: DispatchWorkItem?
}
