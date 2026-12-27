import Clibsodium
import CryptoKit
import Foundation

public enum CryptoError: Error {
    case badData
    case badParameters
    case failed
}

/// AES-256-GCM from the platform, Argon2id from libsodium. Nothing home-made, and no public-key cryptography.
public enum Crypto {
    public static func randomBytes(_ count: Int) -> Data {
        var generator = SystemRandomNumberGenerator()
        return Data((0..<count).map { _ in UInt8.random(in: .min ... .max, using: &generator) })
    }

    public static func randomKey() -> SymmetricKey { SymmetricKey(size: .bits256) }

    /// Nonce (12 bytes), ciphertext, tag (16 bytes).
    public static func seal(_ plain: Data, key: SymmetricKey, context: String) throws -> Data {
        guard let combined = try AES.GCM.seal(plain, using: key, authenticating: Data(context.utf8)).combined else {
            throw CryptoError.failed
        }
        return combined
    }

    public static func open(_ sealed: Data, key: SymmetricKey, context: String) throws -> Data {
        try AES.GCM.open(try AES.GCM.SealedBox(combined: sealed), using: key, authenticating: Data(context.utf8))
    }

    public static let saltLength = 16

    /// Argon2id version 1.3 with one lane, giving a 256-bit key.
    public static func argon2id(password: Data, salt: Data, iterations: Int, memoryBytes: Int) throws -> SymmetricKey {
        guard salt.count == saltLength, iterations >= 1, memoryBytes >= 8192, sodium_init() >= 0 else {
            throw CryptoError.badParameters
        }
        var out = [UInt8](repeating: 0, count: 32)
        let saltBytes = [UInt8](salt)
        let status = password.withUnsafeBytes { raw -> Int32 in
            // An empty password has no address, and must never protect a file.
            guard let pointer = raw.bindMemory(to: CChar.self).baseAddress else { return -1 }
            return crypto_pwhash(&out, 32, pointer, UInt64(password.count), saltBytes,
                                 UInt64(iterations), numericCast(memoryBytes), crypto_pwhash_alg_argon2id13())
        }
        guard status == 0 else { throw CryptoError.failed }
        defer { out.withUnsafeMutableBytes { sodium_memzero($0.baseAddress, 32) } }
        return SymmetricKey(data: out)
    }
}

extension SymmetricKey {
    public var rawData: Data { withUnsafeBytes { Data($0) } }
}
