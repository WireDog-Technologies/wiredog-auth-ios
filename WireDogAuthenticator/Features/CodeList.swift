import SwiftUI
import WAuthCore

/// The home screen.
struct CodeListScreen: View {
    var twoColumns: Bool

    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var query = ""
    /// The card whose Delete tile is showing.
    @State private var swiped: UUID?
    @FocusState private var searching: Bool

    var body: some View {
        let entries = model.search(query)
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Text("Codes").wdFont(32, .bold).lineLimit(1).minimumScaleFactor(0.5)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                NavIconButton(icon: .plus, label: "Add a code") { router.flow = .add(typing: false) }
                NavIconButton(icon: .gear, label: "Settings") { router.openSettings() }
            }
            .padding(.leading, 20)
            .padding(.trailing, 10)
            .padding(.vertical, 4)

            if model.live.isEmpty {
                empty
            } else {
                HStack(spacing: 4) {
                    SearchField(text: $query, focused: $searching,
                                hint: ProcessInfo.processInfo.isiOSAppOnMac ? "⌘F" : nil)
                    if searching || !query.isEmpty {
                        Button {
                            query = ""
                            searching = false
                        } label: {
                            Text("Cancel").wdFont(16).foregroundStyle(WD.blue).navButtonFrame()
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 8)

                if entries.isEmpty {
                    noResults
                } else {
                    ScrollViewReader { scroll in
                        List {
                            if query.isEmpty && model.noticeHiddenUntil < Date() && !model.backup.status.isSafe {
                                BackupNotice().cardRow()
                            }
                            ForEach(entries) { entry in
                                CardButton(entry: entry, twoColumns: twoColumns)
                                    // The card stays until the person confirms.
                                    .swipeToDelete(id: entry.id, open: $swiped) { router.deleting = entry.id }
                                    // Lifted for dragging, only the card shows, not the row around it.
                                    .contentShape(.dragPreview, RoundedRectangle(cornerRadius: 12))
                                    .cardRow()
                                    .id(entry.id)
                            }
                            // Hold a card to drag it. Not while searching, when some codes are missing.
                            .onMove(perform: query.isEmpty ? move : nil)
                        }
                        .listStyle(.plain)
                        .scrollContentBackground(.hidden)
                        .environment(\.defaultMinListRowHeight, 0)
                        .contentMargins(.top, 0, for: .scrollContent)
                        .contentMargins(.bottom, 20, for: .scrollContent)
                        .scrollDismissesKeyboard(.immediately)
                        .onScrollByHand { if swiped != nil { withAnimation { swiped = nil } } }
                        .onChange(of: query) { swiped = nil }
                        .onChange(of: router.selected) { _, id in
                            if let id { scroll.scrollTo(id) }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: twoColumns ? .infinity : WD.columnWidth)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(WD.bg)
        .background { shortcuts(entries) }
        .onAppear {
            if twoColumns && router.selected == nil { router.selected = model.live.first?.id }
        }
    }

    private func move(from source: IndexSet, to destination: Int) {
        swiped = nil
        guard let from = source.first else { return }
        model.reorder(from: from, to: destination)
    }

    /// Keyboard support on iPad and Mac: arrows move, Return copies, Command-F searches.
    private func shortcuts(_ entries: [Entry]) -> some View {
        func move(_ step: Int) {
            let index = entries.firstIndex { $0.id == router.selected }
            let next = index.map { min(max($0 + step, 0), entries.count - 1) } ?? 0
            if entries.indices.contains(next) { router.selected = entries[next].id }
        }
        return Group {
            Button("Search") { searching = true }.keyboardShortcut("f")
            Button("Previous code") { move(-1) }.keyboardShortcut(.upArrow, modifiers: [])
            Button("Next code") { move(1) }.keyboardShortcut(.downArrow, modifiers: [])
            Button("Copy code") { if let id = router.selected { model.copy(id) } }
                .keyboardShortcut(.return, modifiers: [])
        }
        .opacity(0)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }

    private var empty: some View {
        ActionScreen {
            Hero(icon: .qr, color: WD.text2, title: "Add your first code",
                 message: "A website shows you a QR code when you turn on 2FA. Scan it here.")
            VStack(spacing: 8) {
                Button { router.flow = .add(typing: false) } label: { IconLabel(title: "Scan a QR code", icon: .qr) }
                    .buttonStyle(.wdPrimary)
                Button("Type the setup key") { router.flow = .add(typing: true) }.buttonStyle(.wdSecondary)
                LinkButton(title: "Restore or import") { router.flow = .importCodes }
            }
            .padding(.horizontal, 32)
        } actions: {
            EmptyView()
        }
    }

    private var noResults: some View {
        ActionScreen {
            Hero(icon: .search, color: WD.text2, title: "No match for \"\(query)\"",
                 message: "Check the spelling, or add it as a new code.")
            Button { router.flow = .add(typing: false) } label: { IconLabel(title: "Add a code", icon: .plus) }
                .buttonStyle(WDButtonStyle(kind: .secondary, compact: true))
        } actions: {
            EmptyView()
        }
    }
}

/// A code card with its gestures: tap the code to copy, tap elsewhere to edit. Holding it belongs to the list.
private struct CardButton: View {
    let entry: Entry
    let twoColumns: Bool

    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router

    var body: some View {
        EverySecond { date in
            let card = CodeCard(entry: entry, date: date, hidden: model.isHidden(entry.id),
                                copied: model.copiedID == entry.id,
                                selected: twoColumns && router.selected == entry.id,
                                onNewCode: { model.nextCounter(entry.id) },
                                onCopy: copy)
            card.onTapGesture(perform: open)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(card.spokenLabel)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { copy() }
                .accessibilityAction(named: Text("Edit")) { router.flow = .edit(entry.id) }
                .accessibilityAction(named: Text("Delete")) { router.deleting = entry.id }
                .accessibilityActions {
                    if entry.otpKind == .hotp { Button("New code") { model.nextCounter(entry.id) } }
                    // Dragging, without the drag.
                    Button("Move up") { step(-1) }
                    Button("Move down") { step(1) }
                }
        }
    }

    private func copy() {
        router.selected = entry.id
        model.tap(entry.id)
    }

    private func step(_ by: Int) {
        let list = model.live
        guard let from = list.firstIndex(where: { $0.id == entry.id }) else { return }
        model.reorder(from: from, to: by < 0 ? from - 1 : from + 2)
    }

    /// The card away from the code. With two columns, the right one already shows the code and its Edit row.
    private func open() {
        if twoColumns { router.selected = entry.id } else { router.flow = .edit(entry.id) }
    }
}

private extension View {
    func cardRow() -> some View {
        listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
}

/// Sits above the list, scrolls with it, and can be hidden for a while. Never a popup.
private struct BackupNotice: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router

    var body: some View {
        if model.noticeHiddenUntil < Date() {
            switch model.backup.status {
            case .off:
                notice(.warning, icon: .warning, title: "Your codes have no backup",
                       message: "If you lose this device, nobody can get them back.", action: "Set up backup", days: 14) {
                    router.openBackupSetup(hasSecrets: model.hasSecrets)
                }
            case .failed:
                notice(.error, icon: .retry, title: "Last backup failed",
                       message: "Your codes are still safe on this device.", action: "Try again", days: 1) {
                    Task { try? await model.backup.write(model.records) }
                }
            case .onDevice:
                notice(.warning, icon: .iphone, title: "Your backup is only on this device",
                       message: "Save a copy somewhere else too.", action: "Save a copy", days: 14) {
                    router.exportFromNotice()
                }
            case .unknown:
                notice(.warning, icon: .iphone, title: "Check where your backup is",
                       message: "We can't tell if it survives losing this device.", action: "Save a copy", days: 30) {
                    router.exportFromNotice()
                }
            case .safe:
                EmptyView()
            }
        }
    }

    private func notice(_ kind: BannerKind, icon: Icon, title: LocalizedStringKey, message: LocalizedStringKey,
                        action: LocalizedStringKey, days: Int, run: @escaping () -> Void) -> some View {
        HStack(alignment: .top, spacing: 10) {
            WDIcon(icon, 18).foregroundStyle(kind.iconColor)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).wdFont(14, .semibold)
                Text(message).wdFont(13).foregroundStyle(WD.textSoft)
                Button(action: run) {
                    HStack(spacing: 4) {
                        Text(action).wdFont(14, .semibold)
                        WDIcon(.chevronRight, 12)
                    }
                    .frame(minHeight: 32)
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
            Button {
                model.noticeHiddenUntil = Date().addingTimeInterval(Double(days) * 86_400)
            } label: {
                WDIcon(.close, 16).foregroundStyle(WD.textSoft).frame(width: 32, height: 32).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Hide this notice")
        }
        .bannerBackground(kind)
    }
}
