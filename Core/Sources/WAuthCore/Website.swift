import Foundation

/// The web addresses AutoFill suggests a code for.
public enum Website {
    /// The bare host, such as `example.com`, from what a person typed or a file holds. Nil if it isn't one.
    public static func normalize(_ text: String) -> String? {
        let typed = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        // An email address names the mail provider, not the site.
        guard !typed.isEmpty, typed.count <= 2048, !typed.contains("@"),
              var host = URLComponents(string: typed.contains("://") ? typed : "https://" + typed)?.host
        else { return nil }
        if host.hasPrefix("www."), host.dropFirst(4).contains(".") { host.removeFirst(4) }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        // Plain letters only, so a look-alike letter from another alphabet can't pass for a real site.
        let allowed = Set("abcdefghijklmnopqrstuvwxyz0123456789-")
        guard host.count <= 253, labels.count >= 2, labels.last?.contains(where: \.isLetter) == true,
              labels.allSatisfy({ !$0.isEmpty && $0.count <= 63 && $0.allSatisfy(allowed.contains)
                  && $0.first != "-" && $0.last != "-" }) else { return nil }
        return host
    }

    /// Each one as a bare host, in order, without repeats or anything that isn't an address.
    public static func clean(_ texts: [String]) -> [String] {
        var seen: Set<String> = []
        return texts.compactMap(normalize).filter { seen.insert($0).inserted }
    }

    /// The addresses to offer a code on: the ones stored, or else the ones worked out from the site's name.
    public static func offered(_ stored: [String], automatic: [String]) -> [String] {
        let chosen = clean(stored)
        return chosen.isEmpty ? automatic : chosen
    }

    /// What to store for the addresses a person typed. Nil if one of them isn't an address. Blank ones are ignored.
    public static func choice(_ typed: [String], automatic: [String]) -> [String]? {
        let filled = typed.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard filled.allSatisfy({ normalize($0) != nil }) else { return nil }
        let hosts = clean(filled)
        // What the app would work out anyway isn't stored, so it keeps following the site's name.
        return Set(hosts) == Set(automatic) ? [] : hosts
    }

    /// The first of `sites` that one of the addresses covers.
    public static func match(_ sites: [String], _ addresses: [String]) -> String? {
        sites.first { covers($0, addresses) }
    }

    /// True for one of the addresses or a subdomain of one. A look-alike such as "github.com.example" isn't, and
    /// neither is a subdomain where people publish their own pages.
    public static func covers(_ site: String, _ addresses: [String]) -> Bool {
        let site = site.lowercased(), exactOnly = SiteDirectory.shared.exactOnly
        return addresses.contains {
            site == $0 || site == "www." + $0 || (!exactOnly.contains($0) && site.hasSuffix("." + $0))
        }
    }
}
