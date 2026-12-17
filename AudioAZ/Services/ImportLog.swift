import Foundation
import OSLog

final class ImportLog: @unchecked Sendable {
    static let shared = ImportLog(fileURL: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("AudioAZ/Import.log"))

    private let fileURL: URL
    private let lineLimit: Int
    private let lock = NSLock()
    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.aguoguoguo.AudioAZ", category: "import")
    private let dates = ISO8601DateFormatter()

    init(fileURL: URL, lineLimit: Int = 500) {
        self.fileURL = fileURL
        self.lineLimit = max(1, lineLimit)
    }

    func record(_ message: String) {
        lock.withLock {
            let safeLine = message.split(whereSeparator: \.isNewline).joined(separator: " ").prefix(512)
            let line = "\(dates.string(from: Date())) \(safeLine)"
            logger.info("\(line, privacy: .public)")
            let existing = read().split(separator: "\n")
            let updated = Array(existing.suffix(lineLimit - 1)) + [Substring(line)]
            do {
                try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try updated.joined(separator: "\n").write(to: fileURL, atomically: true, encoding: .utf8)
            } catch {
                logger.error("Could not save import log: \(Self.describe(error), privacy: .public)")
            }
        }
    }

    func snapshot() -> String {
        lock.withLock { read() }
    }

    func clear() throws {
        try lock.withLock {
            if FileManager.default.fileExists(atPath: fileURL.path) {
                try FileManager.default.removeItem(at: fileURL)
            }
        }
    }

    private func read() -> String {
        (try? String(contentsOf: fileURL, encoding: .utf8)) ?? ""
    }

    static func describe(_ error: Error) -> String {
        var current: NSError? = error as NSError
        var details: [String] = []
        while let error = current, details.count < 5 {
            details.append("\(error.domain)(\(error.code))")
            current = error.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return details.joined(separator: " <- ")
    }
}

struct ImportFailure: LocalizedError {
    let step: String
    let underlying: Error

    var errorDescription: String? {
        "\(step): \(underlying.localizedDescription)"
    }
}

struct ImportTrace: Sendable {
    let id: UUID

    func record(_ message: String) {
        ImportLog.shared.record("[\(id.uuidString.prefix(8))] \(message)")
    }

    func failure(_ step: String, _ error: Error) -> ImportFailure {
        record("\(step) failed: \(ImportLog.describe(error))")
        return ImportFailure(step: step, underlying: error)
    }

    func perform<T>(_ step: String, _ work: () throws -> T) throws -> T {
        do { return try work() } catch { throw failure(step, error) }
    }
}
