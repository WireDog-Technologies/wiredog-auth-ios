import SwiftUI
import UniformTypeIdentifiers
import WAuthCore

extension UTType {
    static let wdBackup = UTType(exportedAs: "com.wiredog.authenticator.backup", conformingTo: .data)
}

struct ExportDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.wdBackup, .plainText] }
    var data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

/// The encrypted copy made for the share button. Removed when the person is done, and by an erase.
enum ExportFile {
    static var temporaryCopy: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("WireDog Auth export.\(BackupFile.fileExtension)")
    }

    static func removeTemporaryCopy() throws {
        guard FileManager.default.fileExists(atPath: temporaryCopy.path) else { return }
        try FileManager.default.removeItem(at: temporaryCopy)
    }
}

/// The unlock happened on the way in.
struct ExportScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var plain = false
    @State private var confirming = false
    @State private var saving = false
    @State private var saved = false
    @State private var choosingCode = false

    var body: some View {
        VStack(spacing: 0) {
            if saved {
                ExportSavedView(count: model.live.count, share: nil)
            } else {
                PageBar(title: "Export")
                ActionScreen(centered: false) {
                    choice(selected: !plain, title: "Encrypted file, recommended",
                           message: "Needs a password to open. Use it as a backup or to move to another device.",
                           icon: .lock, color: WD.green) { plain = false }
                    choice(selected: plain, title: "Plain file",
                           message: "Other apps can read it, and so can anyone who gets it.",
                           icon: .warning, color: WD.yellow) { plain = true }
                    ListGroup {
                        Row(icon: .qr, title: "One code as a QR code") { choosingCode = true }
                    }
                } actions: {
                    Button("Continue") {
                        if plain { confirming = true } else { router.open(.exportEncrypted) }
                    }
                    .buttonStyle(.wdPrimary)
                    .disabled(model.live.isEmpty)
                }
            }
        }
        .wdAlert(isPresented: $confirming,
                 WDAlertContent(title: "Save a file anyone can read?",
                                message: "Whoever opens it can use your codes. Delete it as soon as your other app has them.",
                                confirmTitle: "Save plain file")) {
            Task { if await router.stillUnlocked(String(localized: "Export your codes")) { saving = true } }
        }
        .fileExporter(isPresented: $saving, document: ExportDocument(data: Importer.plainExport(model.records)),
                      contentType: .plainText, defaultFilename: "WireDog codes (not encrypted)") { result in
            if case .success = result { saved = true }
        }
        .sheet(isPresented: $choosingCode) {
            ScrollView {
                Text("Choose a code").wdFont(20, .bold).padding(.vertical, 16)
                ListGroup {
                    ForEach(model.live) { entry in
                        Row(title: "\(entry.title)", subtitle: entry.subtitle.isEmpty ? nil : "\(entry.subtitle)") {
                            choosingCode = false
                            Task {
                                guard await router.stillUnlocked(String(localized: "Show this code's secret")) else { return }
                                router.flow = .reveal(entry.id, qr: true)
                            }
                        }
                    }
                }
            }
            .background(WD.bg)
            .foregroundStyle(.white)
        }
    }

    private func choice(selected: Bool, title: LocalizedStringKey, message: LocalizedStringKey, icon: Icon, color: Color,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 12) {
                Circle()
                    .strokeBorder(selected ? WD.blue : WD.outline, lineWidth: 2)
                    .background(Circle().fill(selected ? WD.blue : .clear))
                    .overlay { if selected { WDIcon(.check, 12, weight: .bold).foregroundStyle(WD.ink) } }
                    .frame(width: 22, height: 22)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).wdFont(16, .semibold)
                    Text(message).wdFont(14).foregroundStyle(WD.textSoft).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                WDIcon(icon, 18).foregroundStyle(color)
            }
            .padding(14)
            .background(WD.card, in: RoundedRectangle(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(selected ? WD.blue : WD.border, lineWidth: 1) }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct ExportEncryptedScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var ownPassword = false
    @State private var choice = PasswordChoice()
    @State private var document: ExportDocument?
    @State private var saving = false
    @State private var working = false
    @State private var saved = false

    private var usesBackupKey: Bool { !ownPassword && model.backup.storedKey != nil }

    var body: some View {
        VStack(spacing: 0) {
            if saved {
                ExportSavedView(count: model.live.count, share: document?.data)
            } else {
                PageBar(title: "Encrypted file", back: "Export")
                ActionScreen(centered: false) {
                    Text("Password for this file").wdFont(24, .bold)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 20)
                    if model.backup.isOn {
                        ListGroup {
                            Row(icon: .key, title: "Use my backup password", accessory: usesBackupKey ? .check : nil,
                                selected: usesBackupKey) { ownPassword = false }
                            Row(icon: .edit, title: "Make a different one", accessory: usesBackupKey ? nil : .check,
                                selected: !usesBackupKey) { ownPassword = true }
                        }
                    }
                    if usesBackupKey {
                        Banner(kind: .info,
                               text: "WireDog can't recover this password. Without it, the file can't be opened.")
                    } else {
                        PasswordFields(choice: choice, title: "File password",
                                       warning: "WireDog can't recover this password. Without it, the file can't be opened.")
                        Button(choice.usesOwn ? "Make one for me" : "Use my own password") { choice.usesOwn.toggle() }
                            .wdFont(16).foregroundStyle(WD.blue).frame(minHeight: 44)
                    }
                } actions: {
                    Button(action: save) {
                        if working { ProgressView() }
                        else { IconLabel(title: "Save \(model.live.count) codes", icon: .download) }
                    }
                    .buttonStyle(.wdPrimary)
                    .disabled(working || (!usesBackupKey && choice.password == nil))
                }
            }
        }
        .fileExporter(isPresented: $saving, document: document, contentType: .wdBackup,
                      defaultFilename: "WireDog Auth export") { result in
            if case .success = result { saved = true }
        }
    }

    private func save() {
        working = true
        let records = model.records
        let stored = usesBackupKey ? model.backup.storedKey : nil
        let password = choice.password
        Task {
            // The person may have left to save the password somewhere.
            guard await router.stillUnlocked(String(localized: "Export your codes")) else {
                working = false
                return
            }
            let data = try? await Task.detached { () throws -> Data in
                let key: BackupFile.Key
                if let stored { key = stored } else { key = try BackupFile.Key(password: password ?? "") }
                return try BackupFile.write(records, key: key)
            }.value
            working = false
            if let data {
                document = ExportDocument(data: data)
                saving = true
            }
        }
    }
}

/// Only the encrypted file can be shared onward: a plain copy shouldn't be left in temporary storage.
private struct ExportSavedView: View {
    let count: Int
    let share: Data?
    @Environment(Router.self) private var router
    @State private var url: URL?

    var body: some View {
        ActionScreen {
            Hero(icon: .checkCircle, color: WD.green, title: "File saved", message: "\(count) codes saved.")
        } actions: {
            Button("Done") { router.path = [] }.buttonStyle(.wdPrimary)
            if let url {
                ShareLink(item: url) { Text("Share it").wdFont(16, .semibold).foregroundStyle(WD.linkGradient) }
                    .frame(minHeight: 44)
            }
        }
        .onAppear {
            guard let share else { return }
            let target = ExportFile.temporaryCopy
            if (try? share.write(to: target, options: .atomic)) != nil { url = target }
        }
        .onDisappear { if let url { try? FileManager.default.removeItem(at: url) } }
    }
}
