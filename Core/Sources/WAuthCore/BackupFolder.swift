import Foundation

/// Automatic backups in a folder the user picked: one file a day, the last 5 kept, each one reopened
/// after writing.
///
/// File names carry the install ID, so two devices sharing one folder never replace or rotate out each other's files.
public struct BackupFolder {
    public static let keep = 5
    static let prefix = "WireDog Auth backup "

    public let url: URL
    private let tag: String

    public init(url: URL, install: UUID) {
        self.url = url
        tag = String(install.uuidString.prefix(8))
    }

    public enum Outcome: Equatable {
        case written(URL)
        /// An empty list never replaces a backup that has codes in it. `newest` is when that one was written.
        case skippedEmpty(newest: Date)
    }

    public func fileName(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd"
        return "\(Self.prefix)\(formatter.string(from: date)) \(tag).\(BackupFile.fileExtension)"
    }

    /// This install's files, oldest first.
    public func ownFiles() throws -> [URL] {
        let suffix = " \(tag).\(BackupFile.fileExtension)"
        return try FileManager.default.contentsOfDirectory(atPath: url.path)
            // A file iCloud has not downloaded appears as ".name.icloud".
            .map { $0.hasPrefix(".") && $0.hasSuffix(".icloud") ? String($0.dropFirst().dropLast(7)) : $0 }
            .filter { $0.hasPrefix(Self.prefix) && $0.hasSuffix(suffix) }
            .sorted()
            .map { url.appendingPathComponent($0) }
    }

    public func write(_ records: [Entry], key: BackupFile.Key, now: Date = Date()) throws -> Outcome {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        if !records.contains(where: \.isLive), let newest = try ownFiles().last {
            let attributes = try? FileManager.default.attributesOfItem(atPath: newest.path)
            return .skippedEmpty(newest: attributes?[.modificationDate] as? Date ?? now)
        }
        let target = url.appendingPathComponent(fileName(for: now))
        let data = try BackupFile.write(records, key: key, now: now)
        try coordinate(writingTo: target) { try data.write(to: $0, options: .atomic) }
        let saved = try Data(contentsOf: target)
        guard try BackupFile.read(saved, key: key).count == records.count else { throw BackupError.damaged }
        for old in try ownFiles().dropLast(Self.keep) {
            try? FileManager.default.removeItem(at: old)
        }
        return .written(target)
    }

    private func coordinate(writingTo target: URL, _ body: (URL) throws -> Void) throws {
        var coordinationError: NSError?
        var bodyError: Error?
        NSFileCoordinator().coordinate(writingItemAt: target, options: .forReplacing, error: &coordinationError) { url in
            do { try body(url) } catch { bodyError = error }
        }
        if let error = (coordinationError as Error?) ?? bodyError { throw error }
    }
}
