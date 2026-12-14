import Foundation
import XCTest
@testable import QSLog

final class QSLogTests: XCTestCase {
    /// Custom Funcs

    func testDefaults() {
        #if DEBUG
        XCTAssertTrue(QSLog.isEnabled)
        #else
        XCTAssertFalse(QSLog.isEnabled)
        #endif
        XCTAssertEqual(QSLog.minimumLevel, .debug)
    }

    func testMinimumLevelAndLazyEvaluation() {
        let enabled = QSLog.isEnabled
        let minimum = QSLog.minimumLevel
        defer {
            QSLog.isEnabled = enabled
            QSLog.minimumLevel = minimum
        }

        var calls: [String] = []
        func record(name: String) -> String {
            calls.append(name)
            return name
        }

        QSLog.isEnabled = false
        QSLog.error(message: record(name: "disabled"))
        XCTAssertTrue(calls.isEmpty)

        QSLog.isEnabled = true
        QSLog.minimumLevel = .warning
        QSLog.debug(message: record(name: "debug"))
        QSLog.info(message: record(name: "info"))
        QSLog.warning(message: record(name: "warning"))
        QSLog.error(message: record(name: "error"))
        XCTAssertEqual(calls, ["warning", "error"])
    }

    func testThresholds() {
        let levels: [QSLogLevel] = [.debug, .info, .warning, .error]
        let config = QSLogConfiguration()
        config.isEnabled = true
        for (index, minimum) in levels.enumerated() {
            config.minimumLevel = minimum
            XCTAssertEqual(levels.filter { config.shouldLog(level: $0) }, Array(levels[index...]))
        }
    }

    func testFrameAndSourceLocation() {
        let output = QSLogFormatter.format(
            level: .debug, message: "first\r\n\nlast", tag: "Network",
            file: "Example/Home.swift", function: "load()", line: 86
        )
        let lines = output.components(separatedBy: "\n")
        XCTAssertEqual(lines.first?.first, "┌")
        XCTAssertTrue(lines.contains("│ 🐛 DEBUG [Network]"))
        XCTAssertNotNil(output.range(of: #"🕐 \d{4}-\d\d-\d\d \d\d:\d\d:\d\d\.\d{3}"#, options: .regularExpression))
        XCTAssertTrue(lines.contains("│ 📄 Home.swift:86"))
        XCTAssertTrue(lines.contains("│ 📌 load()"))
        XCTAssertTrue(lines.contains(Thread.isMainThread ? "│ 🧵 Main Thread" : "│ 🧵 Background Thread"))
        XCTAssertTrue(output.contains("\n├"))
        XCTAssertTrue(output.contains("\n│ first\n│ \n│ last\n└"))
    }

    func testMissingTag() {
        for tag in [nil, "", "  "] {
            let output = QSLogFormatter.format(
                level: .info, message: "", tag: tag, file: "File.swift", function: "load()", line: 1
            )
            XCTAssertTrue(output.contains("\n│ 💡 INFO\n"))
            XCTAssertTrue(output.contains("\n│ \n└"))
        }
    }

    func testTextAndOptional() {
        let name: String? = "张三"
        let empty: Int? = nil
        XCTAssertEqual(QSLogFormatter.content(message: name), "张三")
        XCTAssertEqual(QSLogFormatter.content(message: empty), "nil")
        XCTAssertEqual(QSLogFormatter.content(message: "[未完成"), "[未完成")
        XCTAssertEqual(QSLogFormatter.content(message: " hello "), " hello ")
    }

    func testJSONAndCollections() throws {
        let object: [String: Any] = ["name": "张三", "items": [1, 2]]
        let text = #" {"name":"张三","items":[1,2]}"#
        let result = QSLogFormatter.content(message: object)
        XCTAssertEqual(result, QSLogFormatter.content(message: text))
        XCTAssertTrue(result.hasPrefix("{\n"))
        let decoded = try JSONSerialization.jsonObject(with: Data(result.utf8)) as? [String: Any]
        XCTAssertEqual(decoded?["items"] as? [Int], [1, 2])
        XCTAssertEqual(decoded?["name"] as? String, "张三")
        XCTAssertEqual(QSLogFormatter.content(message: [1, 2]), QSLogFormatter.content(message: "[1,2]"))
    }

    func testEncodableModelAndArray() throws {
        let model = Person(name: "张三")
        let item = QSLogFormatter.content(message: model)
        let list = QSLogFormatter.content(message: [model])
        XCTAssertTrue(item.hasPrefix("{\n"))
        XCTAssertTrue(list.hasPrefix("[\n"))
        XCTAssertEqual(try JSONDecoder().decode(Person.self, from: Data(item.utf8)), model)
        XCTAssertEqual(try JSONDecoder().decode([Person].self, from: Data(list.utf8)), [model])
    }

    func testErrorAndFallback() {
        let error = NSError(domain: "Network", code: 42, userInfo: [NSLocalizedDescriptionKey: "连接失败"])
        XCTAssertTrue(QSLogFormatter.content(message: error).contains("连接失败"))
        XCTAssertEqual(QSLogFormatter.content(message: Double.infinity), String(describing: Double.infinity))
        let object = NSObject()
        XCTAssertEqual(QSLogFormatter.content(message: object), String(describing: object))
    }
}
