import SwiftUI

/// 每个挂载容器独立维护一个任务栈和一条临时提示。
@MainActor
final class HUDStore: ObservableObject {
    struct Presentation {
        var item: HUDItem?
        var mask: HUDMask = .none
        var maskColor: Color = .clear
        var animated = false
    }

    @Published private(set) var presentation = Presentation()
    var onMaskChange: ((HUDMask) -> Void)?
    var onIdle: (() -> Void)?

    private var tasks: [HUDItem] = []
    private var notice: HUDItem?
    private var held: HUDItem?
    private var delay: Task<Void, Never>?
    private var expiry: Task<Void, Never>?
    private var minimum: Task<Void, Never>?
    private var visibleSince: TimeInterval?
    private var idle: Task<Void, Never>?

    func show(_ item: HUDItem, duration: TimeInterval? = nil) {
        let replaced = item.kind.isTask ? nil : notice
        if item.kind.isTask {
            let first = tasks.isEmpty
            tasks.append(item)
            if first && item.kind.isLoading && held == nil && item.style.loadingDelay > 0 {
                delay = schedule(item.style.loadingDelay) { store in
                    store.delay = nil
                    store.render()
                }
            } else if !item.kind.isLoading {
                cancelDelay()
            }
        } else {
            notice = item
            expiry?.cancel()
            expiry = nil
            if let duration, duration.isFinite {
                expiry = schedule(duration) { store in
                    guard store.notice?.id == item.id else { return }
                    store.notice = nil
                    store.expiry = nil
                    store.render()
                    store.finish(item, reason: .timeout, animated: true)
                }
            }
        }
        let completed = takeHeld()
        render()
        if !item.kind.isTask && item.style.hapticEnabled { HUDFeedback.play(item.kind) }
        if let completed { finish(completed, reason: .dismissed, animated: true) }
        if let replaced { finish(replaced, reason: .replaced, animated: true) }
    }

    func update(id: UUID, kind: HUDItem.Kind? = nil, title: String?) {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
        if let title { tasks[index].title = title }
        if let kind {
            tasks[index].kind = kind
            if index == tasks.count - 1 && !kind.isLoading { cancelDelay() }
        }
        if index == tasks.count - 1 { render() }
    }

    func dismiss(id: UUID, animated: Bool) {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
        let item = tasks.remove(at: index)
        let wasVisible = presentation.item?.id == id
        if tasks.isEmpty {
            cancelDelay()
            // 只有最后一个可见加载任务需要补足最短时间，切换内容不用等。
            if wasVisible && item.kind.isLoading, let start = visibleSince {
                let remaining = item.style.minimumDisplayDuration - (ProcessInfo.processInfo.systemUptime - start)
                if remaining.isFinite && remaining > 0 {
                    held = item
                    minimum = schedule(remaining) { store in
                        guard let completed = store.takeHeld() else { return }
                        store.render(animated: animated)
                        store.finish(completed, reason: .dismissed, animated: animated)
                    }
                    return
                }
            }
        }
        render(animated: animated)
        finish(item, reason: .dismissed, animated: animated && wasVisible)
    }

    func dismissAll(animated: Bool = true, reason: HUDDismissReason = .dismissed) {
        let visibleID = presentation.item?.id
        let removed = tasks + [notice, held].compactMap { $0 }
        guard !removed.isEmpty else { return }
        cancelDelay()
        expiry?.cancel()
        minimum?.cancel()
        expiry = nil
        minimum = nil
        held = nil
        notice = nil
        tasks.removeAll()
        render(animated: animated)
        for item in removed {
            finish(item, reason: reason, animated: animated && visibleID == item.id)
        }
    }

    private func cancelDelay() {
        delay?.cancel()
        delay = nil
    }

    private func takeHeld() -> HUDItem? {
        minimum?.cancel()
        minimum = nil
        defer { held = nil }
        return held
    }

    private func render(animated: Bool = true) {
        if tasks.last?.kind.isLoading != true { cancelDelay() }
        let old = presentation.item
        let current = notice ?? held ?? (delay == nil ? tasks.last : nil)
        if current?.kind.isLoading != true {
            visibleSince = nil
        } else if visibleSince == nil {
            visibleSince = ProcessInfo.processInfo.systemUptime
        }
        // 临时提示不能解除仍在执行的任务所要求的交互拦截。
        let blocker = [notice, held].compactMap { $0 }.first { $0.mask != .none }
            ?? tasks.last { $0.mask != .none }
        let useAnimation = animated && (current ?? old)?.style.animationEnabled == true
        let next = Presentation(item: current, mask: blocker?.mask ?? .none,
                                maskColor: blocker?.style.maskColor ?? .clear, animated: useAnimation)
        onMaskChange?(next.mask)
        presentation = next
        idle?.cancel()
        if tasks.isEmpty && notice == nil && held == nil && onIdle != nil {
            idle = schedule(useAnimation ? Self.fadeDuration : 0) { store in store.onIdle?() }
        }
    }

    nonisolated static let fadeDuration: TimeInterval = 0.2

    private func finish(_ item: HUDItem, reason: HUDDismissReason, animated: Bool) {
        guard let completion = item.completion else { return }
        // 回调与后续任务的计时器独立，已结束的任务不会因下一个提示出现而丢失回调。
        if animated && item.style.animationEnabled {
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(Self.fadeDuration * 1e9))
                completion(reason)
            }
        } else {
            completion(reason)
        }
    }

    private func schedule(_ seconds: TimeInterval, action: @escaping @MainActor (HUDStore) -> Void) -> Task<Void, Never> {
        Task { @MainActor [weak self] in
            let interval = seconds.isFinite ? max(0, min(seconds, 1e10)) : 0
            do { try await Task.sleep(nanoseconds: UInt64(interval * 1e9)) }
            catch { return }
            guard !Task.isCancelled, let self else { return }
            action(self)
        }
    }
}
