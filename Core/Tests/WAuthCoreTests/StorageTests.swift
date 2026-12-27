import XCTest
@testable import WAuthCore

final class StorageTests: XCTestCase {
    private var directory: URL!
    private let password = "maple river lantern orbit copper meadow"
    private let install = UUID()

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: directory) }

    private func entry(_ name: String) -> Entry {
        Entry(issuer: name, account: "sample@example.com", secret: Data("made-up-\(name)".utf8), origin: install)
    }

    private func fastKey() throws -> BackupFile.Key {
        try BackupFile.Key(password: password, kdf: .new(iterations: 1, memoryBytes: 8 * 1024 * 1024))
    }

    func testVaultRoundTrip() throws {
        let keys = MemoryKeyStore()
        let store = VaultStore(directory: directory, keys: keys)
        try store.load()
        try store.save([entry("GitHub"), entry("Reddit")])
        let again = VaultStore(directory: directory, keys: keys)
        try again.load()
        XCTAssertEqual(again.records, store.records)
    }

    func testUnreadableListIsNeverEmptyOrOverwritten() throws {
        let store = VaultStore(directory: directory, keys: MemoryKeyStore())
        try store.load()
        try store.save([entry("GitHub")])
        let before = try Data(contentsOf: store.url)

        let lost = VaultStore(directory: directory, keys: MemoryKeyStore())
        XCTAssertThrowsError(try lost.load()) { XCTAssertEqual($0 as? VaultError, .cannotOpen) }
        XCTAssertThrowsError(try lost.save([]))
        XCTAssertEqual(try Data(contentsOf: store.url), before)

        try lost.setAsideAndReset()
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path).count, 1)
    }

    /// Nothing of the list is left, the next list is a new install's, and backup files are untouched.
    func testEraseRemovesTheListButNotBackups() throws {
        let vault = directory.appendingPathComponent("vault"), backups = directory.appendingPathComponent("backups")
        let keys = MemoryKeyStore()
        let before = installID(keys)
        try keys.write(Data("made-up".utf8), name: KeyName.backup, thisDeviceOnly: false)
        let store = VaultStore(directory: vault, keys: keys)
        try store.load()
        try store.save([entry("GitHub")])
        try store.setAsideAndReset()
        try store.save([entry("Reddit")])
        let wrapping = try keys.read(KeyName.vaultWrapping)
        let folder = BackupFolder(url: backups, install: before)
        guard case .written(let file) = try folder.write(store.records, key: try fastKey()) else { return XCTFail("no backup") }
        let saved = try Data(contentsOf: file)

        try store.erase()
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: vault.path), [])
        XCTAssertTrue(keys.items.isEmpty)
        XCTAssertEqual(store.records, [])
        XCTAssertEqual(try Data(contentsOf: file), saved)
        XCTAssertEqual(try BackupFile.read(saved, password: password).map(\.issuer), ["Reddit"])

        XCTAssertNotEqual(installID(keys), before)
        try store.save([entry("GitLab")])
        XCTAssertNotEqual(try keys.read(KeyName.vaultWrapping), wrapping)
        let again = VaultStore(directory: vault, keys: keys)
        try again.load()
        XCTAssertEqual(again.records.map(\.issuer), ["GitLab"])
    }

    /// An erase that stops partway reports it, refuses to save, and finishes when run again. Also for a list that
    /// can't be opened.
    func testEraseCanBeRunAgain() throws {
        final class StuckKeys: KeyStore {
            let inner = MemoryKeyStore()
            var stuck = true
            func read(_ name: String) throws -> Data? { try inner.read(name) }
            func write(_ data: Data, name: String, thisDeviceOnly: Bool) throws {
                try inner.write(data, name: name, thisDeviceOnly: thisDeviceOnly)
            }
            func delete(_ name: String) throws {
                if stuck { throw KeyStoreError.unavailable }
                try inner.delete(name)
            }
        }
        let first = VaultStore(directory: directory, keys: MemoryKeyStore())
        try first.load()
        try first.save([entry("GitHub")])

        let keys = StuckKeys()
        _ = installID(keys)
        let store = VaultStore(directory: directory, keys: keys)
        XCTAssertThrowsError(try store.load())
        XCTAssertThrowsError(try store.erase())
        XCTAssertThrowsError(try store.save([entry("GitLab")]))
        keys.stuck = false
        try store.erase()
        XCTAssertFalse(store.fileExists)
        XCTAssertTrue(keys.inner.items.isEmpty)
        try store.save([entry("GitLab")])
    }

    /// Nothing written by storage or backup holds a secret or a name in the clear.
    func testNoPlaintextOnDisk() throws {
        let marker = "ZZ-CANARY-7731"
        let canary = Entry(issuer: marker, account: marker, note: marker, secret: Data(marker.utf8))
        let store = VaultStore(directory: directory, keys: MemoryKeyStore())
        try store.load()
        try store.save([canary])
        _ = try BackupFolder(url: directory, install: install).write([canary], key: try fastKey())

        for name in try FileManager.default.subpathsOfDirectory(atPath: directory.path) {
            guard let data = try? Data(contentsOf: directory.appendingPathComponent(name)) else { continue }
            let text = String(decoding: data, as: UTF8.self)
            XCTAssertFalse(text.contains(marker), name)
            XCTAssertFalse(text.contains(Data(marker.utf8).base64EncodedString()), name)
        }
    }

    func testBackupPassword() throws {
        let data = try BackupFile.write([entry("GitHub")], key: try fastKey())
        XCTAssertEqual(try BackupFile.read(data, password: "  \(password) ").count, 1)
        XCTAssertThrowsError(try BackupFile.read(data, password: "maple river")) {
            XCTAssertEqual($0 as? BackupError, .wrongPassword)
        }
        XCTAssertThrowsError(try BackupFile.read(Data("nonsense".utf8), password: password)) {
            XCTAssertEqual($0 as? BackupError, .damaged)
        }
    }

    func testFolderKeepsFiveAndRefusesEmpty() throws {
        let folder = BackupFolder(url: directory, install: install)
        let other = BackupFolder(url: directory, install: UUID())
        let key = try fastKey()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        _ = try other.write([entry("Other device")], key: key, now: start)
        for day in 0..<7 {
            _ = try folder.write([entry("GitHub")], key: key, now: start.addingTimeInterval(Double(day) * 86_400))
        }
        XCTAssertEqual(try folder.ownFiles().count, 5)
        XCTAssertEqual(try other.ownFiles().count, 1)
        guard case .skippedEmpty = try folder.write([], key: key, now: start.addingTimeInterval(30 * 86_400)) else {
            return XCTFail("an empty list replaced a backup with codes")
        }
        XCTAssertEqual(try folder.ownFiles().count, 5)
    }
}
