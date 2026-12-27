import SwiftUI
import WAuthCore

struct SettingsHome: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.openURL) private var openURL

    /// "More from WireDog" is hidden for now. The screen stays, so this brings it back.
    private static let showsMore = false

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            NavBar(backTitle: "Codes", onBack: { router.closeSettings() })
            LargeTitle(title: "Settings")
            ScrollView {
                VStack(spacing: 14) {
                    ListGroup {
                        Row(icon: backupIcon.0, iconColor: backupIcon.1, title: "Backup", subtitle: backupLine,
                            selected: isOpen(.backup)) { open(.backup) }
                        Row(icon: .lock, title: "App lock", value: model.appLock ? "On" : "Off",
                            selected: isOpen(.appLock)) { open(.appLock) }
                        if AutoFillSettings.isSupported {
                            Row(icon: .autofill, title: "AutoFill", value: model.autoFillOn.map { $0 ? "On" : "Off" },
                                accessory: .arrowUpRight) { AutoFillSettings.openSystemPage() }
                        }
                        ToggleRow(title: "Hide codes until tapped", icon: .eyeOff, isOn: $model.hideCodes)
                    }
                    ListGroup {
                        Row(icon: .devices, title: "Move to a new device") {
                            router.flow = .moveSend
                        }
                        Row(icon: .download, title: "Import", selected: isOpen(.imports)) { open(.imports) }
                        Row(icon: .share, title: "Export", selected: isOpen(.export)) { router.openExport() }
                        Row(icon: .trash, title: "Trash", value: "\(model.trash.count)",
                            selected: isOpen(.trash)) { open(.trash) }
                    }
                    ListGroup {
                        Row(icon: .help, title: "Help", selected: isOpen(.help)) { open(.help) }
                        if Self.showsMore {
                            Row(icon: .shield, title: "More from WireDog", selected: isOpen(.more)) { open(.more) }
                        }
                        Row(icon: .info, title: "About", selected: isOpen(.about)) { open(.about) }
                    }
                    if let review = Links.review, let invite = Links.invite {
                        ListGroup {
                            Row(icon: .star, title: "Rate WireDog Authenticator", accessory: .arrowUpRight) { openURL(review) }
                            ShareLink(item: invite,
                                      message: Text("I use WireDog Authenticator for my 2FA codes. It's free and open source, with no account needed.")) {
                                Row(icon: .invite, title: "Invite your friends", accessory: nil)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    ListGroup {
                        Row(icon: .trash, title: "Erase this device", subtitle: "Removes all codes and settings from this app",
                            destructive: true) { router.flow = .erase }
                    }
                }
                .padding(.bottom, 24)
            }
        }
        .wdColumn()
        .background(WD.bg)
        .task { await model.refreshAutoFill() }
    }

    private func open(_ page: Page) { router.path = [page] }

    /// Only marks a row on a wide screen, where the page shows beside it.
    private func isOpen(_ page: Page) -> Bool {
        sizeClass == .regular && (router.path.first ?? .backup) == page
    }

    private var backupIcon: (Icon, Color) {
        switch model.backup.status {
        case .safe: return (.checkCircle, WD.green)
        case .onDevice, .unknown: return (.iphone, WD.yellow)
        case .failed: return (.warning, WD.redText)
        case .off: return (.warning, WD.yellow)
        }
    }

    private var backupLine: LocalizedStringKey {
        switch model.backup.status {
        case .safe(let date): return "Backed up \(Self.when(date))"
        case .onDevice(let date): return "Only on this device, \(Self.when(date))"
        case .unknown(let date): return "Backed up \(Self.when(date)), check the folder"
        case .failed: return "Last backup failed"
        case .off: return "Off"
        }
    }

    static func when(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        return formatter.string(from: date)
    }
}

struct BackupSettingsScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var turningOff = false
    @State private var working = false

    var body: some View {
        VStack(spacing: 0) {
            PageBar(title: "Backup")
            ScrollView {
                VStack(spacing: 12) {
                    ListGroup {
                        ToggleRow(title: "Back up my codes", isOn: Binding(
                            get: { model.backup.isOn },
                            set: { if $0 { router.openBackupSetup(hasSecrets: model.hasSecrets) } else { turningOff = true } }))
                    }
                    if model.backup.isOn { on } else { off }
                }
                .padding(.top, 4)
            }
        }
        .wdAlert(isPresented: $turningOff,
                 WDAlertContent(title: "Turn off backup?",
                                message: "New changes won't be backed up. Files already saved stay where they are.",
                                confirmTitle: "Turn off")) {
            Task {
                if await DeviceAuth.ask(String(localized: "Turn off backup")) { model.backup.turnOff() }
            }
        }
    }

    private var off: some View {
        VStack(spacing: 12) {
            Banner(kind: .warning,
                   text: "Backup is off. If you lose this device, nobody can get your codes back, including us.")
            Button("Set up backup") { router.openBackupSetup(hasSecrets: model.hasSecrets) }.buttonStyle(.wdPrimary).padding(.horizontal, 16)
        }
    }

    @ViewBuilder private var on: some View {
        switch model.backup.status {
        case .safe: Banner(kind: .success, text: "This backup survives losing your device.")
        case .onDevice:
            Banner(kind: .warning, text: "This backup is only on this device. Save a copy somewhere else too.")
        case .unknown:
            Banner(kind: .warning, text: "We can't tell if this backup survives losing your device. Save a copy somewhere else too.")
        case .failed: Banner(kind: .error, text: "Last backup failed. Your codes are still safe on this device.")
        case .off: EmptyView()
        }
        ListGroup {
            Row(icon: .timer, iconColor: WD.text2, title: "Last backup",
                subtitle: model.backup.lastBackup.map { "\(SettingsHome.when($0))" } ?? "Never", accessory: nil)
            Row(icon: .cloud, title: "\(model.backup.placeName)", subtitle: "WireDog Auth folder") {
                router.openBackupSetup(hasSecrets: model.hasSecrets)
            }
        }
        Button {
            working = true
            Task {
                try? await model.backup.write(model.records)
                working = false
            }
        } label: {
            if working { ProgressView() } else { IconLabel(title: "Back up now", icon: .cloud) }
        }
        .buttonStyle(.wdTonal)
        .disabled(working)
        .padding(.horizontal, 16)
        ListGroup {
            Row(icon: .download, title: "Save a copy", subtitle: "An extra encrypted file, anywhere you like") {
                Task {
                    if await router.unlock(String(localized: "Save a copy of your codes")) {
                        router.path = [.export, .exportEncrypted]
                    }
                }
            }
            Row(icon: .key, title: "Change backup password") {
                Task {
                    if await router.unlock(String(localized: "Change the backup password")) { router.flow = .changePassword }
                }
            }
        }
    }
}

struct AppLockScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            PageBar(title: "App lock")
            ScrollView {
                ListGroup {
                    ToggleRow(title: "Unlock with \(DeviceAuth.name)", icon: DeviceAuth.icon, isOn: Binding(
                        get: { model.appLock },
                        set: { on in
                            // Turning it off needs a fresh unlock, and turning it on proves it works.
                            Task {
                                if await DeviceAuth.ask(String(localized: "Change app lock")) { model.appLock = on }
                            }
                        }))
                    if model.appLock {
                        Row(icon: .timer, title: "Lock", value: LockDelayScreen.label(model.lockDelay)) {
                            router.open(.lockDelay)
                        }
                    }
                }
                Footnote(text: DeviceAuth.canLock
                         ? "If \(DeviceAuth.name) doesn't work, you can use your device passcode."
                         : "Set a passcode on this device to use app lock.")
                ListGroup {
                    ToggleRow(title: "Hide codes in the app switcher", icon: .eyeOff, isOn: $model.hideInSwitcher)
                }
                Footnote(text: "Shows a blank screen instead of your codes when you switch apps.")
            }
            .disabled(!DeviceAuth.canLock && !model.appLock)
        }
    }
}

struct LockDelayScreen: View {
    static let choices = [0, 60, 300, 900, 3600]
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    static func label(_ seconds: Int) -> LocalizedStringKey {
        switch seconds {
        case 0: return "Right away"
        case 60: return "After 1 minute"
        case 3600: return "After 1 hour"
        default: return "After \(seconds / 60) minutes"
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            PageBar(title: "Lock", back: "App lock")
            ScrollView {
                ListGroup {
                    ForEach(Self.choices, id: \.self) { seconds in
                        Row(title: Self.label(seconds), accessory: model.lockDelay == seconds ? .check : nil,
                            selected: model.lockDelay == seconds) {
                            // A longer delay weakens the lock, so it needs a fresh unlock.
                            Task {
                                if seconds > model.lockDelay {
                                    guard await DeviceAuth.ask(String(localized: "Change app lock")) else { return }
                                }
                                model.lockDelay = seconds
                                dismiss()
                            }
                        }
                    }
                }
                Footnote(text: "Counted from when you leave the app.")
            }
        }
    }
}
