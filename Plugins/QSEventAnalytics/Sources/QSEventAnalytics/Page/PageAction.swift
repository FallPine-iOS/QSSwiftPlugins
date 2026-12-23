enum PageAction: Sendable {
    case push(QSPageData)
    case replace(current: String, page: QSPageData)
    case reset(QSPageData)
    case back(current: String, target: String?)
    case exit(String)
    case tab(QSPageData, reset: Bool)
    case resetTab(code: String, newRootId: String?)
}
