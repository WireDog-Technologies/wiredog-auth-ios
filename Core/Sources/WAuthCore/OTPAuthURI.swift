import Foundation

/// `otpauth://` links, the form a website's QR code and most apps' exports use.
public enum OTPAuthURI {
    public enum Problem: Error, Equatable {
        case notACode
        case badKey
        case unsupported
    }

    public static let maxLength = 4096

    public static func parse(_ text: String, now: Date = Date()) throws -> Entry {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count <= maxLength,
              let components = URLComponents(string: trimmed) ?? URLComponents(string: encodeSpaces(trimmed)),
              components.scheme?.lowercased() == "otpauth", let host = components.host else { throw Problem.notACode }
        guard let kind = OTPKind(rawValue: host.lowercased()) else { throw Problem.unsupported }
        var query: [String: String] = [:]
        for item in components.queryItems ?? [] { query[item.name.lowercased()] = item.value ?? "" }

        guard case .success(let secret) = Base32.decode(query["secret"] ?? "") else { throw Problem.badKey }

        var label = components.path
        if label.hasPrefix("/") { label.removeFirst() }
        var issuer = "", account = label
        if let colon = label.firstIndex(of: ":") {
            issuer = String(label[..<colon])
            account = String(label[label.index(after: colon)...])
        }
        if let named = query["issuer"], !named.isEmpty { issuer = named }

        var algorithm = OTPAlgorithm.sha1
        if let name = query["algorithm"], !name.isEmpty {
            guard let found = OTPAlgorithm(rawValue: name.uppercased().replacingOccurrences(of: "-", with: "")) else {
                throw Problem.unsupported
            }
            algorithm = found
        }
        let digits = query["digits"].flatMap { Int($0) } ?? 6
        let period = query["period"].flatMap { Int($0) } ?? 30
        guard OTP.digitRange.contains(digits), OTP.periodRange.contains(period) else { throw Problem.unsupported }

        let counter = query["counter"].flatMap { UInt64($0) } ?? 0
        // The largest counter has no next code.
        guard kind != .hotp || counter < .max else { throw Problem.unsupported }

        return Entry(issuer: clip(issuer), account: clip(account), secret: secret, kind: kind, algorithm: algorithm,
                     digits: digits, period: period, counter: counter, now: now)
    }

    /// Names are limited so a hostile file can't make enormous ones.
    static func clip(_ text: String) -> String {
        String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
    }

    private static func encodeSpaces(_ text: String) -> String { text.replacingOccurrences(of: " ", with: "%20") }

    public static func string(for entry: Entry) -> String {
        var components = URLComponents()
        components.scheme = "otpauth"
        components.host = entry.kind
        components.path = "/" + (entry.issuer.isEmpty ? entry.account : "\(entry.issuer):\(entry.account)")
        var items = [URLQueryItem(name: "secret", value: Base32.encode(entry.secret))]
        if !entry.issuer.isEmpty { items.append(URLQueryItem(name: "issuer", value: entry.issuer)) }
        items.append(URLQueryItem(name: "algorithm", value: entry.algorithm))
        items.append(URLQueryItem(name: "digits", value: String(entry.digits)))
        if entry.kind == OTPKind.hotp.rawValue {
            items.append(URLQueryItem(name: "counter", value: String(entry.counter)))
        } else {
            items.append(URLQueryItem(name: "period", value: String(entry.period)))
        }
        components.queryItems = items
        return components.string ?? ""
    }
}
