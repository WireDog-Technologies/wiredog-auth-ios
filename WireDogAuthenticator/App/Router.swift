import Observation
import SwiftUI
import WAuthCore

/// Pages inside Settings. On an iPad or a Mac they open on the right.
enum Page: Hashable {
    case backup, appLock, lockDelay, trash
    case imports, importSteps(SourceApp), export, exportEncrypted
    case help, article(HelpTopic), more, about, licenses, license(License)
}

/// Full-screen tasks, reachable from more than one place.
enum Flow: Identifiable {
    case add(typing: Bool)
    case edit(UUID)
    case reveal(UUID, qr: Bool)
    case backupSetup
    case changePassword
    case moveSend
    case moveReceive
    case restore
    case importCodes
    case help
    case autoFillOffer
    case erase

    var id: String { String(describing: self) }
}

@MainActor @Observable
final class Router {
    var settingsOpen = false
    var path: [Page] = []
    var flow: Flow?
    var selected: UUID?
    var deleting: UUID?
    /// Just moved to Trash, so it can be undone.
    var trashed: UUID?

    /// App lock is on screen. Everything under it is turned off, not just covered.
    var locked = false
    /// The person has unlocked for a protected task and hasn't left the app since.
    private var unlocked = false

    /// A fresh unlock, always asked for.
    func unlock(_ reason: String) async -> Bool {
        let passed = await DeviceAuth.ask(reason)
        if passed { unlocked = true }
        return passed
    }

    /// Before a protected task finishes: asks again only if the person left the app since unlocking.
    func stillUnlocked(_ reason: String) async -> Bool {
        if unlocked { return true }
        return await unlock(reason)
    }

    func leftApp() { unlocked = false }

    /// Backup setup writes every code under a new password, so it is an export.
    func openBackupSetup(hasSecrets: Bool) {
        Task {
            if hasSecrets { guard await unlock(String(localized: "Set up backup")) else { return } }
            flow = .backupSetup
        }
    }

    func openSettings() {
        path = []
        settingsOpen = true
    }

    func closeSettings() {
        settingsOpen = false
        path = []
    }

    /// Back to the start, with nothing open.
    func reset() {
        flow = nil
        closeSettings()
        selected = nil
        deleting = nil
        trashed = nil
    }

    func open(_ page: Page) { path.append(page) }

    func back() { if !path.isEmpty { path.removeLast() } }

    /// A setup key or QR code is only shown after a fresh unlock.
    func reveal(_ id: UUID, qr: Bool) {
        Task {
            if await unlock(String(localized: "Show this code's secret")) { flow = .reveal(id, qr: qr) }
        }
    }

    /// Export needs a fresh unlock first.
    func openExport(encrypted: Bool = false) {
        Task {
            if await unlock(String(localized: "Export your codes")) {
                settingsOpen = true
                path = encrypted ? [.export, .exportEncrypted] : [.export]
            }
        }
    }

    func exportFromNotice() { openExport() }
}
