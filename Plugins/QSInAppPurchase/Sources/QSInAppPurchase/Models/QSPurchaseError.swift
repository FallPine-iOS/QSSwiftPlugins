import Foundation
import StoreKit

/// 内购强类型错误
@available(macOS 14, *)
public enum QSPurchaseError: LocalizedError, Equatable, Sendable {
    /// 尚未调用 `start(configuration:)` 启动内购模块
    case notStarted
    /// 配置的 `vipProductIDs` 为空
    case emptyVipProductIDs
    /// 商品不在 `vipProductIDs` 名单内
    case unconfiguredProduct(productID: String)
    /// 不支持的商品类型（例如消耗品）
    case unsupportedProductType(productID: String, productType: Product.ProductType)
    /// 非自动续订商品未配置有效时长
    case missingNonRenewableDuration(productID: String)
    /// 未找到对应商品
    case productNotFound(productID: String)
    /// 已有商品正在购买，关联值为正在购买的商品 ID
    case purchaseInProgress(productID: String)
    /// 已有正在进行的恢复购买流程
    case restoreInProgress
    /// 单笔交易本地签名验证失败
    case unverifiedTransaction(productID: String, reason: String)
    /// 权益扫描/恢复中无有效会员权益，但存在无法通过本地签名验证的会员候选交易
    case unverifiedEntitlementCandidates(productIDs: [String], reason: String)
    /// 购买返回的交易已到期、升级或被撤销
    case noLongerEntitled(productID: String)
    /// 续订数据读写异常
    case storageError(String)
    /// StoreKit 底层错误
    case storeKitError(String)

    /// 在转换为本地化错误描述前识别系统弹窗取消，不依赖当前语言。
    static func isCancellation(_ error: Error) -> Bool {
        var current = error
        // 限制底层错误链的深度，避免异常的循环引用。
        for _ in 0..<8 {
            switch current {
            case is CancellationError, StoreKitError.userCancelled, SKError.paymentCancelled,
                CocoaError.userCancelled, URLError.userCancelledAuthentication:
                return true
            case StoreKitError.systemError(let underlying):
                current = underlying
            case StoreKitError.networkError(let underlying):
                current = underlying
            default:
                guard let underlying = (current as NSError).userInfo[NSUnderlyingErrorKey] as? Error else {
                    return false
                }
                current = underlying
            }
        }
        return false
    }

    /// Properties

    public var errorDescription: String? {
        switch self {
        case .notStarted:
            return "请先调用 QSPurchase.shared.start(configuration:) 完成初始化配置"
        case .emptyVipProductIDs:
            return "vipProductIDs 不能为空，请至少配置一个会员商品 ID"
        case let .unconfiguredProduct(productID):
            return "商品未在 vipProductIDs 中配置：\(productID)"
        case let .unsupportedProductType(productID, productType):
            return "不支持的商品类型：\(productID)（\(productType.rawValue)）"
        case let .missingNonRenewableDuration(productID):
            return "非自动续订商品未配置有效时长：\(productID)"
        case let .productNotFound(productID):
            return "未找到商品：\(productID)"
        case let .purchaseInProgress(productID):
            return "商品正在购买中：\(productID)"
        case .restoreInProgress:
            return "恢复购买正在进行中"
        case let .unverifiedTransaction(productID, reason):
            return "交易签名验证失败（\(productID)）：\(reason)"
        case let .unverifiedEntitlementCandidates(productIDs, reason):
            return "存在无法验证的会员权益候选（\(productIDs.joined(separator: ", "))）：\(reason)"
        case let .noLongerEntitled(productID):
            return "交易已失效：\(productID)"
        case let .storageError(message):
            return "内购记录读写失败：\(message)"
        case let .storeKitError(message):
            return message
        }
    }
}
