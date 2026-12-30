# QSInAppPurchase

基于 StoreKit 2 的会员内购组件。自动续订、非消耗型买断和配置了有效期的非自动续订商品共享一个 VIP 状态，可用 `excludedProductIDs` 排除非会员商品。插件在本机验签、应用权益并确认交易，不处理消耗品，也不发起业务网络请求。

- 首版为 `1.0.0`，仅通过 Swift Package Manager 分发。
- 支持 iOS 17 和 watchOS 10 及以上，清单使用 Swift tools 5.9。
- 依赖 Foundation、StoreKit 和 iOS 上的 UIKit，无其他包依赖。
- iOS 的 SwiftUI 与 UIKit 工程均可直接接入。插件监听应用从后台回到前台的通知，宿主无需再注册前台监听。

## 安装

本地开发时，在 Xcode 的 **File → Add Package Dependencies → Add Local** 中选择包含本文件的目录，向应用目标添加 `QSInAppPurchase` 产品。远程安装时使用 `https://github.com/FallPine-iOS/QSInAppPurchase-SPM.git`，选择 `2.0.0` 或更新版本。若宿主使用 Package.swift，分别将以下声明放入包依赖和目标依赖中。

```swift
.package(url: "https://github.com/FallPine-iOS/QSInAppPurchase-SPM.git", from: "2.0.0")
.product(name: "QSInAppPurchase", package: "QSInAppPurchase-SPM")
```

## 2.0.0 会员商品与升级

如果所有自动续订和非消耗型商品都提供 VIP，且没有非自动续订商品，启动时可直接使用默认配置。

```swift
QSPurchase.shared.start(configuration: QSPurchaseConfiguration())
```

- 从白名单版本升级时，删除 `vipProductIDs` 参数。只把去广告、主题包等**非会员商品**的 ID 填入 `excludedProductIDs`，不要照搬原会员列表。旧版 `1.0.4` 不支持此参数。
- 黑名单默认为空。插件从 StoreKit 返回的已验签有效权益中识别自动续订和买断，无需列出已下架的会员 ID。遗漏非会员买断会导致用户被授予永久 VIP，因此首次启动就应传入完整的排除项。
- 非自动续订仍需在 `nonRenewableDurations` 中提供每个商品的时长，包括参与历史计算的旧商品。黑名单优先于时长配置。
- 商品信息仍可查询。通过插件购买被排除的商品会抛出 `.excludedProduct(productID:)`。旧错误 `.emptyVipProductIDs` 和 `.unconfiguredProduct` 已移除。被排除的交易不参与会员恢复、续订状态计算和补单，插件不会对其调用 `finish()`。

## 启动和观察权益

在应用启动时尽早执行 `start(configuration:)`。所有公开状态和回调均在主线程更新。将下例中的商品 ID 替换为 App Store Connect 中实际的商品 ID。持有 `Membership` 实例即可保留观察凭证，释放凭证或调用 `cancel()` 后停止监听。

```swift
import Foundation
import StoreKit
import QSInAppPurchase

@MainActor
final class Membership {
    init() {
        let store = QSPurchase.shared
        observations = [
            store.observeVipState { state in
                switch state {
                case .unknown: print("正在核验")
                case .active: print("可使用会员功能")
                case .inactive: print("无有效权益")
                }
            },
            store.observeTransactionUpdates { transaction in
                print("交易变更", transaction.transactionIDString, transaction.isRevoked)
            },
            store.observeDiagnostics { error in
                print(error.localizedDescription)
            }
        ]
        store.start(configuration: QSPurchaseConfiguration(
            excludedProductIDs: ["remove_ads", "theme_pack"],
            nonRenewableDurations: ["vip.days30": 30 * 86400, "vip.days90": 90 * 86400],
            nonRenewableExpirationPolicy: .stackDurations,
            allowsCachedVipHint: true,
            enableRenewalEventPersistence: true
        ))
    }

    private var observations: [QSPurchaseObservation] = []
}
```

- `vipState` 有三个状态。首次扫描完成前为 `.unknown`。验签异常时只暂留对应商品尚未到期的已验证权益，无法确认时回到 `.unknown` 并安排复核。
- `isVip` 仅在 `.active` 时为真。`cachedIsVipHint` 只用于冷启动占位，授权应读取核验后的状态。
- `activeVipEntitlements` 提供有效权益及到期时间，买断没有到期时间。`hasHistoryTransactions` 表示当前账号在应用中有过已验证交易，包含非会员商品。
- 重复启动不会重复注册监听。调用 `update(configuration:)` 更新配置会重新扫描权益。新增排除项时先清除旧授权，移除排除项后可重新识别仍有效的权益。
- SwiftUI 可在视图的 `.task` 中使用 `for await state in QSPurchase.shared.vipStateStream()` 更新视图状态。watchOS 宿主应在 `scenePhase == .active` 时调用 `try await QSPurchase.shared.refreshEntitlements()`。

## 查询和购买

```swift
@MainActor
func buyMonthly(userID: UUID) async throws {
    let store = QSPurchase.shared
    let products = try await store.products(ids: ["vip.monthly", "vip.lifetime"])
    guard let monthly = products.first(where: { $0.id == "vip.monthly" }) else { return }
    print(monthly.displayPrice)
    let result = try await store.purchase(product: monthly, options: [.appAccountToken(userID)])
    switch result {
    case let .success(transaction):
        print("会员权益已生效", transaction.transactionIDString)
    case .userCancelled:
        print("已取消")
    case .pending:
        print("等待支付授权或家长批准")
    case let .pendingDelivery(transaction):
        print("交易已核验，权益同步中，请勿重复购买", transaction.productID)
    }
}
```

也可直接使用 `try await QSPurchase.shared.purchase(productID: "vip.monthly")`。两种入口共享购买限制，从查询商品开始，到本次调用返回或抛错为止。期间再次购买任意商品都会抛出 `purchaseInProgress`，后台交易监听和补单继续运行。

| 场景 | 处理方式 |
| --- | --- |
| 本次交易已应用到权益 | 记录交付指纹、通知观察者、调用 `finish()`，返回 `.success` |
| 等待支付批准 | 返回 `.pending`，批准后由交易监听处理 |
| 已验签但尚无本次交易的交付依据 | 返回 `.pendingDelivery`，保留未完成交易。已有其他会员权益不能证明本次交付 |
| 收到退款、升级或过期交易 | 重算整体权益，确认终态后结束交易。其他仍有效的商品继续授权 |
| 无法验签 | 报告错误，不授予新权益，也不结束该笔交易 |

待交付订单和临时核验异常按 2、5、15、60、300 秒的间隔自动复核。应用启动、回到前台、手动刷新和更新配置时也会重新检查未完成交易。支付期间如果把商品加入黑名单，插件会保留未完成交易，解除排除后再检查。补单结果通过 `observeTransactionUpdates` 和会员状态监听获取。

购买返回值和交易通知可能涉及同一交易。业务上报请按交易 ID 和退款、升级状态去重。`QSPurchaseTransaction` 提供交易 ID、原始交易 ID、毫秒时间戳、价格、币种、试用标记、账号标识和 JWS 凭据。避免在日志中输出完整凭据。

## 主动购买成功事件（1.0.2）

需要追踪立即成功、等待批准和延迟交付的宿主，可以使用带 `context` 的购买入口。该入口独占本次请求的 `appAccountToken`，将随机 UUID 传给 StoreKit，分类和页面等业务字段保存在本机。已有固定账号令牌或其他购买选项的宿主继续使用原 `options` 接口，该接口不会创建主动购买事件。

```swift
// 启动时持有观察凭证，并主动读取尚未确认的结果。
let observation = store.observePurchaseSuccess { event in
    // 交给宿主的业务上报流程。
}
let pending = try await store.pendingPurchaseSuccesses()

// 发起购买时固定本次分类。页面跳转和权益处理继续依据原购买结果。
let result = try await store.purchase(product: monthly, context: ["category": "first"])

// 仅在业务服务确认后调用此方法。
func acknowledge(event: QSPurchaseSuccess) async throws {
    try await store.acknowledgePurchaseSuccess(transactionID: event.transactionID)
}
```

- 在首次购买前注册观察并读取遗留事件。即时返回的 `.success(transaction)` 和 `observePurchaseSuccess` 可能对应同一笔交易，业务上报按 `transactionID` 去重。
- 从 `1.0.4` 起，新生成的 `QSPurchaseSuccess` 与 `.success` 使用同一份交付结果。实时事件和重启后读取的待确认记录均提供商品 ID 与类型、当前及原始交易 ID、当前及原始购买时间、有效到期时间、撤销和升级状态、价格、币种、试用标记及 `appAccountToken`。两者均可使用 `transactionIDString`、`originalTransactionIDString`、`purchaseTimestampMs`、`originalPurchaseTimestampMs` 和 `priceString`。
- 旧版待确认记录仍可读取和确认。旧记录未保存的 `originalTransactionID`、`originalPurchaseDate` 等新增字段为 `nil`，不会用本次交易信息填充。
- 成功事件额外保留发起购买时的 `context`，JWS 签名凭据仅由 `QSPurchaseTransaction` 提供。上下文仅传简短业务字段，不要传入凭据、个人信息或交易签名。
- 支付前原子保存关联信息。仅已验签、本人购买、原因为主动购买、令牌与商品匹配且交付生效的交易才进入成功队列。自动续费、家庭共享、普通恢复及无法关联的交易不会产生新成功记录。取消和明确失败时结束本次请求，待批准和待交付记录留待后续交易更新或重启补单。
- 主动购买记录位于 Application Support，和 StoreKit 交易交付分开确认。请求记录无法写入时仍允许正常支付并发出存储诊断，此时无法可靠归属的交易不生成事件。确认失败时下次读取待处理结果再确认。

## 恢复与有效期

仅在用户主动点击“恢复购买”时调用 `restorePurchases()`。该方法先执行 `AppStore.sync()` 再读取新快照。普通刷新无需同步账号。

从 `1.0.1` 起，用户取消恢复时的账号验证会抛出 `CancellationError`，调用方可直接结束加载，无需提示失败。购买时的系统取消仍返回 `.userCancelled`。

```swift
@MainActor
func restoreMembership() async throws {
    do {
        switch try await QSPurchase.shared.restorePurchases() {
        case let .restored(entitlements):
            print("恢复成功", entitlements.count)
        case .noActiveEntitlements:
            print("未找到有效会员权益")
        }
    } catch is CancellationError {
        return
    }
}
```

同步失败或只存在无法验签的会员候选时会抛出错误。有效权益和异常候选同时存在时保留有效权益，并通过 `observeDiagnostics` 报告异常。

自动续订在订阅期及账单宽限期内有效。关闭续订不会提前停权。非自动续订商品须配置以秒为单位的有限正时长。重新计算会排除已撤销的交易，按交易 ID 去重，同时间按交易 ID 排序。

| 策略 | 第 0 天购买 30 天卡，第 20 天复购 30 天卡 | 第 0 天购买 30 天卡，第 20 天购买 90 天卡 |
| --- | --- | --- |
| `.stackDurations`（默认） | 第 60 天到期 | 第 120 天到期 |
| `.fromLatestPurchase` | 第 50 天到期 | 各商品独立计算，最晚第 110 天到期 |

累加时从上次到期日和本次购买日中取较晚者，间断期不计入。统一累加的权益在列表中以最后一笔交易及合并到期日展示。已售商品的时长会参与历史重算，变更时长时建议使用新商品 ID。

## 续订变化与上报

`observeRenewalState` 提供续订意愿快照，`observeRenewalEvents` 提供变化事件。首次看到某条订阅链只记录基线，即使已关闭自动续订也不补报历史取消。之后开启变关闭时发出 `.autoRenewCancelled`，已确认处于试用期时同时发出 `.freeTrialCancelled`。关闭变开启时发出 `.autoRenewResumed`。离线期间如果发生多次切换，客户端只能对比实际观测到的状态。

```swift
@MainActor
func observeRenewals(
    report: @escaping @MainActor (QSRenewalEvent) async throws -> Void
) -> QSPurchaseObservation {
    QSPurchase.shared.observeRenewalEvents { event in
        Task { @MainActor in
            do {
                try await report(event)
                try await QSPurchase.shared.acknowledgeRenewalEvent(id: event.eventID)
            } catch {
                print("续订事件处理失败", error.localizedDescription)
            }
        }
    }
}
```

从 1.0.2 起，新增事件携带 `originalTransactionID`，同一订阅链不同周期共享该标识。旧队列缺少此字段时解码为 nil，原事件 ID 和顺序保持不变。

宿主需要持有返回的凭证，并按 `eventID` 幂等上报。默认将续订基线和待确认事件一起保存，注册监听时补发未确认事件。也可以通过 `try await QSPurchase.shared.pendingRenewalEvents()` 读取队列。上报失败时不要确认，稍后由宿主重试。设置 `enableRenewalEventPersistence: false` 后，仍会保存续订基线并实时通知，已有队列保留，新事件不入队。

## 价格展示

从 `1.0.3` 起，提供 `QSSubscriptionPeriod` 统一表示归一化后的订阅周期与免费试用周期（将 7 的倍数天统一换算为周，例如 `7 天 → 1 周`、`14 天 → 2 周`；试用周期会先合并 `periodCount` 再归一化）。

| Product 扩展 | 含义 |
| --- | --- |
| `await product.isFreeTrial` | 当前用户是否有资格享受免费试用 |
| `normalizedTrialPeriod` | 归一化后的免费试用周期（`QSSubscriptionPeriod?`，合并 `periodCount`；付费优惠或无效周期返回 nil） |
| `normalizedSubscriptionPeriod` | 归一化后的标准订阅周期（`QSSubscriptionPeriod?`） |
| `trialPeriodValue`、`trialPeriodUnit` | 免费试用周期数值与单位（读取 `normalizedTrialPeriod`，付费优惠返回 nil） |
| `subscriptionPeriodValue`、`subscriptionPeriodUnit` | 标准订阅周期数值与单位（读取 `normalizedSubscriptionPeriod`） |
| `currencyPrice`、`discountCurrencyPrice`、`paymentMode` | 本地化原价、配置的首期优惠价、优惠支付方式 |
| `discountRate` | 按周期折算的节省百分比，支持分期和预付优惠 |
| `weekAveragePrice` | 周均价，按每年 52 周、每月 52/12 周折算 |

## 从旧仓库迁移

移除原来的包引用后，再添加本包。模块名和 `QSPurchase.shared` 入口保持一致。新版使用独立存储键，不读取、迁移或删除原版 1.x、2.x 的缓存、交付指纹、续订基线及待上报队列。上线前若有未确认的历史事件，请在旧版完成处理。会员权益会从 StoreKit 重建。

| 原接口 | 新接口 |
| --- | --- |
| `updateConfiguration(_:)` | `update(configuration:)` |
| `getProducts(productIds:forceRefresh:)` | `products(ids:forceRefresh:)` |
| `getProduct(by:)` | `product(id:)` |
| 三种购买结果 | 增加 `.pendingDelivery`，更新所有穷举分支 |
| `observeVipState`、`vipStateStream` | 默认立即提供当前值，可能为 `.unknown` |
| 查询、确认待上报事件 | `pendingRenewalEvents()` 和 `acknowledgeRenewalEvent(id:)` 均使用 `try await` |

## 测试与许可

在插件目录执行 `swift test` 运行本地规则测试。以下命令仅编译通用设备目标，不发起交易。支付、家长批准、退款和跨设备同步仍需通过 StoreKit 测试环境或沙盒进行集成验证。

```bash
xcodebuild -scheme QSInAppPurchase -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
xcodebuild -scheme QSInAppPurchase -configuration Release -destination 'generic/platform=watchOS' CODE_SIGNING_ALLOWED=NO build
```

本插件采用 [MIT 许可证](LICENSE)，包含声明 UserDefaults 用途的 [PrivacyInfo.xcprivacy](Sources/QSInAppPurchase/PrivacyInfo.xcprivacy)。
