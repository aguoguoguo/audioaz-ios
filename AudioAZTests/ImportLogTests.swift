import XCTest
@testable import AudioAZ

final class ImportLogTests: XCTestCase {
    func testAppendKeepsNewestLinesAndClearPersists() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let fileURL = root.appendingPathComponent("import.log")
        let log = ImportLog(fileURL: fileURL, lineLimit: 2)
        log.record("first")
        log.record("second")
        log.record("third")

        let reopened = ImportLog(fileURL: fileURL, lineLimit: 2)
        let lines = reopened.snapshot().split(separator: "\n")
        XCTAssertEqual(lines.count, 2)
        XCTAssertTrue(lines.first?.hasSuffix("second") == true)
        XCTAssertTrue(lines.last?.hasSuffix("third") == true)
        try reopened.clear()
        XCTAssertTrue(log.snapshot().isEmpty)
        try reopened.clear()
    }
}
