import Foundation
import WAuthCore

/// The folder and settings the app and AutoFill share. Named for both from the first release, so widgets and a
/// watch can be added later without moving anything.
enum AppGroup {
    static let id = "group.com.wiredog.authenticator"

    /// Falls back to the app's own folder where there is no group (previews, unsigned Simulator builds).
    static var directory: URL {
        if let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id) {
            return container.appendingPathComponent("Library/Application Support")
        }
        return URL.applicationSupportDirectory
    }

    static var defaults: UserDefaults {
        #if DEMO_DATA
        // Demo mode (`-screen <name>`) keeps its settings apart from real ones.
        if UserDefaults.standard.string(forKey: "screen") != nil {
            return UserDefaults(suiteName: "demo") ?? .standard
        }
        #endif
        return UserDefaults(suiteName: id) ?? .standard
    }

    /// Set before anything is erased and cleared last, so an interrupted erase is finished at the next launch. Until
    /// then neither the app nor AutoFill opens the list.
    static var isErasing: Bool { defaults.bool(forKey: SettingsKey.erasing) }

    static func makeStore() -> VaultStore { VaultStore(directory: directory, keys: KeychainStore()) }
}

/// Settings both targets read.
enum SettingsKey {
    static let onboarded = "onboarded"
    static let appLock = "appLock"
    static let lockDelay = "lockDelay"
    static let hideCodes = "hideCodes"
    static let hideInSwitcher = "hideInSwitcher"
    static let noticeHiddenUntil = "noticeHiddenUntil"
    static let autoFillOfferDue = "autoFillOfferDue"
    static let autoFillOffered = "autoFillOffered"
    static let erasing = "erasing"
}
