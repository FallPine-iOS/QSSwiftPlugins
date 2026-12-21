import Foundation
import StoreKit

/// 在应用启动时调用 start(configuration:)。所有公开状态与通知均在主线程更新。
@available(macOS 14, *)
@MainActor
public final class QSPurchase {
    /// System Funcs

    private init() {}

    /// Custom Funcs

    /// 重复启动仅更新配置。购买、交易更新、补单共用同一套交付规则。
    public func start(configuration: QSPurchaseConfiguration) {
        if !isStarted {
            isStarted = true
            startListeners()
        }
        update(configuration: configuration)
    }

    /// 用于动态下发商品。在删除白名单或更改有效期规则后，停止沿用旧授权。
    public func update(configuration: QSPurchaseConfiguration) {
        let previous = self.configuration
        self.configuration = configuration
        guard isStarted else { return }
        needsRefresh = true
        if configuration.vipProductIDs.isEmpty {
            clearEntitlements()
            diagnostics.send(value: .emptyVipProductIDs)
        } else if let previous, !previous.vipProductIDs.isSubset(of: configuration.vipProductIDs)
            || previous.nonRenewableDurations != configuration.nonRenewableDurations
            || previous.nonRenewableExpirationPolicy != configuration.nonRenewableExpirationPolicy {
            clearEntitlements()
        }
        rescan()
    }

    /// 按传入顺序返回。成功强刷时只撤回本次未返回的商品，网络失败时保留缓存。
    public func products(ids: [String], forceRefresh: Bool = false) async throws -> [Product] {
        let missing = Set(ids.filter { forceRefresh || cachedProducts[$0] == nil })
        if !missing.isEmpty {
            let requestID = UUID()
            for id in missing { productRequests[id] = requestID }
            defer {
                for id in missing where productRequests[id] == requestID { productRequests[id] = nil }
            }
            let fetched: [Product]
            do {
                fetched = try await Product.products(for: missing)
            } catch {
                throw QSPurchaseError.storeKitError(error.localizedDescription)
            }
            let returned = Dictionary(fetched.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
            for id in missing where productRequests[id] == requestID {
                cachedProducts[id] = returned[id]
            }
            // 并发请求独立返回本次实际获取的商品，较早发出的请求不能覆盖新缓存。
            return ids.compactMap { missing.contains($0) ? returned[$0] : cachedProducts[$0] }
        }
        return ids.compactMap { cachedProducts[$0] }
    }

    public func product(id: String) -> Product? {
        cachedProducts[id]
    }

    public func purchase(
        productID: String,
        options: Set<Product.PurchaseOption> = []
    ) async throws -> QSPurchaseResult {
        try await purchase(productID: productID, supplied: nil, options: options)
    }

    public func purchase(
        product: Product,
        options: Set<Product.PurchaseOption> = []
    ) async throws -> QSPurchaseResult {
        try await purchase(productID: product.id, supplied: product, options: options)
    }

    /// 主动购买入口。插件为每次请求独占一个 appAccountToken，业务上下文只保存在本机。
    public func purchase(product: Product, context: [String: String]) async throws -> QSPurchaseResult {
        try await purchase(productID: product.id, supplied: product, options: [], context: context)
    }

    public func purchase(productID: String, context: [String: String]) async throws -> QSPurchaseResult {
        try await purchase(productID: productID, supplied: nil, options: [], context: context)
    }

    /// 仅响应用户主动恢复的操作。取消账号验证时抛出 CancellationError，不触发后续扫描。
    public func restorePurchases() async throws -> QSRestoreResult {
        _ = try requireConfiguration()
        guard !isRestoring else { throw QSPurchaseError.restoreInProgress }
        isRestoring = true
        defer { isRestoring = false }

        do {
            try await AppStore.sync()
        } catch {
            if QSPurchaseError.isCancellation(error) { throw CancellationError() }
            throw QSPurchaseError.storeKitError(error.localizedDescription)
        }
        let snapshot = try await refreshForUser()
        if snapshot.entitlements.isEmpty { return .noActiveEntitlements }
        return .restored(entitlements: snapshot.entitlements)
    }

    /// watchOS 宿主可在场景回到前台时调用。
    @discardableResult
    public func refreshEntitlements() async throws -> QSVipState {
        _ = try await refreshForUser()
        return vipState
    }

    private func requireConfiguration() throws -> QSPurchaseConfiguration {
        guard isStarted, let configuration else { throw QSPurchaseError.notStarted }
        guard !configuration.vipProductIDs.isEmpty else { throw QSPurchaseError.emptyVipProductIDs }
        return configuration
    }

    private func refreshForUser() async throws -> QSEntitlementSnapshot {
        _ = try requireConfiguration()
        resetRetries()
        checkHistory()
        let snapshot = await refresh()
        _ = try requireConfiguration()
        checkUnfinished()
        if snapshot.entitlements.isEmpty, let error = snapshot.verificationError { throw error }
        return snapshot
    }

    private func purchase(
        productID: String,
        supplied: Product?,
        options: Set<Product.PurchaseOption>,
        context: [String: String]? = nil
    ) async throws -> QSPurchaseResult {
        try gate.begin(productID: productID, configuration: requireConfiguration())
        defer { gate.end() }
        let product: Product
        if let supplied {
            product = supplied
        } else {
            guard let fetched = try await products(ids: [productID]).first else {
                throw QSPurchaseError.productNotFound(productID: productID)
            }
            product = fetched
        }
        var purchaseOptions = options
        var token: UUID?
        if let context {
            try gate.validate(productType: product.type, configuration: requireConfiguration())
            do {
                let id = try await directStore.begin(productID: productID, context: context)
                token = id
                purchaseOptions.insert(.appAccountToken(id))
            } catch {
                // 本地记录异常不阻断系统购买，也不根据商品和时间猜测交易归属。
                diagnostics.send(value: .storageError(error.localizedDescription))
            }
        }
        let result: Product.PurchaseResult
        do {
            try gate.validate(productType: product.type, configuration: requireConfiguration())
            result = try await product.purchase(options: purchaseOptions)
        } catch {
            await cancelDirectPurchase(token: token)
            if let error = error as? QSPurchaseError { throw error }
            if QSPurchaseError.isCancellation(error) { return .userCancelled }
            throw QSPurchaseError.storeKitError(error.localizedDescription)
        }
        switch result {
        case let .success(verification):
            // 新交易重新获得重试次数，保留其他订单已经排定的重试。
            retryIndex = 0
            guard let delivery = try await process(verification: verification) else {
                // 等待支付期间配置可能已移除该商品。保留未完成交易。
                if case let .verified(transaction) = verification {
                    return .pendingDelivery(QSPurchaseTransaction(
                        transaction: transaction, jwsRepresentation: verification.jwsRepresentation
                    ))
                }
                throw QSPurchaseError.unconfiguredProduct(productID: productID)
            }
            switch delivery {
            case let .active(transaction): return .success(transaction)
            case let .waiting(transaction): return .pendingDelivery(transaction)
            case let .ended(transaction): throw QSPurchaseError.noLongerEntitled(productID: transaction.productID)
            }
        case .userCancelled:
            await cancelDirectPurchase(token: token)
            return .userCancelled
        case .pending: return .pending
        @unknown default: return .pending
        }
    }

    private func cancelDirectPurchase(token: UUID?) async {
        guard let token else { return }
        do { try await directStore.cancel(token: token) }
        catch { diagnostics.send(value: .storageError(error.localizedDescription)) }
    }

    /// Properties

    public static let shared = QSPurchase()
    public private(set) var configuration: QSPurchaseConfiguration?
    public private(set) var isStarted = false
    public internal(set) var vipState: QSVipState = .unknown
    public var isVip: Bool { vipState.isVip }
    public internal(set) var activeVipEntitlements: [QSPurchaseTransaction] = []
    public internal(set) var currentRenewalStates: [QSRenewalState] = []
    /// 任意已验证的历史交易，包含非会员商品。
    public internal(set) var hasHistoryTransactions = false
    /// 仅供冷启动展示占位，禁止用作授权依据。
    public var cachedIsVipHint: Bool {
        (configuration?.allowsCachedVipHint ?? true) && QSPurchaseStorage.cachedVipHint
    }

    private var cachedProducts: [String: Product] = [:]
    private var productRequests: [String: UUID] = [:]
    private var gate = QSPurchaseGate()
    private var isRestoring = false

    let storage = QSPurchaseStorage()
    let directStore = QSDirectPurchaseStore(directory: URL.applicationSupportDirectory
        .appendingPathComponent("QSInAppPurchase", isDirectory: true))
    let successObservers = QSPurchaseObservers<QSPurchaseSuccess>()
    let vipObservers = QSPurchaseObservers<QSVipState>()
    let transactionObservers = QSPurchaseObservers<QSPurchaseTransaction>()
    let renewalObservers = QSPurchaseObservers<[QSRenewalState]>()
    let eventObservers = QSPurchaseObservers<QSRenewalEvent>()
    let diagnostics = QSPurchaseObservers<QSPurchaseError>()
    var pendingEvents: [QSRenewalEvent]?
    var hasRenewalSnapshot = false

    var refreshTask: Task<QSEntitlementSnapshot, Never>?
    var needsRefresh = false
    var historyTask: Task<Void, Never>?
    var expirationTask: Task<Void, Never>?
    var retryTask: Task<Void, Never>?
    var retryIndex = 0
    var unfinishedTask: Task<Void, Never>?
    var waitingTransactions: [UInt64: VerificationResult<Transaction>] = [:]
    var deliveries: [UInt64: (fingerprint: String, task: Task<QSDelivery, Never>)] = [:]
}
