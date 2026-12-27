import CryptoKit
import Foundation

public enum BackupError: Error, Equatable {
    case damaged
    case newerVersion
    case wrongPassword
}

/// The password-protected file used for backups and encrypted export. See `docs/file-format.md`.
public enum BackupFile {
    static let format = "wiredog-authenticator-backup"
    static let version = 1
    public static let fileExtension = "wdauth"
    public static let maxBytes = 10_000_000

    public struct KDF: Codable, Equatable, Sendable {
        public var name: String
        public var salt: Data
        public var iterations: Int
        public var memoryBytes: Int

        /// Fresh settings. Memory and passes are pending test T-6.
        public static func new(iterations: Int = 3, memoryBytes: Int = 64 * 1024 * 1024) -> KDF {
            KDF(name: "argon2id", salt: Crypto.randomBytes(Crypto.saltLength), iterations: iterations,
                memoryBytes: memoryBytes)
        }
    }

    /// A key made from a password, kept so automatic backups don't need the password again.
    public struct Key: Codable, Equatable, Sendable {
        public var kdf: KDF
        public var key: Data

        public init(password: String, kdf: KDF = .new()) throws {
            self.kdf = kdf
            key = try Crypto.argon2id(password: BackupFile.passwordBytes(password), salt: kdf.salt,
                                      iterations: kdf.iterations, memoryBytes: kdf.memoryBytes).rawData
        }
    }

    struct Envelope: Codable {
        var format: String
        var version: Int
        var created: Int64
        var cipher: String
        var kdf: KDF
        var data: Data
    }

    struct Payload: Codable { var records: [Entry] }

    public struct Info: Sendable {
        public var created: Date
    }

    static func passwordBytes(_ password: String) -> Data {
        Data(password.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping.utf8)
    }

    private static func context(_ created: Int64, _ kdf: KDF) -> String {
        "\(format)|1|\(created)|\(kdf.name)|\(kdf.salt.base64EncodedString())|\(kdf.iterations)|\(kdf.memoryBytes)"
    }

    public static func write(_ records: [Entry], key: Key, now: Date = Date()) throws -> Data {
        let created = now.milliseconds
        let sealed = try Crypto.seal(try canonicalJSON(Payload(records: records)), key: SymmetricKey(data: key.key),
                                     context: context(created, key.kdf))
        return try canonicalJSON(Envelope(format: format, version: version, created: created, cipher: "AES-256-GCM",
                                          kdf: key.kdf, data: sealed))
    }

    /// Checks the outside of the file, without a password. Imported files are hostile until proven otherwise.
    static func envelope(_ data: Data) throws -> Envelope {
        guard data.count <= maxBytes else { throw BackupError.damaged }
        struct Header: Decodable { var format: String; var version: Int }
        guard let header = try? JSONDecoder().decode(Header.self, from: data), header.format == format else {
            throw BackupError.damaged
        }
        guard header.version <= version else { throw BackupError.newerVersion }
        guard let envelope = try? JSONDecoder().decode(Envelope.self, from: data) else { throw BackupError.damaged }
        guard envelope.cipher == "AES-256-GCM", envelope.kdf.name == "argon2id" else { throw BackupError.newerVersion }
        let kdf = envelope.kdf
        guard kdf.salt.count == Crypto.saltLength, (1...10).contains(kdf.iterations),
              (8192...(256 * 1024 * 1024)).contains(kdf.memoryBytes) else { throw BackupError.damaged }
        return envelope
    }

    public static func inspect(_ data: Data) throws -> Info {
        Info(created: Date(milliseconds: try envelope(data).created))
    }

    public static func read(_ data: Data, password: String) throws -> [Entry] {
        let envelope = try envelope(data)
        let key = try Key(password: password, kdf: envelope.kdf)
        return try read(envelope, key: key)
    }

    public static func read(_ data: Data, key: Key) throws -> [Entry] {
        try read(try envelope(data), key: key)
    }

    private static func read(_ envelope: Envelope, key: Key) throws -> [Entry] {
        let plain: Data
        do {
            plain = try Crypto.open(envelope.data, key: SymmetricKey(data: key.key),
                                    context: context(envelope.created, envelope.kdf))
        } catch {
            // GCM can't tell a wrong password from a changed file. A wrong password is far more likely.
            throw BackupError.wrongPassword
        }
        guard let payload = try? JSONDecoder().decode(Payload.self, from: plain) else { throw BackupError.damaged }
        return payload.records
    }
}
