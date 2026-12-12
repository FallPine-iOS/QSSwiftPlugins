import QSAesEncrypt
import XCTest

final class QSAesEncryptTests: XCTestCase {
    /// System Funcs

    // 期望值来自 Flutter 参考库锁定的 encrypt 5.0.3 和 pointycastle 3.9.1。
    func testMatchesDartCiphertexts() throws {
        let cases = [
            (key, iv, "需要加密的内容", "Dgl/3OGfAvGxM+hH9kkiWx0Fa2v/2+JUhuBo1P3xSQk="),
            (key, iv, "123456789012345", "jhBSSc0+NKSCbocq/0C1GA=="),
            (key, iv, "1234567890123456", "Nn9CFFuC+/O84cV1NiwLYoyd25Z9nmWv16dIFKzf2b4="),
            (key, iv, "12345678901234567", "Nn9CFFuC+/O84cV1NiwLYhOwx479bnOpkOKo4pfeZq8="),
            ("123456789012345678901234", iv, "Flutter 与 Swift 👋", "JwGycsZp6MifKnE0eYguZr6iJnWV/R/VInGCkpxcVlA="),
            (
                "12345678901234567890123456789012", iv, String(repeating: "跨平台🔐", count: 12),
                "nZqnOFxxRAQjh2Zr/Ii7XkOFHQRH7BRMV+YdQgOXDdnHPlR8ipC+RgiuL4OoJoDQ"
                    + "erbyIi65PDLXjkJrYt379jT8uRvSMIlFmy1KYvYSI9zMP1M7eh3OTouvjMICrJfJyc"
                    + "VmNb2aUwgkMbAfSlUwGAxZzAJkEXCs2AYB6IvY84RpSR5v1IZpzisSBwxUqo6AEUm/d7R/vamZ3bgpi9Qt3Q=="
            ),
            ("密钥🔑abcdef", "向量🧭123456", "e\u{301}\0é", "MrL/4ZM+sbLcfBl+EttjKA==")
        ]
        for (key, iv, content, expected) in cases {
            let encrypted = try QSAesEncrypt.encrypt(secretKey: key, iv: iv, content: content)
            XCTAssertEqual(encrypted, expected)
            let decrypted = try QSAesEncrypt.decrypt(secretKey: key, iv: iv, ciphertext: expected)
            XCTAssertTrue(decrypted.utf8.elementsEqual(content.utf8))
        }
    }

    func testRejectsInvalidKeysAndIVs() {
        for invalidKey in ["", "short", "123456789012345中", String(repeating: "x", count: 33)] {
            assertFailure(expected: .invalidKeyLength, operation: try QSAesEncrypt.encrypt(
                secretKey: invalidKey, iv: iv, content: "x"
            ))
            assertFailure(expected: .invalidKeyLength, operation: try QSAesEncrypt.decrypt(
                secretKey: invalidKey, iv: iv, ciphertext: ciphertext
            ))
        }
        for invalidIV in ["", "short", "abcdefghijklmno中"] {
            assertFailure(expected: .invalidIVLength, operation: try QSAesEncrypt.encrypt(
                secretKey: key, iv: invalidIV, content: "x"
            ))
            assertFailure(expected: .invalidIVLength, operation: try QSAesEncrypt.decrypt(
                secretKey: key, iv: invalidIV, ciphertext: ciphertext
            ))
        }
    }

    func testRejectsEmptyStrings() {
        assertFailure(expected: .emptyContent, operation: try QSAesEncrypt.encrypt(
            secretKey: key, iv: iv, content: ""
        ))
        assertFailure(expected: .emptyCiphertext, operation: try QSAesEncrypt.decrypt(
            secretKey: key, iv: iv, ciphertext: ""
        ))
    }

    func testRejectsMalformedCiphertexts() {
        for invalid in ["%%%", "====", ciphertext + "\n", String(ciphertext.dropLast(2)) + "l="] {
            assertFailure(expected: .invalidBase64, operation: try QSAesEncrypt.decrypt(
                secretKey: key, iv: iv, ciphertext: invalid
            ))
        }
        assertFailure(expected: .invalidCiphertextLength, operation: try QSAesEncrypt.decrypt(
            secretKey: key, iv: iv, ciphertext: "AQID"
        ))
    }

    func testRejectsInvalidPadding() {
        // OpenSSL 不填充加密的尾块，分别对应零长度、超过块大小、填充字节不一致。
        for invalid in ["/K1xW9c7XLBIj4QPO614iQ==", "/n/YutRC9U9OLkzBYeSoCw==", "94tq9QvaJeMTpW+c3ex0aQ=="] {
            assertFailure(expected: .invalidPadding, operation: try QSAesEncrypt.decrypt(
                secretKey: key, iv: iv, ciphertext: invalid
            ))
        }
    }

    func testRejectsInvalidPlaintext() {
        // 使用 OpenSSL 分别加密单字节 0xFF 和空明文。
        assertFailure(expected: .invalidUTF8, operation: try QSAesEncrypt.decrypt(
            secretKey: key, iv: iv, ciphertext: "kiMLvGqRo+VWEKdt6nAk0w=="
        ))
        assertFailure(expected: .emptyContent, operation: try QSAesEncrypt.decrypt(
            secretKey: key, iv: iv, ciphertext: "IhtXErS0+ZoF1hhWZSll8A=="
        ))
    }

    func testEveryPaddingLength() throws {
        for length in 1...16 {
            let content = String(repeating: "x", count: length)
            let encrypted = try QSAesEncrypt.encrypt(secretKey: key, iv: iv, content: content)
            XCTAssertEqual(try QSAesEncrypt.decrypt(secretKey: key, iv: iv, ciphertext: encrypted), content)
        }
    }

    func testPreservesWhitespaceAndLargeContent() throws {
        for content in [" ", "\t\n\r\n", String(repeating: "中文🔐\n\0", count: 100_000)] {
            let encrypted = try QSAesEncrypt.encrypt(secretKey: key, iv: iv, content: content)
            XCTAssertFalse(encrypted.contains("\n"))
            let decrypted = try QSAesEncrypt.decrypt(secretKey: key, iv: iv, ciphertext: encrypted)
            XCTAssertTrue(decrypted.utf8.elementsEqual(content.utf8))
        }
    }

    func testDifferentIVsChangeCiphertext() throws {
        let otherIV = "ponmlkjihgfedcba"
        let content = "需要加密的内容"
        let first = try QSAesEncrypt.encrypt(secretKey: key, iv: iv, content: content)
        let second = try QSAesEncrypt.encrypt(secretKey: key, iv: otherIV, content: content)
        XCTAssertNotEqual(first, second)
        XCTAssertEqual(try QSAesEncrypt.decrypt(secretKey: key, iv: otherIV, ciphertext: second), content)
    }

    func testConcurrentRoundTrips() async throws {
        let key = self.key
        let iv = self.iv
        let expected = self.ciphertext
        try await withThrowingTaskGroup(of: Bool.self) { group in
            for _ in 0..<32 {
                group.addTask {
                    let encrypted = try QSAesEncrypt.encrypt(secretKey: key, iv: iv, content: "需要加密的内容")
                    let decrypted = try QSAesEncrypt.decrypt(secretKey: key, iv: iv, ciphertext: encrypted)
                    return encrypted == expected && decrypted == "需要加密的内容"
                }
            }
            for try await matches in group {
                XCTAssertTrue(matches)
            }
        }
    }

    /// Custom Funcs

    private func assertFailure(
        expected: QSAesEncryptError, operation: @autoclosure () throws -> String,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertThrowsError(try operation(), file: file, line: line) { error in
            XCTAssertEqual(error as? QSAesEncryptError, expected, file: file, line: line)
        }
    }

    /// Properties

    private let key = "1234567890123456"
    private let iv = "abcdefghijklmnop"
    private let ciphertext = "Dgl/3OGfAvGxM+hH9kkiWx0Fa2v/2+JUhuBo1P3xSQk="
}
