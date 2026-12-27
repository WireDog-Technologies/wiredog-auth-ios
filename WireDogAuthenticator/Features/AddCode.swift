import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import WAuthCore

struct AddCodeFlow: View {
    var typing: Bool

    private enum Step: Equatable {
        case scan, type
        case added(UUID)
    }

    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var step: Step
    @State private var problem: LocalizedStringKey?
    @State private var duplicate: Entry?
    @State private var photo: PhotosPickerItem?
    @State private var imported: ImportSummary?

    init(typing: Bool) {
        self.typing = typing
        _step = State(initialValue: typing ? .type : .scan)
    }

    var body: some View {
        Group {
            if let imported {
                ImportResultView(summary: imported) { router.flow = nil }
            } else {
                switch step {
                case .scan: scanner
                case .type:
                    TypeItScreen(onCancel: { if typing { router.flow = nil } else { step = .scan } }, onAdd: add)
                case .added(let id): AddedScreen(id: id)
                }
            }
        }
        .wdAlert(isPresented: Binding(get: { duplicate != nil }, set: { if !$0 { duplicate = nil } }),
                 WDAlertContent(title: "You already have this code",
                                message: "\(duplicate?.title ?? ""), \(duplicate?.subtitle ?? "") is in your list with the same setup key.",
                                confirmTitle: "Show it", cancelTitle: "Scan another", destructive: false),
                 onCancel: { step = .scan }) {
            router.selected = duplicate?.id
            router.flow = nil
        }
    }

    private var scanner: some View {
        VStack(spacing: 8) {
            SheetBar(title: "Add a code", closeIcon: true, onCancel: { router.flow = nil })
            ScannerArea(instruction: "Point your camera at the QR code on the website.", onText: handle)
            VStack(spacing: 8) {
                if let problem { Banner(kind: .error, text: problem, margin: 0) }
                if ScannerArea.cameraDenied {
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                    .buttonStyle(.wdPrimary)
                }
                PhotosPicker(selection: $photo, matching: .images) {
                    IconLabel(title: "Choose a picture", icon: .image)
                }
                .buttonStyle(.wdTonal)
                Button { step = .type } label: { IconLabel(title: "Type the setup key", icon: .edit) }
                    .buttonStyle(.wdTonal)
                PasteButton(supportedContentTypes: [.image, .plainText]) { providers in paste(providers) }
                    .labelStyle(.titleAndIcon)
                    .tint(WD.secondary)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 12)
            .wdColumn()
        }
        .background(WD.scannerBackground)
        .onChange(of: photo) { _, item in
            guard let item else { return }
            photo = nil
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) { read(picture: data) }
            }
        }
    }

    private func paste(_ providers: [NSItemProvider]) {
        guard let provider = providers.first else { return }
        if provider.canLoadObject(ofClass: String.self) {
            _ = provider.loadObject(ofClass: String.self) { text, _ in
                guard let text else { return }
                Task { @MainActor in handle(text) }
            }
        } else {
            _ = provider.loadDataRepresentation(for: .image) { data, _ in
                guard let data else { return }
                Task { @MainActor in read(picture: data) }
            }
        }
    }

    private func read(picture: Data) {
        let texts = QR.read(picture)
        if let text = texts.first(where: { $0.hasPrefix("otpauth") }) ?? texts.first {
            handle(text)
        } else {
            problem = "There's no QR code in that picture."
        }
    }

    private func handle(_ text: String) {
        guard step == .scan, duplicate == nil, imported == nil else { return }
        if let batch = GoogleMigration.parse(text) {
            imported = ImportSummary.add(batch.items, to: model)
            return
        }
        do {
            add(try OTPAuthURI.parse(text))
        } catch OTPAuthURI.Problem.badKey {
            problem = "That code's setup key is damaged. Ask the website for a new one."
        } catch OTPAuthURI.Problem.unsupported {
            problem = "This kind of code isn't supported."
        } catch {
            problem = "That QR code isn't for 2FA. Look for one on the site's security page."
        }
    }

    private func add(_ entry: Entry) {
        if let existing = model.duplicate(of: entry) {
            duplicate = existing
        } else if let added = model.add(entry) {
            router.selected = added.id
            step = .added(added.id)
        }
    }
}

private struct TypeItScreen: View {
    var onCancel: () -> Void
    var onAdd: (Entry) -> Void

    @State private var site = ""
    @State private var account = ""
    @State private var key = ""
    @State private var advanced = false
    @State private var digits = 6
    @State private var period = 30
    @State private var algorithm = OTPAlgorithm.sha1
    @State private var kind = OTPKind.totp
    @State private var counter = "0"

    private var decoded: Result<Data, Base32.Problem> { Base32.decode(key) }

    private var secret: Data? {
        guard Base32.clean(key).count >= 8, case .success(let data) = decoded else { return nil }
        return data
    }

    private var mistake: LocalizedStringKey? {
        guard case .failure(.badCharacter(let character, let group)) = decoded else { return nil }
        return "0189".contains(character)
            ? "A setup key never has a 0, 1, 8 or 9. Check group \(group)."
            : "A setup key has only letters and the numbers 2 to 7. Check group \(group)."
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetBar(title: "Type it in", onCancel: onCancel)
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    labeled("Site") { TextField("GitHub", text: $site).wdField() }
                    labeled("Account") {
                        TextField("name@example.com", text: $account)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.emailAddress)
                            .wdField()
                    }
                    labeled("Setup key") {
                        HStack {
                            TextField("From the website", text: $key)
                                .font(.custom(WD.monoFontName, size: 17))
                                .textInputAutocapitalization(.characters)
                                .autocorrectionDisabled()
                                .keyboardType(.asciiCapable)
                            if mistake != nil {
                                WDIcon(.warning, 18).foregroundStyle(WD.redText)
                            } else if secret != nil {
                                WDIcon(.checkCircle, 18).foregroundStyle(WD.green)
                            }
                        }
                        .wdField(mistake != nil ? .invalid : secret != nil ? .valid : .normal)
                    }
                    if let mistake { Banner(kind: .error, text: mistake, margin: 0).padding(.top, 4) }

                    Button {
                        advanced.toggle()
                    } label: {
                        HStack(spacing: 6) {
                            WDIcon(advanced ? .chevronDown : .chevronRight, 14)
                            Text("Advanced options").wdFont(16)
                        }
                        .foregroundStyle(WD.blue)
                        .frame(minHeight: 44)
                    }
                    if advanced { options }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 16)
            }
            .scrollDismissesKeyboard(.interactively)
            Button("Add code") {
                guard let secret else { return }
                onAdd(Entry(issuer: site.trimmingCharacters(in: .whitespaces),
                            account: account.trimmingCharacters(in: .whitespaces), secret: secret, kind: kind,
                            algorithm: algorithm, digits: digits, period: period, counter: UInt64(counter) ?? 0))
            }
            .buttonStyle(.wdPrimary)
            .disabled(secret == nil || (site + account).trimmingCharacters(in: .whitespaces).isEmpty)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .wdColumn()
    }

    private func labeled<Field: View>(_ title: LocalizedStringKey, @ViewBuilder field: () -> Field) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).wdFont(14).foregroundStyle(WD.textSoft)
            field()
        }
        .padding(.top, 6)
    }

    private var options: some View {
        VStack(alignment: .leading, spacing: 0) {
            ListGroup(margin: 0) {
                menu("Digits", value: "\(digits)") {
                    Picker("Digits", selection: $digits) { ForEach(6...8, id: \.self) { Text(verbatim: "\($0)").tag($0) } }
                }
                if kind == .totp {
                    menu("New code every", value: "\(period) seconds") {
                        Picker("New code every", selection: $period) {
                            ForEach([15, 30, 60, 90], id: \.self) { Text("\($0) seconds").tag($0) }
                        }
                    }
                }
                menu("Method", value: "\(algorithm.label)") {
                    Picker("Method", selection: $algorithm) {
                        ForEach(OTPAlgorithm.allCases, id: \.self) { Text(verbatim: $0.label).tag($0) }
                    }
                }
                menu("Type", value: kind == .totp ? "Time-based" : "Counter-based") {
                    Picker("Type", selection: $kind) {
                        Text("Time-based").tag(OTPKind.totp)
                        Text("Counter-based").tag(OTPKind.hotp)
                    }
                }
                if kind == .hotp {
                    HStack {
                        Text("Counter").wdFont(17)
                        TextField("0", text: $counter).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                    }
                    .listRow()
                }
            }
            Text("Leave these alone unless the website gives you other values.")
                .wdFont(13).foregroundStyle(WD.text2).padding(.top, 8)
        }
    }

    private func menu<Items: View>(_ title: LocalizedStringKey, value: LocalizedStringKey,
                                   @ViewBuilder items: () -> Items) -> some View {
        Menu {
            items()
        } label: {
            Row(title: title, value: value)
        }
        .buttonStyle(.plain)
    }
}

private struct AddedScreen: View {
    let id: UUID
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(\.scenePhase) private var scenePhase
    @State private var website = ""

    /// Nil while the field holds something that isn't an address.
    private var choice: [String]? { Website.choice([website], automatic: []) }

    var body: some View {
        ActionScreen {
            Hero(icon: .checkCircle, color: WD.green, title: "Added",
                 message: "Enter this code on the website to finish.")
            if let entry = model.entry(id) {
                EverySecond { date in
                    CodeCard(entry: entry, date: date, copied: model.copiedID == id,
                             onNewCode: { model.nextCounter(id) }, onCopy: { model.copy(id) })
                }
                .padding(.horizontal, 20)
                if asksForWebsite(entry) { websiteField }
            }
        } actions: {
            Button("Done") { router.flow = nil }.buttonStyle(.wdPrimary).disabled(choice == nil)
            LinkButton(title: "Copy code") { model.copy(id) }
        }
        // Also saved on leaving the app, so it works when the person goes straight to the website.
        .onChange(of: scenePhase) { _, phase in if phase != .active { save() } }
        .onDisappear(perform: save)
    }

    /// Only for a site the app doesn't know, and only where AutoFill can use the answer.
    private func asksForWebsite(_ entry: Entry) -> Bool {
        guard #available(iOS 18.0, *) else { return false }
        return entry.otpKind == .totp && entry.automaticWebsites.isEmpty
    }

    private var websiteField: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Website").wdFont(14).foregroundStyle(WD.textSoft)
            TextField("Optional, like example.com", text: $website)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .submitLabel(.done)
                .onSubmit(save)
                .wdField(choice == nil ? .invalid : .normal)
            Text(choice == nil ? "Enter a website like example.com." : "Add a website so AutoFill can suggest this code.")
                .wdFont(13)
                .foregroundStyle(choice == nil ? WD.redText : WD.text2)
        }
        .padding(.horizontal, 20)
    }

    private func save() {
        guard var entry = model.entry(id), asksForWebsite(entry), let choice, choice != entry.websites else { return }
        entry.websites = choice
        model.save(entry)
    }
}
