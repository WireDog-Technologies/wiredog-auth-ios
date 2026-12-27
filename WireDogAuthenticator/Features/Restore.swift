import SwiftUI
import UniformTypeIdentifiers
import WAuthCore

/// Nothing here changes or removes a code already on the device.
struct RestoreFlow: View {
    var onBack: (() -> Void)? = nil

    private enum Step { case choose, password, unreadable(newer: Bool), done(added: Int, here: Int) }

    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var step = Step.choose
    @State private var choosing = false
    @State private var file = Data()
    @State private var created = Date()
    @State private var password = ""
    @State private var shown = false
    @State private var wrong = false
    @State private var working = false
    @State private var forgot = false

    var body: some View {
        VStack(spacing: 0) {
            if case .done = step {} else {
                NavBar(title: "Restore", backTitle: "Back", onBack: { if let onBack { onBack() } else { router.flow = nil } })
            }
            switch step {
            case .choose: choose
            case .password: passwordStep
            case .unreadable(let newer): unreadable(newer)
            case .done(let added, let here): done(added, here)
            }
        }
        .wdColumn()
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.data]) { picked in
            if case .success(let url) = picked { open(url) }
        }
        .wdAlert(isPresented: $forgot,
                 WDAlertContent(title: "Forgot your password?",
                                message: "Nobody can open this file without it, not even us. If another device still has your codes, move them from it instead.",
                                confirmTitle: "OK", cancelTitle: nil, destructive: false)) {}
    }

    private var choose: some View {
        ActionScreen {
            Hero(icon: .file, title: "Choose your backup file",
                 message: "It's usually in iCloud Drive, in the WireDog Auth folder.")
        } actions: {
            Button("Choose a file") { choosing = true }.buttonStyle(.wdPrimary)
        }
    }

    private var passwordStep: some View {
        ActionScreen(centered: false) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Enter your backup password").wdFont(24, .bold)
                ListGroup(margin: 0) {
                    Row(icon: .file, title: "WireDog backup",
                        subtitle: "\(created.formatted(date: .abbreviated, time: .shortened))", accessory: nil)
                }
                HStack {
                    Group {
                        if shown { TextField("Backup password", text: $password) }
                        else { SecureField("Backup password", text: $password) }
                    }
                    .font(.custom(WD.monoFontName, size: 16))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textContentType(.password)
                    .onSubmit(restore)
                    Button { shown.toggle() } label: {
                        WDIcon(shown ? .eyeOff : .eye, 20).foregroundStyle(WD.text2).frame(width: 36, height: 36)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(shown ? "Hide password" : "Show password")
                }
                .wdField(wrong ? .invalid : .normal)
                if wrong {
                    Banner(kind: .error, text: "That password doesn't open this file. Check each word for typos.", margin: 0)
                    Button("I forgot my password") { forgot = true }.wdFont(16).foregroundStyle(WD.blue).frame(minHeight: 44)
                } else {
                    Text("Type the words in order, with a space between them.").wdFont(13).foregroundStyle(WD.text2)
                }
            }
            .padding(.horizontal, 20)
        } actions: {
            Button(action: restore) {
                if working { ProgressView() } else { Text("Restore") }
            }
            .buttonStyle(.wdPrimary)
            .disabled(password.isEmpty || working)
        }
    }

    private func unreadable(_ newer: Bool) -> some View {
        ActionScreen {
            if newer {
                Hero(icon: .warning, color: WD.redText, title: "Update the app first",
                     message: "This file was made by a newer version. Your codes on this device haven't changed.")
            } else {
                Hero(icon: .warning, color: WD.redText, title: "This file can't be read",
                     message: "It may be damaged or not finished downloading. Your codes on this device haven't changed.")
            }
        } actions: {
            Button("Choose another file") { choosing = true }.buttonStyle(.wdPrimary)
        }
    }

    private func done(_ added: Int, _ here: Int) -> some View {
        ActionScreen {
            Hero(icon: .checkCircle, color: WD.green, title: "\(added) codes restored",
                 message: here > 0 ? "\(here) more were already on this device, so they were left alone." : nil)
        } actions: {
            Button("See my codes") {
                model.onboarded = true
                router.flow = nil
            }
            .buttonStyle(.wdPrimary)
        }
    }

    private func open(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        var coordinationError: NSError?
        var data: Data?
        // Coordinated, so a file still in iCloud is downloaded first.
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { readable in
            let size = (try? readable.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            if size <= BackupFile.maxBytes { data = try? Data(contentsOf: readable) }
        }
        password = ""
        wrong = false
        do {
            guard let data else { throw BackupError.damaged }
            created = try BackupFile.inspect(data).created
            file = data
            step = .password
        } catch {
            step = .unreadable(newer: error as? BackupError == .newerVersion)
        }
    }

    private func restore() {
        guard !password.isEmpty, !working else { return }
        working = true
        wrong = false
        let data = file, secret = password
        Task {
            defer { working = false }
            do {
                let records = try await Task.detached { try BackupFile.read(data, password: secret) }.value
                if model.problem != nil, !model.setAsideUnreadableList() { return }
                if let result = model.addIncoming(records) {
                    step = .done(added: result.added.count, here: result.alreadyHere.count)
                }
            } catch BackupError.wrongPassword {
                wrong = true
            } catch {
                step = .unreadable(newer: error as? BackupError == .newerVersion)
            }
        }
    }
}
