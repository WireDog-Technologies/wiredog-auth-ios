import CryptoKit
import Foundation
import Security

public enum KeyStoreError: Error {
    /// The Keychain can't be read right now (for example, before the first unlock). Try again later.
    case unavailable
    case failed(OSStatus)
}

/// Everything the app keeps in the Keychain. Erasing the device removes them all, so a new item must be added here.
public enum KeyName {
    public static let vaultWrapping = "vault-wrapping-key"
    public static let backup = "backup-key"
    public static let install = "install-id"
    public static let all = [vaultWrapping, backup, install]
}

/// Where the few device secrets live.
public protocol KeyStore {
    func read(_ name: String) throws -> Data?
    /// `thisDeviceOnly` items are never carried to another device.
    func write(_ data: Data, name: String, thisDeviceOnly: Bool) throws
    /// Succeeds when there is nothing to delete.
    func delete(_ name: String) throws
}

/// The Keychain. Items have no biometric condition, so a new face, fingerprint or passcode never destroys them.
///
/// Items that are not "this device only" move with Apple's device-to-device transfer. That is accepted on the
/// condition that test T-1 passes. If it fails, change `movesWithAppleTransfer` to false.
public struct KeychainStore: KeyStore {
    public static let movesWithAppleTransfer = true

    private let service: String

    public init(service: String = "com.wiredog.authenticator") { self.service = service }

    private func query(_ name: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: name]
    }

    public func read(_ name: String) throws -> Data? {
        var q = query(name)
        q[kSecReturnData] = true
        q[kSecMatchLimit] = kSecMatchLimitOne
        var result: CFTypeRef?
        switch SecItemCopyMatching(q as CFDictionary, &result) {
        case errSecSuccess: return result as? Data
        case errSecItemNotFound: return nil
        case errSecInteractionNotAllowed: throw KeyStoreError.unavailable
        case let status: throw KeyStoreError.failed(status)
        }
    }

    public func write(_ data: Data, name: String, thisDeviceOnly: Bool) throws {
        let local = thisDeviceOnly || !Self.movesWithAppleTransfer
        let attributes: [CFString: Any] = [
            kSecValueData: data,
            kSecAttrAccessible: local ? kSecAttrAccessibleWhenUnlockedThisDeviceOnly : kSecAttrAccessibleWhenUnlocked,
        ]
        var status = SecItemUpdate(query(name) as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query(name).merging(attributes) { _, new in new } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw KeyStoreError.failed(status) }
    }

    public func delete(_ name: String) throws {
        switch SecItemDelete(query(name) as CFDictionary) {
        case errSecSuccess, errSecItemNotFound: return
        case errSecInteractionNotAllowed: throw KeyStoreError.unavailable
        case let status: throw KeyStoreError.failed(status)
        }
    }
}

/// For tests.
public final class MemoryKeyStore: KeyStore {
    public var items: [String: Data] = [:]
    public init() {}
    public func read(_ name: String) throws -> Data? { items[name] }
    public func write(_ data: Data, name: String, thisDeviceOnly: Bool) throws { items[name] = data }
    public func delete(_ name: String) throws { items[name] = nil }
}

/// A random ID for this install, kept on this device only, so two devices never claim to be the same one.
public func installID(_ keys: KeyStore) -> UUID {
    let name = KeyName.install
    if let data = try? keys.read(name), let text = String(data: data, encoding: .utf8), let id = UUID(uuidString: text) {
        return id
    }
    let id = UUID()
    try? keys.write(Data(id.uuidString.utf8), name: name, thisDeviceOnly: true)
    return id
}
