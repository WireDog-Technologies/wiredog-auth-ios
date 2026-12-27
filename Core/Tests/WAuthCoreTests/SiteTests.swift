import XCTest
@testable import WAuthCore

final class SiteTests: XCTestCase {
    private let directory = SiteDirectory.shared

    private func websites(_ issuer: String) -> [String] { directory.find(issuer)?.websites ?? [] }

    func testScannedCodeFillsInItsWebsite() throws {
        let entry = try OTPAuthURI.parse("otpauth://totp/Roblox:sample?secret=JBSWY3DPEHPK3PXP&issuer=Roblox")
        XCTAssertEqual(websites(entry.issuer), ["roblox.com"])
        for name in ["Microsoft", "Yahoo", "Kraken", "Fastmail", "Xbox", "EA", "Login.gov", "ID.me", "GitHub"] {
            XCTAssertFalse(websites(name).isEmpty, name)
        }
        XCTAssertTrue(Website.covers("login.live.com", websites("Microsoft")))
        XCTAssertTrue(Website.covers("login.microsoftonline.com", websites("Microsoft")))
        XCTAssertTrue(Website.covers("my.account.sony.com", websites("PlayStation")))
        XCTAssertTrue(Website.covers("id.atlassian.com", websites("Bitbucket")))
        XCTAssertTrue(Website.covers("id.atlassian.com", websites("Trello")))
    }

    /// The names and addresses the first version knew must keep working.
    func testEarlierSites() {
        for (address, names) in Self.earlier {
            for name in names + [address] {
                XCTAssertTrue(Website.covers(address, websites(name)), "\(name): \(address)")
            }
        }
    }

    func testListIsSound() {
        XCTAssertGreaterThan(directory.sites.count, 1200)
        for site in directory.sites {
            XCTAssertFalse(site.websites.isEmpty, site.name)
            XCTAssertEqual(Website.clean(site.websites), site.websites, site.name)
            XCTAssertNotNil(directory.find(site.name), "two sites answer to \(site.name)")
        }
    }

    func testPeoplesOwnPagesAreNotTheSite() {
        for (issuer, page) in [("Tumblr", "stranger.tumblr.com"), ("WordPress", "stranger.wordpress.com"),
                               ("Square", "stranger.square.site")] {
            XCTAssertFalse(Website.covers(page, websites(issuer)), page)
        }
        XCTAssertTrue(Website.covers("www.tumblr.com", websites("Tumblr")))
        XCTAssertTrue(Website.covers("tumblr.com", websites("Tumblr")))
    }

    /// The biggest sites in the United States that offer codes, written the ways their QR codes might write them.
    func testBiggestSites() {
        let expected: [(String, [String])] = [
            ("google.com", ["Google", "GOOGLE", "Gmail"]), ("microsoft.com", ["Microsoft"]),
            ("amazon.com", ["Amazon", "Amazon.com"]), ("apple.com", ["Apple"]), ("facebook.com", ["Facebook", "face book"]),
            ("instagram.com", ["Instagram"]), ("x.com", ["X", "Twitter", "X (Twitter)"]),
            ("linkedin.com", ["LinkedIn", "Linked In"]), ("reddit.com", ["Reddit"]), ("discord.com", ["Discord"]),
            ("snapchat.com", ["Snapchat"]), ("tiktok.com", ["TikTok", "Tik Tok"]), ("yahoo.com", ["Yahoo", "Yahoo!"]),
            ("aol.com", ["AOL"]), ("outlook.com", ["Outlook", "Outlook.com", "Hotmail"]),
            ("github.com", ["GitHub", "Git Hub"]), ("gitlab.com", ["GitLab", "gitlab.com"]),
            ("bitbucket.org", ["Bitbucket"]), ("atlassian.com", ["Atlassian", "Atlassian Cloud"]),
            ("trello.com", ["Trello"]), ("slack.com", ["Slack"]), ("zoom.us", ["Zoom", "zoom.us"]),
            ("dropbox.com", ["Dropbox"]), ("paypal.com", ["PayPal", "Pay Pal"]), ("cash.app", ["Cash App", "CashApp"]),
            ("coinbase.com", ["Coinbase"]), ("kraken.com", ["Kraken", "Kraken.com"]), ("binance.us", ["Binance.US"]),
            ("robinhood.com", ["Robinhood"]), ("fidelity.com", ["Fidelity", "Fidelity Investments"]),
            ("stripe.com", ["Stripe"]), ("squareup.com", ["Square"]), ("shopify.com", ["Shopify"]),
            ("ebay.com", ["eBay"]), ("etsy.com", ["Etsy"]), ("bestbuy.com", ["Best Buy", "BestBuy"]),
            ("uber.com", ["Uber"]), ("steampowered.com", ["Steam"]), ("epicgames.com", ["Epic Games", "EpicGames"]),
            ("roblox.com", ["Roblox"]), ("xbox.com", ["Xbox", "Xbox Live"]),
            ("playstation.com", ["PlayStation", "PlayStation Network", "Sony"]),
            ("nintendo.com", ["Nintendo", "Nintendo Account"]), ("ea.com", ["EA", "Electronic Arts"]),
            ("ubisoft.com", ["Ubisoft"]), ("twitch.tv", ["Twitch"]), ("salesforce.com", ["Salesforce"]),
            ("adobe.com", ["Adobe"]), ("wordpress.com", ["WordPress", "WordPress.com"]), ("godaddy.com", ["GoDaddy"]),
            ("cloudflare.com", ["Cloudflare"]), ("aws.amazon.com", ["AWS", "Amazon Web Services"]),
            ("login.gov", ["Login.gov", "LOGIN.GOV"]), ("id.me", ["ID.me"]),
        ]
        for (address, names) in expected {
            for name in names { XCTAssertEqual(websites(name).first, address, name) }
        }
    }

    func testLookAlikesDoNotMatch() {
        for name in ["Applebee's", "Apple Bank", "Pineapple", "Googol", "Google Fan Club", "Amazonia", "Micro",
                     "Microsoft Rewards Club", "PayPa1", "\u{410}pple", "Git", "GitHub Enterprise", "Steamboat",
                     "Ubereats Driver", "Chase Field", "EA Credit Union", "Discovery", "Robloxx", "My Yahoo",
                     "Face", "", "  ", "!!!"] {
            XCTAssertNil(directory.find(name), name)
        }
        // An address is taken as written, never read as a name with the dot removed.
        for address in ["pay.pal", "git.hub", "face.book"] { XCTAssertNil(directory.find(address), address) }
    }

    func testANameForTwoSitesMatchesNeither() {
        let two = SiteDirectory(data: Data(#"""
        {"exactOnly":[],"sites":[{"name":"Acme Bank","websites":["acme.test"]},
        {"name":"AcmeBank","websites":["acmebank.test"]},{"name":"Other","names":["Acme"],"websites":["other.test"]},
        {"name":"Acme","websites":["acme.example"]}]}
        """#.utf8))
        XCTAssertNil(two.find("Acme Bank"))
        XCTAssertNil(two.find("acme"))
        XCTAssertEqual(two.find("acme.test")?.name, "Acme Bank")
    }

    func testLogoByWebsiteThenName() {
        func logo(_ websites: [String], _ name: String) -> String? { directory.logo(websites: websites, name: name)?.slug }
        XCTAssertEqual(logo(["github.com"], "Work"), "github", "renaming keeps the logo")
        XCTAssertEqual(logo(["accounts.google.com"], "Mine"), "google")
        XCTAssertEqual(logo(["example.com", "dropbox.com"], "Mine"), "dropbox")
        XCTAssertEqual(logo([], "GitHub"), "github")
        XCTAssertEqual(logo(["example.com"], "GitHub"), "github")
        XCTAssertNil(logo(["example.com"], "Mine"))
        XCTAssertNil(logo(["stranger.tumblr.com"], "Mine"))
        XCTAssertNil(logo([], "Microsoft"))
    }

    /// Logos the first version had. The ones Simple Icons has since removed are not here.
    func testEarlierLogosRemain() {
        for name in [
            "github", "google", "reddit", "discord", "apple", "facebook", "instagram", "x", "dropbox", "paypal",
            "coinbase", "binance", "cloudflare", "gitlab", "bitbucket", "atlassian", "zoom", "twitch", "steam",
            "epic games", "playstation", "ubisoft", "snapchat", "tiktok", "pinterest", "tumblr", "mastodon",
            "proton", "proton vpn", "bitwarden", "1password", "lastpass", "nextcloud", "digitalocean", "vultr",
            "vercel", "netlify", "render", "npm", "docker", "namecheap", "godaddy", "wordpress", "shopify",
            "stripe", "ebay", "etsy", "uber", "airbnb", "robinhood", "okta", "hubspot", "figma", "notion",
            "asana", "trello", "kickstarter", "patreon", "anthropic",
        ] {
            XCTAssertNotNil(directory.find(name)?.icon, name)
        }
    }

    /// Every logo is in the asset catalog and stands out from the color behind it.
    func testLogosAreThereAndReadable() throws {
        let catalog = URL(fileURLWithPath: #filePath).appendingPathComponent("../../../../Shared/Resources/Brands.xcassets")
            .standardized
        func light(_ color: UInt32) -> Double {
            let parts = [16, 8, 0].map { Double((color >> $0) & 0xFF) / 255 }
                .map { $0 <= 0.03928 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
            return 0.2126 * parts[0] + 0.7152 * parts[1] + 0.0722 * parts[2]
        }
        let logos = directory.sites.compactMap(\.icon)
        XCTAssertGreaterThan(logos.count, 300)
        for logo in logos {
            let file = catalog.appendingPathComponent("brand-\(logo.slug).imageset/\(logo.slug).svg")
            XCTAssertTrue(FileManager.default.fileExists(atPath: file.path), logo.slug)
            let back = light(try XCTUnwrap(UInt32(logo.color, radix: 16))), front = light(logo.ink ? 0x0B1017 : 0xFFFFFF)
            XCTAssertGreaterThan((max(back, front) + 0.05) / (min(back, front) + 0.05), 4, logo.slug)
        }
    }

    private static let earlier: [(String, [String])] = [
        ("github.com", ["github"]),
        ("google.com", ["google", "gmail"]),
        ("amazon.com", ["amazon", "amazon web services", "aws"]),
        ("reddit.com", ["reddit"]),
        ("discord.com", ["discord"]),
        ("apple.com", ["apple"]),
        ("facebook.com", ["facebook", "meta"]),
        ("instagram.com", ["instagram"]),
        ("x.com", ["x", "twitter"]),
        ("linkedin.com", ["linkedin"]),
        ("dropbox.com", ["dropbox"]),
        ("paypal.com", ["paypal"]),
        ("coinbase.com", ["coinbase"]),
        ("binance.com", ["binance"]),
        ("cloudflare.com", ["cloudflare"]),
        ("gitlab.com", ["gitlab"]),
        ("bitbucket.org", ["bitbucket"]),
        ("atlassian.com", ["atlassian"]),
        ("slack.com", ["slack"]),
        ("zoom.us", ["zoom"]),
        ("twitch.tv", ["twitch"]),
        ("steampowered.com", ["steam"]),
        ("epicgames.com", ["epic games"]),
        ("nintendo.com", ["nintendo"]),
        ("playstation.com", ["playstation", "sony"]),
        ("ubisoft.com", ["ubisoft"]),
        ("snapchat.com", ["snapchat"]),
        ("tiktok.com", ["tiktok"]),
        ("pinterest.com", ["pinterest"]),
        ("tumblr.com", ["tumblr"]),
        ("mastodon.social", ["mastodon"]),
        ("proton.me", ["proton", "protonmail"]),
        ("protonvpn.com", ["proton vpn"]),
        ("tuta.com", ["tutanota", "tuta"]),
        ("bitwarden.com", ["bitwarden"]),
        ("1password.com", ["1password"]),
        ("lastpass.com", ["lastpass"]),
        ("nextcloud.com", ["nextcloud"]),
        ("digitalocean.com", ["digitalocean"]),
        ("vultr.com", ["vultr"]),
        ("heroku.com", ["heroku"]),
        ("vercel.com", ["vercel"]),
        ("netlify.com", ["netlify"]),
        ("render.com", ["render"]),
        ("npmjs.com", ["npm"]),
        ("docker.com", ["docker"]),
        ("namecheap.com", ["namecheap"]),
        ("godaddy.com", ["godaddy"]),
        ("wordpress.com", ["wordpress"]),
        ("shopify.com", ["shopify"]),
        ("stripe.com", ["stripe"]),
        ("ebay.com", ["ebay"]),
        ("etsy.com", ["etsy"]),
        ("uber.com", ["uber"]),
        ("airbnb.com", ["airbnb"]),
        ("robinhood.com", ["robinhood"]),
        ("okta.com", ["okta"]),
        ("salesforce.com", ["salesforce"]),
        ("hubspot.com", ["hubspot"]),
        ("figma.com", ["figma"]),
        ("notion.so", ["notion"]),
        ("asana.com", ["asana"]),
        ("trello.com", ["trello"]),
        ("kickstarter.com", ["kickstarter"]),
        ("patreon.com", ["patreon"]),
        ("openai.com", ["openai", "chatgpt"]),
        ("anthropic.com", ["anthropic", "claude"]),
    ]
}
