public enum QSAdType {
    case appOpen, interstitial, rewarded, banner

    var testID: String {
        let suffix: String
        switch self {
        case .appOpen: suffix = "5575463023"
        case .interstitial: suffix = "4411468910"
        case .rewarded: suffix = "1712485313"
        case .banner: suffix = "2435281174"
        }
        return "ca-app-pub-3940256099942544/" + suffix
    }
}
