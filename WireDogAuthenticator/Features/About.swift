import SwiftUI

/// Every outside link the app has. They open in the browser or the App Store: the app itself makes no requests.
enum Links {
    /// This app's App Store ID. While it is nil, Settings hides the rows for rating and inviting.
    private static let appStoreID: String? = nil
    /// What an invitation shares. Nothing about the person is in it.
    static let invite = appStoreID.flatMap { URL(string: "https://apps.apple.com/app/id\($0)") }
    static let review = appStoreID.flatMap { URL(string: "https://apps.apple.com/app/id\($0)?action=write-review") }
    static let vpn = URL(string: "https://apps.apple.com/us/app/wiredog-vpn/id6761786202")!
    /// Opens once Messenger is on the App Store.
    static let messenger = URL(string: "https://apps.apple.com/us/app/wiredog-private-messenger/id6844184540")!
    static let source = URL(string: "https://github.com/WireDog-Technologies/wiredog-auth-ios")!
    static let privacy = URL(string: "https://www.wiredogvpn.com/legal/authenticator/privacy")!
    static let terms = URL(string: "https://www.wiredogvpn.com/legal/authenticator/terms")!
}

/// The only place other products appear.
struct MoreScreen: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 0) {
            PageBar(title: "More from WireDog")
            ScrollView {
                VStack(spacing: 12) {
                    product("LogoDog", "WireDog VPN", "Private browsing on every network", Links.vpn, "Open App Store")
                    product("LogoMessenger", "Private Messenger", "No phone number. No spam. No one watching.",
                            Links.messenger, "Open App Store")
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
            }
        }
    }

    private func product(_ image: String, _ name: LocalizedStringKey, _ line: LocalizedStringKey, _ url: URL,
                         _ button: LocalizedStringKey) -> some View {
        VStack(spacing: 14) {
            HStack(spacing: 12) {
                Image(image).resizable().scaledToFit().frame(width: 44, height: 44).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).wdFont(19, .bold)
                    Text(line).wdFont(13).foregroundStyle(WD.text2)
                }
                Spacer(minLength: 0)
            }
            Button(button) { openURL(url) }.buttonStyle(.wdSecondary)
        }
        .padding(14)
        .background(WD.card, in: RoundedRectangle(cornerRadius: 12))
    }
}

struct AboutScreen: View {
    @Environment(Router.self) private var router
    @Environment(\.openURL) private var openURL

    private var version: String {
        let info = Bundle.main.infoDictionary
        let number = info?["CFBundleShortVersionString"] as? String ?? ""
        let build = info?["CFBundleVersion"] as? String ?? ""
        return "\(number) (\(build))"
    }

    var body: some View {
        VStack(spacing: 0) {
            PageBar(title: "About")
            ScrollView {
                VStack(spacing: 8) {
                    Image("LogoDog").resizable().scaledToFit().frame(height: 80).accessibilityHidden(true)
                    Text("WireDog Authenticator").wdFont(22, .bold)
                    Text("Version \(version)").wdFont(14).foregroundStyle(WD.text2)
                }
                .padding(.vertical, 16)
                ListGroup {
                    Row(title: "Open source", accessory: .arrowUpRight) { openURL(Links.source) }
                    Row(title: "Licenses") { router.open(.licenses) }
                    Row(title: "Privacy policy", accessory: .arrowUpRight) { openURL(Links.privacy) }
                    Row(title: "Terms", accessory: .arrowUpRight) { openURL(Links.terms) }
                }
                Footnote(text: "Made by WireDog Technologies", centered: true)
            }
        }
    }
}

struct License: Hashable {
    let name: String
    let kind: String
    let file: String
    let page: String

    static let all = [
        License(name: "Iosevka", kind: "SIL Open Font License 1.1", file: "license-iosevka",
                page: "https://github.com/be5invis/Iosevka"),
        License(name: "libsodium", kind: "ISC License", file: "license-libsodium",
                page: "https://github.com/jedisct1/libsodium"),
        License(name: "swift-sodium", kind: "ISC License", file: "license-swift-sodium",
                page: "https://github.com/jedisct1/swift-sodium"),
        License(name: "Simple Icons", kind: "CC0 1.0", file: "license-simple-icons",
                page: "https://github.com/simple-icons/simple-icons"),
        License(name: "2FA Directory", kind: "MIT License", file: "license-2fa-directory",
                page: "https://github.com/2factorauth/twofactorauth"),
        License(name: "BIP-39 word list", kind: "MIT License", file: "license-bip39",
                page: "https://github.com/bitcoin/bips/blob/master/bip-0039.mediawiki"),
    ]
}

struct LicensesScreen: View {
    @Environment(Router.self) private var router

    var body: some View {
        VStack(spacing: 0) {
            PageBar(title: "Licenses", back: "About")
            ScrollView {
                Footnote(text: "WireDog Authenticator is built with these open source projects.")
                ListGroup {
                    ForEach(License.all, id: \.self) { license in
                        Row(title: "\(license.name)", subtitle: "\(license.kind)") { router.open(.license(license)) }
                    }
                }
            }
        }
    }
}

struct LicenseScreen: View {
    let license: License
    @Environment(\.openURL) private var openURL

    private var text: String {
        Bundle.main.url(forResource: license.file, withExtension: "txt")
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? license.kind
    }

    var body: some View {
        VStack(spacing: 0) {
            PageBar(title: "\(license.name)", back: "Licenses")
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(verbatim: license.kind).wdFont(14).foregroundStyle(WD.text2)
                    Text(verbatim: text).wdFont(13).foregroundStyle(WD.textSoft).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .background(WD.card, in: RoundedRectangle(cornerRadius: 12))
                    Button {
                        if let url = URL(string: license.page) { openURL(url) }
                    } label: {
                        IconLabel(title: "Open project page", icon: .arrowUpRight)
                    }
                    .buttonStyle(.wdTonal)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
        }
    }
}
