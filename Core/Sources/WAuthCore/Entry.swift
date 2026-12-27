import Foundation

/// One code, or the record that one was deleted for good.
///
/// `kind` and `algorithm` are kept as text so that a value from a newer version survives a round trip.
public struct Entry: Identifiable, Equatable, Sendable {
    public var id: UUID
    public var revision: Int
    /// Milliseconds since 1970.
    public var modified: Int64
    /// The install that made the last change.
    public var origin: UUID
    public var created: Int64
    public var issuer: String
    public var account: String
    public var note: String
    /// The sites AutoFill suggests this code for. Empty means work it out from the site's name.
    public var websites: [String]
    public var secret: Data
    public var kind: String
    public var algorithm: String
    public var digits: Int
    public var period: Int
    public var counter: UInt64
    public var pinned: Bool
    /// Place in the user's own order. Its own value, not a row number.
    public var position: Double
    /// When it went to Trash, in milliseconds. Nil means it is in the list.
    public var trashed: Int64?
    /// Deleted for good. Only the ID and change fields remain.
    public var purged: Bool
    /// Fields written by a newer version.
    public var extra: [String: JSONValue]

    public init(id: UUID = UUID(), issuer: String, account: String, note: String = "", secret: Data,
                kind: OTPKind = .totp, algorithm: OTPAlgorithm = .sha1, digits: Int = 6, period: Int = 30,
                counter: UInt64 = 0, pinned: Bool = false, position: Double = 0, now: Date = Date(), origin: UUID = UUID()) {
        self.id = id
        self.revision = 1
        self.modified = now.milliseconds
        self.origin = origin
        self.created = now.milliseconds
        self.issuer = issuer
        self.account = account
        self.note = note
        self.websites = []
        self.secret = secret
        self.kind = kind.rawValue
        self.algorithm = algorithm.rawValue
        self.digits = digits
        self.period = period
        self.counter = counter
        self.pinned = pinned
        self.position = position
        self.trashed = nil
        self.purged = false
        self.extra = [:]
    }

    public var otpKind: OTPKind? { OTPKind(rawValue: kind) }
    public var otpAlgorithm: OTPAlgorithm? { OTPAlgorithm(rawValue: algorithm) }
    public var isLive: Bool { !purged && trashed == nil }

    /// What the list calls it when a site gave no name.
    public var title: String { issuer.isEmpty ? account : issuer }
    public var subtitle: String { issuer.isEmpty ? "" : account }

    /// False for a kind, method or size this version can't compute.
    public var isUsable: Bool {
        otpKind != nil && otpAlgorithm != nil && !secret.isEmpty
            && OTP.digitRange.contains(digits) && OTP.periodRange.contains(period)
    }

    public func code(at date: Date) -> String? {
        guard isUsable, let algorithm = otpAlgorithm, let kind = otpKind else { return nil }
        let step = kind == .totp ? OTP.totpCounter(at: date, period: period) : counter
        return OTP.hotp(secret: secret, counter: step, digits: digits, algorithm: algorithm)
    }

    /// The code after this one. Counter codes have no "next" to show.
    public func nextCode(at date: Date) -> String? {
        guard otpKind == .totp else { return nil }
        return code(at: date.addingTimeInterval(TimeInterval(period)))
    }

    /// Two entries with this in common make the same codes.
    public var codeIdentity: String {
        "\(kind)|\(algorithm)|\(digits)|\(period)|\(secret.base64EncodedString())"
    }

    /// Marks a change made on this install.
    public mutating func touch(by install: UUID, now: Date = Date()) {
        // A restored file can hold any number, and going past the largest would crash.
        if revision < .max { revision += 1 }
        modified = now.milliseconds
        origin = install
    }

    /// The next code of a counter code. Stops at the largest counter rather than crash.
    public mutating func advanceCounter() {
        if counter < .max { counter += 1 }
    }

    /// Removes everything but the record that it existed.
    public mutating func purge(by install: UUID, now: Date = Date()) {
        touch(by: install, now: now)
        purged = true
        issuer = ""; account = ""; note = ""; websites = []; secret = Data(); counter = 0; pinned = false
        extra = [:]
    }
}

extension Entry: Codable {
    private static let known: Set<String> = [
        "id", "revision", "modified", "origin", "created", "issuer", "account", "note", "secret", "kind", "algorithm",
        "digits", "period", "counter", "pinned", "position", "trashed", "purged", "website", "websites",
    ]

    public init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: AnyKey.self)
        func value<T: Decodable>(_ key: String, _ fallback: T) throws -> T {
            try box.decodeIfPresent(T.self, forKey: AnyKey(key)) ?? fallback
        }
        id = try box.decode(UUID.self, forKey: AnyKey("id"))
        revision = try box.decode(Int.self, forKey: AnyKey("revision"))
        modified = try box.decode(Int64.self, forKey: AnyKey("modified"))
        origin = try box.decode(UUID.self, forKey: AnyKey("origin"))
        created = try value("created", Int64(0))
        issuer = try value("issuer", "")
        account = try value("account", "")
        note = try value("note", "")
        // `website` held one address before `websites`. It is still read, and never written.
        let single = try value("website", "")
        websites = try value("websites", single.isEmpty ? [] : [single])
        secret = try value("secret", Data())
        kind = try value("kind", "totp")
        algorithm = try value("algorithm", "SHA1")
        digits = try value("digits", 6)
        period = try value("period", 30)
        counter = try value("counter", UInt64(0))
        pinned = try value("pinned", false)
        position = try value("position", 0.0)
        trashed = try box.decodeIfPresent(Int64.self, forKey: AnyKey("trashed"))
        purged = try value("purged", false)
        var extra: [String: JSONValue] = [:]
        for key in box.allKeys where !Self.known.contains(key.stringValue) {
            extra[key.stringValue] = try box.decode(JSONValue.self, forKey: key)
        }
        self.extra = extra
    }

    public func encode(to encoder: Encoder) throws {
        var box = encoder.container(keyedBy: AnyKey.self)
        for (key, value) in extra where !Self.known.contains(key) { try box.encode(value, forKey: AnyKey(key)) }
        try box.encode(id, forKey: AnyKey("id"))
        try box.encode(revision, forKey: AnyKey("revision"))
        try box.encode(modified, forKey: AnyKey("modified"))
        try box.encode(origin, forKey: AnyKey("origin"))
        try box.encode(created, forKey: AnyKey("created"))
        try box.encode(issuer, forKey: AnyKey("issuer"))
        try box.encode(account, forKey: AnyKey("account"))
        try box.encode(note, forKey: AnyKey("note"))
        if !websites.isEmpty { try box.encode(websites, forKey: AnyKey("websites")) }
        try box.encode(secret, forKey: AnyKey("secret"))
        try box.encode(kind, forKey: AnyKey("kind"))
        try box.encode(algorithm, forKey: AnyKey("algorithm"))
        try box.encode(digits, forKey: AnyKey("digits"))
        try box.encode(period, forKey: AnyKey("period"))
        try box.encode(counter, forKey: AnyKey("counter"))
        try box.encode(pinned, forKey: AnyKey("pinned"))
        try box.encode(position, forKey: AnyKey("position"))
        try box.encodeIfPresent(trashed, forKey: AnyKey("trashed"))
        try box.encode(purged, forKey: AnyKey("purged"))
    }
}

extension Date {
    public var milliseconds: Int64 { Int64((timeIntervalSince1970 * 1000).rounded()) }
    public init(milliseconds: Int64) { self.init(timeIntervalSince1970: Double(milliseconds) / 1000) }
}
