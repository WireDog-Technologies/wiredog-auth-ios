import Foundation
import Observation
import UIKit
import WAuthCore

/// Where the backup folder is, as far as the app can tell. "Survives" is only ever claimed for iCloud Drive.
enum BackupPlace: String {
    case iCloud, onDevice, unknown
}

enum BackupStatus: Equatable {
    case off
    case safe(Date)
    case onDevice(Date)
    case unknown(Date)
    case failed

    var isSafe: Bool {
        if case .safe = self { return true }
        return false
    }
}

/// Automatic encrypted backups. The derived key is kept in the Keychain; the password never is.
@MainActor @Observable
final class BackupService {
    nonisolated static let subfolder = "WireDog Auth"
    private static let keyName = KeyName.backup

    private let keys: KeyStore
    private var install: UUID
    private let defaults = AppGroup.defaults
    private var pending: [Entry]?
    private var running = false

    private(set) var isOn: Bool
    private(set) var lastBackup: Date?
    private(set) var failed: Bool
    private(set) var place: BackupPlace
    private(set) var folderName: String

    init(keys: KeyStore, install: UUID) {
        self.keys = keys
        self.install = install
        isOn = defaults.bool(forKey: "backupOn")
        lastBackup = defaults.object(forKey: "backupLast") as? Date
        failed = defaults.bool(forKey: "backupFailed")
        place = BackupPlace(rawValue: defaults.string(forKey: "backupPlace") ?? "") ?? .unknown
        folderName = defaults.string(forKey: "backupFolderName") ?? ""
    }

    var status: BackupStatus {
        guard isOn else { return .off }
        guard !failed, let lastBackup else { return .failed }
        switch place {
        case .iCloud: return .safe(lastBackup)
        case .onDevice: return .onDevice(lastBackup)
        case .unknown: return .unknown(lastBackup)
        }
    }

    /// A change that isn't in a backup yet, for example because the app was closed mid-write.
    var isBehind: Bool { isOn && defaults.bool(forKey: "backupBehind") }

    var storedKey: BackupFile.Key? {
        guard let data = try? keys.read(Self.keyName) else { return nil }
        return try? JSONDecoder().decode(BackupFile.Key.self, from: data)
    }

    var placeName: String {
        switch place {
        case .iCloud: return "iCloud Drive"
        case .onDevice:
            return UIDevice.current.userInterfaceIdiom == .pad ? "On My iPad" : "On My iPhone"
        case .unknown: return folderName
        }
    }

    // MARK: - Setup

    /// Turns backup on for a folder the user just picked. Nothing changes unless the first file is written, so a
    /// failed change of folder leaves the old backup working.
    func setUp(key: BackupFile.Key, folder: URL, records: [Entry]) async throws {
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        let bookmark = try folder.bookmarkData()
        let written = try await perform(records, key: key, in: folder)
        try keys.write(try JSONEncoder().encode(key), name: Self.keyName, thisDeviceOnly: false)
        defaults.set(bookmark, forKey: "backupBookmark")
        place = Self.place(of: folder)
        folderName = folder.lastPathComponent
        defaults.set(place.rawValue, forKey: "backupPlace")
        defaults.set(folderName, forKey: "backupFolderName")
        isOn = true
        defaults.set(true, forKey: "backupOn")
        succeeded(written)
    }

    /// The new password is kept only once a file has been written with it. Older files keep the old one.
    func changeKey(_ key: BackupFile.Key, records: [Entry]) async throws {
        let written = try await perform(records, key: key, in: try folder())
        try keys.write(try JSONEncoder().encode(key), name: Self.keyName, thisDeviceOnly: false)
        succeeded(written)
    }

    /// Stops writing. The files already there are left alone.
    func turnOff() {
        isOn = false
        failed = false
        lastBackup = nil
        for key in ["backupOn", "backupBookmark", "backupLast", "backupFailed", "backupBehind"] {
            defaults.removeObject(forKey: key)
        }
        try? keys.delete(Self.keyName)
    }

    /// Before an erase: lets a backup already being written finish, then stops for good. A folder that doesn't answer
    /// can't hold the erase up.
    func stop() async {
        for _ in 0..<100 where running { try? await Task.sleep(for: .milliseconds(100)) }
        pending = nil
        isOn = false
    }

    /// After an erase: nothing is remembered. Files in the backup folder are never touched.
    func forget(install: UUID) {
        self.install = install
        lastBackup = nil
        failed = false
        place = .unknown
        folderName = ""
    }

    // MARK: - Writing

    /// Called after every change.
    func schedule(_ records: [Entry]) {
        guard isOn else { return }
        defaults.set(true, forKey: "backupBehind")
        pending = records
        guard !running else { return }
        running = true
        let task = UIApplication.shared.beginBackgroundTask()
        Task {
            while let next = pending {
                pending = nil
                try? await write(next)
            }
            running = false
            UIApplication.shared.endBackgroundTask(task)
        }
    }

    func write(_ records: [Entry]) async throws {
        guard isOn else { return }
        do {
            guard let key = storedKey else { throw BackupError.damaged }
            let written = try await perform(records, key: key, in: try folder())
            // Turned off or erased meanwhile: there is no backup to report on.
            guard isOn else { return }
            succeeded(written)
        } catch {
            guard isOn else { return }
            setFailed(true)
            throw error
        }
    }

    /// The folder the user picked, from its bookmark.
    private func folder() throws -> URL {
        guard let bookmark = defaults.data(forKey: "backupBookmark") else { throw BackupError.damaged }
        var stale = false
        let url = try URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &stale)
        if stale {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if let fresh = try? url.bookmarkData() { defaults.set(fresh, forKey: "backupBookmark") }
        }
        return url
    }

    /// Writes off the main thread, and returns when the newest good file was made.
    private func perform(_ records: [Entry], key: BackupFile.Key, in picked: URL) async throws -> Date {
        let install = self.install
        return try await Task.detached(priority: .utility) { () throws -> Date in
            let scoped = picked.startAccessingSecurityScopedResource()
            defer { if scoped { picked.stopAccessingSecurityScopedResource() } }
            let folder = picked.lastPathComponent == BackupService.subfolder
                ? picked : picked.appendingPathComponent(BackupService.subfolder)
            switch try BackupFolder(url: folder, install: install).write(records, key: key) {
            case .written: return Date()
            case .skippedEmpty(let newest): return newest
            }
        }.value
    }

    private func succeeded(_ date: Date) {
        lastBackup = date
        defaults.set(date, forKey: "backupLast")
        setFailed(false)
        defaults.set(false, forKey: "backupBehind")
    }

    private func setFailed(_ value: Bool) {
        failed = value
        defaults.set(value, forKey: "backupFailed")
    }

    static func place(of url: URL) -> BackupPlace {
        let path = url.standardizedFileURL.path
        if path.contains("/Mobile Documents/")
            || (try? url.resourceValues(forKeys: [.isUbiquitousItemKey]))?.isUbiquitousItem == true {
            return .iCloud
        }
        if path.contains("/File Provider Storage/") || path.hasPrefix(NSHomeDirectory()) { return .onDevice }
        return .unknown
    }
}
