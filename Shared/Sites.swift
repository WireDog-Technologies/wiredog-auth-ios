import WAuthCore

extension Entry {
    /// What the app can tell without being told: a site in the built-in list, or a name that is itself an address.
    var automaticWebsites: [String] {
        SiteDirectory.shared.find(issuer)?.websites ?? [Website.normalize(issuer)].compactMap { $0 }
    }

    /// The sites AutoFill suggests this code for.
    var autoFillSites: [String] { Website.offered(websites, automatic: automaticWebsites) }
}
