import Foundation

enum QSLogFormatter {
    /// Custom Funcs

    static func format(
        level: QSLogLevel, message: Any?, tag: String?,
        file: String, function: String, line: UInt
    ) -> String {
        let timestamp = clock.string(from: Date())
        let label = tag?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let suffix = label.isEmpty ? "" : " [\(label)]"
        let filename = (file as NSString).lastPathComponent
        let thread = Thread.isMainThread ? "Main Thread" : "Background Thread"
        let body = content(message: message)
            .split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            .joined(separator: "\n│ ")
        return """
        ┌\(border)
        │ \(level.title)\(suffix)
        │ 🕐 \(timestamp)
        │ 📄 \(filename):\(line)
        │ 📌 \(function)
        │ 🧵 \(thread)
        ├\(border)
        │ \(body)
        └\(border)
        """
    }

    static func content(message: Any?) -> String {
        guard let value = message else { return "nil" }
        if let string = value as? String {
            guard let first = string.first(where: { !$0.isWhitespace }),
                  first == "{" || first == "[",
                  let json = try? JSONSerialization.jsonObject(with: Data(string.utf8)) else {
                return string
            }
            return prettyJSON(object: json) ?? string
        }
        if let error = value as? Error {
            return (error as? LocalizedError)?.errorDescription ?? String(describing: error)
        }
        if let model = value as? any Encodable {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            if let data = try? encoder.encode(model) {
                return String(decoding: data, as: UTF8.self)
            }
        }
        return prettyJSON(object: value) ?? String(describing: value)
    }

    private static func prettyJSON(object: Any) -> String? {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(
                  withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
              ) else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    /// Properties

    private static let border = String(repeating: "─", count: 42)
    private static let clock: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .autoupdatingCurrent
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return formatter
    }()
}
