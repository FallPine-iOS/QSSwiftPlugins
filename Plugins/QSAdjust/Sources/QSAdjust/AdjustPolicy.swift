import Foundation
import CryptoKit

enum AdjustPolicy {
    /// Custom Funcs
    static func appleAdsStatus(fields: [String: Any]?) -> Bool? {
        guard let value = fields?["attribution"] as? NSNumber,
              CFGetTypeID(value) == CFBooleanGetTypeID() else { return nil }
        return value.boolValue
    }

    static func retryDelay(attempt: Int) -> UInt64 {
        let seconds: [UInt64] = [2, 5, 10, 20, 40, 60]
        return seconds[min(attempt, seconds.count - 1)]
    }

    static func storageKey(userID: String) -> String {
        let owner = SHA256.hash(data: Data(userID.utf8)).map { String(format: "%02x", $0) }.joined()
        return "adjust.reported." + owner
    }

    static func accepted(status: Int, data: Data) -> Bool {
        struct Response: Decodable { let code: Int }
        return status == 200 && (try? JSONDecoder().decode(Response.self, from: data).code) == 0
    }

    static func shouldReport(history: Bool, stored: Bool?) -> Bool {
        !history && stored != true
    }
}
