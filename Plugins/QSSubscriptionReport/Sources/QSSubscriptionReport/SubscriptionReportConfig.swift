import Foundation

struct SubscriptionReportConfig: Sendable {
    /// Properties

    let apiUrl: String
    let names: QSSubscriptionReportApiParameterNameModel
    let aesSecretKey: String
    let aesIv: String
    let aesSctToken: String

    var isValid: Bool {
        guard let url = URL(string: apiUrl),
              let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = url.host, !host.isEmpty else { return false }
        return names.isValid && [16, 24, 32].contains(aesSecretKey.utf8.count) &&
            aesIv.utf8.count == 16 &&
            !aesSctToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            aesSctToken.rangeOfCharacter(from: .newlines) == nil
    }
}
