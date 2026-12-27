#if DEMO_DATA
import SwiftUI
import WAuthCore

/// Demo mode, for trying the app with sample codes and for App Store screenshots.
///
/// Turned on by the launch argument `-screen <name>`, one of `Demo.Screen`. It keeps its own list, keys and settings,
/// so it never reads or changes real codes. Everything here is made up.
@MainActor
enum Demo {
    enum Screen: String {
        case welcome, codes, add, edit, settings, backup, applock
    }

    nonisolated static var screen: Screen? {
        UserDefaults.standard.string(forKey: "screen").flatMap(Screen.init)
    }

    nonisolated static let defaultsSuite = "demo"

    private static let editID = UUID()

    /// A model over a fresh demo list. The list is written before the model opens it, so nothing is backed up.
    static func makeModel(_ screen: Screen) -> AppModel {
        let keys = MemoryKeyStore()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("demo")
        try? FileManager.default.removeItem(at: directory)
        UserDefaults.standard.removePersistentDomain(forName: defaultsSuite)
        let store = VaultStore(directory: directory, keys: keys)
        if screen != .welcome {
            try? store.load()
            try? store.save(entries)
            let defaults = AppGroup.defaults
            defaults.set(true, forKey: SettingsKey.onboarded)
            defaults.set(true, forKey: SettingsKey.autoFillOffered)
            // A backup in iCloud Drive, made a few minutes before the status bar time used for screenshots.
            defaults.set(true, forKey: "backupOn")
            defaults.set(Calendar.current.date(bySettingHour: 12, minute: 23, second: 0, of: Date()), forKey: "backupLast")
            defaults.set(BackupPlace.iCloud.rawValue, forKey: "backupPlace")
        }
        return AppModel(store: store, keys: keys)
    }

    /// Goes to the screen, once the root view is up.
    static func open(_ screen: Screen, model: AppModel, router: Router) {
        switch screen {
        case .welcome, .codes: break
        case .add: router.flow = .add(typing: false)
        case .edit: router.flow = .edit(editID)
        case .settings:
            // Set after launch, so the demo doesn't open locked.
            model.appLock = true
            router.openSettings()
            // Two columns show Backup on the right by default, which is its own screenshot.
            if UIDevice.current.userInterfaceIdiom == .pad { router.path = [.trash] }
        case .backup:
            model.appLock = true
            router.openSettings()
            router.path = [.backup]
        case .applock:
            model.appLock = true
            router.openSettings()
            router.path = [.appLock]
        }
    }

    private static var entries: [Entry] {
        var position = 0.0
        func entry(_ issuer: String, _ account: String, id: UUID = UUID(), pinned: Bool = false,
                   trashedDaysAgo: Int? = nil) -> Entry {
            position += 1
            // Made-up secrets, built from the name.
            let secret = Data("demo secret \(issuer) \(account)".utf8.prefix(20))
            var entry = Entry(id: id, issuer: issuer, account: account, secret: secret, pinned: pinned, position: position)
            if let days = trashedDaysAgo {
                entry.trashed = Date().addingTimeInterval(-Double(days) * 86_400).milliseconds
            }
            return entry
        }
        return [
            entry("Google", "alex.rivera@example.com", id: editID, pinned: true),
            entry("GitHub", "alexrivera", pinned: true),
            entry("PayPal", "alex.rivera@example.com"),
            entry("Dropbox", "alex.rivera@example.com"),
            entry("Discord", "alexr"),
            entry("Reddit", "quiet_maple"),
            entry("Cloudflare", "alex@example.org"),
            entry("Coinbase", "alex.rivera@example.com"),
            entry("Instagram", "alex.takes.photos"),
            entry("Twitch", "alexplays", trashedDaysAgo: 3),
            entry("Steam", "alexr_games", trashedDaysAgo: 12),
        ]
    }
}

/// Stands in for the camera, which the Simulator doesn't have: a made-up website showing a QR code.
struct DemoCamera: View {
    let instruction: LocalizedStringKey

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(white: 0.34), Color(white: 0.18)], startPoint: .top, endPoint: .bottom)
            VStack(spacing: 24) {
                ZStack {
                    QRCard(text: "otpauth://totp/Example:alex?secret=JBSWY3DPEHPK3PXP&issuer=Example", side: 200)
                    CornerMarks().frame(width: 240, height: 240)
                }
                Text(instruction)
                    .wdFont(17)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
                    .shadow(radius: 4)
            }
        }
    }
}
#endif
