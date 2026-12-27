import SwiftUI
import WAuthCore

struct EditScreen: View {
    let id: UUID

    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var draft: Entry?
    /// What the person put in Website. Nil means the one field follows the site's name.
    @State private var typed: [WebsiteField]?
    @State private var deleting: UUID?
    @State private var revealing: Bool?

    var body: some View {
        VStack(spacing: 0) {
            SheetBar(title: "Edit", onCancel: { router.flow = nil }, actionTitle: "Save",
                     actionDisabled: edited == nil || !hasChanges) {
                if let edited { model.save(edited) }
                router.flow = nil
            }
            if draft != nil {
                let binding = Binding(get: { draft! }, set: { draft = $0 })
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        SiteIcon(edited ?? binding.wrappedValue, size: 60).frame(maxWidth: .infinity)
                        label("Site")
                        TextField("Site", text: binding.issuer).wdField()
                        label("Account")
                        TextField("Account", text: binding.account)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .wdField()
                        if binding.wrappedValue.otpKind == .totp { websiteFields(binding.wrappedValue) }
                        ListGroup(margin: 0) {
                            ToggleRow(title: "Pin to top", icon: .pin, isOn: binding.pinned)
                        }
                        .padding(.top, 8)
                        ListGroup(margin: 0) {
                            Row(icon: .key, title: "Show setup key") { reveal(qr: false) }
                            Row(icon: .qr, title: "Show QR code") { reveal(qr: true) }
                        }
                        .padding(.top, 8)
                        Text("Both ask for \(DeviceAuth.name) first.").wdFont(13).foregroundStyle(WD.text2)
                        label("Note")
                        TextField("Optional. Only you see it.", text: binding.note, axis: .vertical)
                            .lineLimit(1...5)
                            .padding(.vertical, 12)
                            .wdField()
                        ListGroup(margin: 0) {
                            Row(icon: .trash, title: "Delete", accessory: nil, destructive: true) { deleting = id }
                        }
                        .padding(.top, 8)
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 24)
                }
                .scrollDismissesKeyboard(.interactively)
            }
        }
        .wdColumn()
        // A swipe never throws away changes: then it takes Cancel or Save.
        .interactiveDismissDisabled(hasChanges || revealing != nil || deleting != nil)
        .onAppear {
            guard draft == nil, let entry = model.entry(id) else { return }
            draft = entry
            typed = entry.websites.isEmpty ? nil : entry.websites.enumerated().map { WebsiteField(id: $0, text: $1) }
        }
        .deleteConfirmation($deleting) { router.flow = nil }
        .overlay {
            if let revealing {
                RevealScreen(id: id, qr: revealing) { self.revealing = nil }.background(WD.bg)
            }
        }
    }

    private var hasChanges: Bool { draft != nil && edited != model.entry(id) }

    /// The draft as it would be saved. Nil while Website holds something that isn't an address.
    private var edited: Entry? {
        guard var entry = draft else { return nil }
        guard let typed else {
            // A new name the app doesn't know keeps the old name's addresses.
            if entry.websites.isEmpty && entry.automaticWebsites.isEmpty { entry.websites = followed(entry) }
            return entry
        }
        guard let websites = Website.choice(typed.map(\.text), automatic: entry.automaticWebsites) else { return nil }
        entry.websites = websites
        return entry
    }

    /// What the Website field shows until the person changes it.
    private func followed(_ entry: Entry) -> [String] {
        let automatic = entry.automaticWebsites
        return automatic.isEmpty ? model.entry(id)?.autoFillSites ?? [] : automatic
    }

    @ViewBuilder private func websiteFields(_ entry: Entry) -> some View {
        let automatic = followed(entry).enumerated().map { WebsiteField(id: $0, text: $1) }
        // While following the site's name, a site with many addresses shows only the main one.
        let all = typed ?? (automatic.isEmpty ? [WebsiteField(id: 0, text: "")] : automatic)
        let shown = typed ?? Array(all.prefix(1))
        label("Website")
        ForEach(shown) { field in
            HStack(spacing: 4) {
                TextField("example.com", text: Binding(get: { field.text }, set: { text in
                    guard text != field.text else { return }
                    typed = all.map { $0.id == field.id ? WebsiteField(id: $0.id, text: text) : $0 }
                }))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .wdField(isWrong(field.text) ? .invalid : .normal)
                if shown.count > 1 {
                    Button { typed = shown.filter { $0.id != field.id } } label: {
                        WDIcon(.close, 16).foregroundStyle(WD.text2).frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove website")
                }
            }
        }
        let wrong = shown.contains { isWrong($0.text) }
        Text(wrong ? "Enter a website like example.com."
             : shown.allSatisfy { $0.text.isEmpty } ? "Add a website so AutoFill can suggest this code."
             : shown.count > 1 ? "AutoFill can suggest this code on these websites."
             : "AutoFill can suggest this code on this website.")
            .wdFont(13)
            .foregroundStyle(wrong ? WD.redText : WD.text2)
        if all.count > shown.count {
            Text("Also suggested on ^[\(all.count - shown.count) more website](inflect: true).")
                .wdFont(13)
                .foregroundStyle(WD.text2)
            LinkButton(title: "Show all websites") { typed = all }
        }
        if shown.allSatisfy({ !$0.text.isEmpty }) {
            LinkButton(title: "Add another website") {
                typed = all + [WebsiteField(id: (all.map(\.id).max() ?? 0) + 1, text: "")]
            }
        }
    }

    private func isWrong(_ text: String) -> Bool {
        !text.trimmingCharacters(in: .whitespaces).isEmpty && Website.normalize(text) == nil
    }

    private func label(_ text: LocalizedStringKey) -> some View {
        Text(text).wdFont(14).foregroundStyle(WD.textSoft).padding(.top, 6)
    }

    private func reveal(qr: Bool) {
        Task {
            if await DeviceAuth.ask(String(localized: "Show this code's secret")) { revealing = qr }
        }
    }
}

private struct WebsiteField: Identifiable {
    let id: Int
    var text: String
}

/// One code's QR code or setup key, always after a fresh unlock.
struct RevealScreen: View {
    let id: UUID
    let qr: Bool
    var onClose: (() -> Void)? = nil

    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        VStack(spacing: 0) {
            SheetBar(title: qr ? "QR code" : "Setup key", closeIcon: true,
                     onCancel: close)
            if let entry = model.entry(id) {
                ActionScreen {
                    SiteIcon(entry, size: 60)
                    Text(verbatim: entry.title).wdFont(24, .bold)
                    if !entry.subtitle.isEmpty { Text(verbatim: entry.subtitle).foregroundStyle(WD.text2) }
                    if qr {
                        QRCard(text: OTPAuthURI.string(for: entry), side: 260)
                    } else {
                        Text(verbatim: Base32.grouped(entry.secret))
                            .wdMono(22)
                            .multilineTextAlignment(.center)
                            .textSelection(.enabled)
                            .padding(20)
                            .frame(maxWidth: .infinity)
                            .background(WD.card, in: RoundedRectangle(cornerRadius: 12))
                            .padding(.horizontal, 20)
                    }
                    Banner(kind: .warning, text: "Anyone who sees this can make your codes.", margin: 20)
                } actions: {
                    if !qr {
                        Button { Clipboard.copy(Base32.encode(entry.secret)) } label: {
                            IconLabel(title: "Copy setup key", icon: .copy)
                        }
                        .buttonStyle(.wdTonal)
                    }
                }
            }
        }
        .wdColumn()
        // The unlock was for this visit only.
        .onChange(of: scenePhase) { _, phase in if phase == .background { close() } }
    }

    private func close() { if let onClose { onClose() } else { router.flow = nil } }
}
