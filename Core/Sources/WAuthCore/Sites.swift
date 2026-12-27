import Foundation

/// A site the app knows: what it is called and where it signs in.
public struct Site: Decodable, Sendable {
    public struct Logo: Decodable, Sendable {
        public let slug: String
        /// Brand color, as six hex digits.
        public let color: String
        /// Draw the logo in dark ink rather than white.
        public let ink: Bool
    }

    public let name: String
    /// Other names it goes by.
    public let names: [String]?
    /// Sign-in addresses, the main one first.
    public let websites: [String]
    public let icon: Logo?
}

/// The bundled site list, made by `scripts/make_sites.py` (it is never downloaded by the app).
public struct SiteDirectory: Sendable {
    public let sites: [Site]
    /// Addresses whose subdomains are other people's pages, so only the address itself counts.
    public let exactOnly: Set<String>
    private let byName: [String: [Int]]
    private let byAddress: [String: [Int]]

    public static let shared = SiteDirectory(
        data: Bundle.module.url(forResource: "sites", withExtension: "json").flatMap { try? Data(contentsOf: $0) })

    private struct File: Decodable {
        var exactOnly: [String]
        var sites: [Site]
    }

    init(data: Data?) {
        let file = data.flatMap { try? JSONDecoder().decode(File.self, from: $0) }
        sites = file?.sites ?? []
        exactOnly = Set(file?.exactOnly ?? [])
        var byName: [String: [Int]] = [:], byAddress: [String: [Int]] = [:]
        for (i, site) in sites.enumerated() {
            for key in Set(([site.name] + (site.names ?? [])).map(Self.key)) where !key.isEmpty {
                byName[key, default: []].append(i)
            }
            if let main = site.websites.first { byAddress[main, default: []].append(i) }
        }
        self.byName = byName
        self.byAddress = byAddress
    }

    /// The site an issuer names, by its main address or by a whole name, ignoring case, spaces and punctuation.
    /// Nil if unknown, or if it could mean two sites.
    public func find(_ issuer: String) -> Site? {
        let typed = issuer.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var found = byAddress[typed] ?? byName[Self.key(typed)] ?? []
        // An issuer that is itself an address only matches a name written the same way: "a.bc" isn't "AB C".
        if byAddress[typed] == nil, Website.normalize(typed) != nil {
            found = found.filter { ([sites[$0].name] + (sites[$0].names ?? [])).contains { $0.lowercased() == typed } }
        }
        return found.count == 1 ? sites[found[0]] : nil
    }

    /// The logo for a code: by its website first, so renaming a code keeps it, then by name.
    public func logo(websites: [String], name: String) -> Site.Logo? {
        for website in websites {
            var host = website.lowercased()
            while host.contains(".") {
                if let found = byAddress[host], found.count == 1, let icon = sites[found[0]].icon { return icon }
                host = String(host.drop { $0 != "." }.dropFirst())
                // Above this is someone's own page, not the site.
                if exactOnly.contains(host) { break }
            }
        }
        return find(name)?.icon
    }

    /// Letters and numbers only. Letters from other alphabets stay themselves, so a look-alike doesn't match.
    static func key(_ name: String) -> String {
        String(name.lowercased().filter { $0.isLetter || $0.isNumber })
    }
}
