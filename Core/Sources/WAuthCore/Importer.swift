import Foundation

/// Reads other apps' export files and plain `otpauth` text. Files are treated as hostile.
public enum Importer {
    public enum Reason: Equatable, Sendable {
        case badKey
        case unsupported
        case notACode
    }

    public enum Item: Sendable {
        case entry(Entry)
        case failed(name: String, reason: Reason)
    }

    public enum Problem: Error, Equatable {
        /// The other app protected the file with a password. It has to be exported without one.
        case encrypted
        case nothingFound
        case tooBig
    }

    public static let maxBytes = 5_000_000
    public static let maxItems = 2000

    public static func read(_ data: Data, now: Date = Date()) throws -> [Item] {
        guard data.count <= maxBytes else { throw Problem.tooBig }
        var items: [Item] = []
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            items = try read(json: json, now: now)
        } else if let text = String(data: data, encoding: .utf8) {
            if text.hasPrefix("folder,") || text.hasPrefix("name,") || text.contains("login_totp") {
                items = csv(text, now: now)
            } else {
                items = lines(text, now: now)
            }
        }
        guard !items.isEmpty else { throw Problem.nothingFound }
        guard items.count <= maxItems else { throw Problem.tooBig }
        return items
    }

    /// One `otpauth` link per line, or Google's transfer link. Other lines are ignored.
    public static func lines(_ text: String, now: Date = Date()) -> [Item] {
        var items: [Item] = []
        for line in text.split(whereSeparator: \.isNewline) {
            let line = line.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("otpauth-migration://") {
                items += GoogleMigration.parse(line, now: now)?.items ?? [.failed(name: "", reason: .notACode)]
            } else if line.hasPrefix("otpauth://") || line.hasPrefix("steam://") {
                items.append(link(line, name: "", now: now))
            }
            if items.count > maxItems { break }
        }
        return items
    }

    private static func link(_ text: String, name: String, now: Date) -> Item {
        do { return .entry(try OTPAuthURI.parse(text, now: now)) }
        catch {
            var label = name
            if label.isEmpty, let components = URLComponents(string: text) {
                label = String(components.path.dropFirst())
            }
            switch error as? OTPAuthURI.Problem {
            case .badKey: return .failed(name: label, reason: .badKey)
            case .unsupported: return .failed(name: label, reason: .unsupported)
            default: return .failed(name: label, reason: text.hasPrefix("steam://") ? .unsupported : .notACode)
            }
        }
    }

    private static func made(issuer: String, account: String, key: String, kind: String, algorithm: String,
                             digits: Int?, period: Int?, counter: Int?, note: String, now: Date) -> Item {
        let name = issuer.isEmpty ? account : issuer
        guard case .success(let secret) = Base32.decode(key) else { return .failed(name: name, reason: .badKey) }
        guard let kind = OTPKind(rawValue: kind.isEmpty ? "totp" : kind.lowercased()),
              let algorithm = OTPAlgorithm(rawValue: algorithm.isEmpty ? "SHA1" : algorithm.uppercased()),
              OTP.digitRange.contains(digits ?? 6), OTP.periodRange.contains(period ?? 30) else {
            return .failed(name: name, reason: .unsupported)
        }
        return .entry(Entry(issuer: OTPAuthURI.clip(issuer), account: OTPAuthURI.clip(account),
                            note: String(note.prefix(1000)), secret: secret, kind: kind, algorithm: algorithm,
                            digits: digits ?? 6, period: period ?? 30, counter: UInt64(max(0, counter ?? 0)), now: now))
    }

    private static func read(json: [String: Any], now: Date) throws -> [Item] {
        // 2FAS
        if json["servicesEncrypted"] != nil, (json["services"] as? [Any])?.isEmpty != false { throw Problem.encrypted }
        if let services = json["services"] as? [[String: Any]] {
            return services.prefix(maxItems + 1).map { service in
                let otp = service["otp"] as? [String: Any] ?? [:]
                let name = service["name"] as? String ?? ""
                return made(issuer: otp["issuer"] as? String ?? name,
                            account: otp["account"] as? String ?? otp["label"] as? String ?? "",
                            key: service["secret"] as? String ?? "", kind: otp["tokenType"] as? String ?? "",
                            algorithm: otp["algorithm"] as? String ?? "", digits: otp["digits"] as? Int,
                            period: otp["period"] as? Int, counter: otp["counter"] as? Int, note: "", now: now)
            }
        }
        // Aegis: the database is an object when unprotected and a string when encrypted.
        if json["header"] != nil, json["db"] is String { throw Problem.encrypted }
        if let db = json["db"] as? [String: Any], let entries = db["entries"] as? [[String: Any]] {
            return entries.prefix(maxItems + 1).map { entry in
                let info = entry["info"] as? [String: Any] ?? [:]
                return made(issuer: entry["issuer"] as? String ?? "", account: entry["name"] as? String ?? "",
                            key: info["secret"] as? String ?? "", kind: entry["type"] as? String ?? "",
                            algorithm: info["algo"] as? String ?? "", digits: info["digits"] as? Int,
                            period: info["period"] as? Int, counter: info["counter"] as? Int,
                            note: entry["note"] as? String ?? "", now: now)
            }
        }
        // Bitwarden
        if json["encrypted"] as? Bool == true { throw Problem.encrypted }
        if let list = json["items"] as? [[String: Any]] {
            return list.prefix(maxItems + 1).compactMap { item in
                let login = item["login"] as? [String: Any] ?? [:]
                guard let totp = login["totp"] as? String, !totp.isEmpty else { return nil }
                return bitwarden(totp: totp, name: item["name"] as? String ?? "",
                                 account: login["username"] as? String ?? "",
                                 note: item["notes"] as? String ?? "", now: now)
            }
        }
        // Proton, and anything else that keeps otpauth links inside its JSON.
        var found: [Item] = []
        func walk(_ value: Any, depth: Int) {
            guard depth < 12, found.count <= maxItems else { return }
            if let text = value as? String, text.hasPrefix("otpauth://") || text.hasPrefix("steam://") {
                found.append(link(text, name: "", now: now))
            } else if let array = value as? [Any] {
                array.forEach { walk($0, depth: depth + 1) }
            } else if let object = value as? [String: Any] {
                object.keys.sorted().forEach { walk(object[$0]!, depth: depth + 1) }
            }
        }
        walk(json, depth: 0)
        return found
    }

    private static func bitwarden(totp: String, name: String, account: String, note: String, now: Date) -> Item {
        if totp.hasPrefix("otpauth://") || totp.hasPrefix("steam://") {
            var item = link(totp, name: name, now: now)
            if case .entry(var entry) = item {
                if entry.issuer.isEmpty { entry.issuer = name }
                if entry.account.isEmpty { entry.account = account }
                item = .entry(entry)
            }
            return item
        }
        return made(issuer: name, account: account, key: totp, kind: "totp", algorithm: "", digits: nil, period: nil,
                    counter: nil, note: note, now: now)
    }

    private static func csv(_ text: String, now: Date) -> [Item] {
        var rows: [[String]] = [[]]
        var field = "", quoted = false
        var iterator = text.makeIterator()
        var pending: Character? = nil
        while let c = pending ?? iterator.next() {
            pending = nil
            if quoted {
                if c == "\"" {
                    let next = iterator.next()
                    if next == "\"" { field.append("\"") } else { quoted = false; pending = next }
                } else { field.append(c) }
            } else if c == "\"" { quoted = true }
            else if c == "," { rows[rows.count - 1].append(field); field = "" }
            else if c.isNewline { rows[rows.count - 1].append(field); field = ""; rows.append([]) }
            else { field.append(c) }
        }
        rows[rows.count - 1].append(field)
        guard let header = rows.first, let totpColumn = header.firstIndex(of: "login_totp") else { return [] }
        let nameColumn = header.firstIndex(of: "name")
        let userColumn = header.firstIndex(of: "login_username")
        return rows.dropFirst().prefix(maxItems + 1).compactMap { row in
            func cell(_ i: Int?) -> String { i.flatMap { $0 < row.count ? row[$0] : nil } ?? "" }
            let totp = cell(totpColumn)
            return totp.isEmpty ? nil : bitwarden(totp: totp, name: cell(nameColumn), account: cell(userColumn),
                                                  note: "", now: now)
        }
    }

    /// The plain export: one link per line, which other apps can read.
    public static func plainExport(_ records: [Entry]) -> Data {
        Data(records.filter(\.isLive).sorted(by: Merge.order).map { OTPAuthURI.string(for: $0) + "\n" }.joined().utf8)
    }
}
