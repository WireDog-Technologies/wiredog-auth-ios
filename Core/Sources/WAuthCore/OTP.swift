import CryptoKit
import Foundation

public enum OTPAlgorithm: String, CaseIterable, Sendable {
    case sha1 = "SHA1", sha256 = "SHA256", sha512 = "SHA512"

    public var label: String {
        switch self {
        case .sha1: return "SHA-1"
        case .sha256: return "SHA-256"
        case .sha512: return "SHA-512"
        }
    }
}

public enum OTPKind: String, CaseIterable, Sendable {
    /// Time-based (RFC 6238).
    case totp
    /// Counter-based (RFC 4226).
    case hotp
}

/// The published standards for website codes. HMAC comes from CryptoKit.
public enum OTP {
    public static let digitRange = 6...8
    public static let periodRange = 5...300

    public static func hotp(secret: Data, counter: UInt64, digits: Int, algorithm: OTPAlgorithm) -> String {
        let key = SymmetricKey(data: secret)
        let message = withUnsafeBytes(of: counter.bigEndian) { Data($0) }
        let hash: [UInt8]
        switch algorithm {
        case .sha1: hash = Array(HMAC<Insecure.SHA1>.authenticationCode(for: message, using: key))
        case .sha256: hash = Array(HMAC<SHA256>.authenticationCode(for: message, using: key))
        case .sha512: hash = Array(HMAC<SHA512>.authenticationCode(for: message, using: key))
        }
        let offset = Int(hash[hash.count - 1] & 0x0F)
        let binary = (UInt32(hash[offset] & 0x7F) << 24) | (UInt32(hash[offset + 1]) << 16)
            | (UInt32(hash[offset + 2]) << 8) | UInt32(hash[offset + 3])
        var modulus: UInt32 = 1
        for _ in 0..<digits { modulus *= 10 }
        let code = String(binary % modulus)
        return String(repeating: "0", count: digits - code.count) + code
    }

    public static func totpCounter(at date: Date, period: Int) -> UInt64 {
        UInt64(max(0, date.timeIntervalSince1970)) / UInt64(period)
    }

    /// Whole seconds until the current code changes: `period` down to 1.
    public static func secondsLeft(at date: Date, period: Int) -> Int {
        period - Int(UInt64(max(0, date.timeIntervalSince1970)) % UInt64(period))
    }

    /// Split for reading: 3 and 3, 3 and 4, or 4 and 4.
    public static func split(_ code: String) -> String {
        let cut = code.count / 2
        return code.prefix(cut) + " " + code.dropFirst(cut)
    }
}
