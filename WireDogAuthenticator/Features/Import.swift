import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import WAuthCore

enum SourceApp: String, CaseIterable, Hashable {
    case google, microsoft, twoFAS, aegis, ente, proton, bitwarden, other

    var name: LocalizedStringKey {
        switch self {
        case .google: return "Google Authenticator"
        case .microsoft: return "Microsoft Authenticator"
        case .twoFAS: return "2FAS"
        case .aegis: return "Aegis"
        case .ente: return "Ente Auth"
        case .proton: return "Proton Authenticator"
        case .bitwarden: return "Bitwarden"
        case .other: return "Another app or a file"
        }
    }

    var steps: [LocalizedStringKey] {
        switch self {
        case .google:
            return ["Open Google Authenticator.", "Tap the menu, then Transfer accounts, then Export accounts.",
                    "It shows one or more QR codes. Scan each one here."]
        case .microsoft:
            // It has no export, so these move one code at a time (the banner says why).
            return ["Sign in to the website and open its security settings.",
                    "Set up an authenticator app again. The website shows a new QR code.",
                    "Here, tap + on the code list and scan it.",
                    "Check that the new code works before you remove the old one from Microsoft Authenticator."]
        case .twoFAS:
            return ["Open 2FAS and go to Settings.", "Choose 2FAS Backup, then Export. Leave the password off.",
                    "Save the file, then choose it here."]
        case .aegis:
            return ["Open Aegis and go to Settings.", "Choose Import & Export, then Export. Turn encryption off.",
                    "Save the JSON file, then choose it here."]
        case .ente:
            return ["Open Ente Auth and go to Settings.", "Choose Data, then Export codes, as plain text.",
                    "Save the file, then choose it here."]
        case .proton:
            return ["Open Proton Authenticator and go to Settings.", "Choose Export.",
                    "Save the file, then choose it here."]
        case .bitwarden:
            return ["Open Bitwarden and go to Settings.", "Choose Export. Pick a JSON or CSV file without a password.",
                    "Save the file, then choose it here."]
        case .other:
            return ["In your other app, export your codes as a text or JSON file without a password.",
                    "Save the file, then choose it here."]
        }
    }
}

struct ImportSummary {
    var added: [Entry] = []
    var alreadyHere: [Entry] = []
    var failed: [(name: String, reason: Importer.Reason)] = []

    @MainActor
    static func add(_ items: [Importer.Item], to model: AppModel) -> ImportSummary {
        var summary = ImportSummary()
        var entries: [Entry] = []
        for item in items {
            switch item {
            case .entry(let entry): entries.append(entry)
            case .failed(let name, let reason): summary.failed.append((name, reason))
            }
        }
        if let result = model.addIncoming(entries) {
            summary.added = result.added
            summary.alreadyHere = result.alreadyHere
        }
        return summary
    }
}

struct ImportScreen: View {
    @Environment(Router.self) private var router

    var body: some View {
        VStack(spacing: 0) {
            PageBar(title: "Import")
            ImportList(select: { router.open(.importSteps($0)) }, restore: { router.flow = .restore })
        }
    }
}

struct ImportList: View {
    var select: (SourceApp) -> Void
    var restore: () -> Void

    var body: some View {
        ScrollView {
            ListGroup {
                Row(icon: .file, title: "A WireDog backup file", action: restore)
            }
            .padding(.bottom, 8)
            Text("Which app are your codes in now?")
                .wdFont(16).foregroundStyle(WD.textSoft)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
            ListGroup {
                ForEach(SourceApp.allCases, id: \.self) { source in
                    Row(title: source.name) { select(source) }
                }
            }
            Footnote(text: "Your old app keeps its codes. Importing only makes a copy.")
        }
    }
}

struct ImportStepsScreen: View {
    let source: SourceApp
    @State private var summary: ImportSummary?
    @Environment(Router.self) private var router

    var body: some View {
        VStack(spacing: 0) {
            if let summary {
                ImportResultView(summary: summary) { router.path = [.imports] }
            } else {
                PageBar(back: "Import")
                ImportSteps(source: source) { summary = $0 }
            }
        }
    }
}

struct ImportSteps: View {
    let source: SourceApp
    var onResult: (ImportSummary) -> Void

    @Environment(AppModel.self) private var model
    @State private var choosing = false
    @State private var scanning = false
    @State private var photos: [PhotosPickerItem] = []
    @State private var batches: [Int: [Importer.Item]] = [:]
    @State private var batchCount = 0
    @State private var error: LocalizedStringKey?

    var body: some View {
        ActionScreen(centered: false) {
            VStack(alignment: .leading, spacing: 14) {
                Text(source.name).wdFont(28, .bold)
                if source == .microsoft {
                    Banner(kind: .info,
                           text: "Microsoft Authenticator can't export codes, so there's no file to import. You can move them one website at a time.",
                           margin: 0)
                }
                ForEach(Array(source.steps.enumerated()), id: \.offset) { step in
                    NumberedStep(number: step.offset + 1, text: step.element)
                }
                if source == .google {
                    Banner(kind: .info,
                           text: "Is it on this same device? If it lets you take screenshots, choose those pictures here and delete them afterward.",
                           margin: 0)
                }
                if batchCount > 1 { Text("Scanned \(batches.count) of \(batchCount)").wdFont(17, .semibold) }
                if let error { Banner(kind: .error, text: error, margin: 0) }
            }
            .padding(.horizontal, 20)
        } actions: {
            if source == .google {
                Button { scanning = true } label: { IconLabel(title: "Scan the QR codes", icon: .qr) }
                    .buttonStyle(.wdPrimary)
                PhotosPicker(selection: $photos, matching: .images) {
                    IconLabel(title: "Choose pictures", icon: .image)
                }
                .buttonStyle(.wdSecondary)
                if !batches.isEmpty {
                    LinkButton(title: "Import what was scanned") { finish() }
                }
            } else if source != .microsoft {
                Button { choosing = true } label: { IconLabel(title: "Choose a file", icon: .file) }
                    .buttonStyle(.wdPrimary)
            }
        }
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.data]) { picked in
            if case .success(let url) = picked { read(file: url) }
        }
        .fullScreenCover(isPresented: $scanning) {
            VStack(spacing: 8) {
                SheetBar(title: "Scan the QR codes", closeIcon: true, onCancel: { scanning = false })
                ScannerArea(instruction: "Point your camera at each QR code in turn.") { receive($0) }
                if batchCount > 1 {
                    Text("Scanned \(batches.count) of \(batchCount)").wdFont(20, .bold).padding(.bottom, 24)
                }
            }
            .background(WD.scannerBackground.ignoresSafeArea())
            .foregroundStyle(.white)
        }
        .onChange(of: photos) { _, items in
            guard !items.isEmpty else { return }
            photos = []
            Task {
                var found = false
                for item in items {
                    guard let data = try? await item.loadTransferable(type: Data.self) else { continue }
                    for text in QR.read(data) where receive(text) { found = true }
                }
                if !found { error = "Those pictures have no transfer QR code." }
            }
        }
    }

    @discardableResult
    private func receive(_ text: String) -> Bool {
        guard let batch = GoogleMigration.parse(text) else { return false }
        error = nil
        batches[batch.index] = batch.items
        batchCount = batch.size
        if batches.count >= batch.size { finish() }
        return true
    }

    private func finish() {
        guard !batches.isEmpty else { return }
        let items = batches.keys.sorted().flatMap { batches[$0] ?? [] }
        batches = [:]
        scanning = false
        onResult(ImportSummary.add(items, to: model))
    }

    private func read(file url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= Importer.maxBytes else { throw Importer.Problem.tooBig }
            let items = try Importer.read(Data(contentsOf: url))
            onResult(ImportSummary.add(items, to: model))
        } catch Importer.Problem.encrypted {
            error = "That file has a password. Export it again without one, and delete it when you're done."
        } catch Importer.Problem.tooBig {
            error = "That file is too big."
        } catch {
            self.error = "No codes were found in that file."
        }
    }
}

struct ImportResultView: View {
    let summary: ImportSummary
    var onDone: () -> Void

    private enum Section { case added, here, failed }
    @State private var open: Section = .failed

    var body: some View {
        ActionScreen(centered: false) {
            Hero(icon: .checkCircle, color: WD.green, title: "\(summary.added.count) codes added").padding(.top, 24)
            ListGroup {
                Row(icon: .checkCircle, iconColor: WD.green, title: "Added", value: "\(summary.added.count)") { open = .added }
                Row(icon: .copy, title: "Already here", value: "\(summary.alreadyHere.count)") { open = .here }
                Row(icon: .warning, iconColor: WD.yellow, title: "Couldn't read", value: "\(summary.failed.count)") {
                    open = .failed
                }
            }
            switch open {
            case .added: names("Added", summary.added.map { ($0.title, $0.subtitle) })
            case .here: names("Already here", summary.alreadyHere.map { ($0.title, $0.subtitle) })
            case .failed:
                names("Couldn't read", summary.failed.map { ($0.name, explain($0.reason)) })
            }
        } actions: {
            Button("Done", action: onDone).buttonStyle(.wdPrimary)
        }
    }

    private func explain(_ reason: Importer.Reason) -> String {
        switch reason {
        case .badKey:
            return String(localized: "Its setup key is damaged. Turn 2FA off and on again on that site to get a new one.")
        case .unsupported: return String(localized: "This kind of code isn't supported. Keep it in your old app.")
        case .notACode: return String(localized: "This isn't a 2FA code.")
        }
    }

    @ViewBuilder private func names(_ title: LocalizedStringKey, _ rows: [(String, String)]) -> some View {
        if !rows.isEmpty {
            VStack(spacing: 0) {
                SectionHeader(title: title)
                ListGroup {
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: row.0.isEmpty ? String(localized: "Unnamed") : row.0).wdFont(17)
                            if !row.1.isEmpty { Text(verbatim: row.1).wdFont(13).foregroundStyle(WD.text2) }
                        }
                        .listRow()
                    }
                }
            }
        }
    }
}

/// "Restore or import", from the welcome screen and the empty list.
struct ImportFlow: View {
    private enum Step { case list, steps(SourceApp), result(ImportSummary), restore }

    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var step = Step.list

    var body: some View {
        VStack(spacing: 0) {
            switch step {
            case .list:
                NavBar(title: "Restore or import", backTitle: "Back", onBack: { router.flow = nil })
                ImportList(select: { step = .steps($0) }, restore: { step = .restore })
            case .steps(let source):
                NavBar(backTitle: "Import", onBack: { step = .list })
                ImportSteps(source: source) { step = .result($0) }
            case .result(let summary):
                ImportResultView(summary: summary) {
                    if !model.live.isEmpty { model.onboarded = true }
                    router.flow = nil
                }
            case .restore:
                RestoreFlow(onBack: { step = .list })
            }
        }
        .wdColumn()
    }
}
