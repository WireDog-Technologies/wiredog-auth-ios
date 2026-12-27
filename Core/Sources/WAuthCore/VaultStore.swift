import CryptoKit
import Foundation

public enum VaultError: Error, Equatable {
    /// The list is there but can't be read. Never treat this as an empty list.
    case cannotOpen
    case newerVersion
    /// The device isn't ready. Try again.
    case notReady
    case saveFailed
}

/// The list on this device.
///
/// One random vault key encrypts each entry on its own. The Keychain key only locks the vault key. The file is
/// written whole and atomically.
public final class VaultStore {
    static let format = "wiredog-authenticator-vault"
    static let version = 1
    static let wrapName = KeyName.vaultWrapping
    private static let asidePrefix = "codes-unreadable-"

    struct File: Codable {
        struct Slot: Codable { var type: String; var data: Data }
        struct Record: Codable { var id: UUID; var data: Data }
        var format: String
        var version: Int
        var cipher: String
        var keys: [Slot]
        var records: [Record]
    }

    public let url: URL
    private let keys: KeyStore
    private var vaultKey: SymmetricKey?
    private var slots: [File.Slot] = []
    public private(set) var records: [Entry] = []
    private var opened = false

    public init(directory: URL, keys: KeyStore) {
        url = directory.appendingPathComponent("codes.wdvault")
        self.keys = keys
    }

    public var fileExists: Bool { FileManager.default.fileExists(atPath: url.path) }

    public func load() throws {
        opened = false
        records = []
        vaultKey = nil
        slots = []
        guard fileExists else { opened = true; return }
        let data: Data
        do { data = try Data(contentsOf: url) } catch { throw VaultError.notReady }
        struct Header: Decodable { var format: String; var version: Int }
        guard let header = try? JSONDecoder().decode(Header.self, from: data), header.format == Self.format else {
            throw VaultError.cannotOpen
        }
        guard header.version <= Self.version else { throw VaultError.newerVersion }
        let wrapping: Data?
        do { wrapping = try keys.read(Self.wrapName) }
        catch KeyStoreError.unavailable { throw VaultError.notReady }
        catch { throw VaultError.cannotOpen }
        guard let wrapping, let file = try? JSONDecoder().decode(File.self, from: data),
              let slot = file.keys.first(where: { $0.type == "device" }) else { throw VaultError.cannotOpen }
        do {
            let key = SymmetricKey(data: try Crypto.open(slot.data, key: SymmetricKey(data: wrapping), context: Self.slotContext))
            records = try file.records.map { record in
                let plain = try Crypto.open(record.data, key: key, context: Self.recordContext(record.id))
                let entry = try JSONDecoder().decode(Entry.self, from: plain)
                guard entry.id == record.id else { throw VaultError.cannotOpen }
                return entry
            }
            vaultKey = key
            slots = file.keys
        } catch {
            records = []
            throw VaultError.cannotOpen
        }
        opened = true
    }

    /// Replaces the list. Refuses unless the current file was opened, so a list that couldn't be read is never
    /// written over.
    public func save(_ new: [Entry]) throws {
        guard opened else { throw VaultError.saveFailed }
        do {
            let key = try vaultKey ?? makeKey()
            let file = File(format: Self.format, version: Self.version, cipher: "AES-256-GCM", keys: slots,
                            records: try new.map { entry in
                File.Record(id: entry.id, data: try Crypto.seal(try canonicalJSON(entry), key: key,
                                                                context: Self.recordContext(entry.id)))
            })
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            var options: Data.WritingOptions = [.atomic]
            #if os(iOS)
            options.insert(.completeFileProtection)
            #endif
            try canonicalJSON(file).write(to: url, options: options)
            vaultKey = key
            records = new
        } catch {
            throw VaultError.saveFailed
        }
    }

    /// Keeps the unreadable file under another name, then starts fresh. Used only when the user restores from a backup.
    public func setAsideAndReset(now: Date = Date()) throws {
        if fileExists {
            let aside = url.deletingLastPathComponent().appendingPathComponent("\(Self.asidePrefix)\(now.milliseconds).wdvault")
            try FileManager.default.moveItem(at: url, to: aside)
        }
        records = []
        vaultKey = nil
        slots = []
        opened = true
    }

    /// Removes the list, any unreadable copies kept aside, and every Keychain item. Safe to run again after
    /// an interruption or an error.
    ///
    /// This only takes the codes off this device. It leaves no deletion records, so it never deletes a code elsewhere.
    public func erase() throws {
        opened = false
        records = []
        vaultKey = nil
        slots = []
        let folder = url.deletingLastPathComponent()
        if FileManager.default.fileExists(atPath: folder.path) {
            for name in try FileManager.default.contentsOfDirectory(atPath: folder.path)
            where name == url.lastPathComponent || (name.hasPrefix(Self.asidePrefix) && name.hasSuffix(".wdvault")) {
                try FileManager.default.removeItem(at: folder.appendingPathComponent(name))
            }
        }
        for name in KeyName.all { try keys.delete(name) }
        opened = true
    }

    private func makeKey() throws -> SymmetricKey {
        let wrapping: SymmetricKey
        if let existing = try keys.read(Self.wrapName) {
            wrapping = SymmetricKey(data: existing)
        } else {
            wrapping = Crypto.randomKey()
            try keys.write(wrapping.rawData, name: Self.wrapName, thisDeviceOnly: false)
        }
        let key = Crypto.randomKey()
        slots = [File.Slot(type: "device", data: try Crypto.seal(key.rawData, key: wrapping, context: Self.slotContext))]
        return key
    }

    private static let slotContext = "\(format)|1|key|device"
    private static func recordContext(_ id: UUID) -> String { "\(format)|1|record|\(id.uuidString)" }
}
