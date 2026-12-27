import SwiftUI
import WAuthCore

/// Erase this device. Removes the codes and settings from this app. Backup files are left alone.
struct EraseScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var understood = false
    @State private var confirming = false
    /// Blanks this screen as it closes, so its text doesn't change while the list empties behind it.
    @State private var started = false

    private var canSaveBackup: Bool { model.problem == nil && !model.live.isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            SheetBar(onCancel: { router.flow = nil })
            ActionScreen(centered: false) {
                Hero(icon: .trash, color: WD.redText, title: "Erase this device?", message: what)
                Banner(kind: .warning,
                       text: "This doesn't turn off 2FA on your sites. Without a backup or recovery codes, you could be locked out.")
                backupNotice
                if canSaveBackup {
                    ListGroup {
                        Row(icon: .download, title: "Save a backup first") {
                            router.flow = nil
                            router.openExport(encrypted: true)
                        }
                    }
                }
                checkbox
            } actions: {
                Button("Erase", action: confirm).buttonStyle(.wdDestructive).disabled(!understood)
            }
        }
        .opacity(started ? 0 : 1)
        .wdAlert(isPresented: $confirming,
                 WDAlertContent(title: "Erase everything now?", message: "This can't be undone.", confirmTitle: "Erase")) {
            erase()
        }
    }

    private var what: LocalizedStringKey {
        guard model.problem == nil else {
            return "The list on this device can't be opened. Erasing removes it for good, along with this app's settings."
        }
        let live = model.live.count, trash = model.trash.count
        if live + trash == 0 { return "Removes this app's settings from this device. There are no codes to remove." }
        if trash == 0 { return "Removes ^[\(live) code](inflect: true) and this app's settings from this device." }
        return "Removes ^[\(live) code](inflect: true), \(trash) more in Trash, and this app's settings from this device."
    }

    @ViewBuilder private var backupNotice: some View {
        switch model.backup.status {
        case .off:
            Banner(kind: .warning, text: "Backup is off. Without a backup file, nobody can bring these codes back, including us.")
        case .failed:
            Banner(kind: .error, text: "Your last backup failed, so your newest codes may not be in it.")
        case .safe, .onDevice, .unknown:
            Banner(kind: .info, text: "Your backup files stay where they are. You'll need your backup password to open them.")
        }
    }

    private var checkbox: some View {
        Button { understood.toggle() } label: {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 7)
                    .fill(understood ? WD.blue : .clear)
                    .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(understood ? WD.blue : WD.outline, lineWidth: 2) }
                    .overlay { if understood { WDIcon(.check, 14, weight: .bold).foregroundStyle(WD.ink) } }
                    .frame(width: 24, height: 24)
                Text("I understand these codes will be gone from this device").wdFont(16).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 20)
        .accessibilityAddTraits(understood ? .isSelected : [])
    }

    /// Always a fresh unlock, even with app lock off. A device with no passcode gets one more question instead.
    private func confirm() {
        guard DeviceAuth.canLock else {
            confirming = true
            return
        }
        Task {
            if await DeviceAuth.ask(String(localized: "Erase all codes on this device")) { erase() }
        }
    }

    private func erase() {
        started = true
        model.beginErase()
        router.reset()
    }
}

/// Does the erasing, right after the person confirms or at the next launch if it was interrupted.
struct ErasingScreen: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        // Not a `Group`: that would run `onAppear` again when the error shows, and retry forever.
        ZStack {
            if model.eraseFailed {
                ActionScreen {
                    Hero(icon: .warning, color: WD.redText, title: "Couldn't erase everything",
                         message: "Something from this app is still on this device. Try again.")
                } actions: {
                    Button("Try again") { Task { await model.finishErase() } }.buttonStyle(.wdPrimary)
                }
            } else {
                VStack(spacing: 16) {
                    ProgressView()
                    Text("Erasing").wdFont(17).foregroundStyle(WD.textSoft)
                }
            }
        }
        // Not `.task`, which would be cancelled if this screen went away.
        .onAppear { Task { await model.finishErase() } }
    }
}
