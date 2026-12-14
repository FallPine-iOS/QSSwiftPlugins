import Foundation

struct AttributionReportConfig: Sendable {
    /// Properties

    let apiUrl: String
    let names: QSAttributionReportApiParameterNameModel
    let aesSecretKey: String
    let aesIv: String
    let aesSctToken: String

    var isValid: Bool {
        guard let url = URL(string: apiUrl),
              let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = url.host, !host.isEmpty else { return false }
        return names.isValid && [16, 24, 32].contains(aesSecretKey.utf8.count) &&
            aesIv.utf8.count == 16 && aesSctToken.rangeOfCharacter(from: .newlines) == nil
    }
}
