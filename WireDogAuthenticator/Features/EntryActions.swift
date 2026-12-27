import SwiftUI
import WAuthCore

/// Shown over the list on every size of screen.
private struct CodeOverlays: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router

    func body(content: Content) -> some View {
        @Bindable var router = router
        content
            .overlay(alignment: .bottom) {
                if let id = router.trashed, let entry = model.records.first(where: { $0.id == id }) {
                    UndoBar(name: entry.title) {
                        model.putBack(id)
                        router.trashed = nil
                    }
                    .task(id: id) {
                        try? await Task.sleep(for: .seconds(6))
                        if !Task.isCancelled { router.trashed = nil }
                    }
                }
            }
            .deleteConfirmation($router.deleting)
    }
}

extension View {
    func codeOverlays() -> some View { modifier(CodeOverlays()) }

    func deleteConfirmation(_ id: Binding<UUID?>, then: @escaping () -> Void = {}) -> some View {
        modifier(DeleteConfirmation(id: id, then: then))
    }
}

private struct DeleteConfirmation: ViewModifier {
    @Binding var id: UUID?
    let then: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router

    func body(content: Content) -> some View {
        content
            .bottomSheet(item: $id) { target in
                if let entry = model.entry(target) {
                    DeletePanel(entry: entry, onCancel: { id = nil }) {
                        model.moveToTrash(target)
                        router.trashed = target
                        if router.selected == target { router.selected = model.live.first?.id }
                        id = nil
                        then()
                    }
                }
            }
            // The keyboard would cover the sheet.
            .onChange(of: id) { _, id in
                guard id != nil else { return }
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            }
    }
}

/// The warning, then the button that moves the code.
private struct DeletePanel: View {
    let entry: Entry
    var onCancel: () -> Void
    var onConfirm: () -> Void

    @AccessibilityFocusState private var titleFocused: Bool

    var body: some View {
        SheetPanel {
            // On a short screen or with large text the warning scrolls, and the buttons stay.
            ViewThatFits(in: .vertical) {
                warning
                ScrollView { warning }
            }
            VStack(spacing: 8) {
                Button(action: onConfirm) { IconLabel(title: "Move to Trash", icon: .trash) }.buttonStyle(.wdDestructive)
                Button("Cancel", action: onCancel).buttonStyle(.wdSecondary)
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
        }
        .foregroundStyle(.white)
        .accessibilityAddTraits(.isModal)
        .task { titleFocused = true }
    }

    private var warning: some View {
        VStack(spacing: 16) {
            VStack(spacing: 10) {
                SiteIcon(entry, size: 56)
                VStack(spacing: 2) {
                    Text("Delete \(entry.title)?").wdFont(22, .bold)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityFocused($titleFocused)
                    if !entry.subtitle.isEmpty { Text(verbatim: entry.subtitle).wdFont(15).foregroundStyle(WD.text2) }
                }
                .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            ListGroup {
                fact(.warning, WD.yellow, "Turn off 2FA on \(entry.title) first", "If it is still on, you could be locked out.")
                fact(.timer, WD.text2, "30 days in Trash", "You can put the code back until then.")
            }
        }
    }

    private func fact(_ icon: Icon, _ color: Color, _ title: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 14) {
            WDIcon(icon, 24).foregroundStyle(color)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).wdFont(16, .semibold)
                Text(detail).wdFont(15).foregroundStyle(WD.textSoft)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 6)
        .listRow()
        .accessibilityElement(children: .combine)
    }
}

private struct UndoBar: View {
    let name: String
    var undo: () -> Void

    @AccessibilityFocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 12) {
            WDIcon(.trash, 22).foregroundStyle(WD.textSoft)
            VStack(alignment: .leading, spacing: 0) {
                Text("\(name) moved to Trash").wdFont(15, .semibold).lineLimit(2)
                Text("Kept for 30 days").wdFont(13).foregroundStyle(WD.text2)
            }
            .accessibilityElement(children: .combine)
            .accessibilityFocused($focused)
            Spacer(minLength: 0)
            Button(action: undo) {
                IconLabel(title: "Undo", icon: .undo, size: 16)
                    .wdFont(15, .semibold)
                    .foregroundStyle(WD.ink)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .background(WD.blue, in: RoundedRectangle(cornerRadius: 8))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, 14)
        .padding([.vertical, .trailing], 8)
        .background(WD.alertBackground, in: RoundedRectangle(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(WD.outline, lineWidth: 1) }
        .frame(maxWidth: WD.columnWidth)
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
        .task { focused = true }
    }
}
