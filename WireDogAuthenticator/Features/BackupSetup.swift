import SwiftUI
import UniformTypeIdentifiers
import WAuthCore

/// A new backup or export password: six words made for the user, or their own.
@MainActor @Observable
final class PasswordChoice {
    static let wordList: [String] = {
        guard let url = Bundle.main.url(forResource: "wordlist-english", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return text.split(whereSeparator: \.isNewline).map(String.init)
    }()

    var words = Passphrase.make(from: PasswordChoice.wordList)
    var usesOwn = false
    var own = ""
    var again = ""

    /// Counted as it will be used: spaces around a password are dropped before it locks anything.
    var ownLength: Int { own.trimmingCharacters(in: .whitespacesAndNewlines).count }

    var password: String? {
        if !usesOwn { return words.joined(separator: " ") }
        return ownLength >= Passphrase.minimumOwnLength && own == again ? own : nil
    }
}

struct WordGrid: View {
    let words: [String]

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
            ForEach(Array(words.enumerated()), id: \.offset) { index, word in
                HStack(spacing: 6) {
                    Text(verbatim: "\(index + 1)").wdFont(11).foregroundStyle(WD.text2)
                    Text(verbatim: word).wdMono(14).lineLimit(1).minimumScaleFactor(0.6)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10)
                .frame(minHeight: 34)
                .background(WD.secondary, in: RoundedRectangle(cornerRadius: 8))
                .accessibilityElement(children: .combine)
            }
        }
    }
}

struct PasswordFields: View {
    @Bindable var choice: PasswordChoice
    let title: LocalizedStringKey
    var warning: LocalizedStringKey? = nil
    @State private var shown = false
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).wdFont(28, .bold).accessibilityAddTraits(.isHeader)
            if choice.usesOwn {
                Text("Use at least 12 characters. A few random words work well.")
                    .wdFont(16).foregroundStyle(WD.textSoft)
                field("Backup password", text: $choice.own)
                field("Type it again", text: $choice.again)
                if choice.ownLength >= Passphrase.minimumOwnLength {
                    let matches = choice.own == choice.again
                    HStack(spacing: 8) {
                        WDIcon(.checkCircle, 16)
                        Text(choice.again.isEmpty || matches ? "Long enough" : "Long enough. The two don't match yet.")
                            .wdFont(14)
                    }
                    .foregroundStyle(choice.again.isEmpty || matches ? WD.green : WD.yellow)
                }
                Banner(kind: .warning,
                       text: warning ?? "WireDog can't recover this password. If you forget it and lose this device, the backup can't be opened.",
                       margin: 0)
            } else {
                Text("You need these six words to open your backup.").wdFont(16).foregroundStyle(WD.textSoft)
                WordGrid(words: choice.words)
                Button {
                    UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier: choice.words.joined(separator: " ")]],
                                                  options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(120)])
                    copied = true
                } label: {
                    IconLabel(title: copied ? "Copied" : "Copy password", icon: copied ? .check : .copy)
                }
                .buttonStyle(.wdTonal)
                Banner(kind: .warning,
                       text: warning ?? "WireDog can't recover this password. Save it somewhere safe, like a password manager.",
                       margin: 0)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.top, 12)
    }

    private func field(_ title: LocalizedStringKey, text: Binding<String>) -> some View {
        HStack {
            Group {
                if shown { TextField(title, text: text) } else { SecureField(title, text: text) }
            }
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .textContentType(.newPassword)
            Button { shown.toggle() } label: {
                WDIcon(shown ? .eyeOff : .eye, 20).foregroundStyle(WD.text2).frame(width: 36, height: 36)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(shown ? "Hide password" : "Show password")
        }
        .wdField()
    }
}

/// The blue bar on the setup screens.
struct StepBar: View {
    let step: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(1...4, id: \.self) { i in
                Capsule().fill(i <= step ? WD.blue : WD.secondary).frame(height: 4)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .accessibilityElement()
        .accessibilityLabel("Step \(step) of 4")
    }
}

/// Password, folder, result.
struct BackupSetupSteps: View {
    var showsSteps: Bool
    var onDone: () -> Void

    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var choice = PasswordChoice()
    @State private var key: BackupFile.Key?
    @State private var working = false
    @State private var picking = false
    @State private var written = false
    @State private var error = false

    var body: some View {
        VStack(spacing: 0) {
            if showsSteps { StepBar(step: written ? 4 : 3) }
            if written { result } else { passwordStep }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { picked in
            if case .success(let folder) = picked { write(to: folder) }
        }
    }

    private var passwordStep: some View {
        ActionScreen(centered: false) {
            PasswordFields(choice: choice, title: "Your backup password")
            if error {
                Banner(kind: .error, text: "Couldn't write to that folder. Choose another one.", margin: 20)
            }
        } actions: {
            Button {
                prepare()
            } label: {
                if working { ProgressView() } else { Text("Continue") }
            }
            .buttonStyle(.wdPrimary)
            .disabled(choice.password == nil || working)
            LinkButton(title: choice.usesOwn ? "Make one for me" : "Use my own password") { choice.usesOwn.toggle() }
        }
    }

    @ViewBuilder private var result: some View {
        let survives = model.backup.place == .iCloud
        ActionScreen {
            if survives {
                Hero(icon: .checkCircle, color: WD.green, title: "This backup survives losing your device",
                     message: "New codes are backed up by themselves.")
            } else if model.backup.place == .onDevice {
                Hero(icon: .iphone, color: WD.yellow, title: "This folder is on this device",
                     message: "If you lose the device, you lose the backup too. Save a copy somewhere else.")
            } else {
                Hero(icon: .warning, color: WD.yellow, title: "Check where this folder is stored",
                     message: "We can't tell if it stays safe when you lose this device. Save a copy somewhere else too.")
            }
            ListGroup {
                Row(icon: survives ? .cloud : .iphone, iconColor: survives ? WD.blue : WD.yellow,
                    title: "\(model.backup.placeName)", subtitle: "WireDog Auth folder", accessory: nil)
            }
        } actions: {
            if survives {
                Button("Done", action: onDone).buttonStyle(.wdPrimary)
                LinkButton(title: "Choose another folder") { picking = true }
            } else {
                Button("Choose another folder") { picking = true }.buttonStyle(.wdPrimary)
                LinkButton(title: "Keep this folder", action: onDone)
            }
        }
    }

    /// Argon2id takes about a second, so it runs off the main thread.
    private func prepare() {
        guard let password = choice.password else { return }
        working = true
        error = false
        Task {
            key = try? await Task.detached { try BackupFile.Key(password: password) }.value
            working = false
            if key != nil { picking = true }
        }
    }

    private func write(to folder: URL) {
        guard let key else { return }
        working = true
        error = false
        Task {
            // The person may have left to save the password somewhere.
            if model.hasSecrets {
                guard await router.stillUnlocked(String(localized: "Set up backup")) else {
                    working = false
                    return
                }
            }
            do {
                try await model.backup.setUp(key: key, folder: folder, records: model.records)
                written = true
            } catch {
                self.error = true
                written = false
            }
            working = false
        }
    }
}

struct BackupSetupFlow: View {
    @Environment(Router.self) private var router

    var body: some View {
        VStack(spacing: 0) {
            SheetBar(title: "Backup", onCancel: { router.flow = nil })
            BackupSetupSteps(showsSteps: false) { router.flow = nil }
        }
    }
}

struct ChangePasswordScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var choice = PasswordChoice()
    @State private var working = false
    @State private var failed = false

    var body: some View {
        VStack(spacing: 0) {
            SheetBar(title: "Change password", onCancel: { router.flow = nil })
            ActionScreen(centered: false) {
                PasswordFields(choice: choice, title: "Your new backup password",
                               warning: "Older backup files still need the old password.")
                if failed {
                    Banner(kind: .error, text: "Couldn't write the backup. Check the backup folder, then try again.",
                           margin: 20)
                }
            } actions: {
                Button {
                    save()
                } label: {
                    if working { ProgressView() } else { Text("Use this password") }
                }
                .buttonStyle(.wdPrimary)
                .disabled(choice.password == nil || working)
                LinkButton(title: choice.usesOwn ? "Make one for me" : "Use my own password") { choice.usesOwn.toggle() }
            }
        }
    }

    private func save() {
        guard let password = choice.password else { return }
        working = true
        failed = false
        Task {
            guard await router.stillUnlocked(String(localized: "Change the backup password")) else {
                working = false
                return
            }
            do {
                let key = try await Task.detached { try BackupFile.Key(password: password) }.value
                try await model.backup.changeKey(key, records: model.records)
                router.flow = nil
            } catch {
                failed = true
            }
            working = false
        }
    }
}
