import GoogleMobileAds
import UIKit

@MainActor
final class QSFullScreenAd: NSObject, FullScreenContentDelegate {
    /// System Funcs

    init(type: QSAdType, loader: @escaping (String) async throws -> QSLoadedAd) {
        self.type = type
        self.loader = loader
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(invalidate),
                                               name: QSAdConsentManager.invalidated, object: nil)
    }

    func adWillPresentFullScreenContent(_ ad: FullScreenPresentingAd) {
        guard active?.ad === ad, !showing else { return }
        showing = true
        displayCount += 1
        event?(.showing)
    }

    func adDidRecordImpression(_ ad: FullScreenPresentingAd) {
        if active?.ad === ad { event?(.impression) }
    }

    func adDidRecordClick(_ ad: FullScreenPresentingAd) {
        if active?.ad === ad { event?(.clicked) }
    }

    func adDidDismissFullScreenContent(_ ad: FullScreenPresentingAd) {
        if active?.ad === ad { finish(.dismissed) }
    }

    func ad(_ ad: FullScreenPresentingAd, didFailToPresentFullScreenContentWithError error: Error) {
        if active?.ad === ad { finish(.failed(.sdk(error))) }
    }

    /// Custom Funcs

    @objc private func invalidate() {
        cached = nil
        loading?.cancel()
        loading = nil
    }

    private func checkLimit() throws {
        if limitReached { throw QSAdError.displayLimit }
    }

    func preload(from controller: UIViewController) async throws {
        guard let config = consent.configuration else { throw QSAdError.notConfigured }
        let id = try config.id(for: type)
        try checkLimit()
        try await consent.requireReady(from: controller)
        try await loadIfNeeded(id: id)?.value
    }

    // 展示中的广告与下一条缓存分开持有，手动预加载和关闭后的补充共用同一任务。
    private func loadIfNeeded(id: String) throws -> Task<Void, Error>? {
        try checkLimit()
        guard consent.allowed else { throw QSAdError.consentRequired }
        guard available == nil else { return nil }
        if let loading { return loading }
        let generation = consent.generation
        let task = Task { @MainActor in
            defer {
                if generation == self.consent.generation { self.loading = nil }
            }
            let loaded = try await self.loader(id)
            guard generation == self.consent.generation, self.consent.allowed else {
                throw QSAdError.canceled
            }
            self.cached = loaded
        }
        loading = task
        return task
    }

    // 超时只结束本次展示的等待，不取消共享加载，也不等待 SDK 返回。
    private func waitForLoad(task: Task<Void, Error>, timeout: TimeInterval, token: UUID) async throws {
        guard timeout > 0 else { throw QSAdError.timeout }
        let timer = DispatchWorkItem { [weak self] in
            self?.resolveWait(token: token, result: .failure(QSAdError.timeout))
        }
        defer { timer.cancel() }
        try await withCheckedThrowingContinuation { continuation in
            waiter = continuation
            DispatchQueue.main.asyncAfter(deadline: .now() + timeout, execute: timer)
            Task {
                let result = await task.result
                resolveWait(token: token, result: result)
            }
        }
    }

    private func resolveWait(token: UUID, result: Result<Void, Error>) {
        guard pending == token, let waiter else { return }
        self.waiter = nil
        waiter.resume(with: result)
    }

    private func replenish() {
        guard let id = try? consent.configuration?.id(for: type),
              consent.allowed else { return }
        Task {
            do { try await loadIfNeeded(id: id)?.value }
            catch QSAdError.displayLimit { return }
            catch { QSAdLogger.log(error) }
        }
    }

    func show(from controller: UIViewController, onEvent: @escaping (QSAdEvent) -> Void,
              onReward: @escaping (QSAdReward) -> Void = { _ in }) async {
        guard !Self.busy else { return onEvent(.failed(.busy)) }
        let token = UUID()
        Self.reservation = token
        pending = token
        event = onEvent
        do {
            guard let config = consent.configuration else { throw QSAdError.notConfigured }
            let id = try config.id(for: type)
            try checkLimit()
            try await consent.requireReady(from: controller)
            guard pending == token else { return }
            onEvent(.ready)
            guard pending == token else { return }
            if type == .interstitial && available == nil {
                replenish()
                throw QSAdError.notReady
            }
            if let task = try loadIfNeeded(id: id) {
                let timeout = type == .appOpen ? config.appOpenAdTimeout : config.rewardedAdTimeout
                try await waitForLoad(task: task, timeout: timeout, token: token)
            }
            guard pending == token else { return }
            guard let loaded = available else { throw QSAdError.notReady }
            onEvent(.loaded)
            guard pending == token else { return }
            guard !Task.isCancelled else { throw QSAdError.canceled }
            guard consent.allowed else { throw QSAdError.consentRequired }
            guard controller.qsCanPresent else { throw QSAdError.invalidPresenter }
            cached = nil
            active = loaded
            pending = nil
            loaded.ad.fullScreenContentDelegate = self
            try loaded.present(controller, onEvent, onReward)
        } catch {
            guard Self.reservation == token else { return }
            let failure = QSAdError.wrap(error)
            if case .canceled = failure { finish(.canceled) }
            else { finish(.failed(failure)) }
        }
    }

    func cancelPending() {
        if pending != nil { finish(.canceled) }
    }

    private func finish(_ result: QSAdEvent) {
        if let pending { resolveWait(token: pending, result: .failure(QSAdError.canceled)) }
        let callback = event
        let shouldReload = active != nil
        active?.ad.fullScreenContentDelegate = nil
        active = nil
        pending = nil
        showing = false
        event = nil
        Self.reservation = nil
        if shouldReload { replenish() }
        callback?(result)
    }

    /// Properties

    var isReady: Bool {
        !Self.busy && consent.allowed && !limitReached && available != nil
    }

    private var limitReached: Bool {
        guard type == .interstitial, let limit = consent.configuration?.maxInterstitialDisplays else {
            return false
        }
        return displayCount >= limit
    }

    private var available: QSLoadedAd? {
        let lifetime: TimeInterval = type == .appOpen ? 14400 : 3600
        guard let cached, Date().timeIntervalSince(cached.loadedAt) < lifetime else { return nil }
        return cached
    }

    private let type: QSAdType
    private let loader: (String) async throws -> QSLoadedAd
    private let consent = QSAdManager.consent
    private static var reservation: UUID?
    static var busy: Bool { reservation != nil }

    private var pending: UUID?
    private var event: ((QSAdEvent) -> Void)?
    private var loading: Task<Void, Error>?
    private var waiter: CheckedContinuation<Void, Error>?
    private var cached: QSLoadedAd?
    private var active: QSLoadedAd?
    private var displayCount = 0
    private var showing = false
}
