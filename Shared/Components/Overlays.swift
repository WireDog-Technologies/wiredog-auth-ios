import SwiftUI

/// Bottom sheet over a dimmed screen.
struct SheetPanel<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 6) {
            Capsule().fill(WD.outline).frame(width: 40, height: 5).padding(.bottom, 4)
            content
        }
        .padding(.top, 8)
        .padding(.bottom, 34)
        .frame(maxWidth: WD.columnWidth)
        .background(WD.secondary, in: UnevenRoundedRectangle(topLeadingRadius: 16, topTrailingRadius: 16))
    }
}

struct WDAlertContent {
    var title: LocalizedStringKey
    var message: LocalizedStringKey
    var confirmTitle: LocalizedStringKey
    var cancelTitle: LocalizedStringKey? = "Cancel"
    var destructive = true
}

/// The design's centered confirmation: the confirming button first, Cancel last.
struct AlertPanel: View {
    let content: WDAlertContent
    var onCancel: () -> Void
    var onConfirm: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()
            VStack(spacing: 0) {
                VStack(spacing: 8) {
                    Text(content.title).wdFont(18, .bold)
                    Text(content.message).wdFont(15).foregroundStyle(WD.textSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .multilineTextAlignment(.center)
                .padding(.horizontal, 18)
                .padding(.vertical, 20)

                button(content.confirmTitle, color: content.destructive ? WD.redText : WD.blue, weight: .semibold,
                       action: onConfirm)
                if let cancel = content.cancelTitle {
                    button(cancel, color: WD.blue, weight: .regular, action: onCancel)
                }
            }
            .frame(width: 290)
            .background(WD.alertBackground)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .foregroundStyle(.white)
            .accessibilityAddTraits(.isModal)
        }
    }

    private func button(_ title: LocalizedStringKey, color: Color, weight: Font.Weight,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .wdFont(17, weight)
                .foregroundStyle(color)
                .frame(maxWidth: .infinity, minHeight: 50)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .top) { Rectangle().fill(WD.border).frame(height: 1) }
    }
}

extension View {
    func bottomSheet<Item, Panel: View>(item: Binding<Item?>, @ViewBuilder panel: @escaping (Item) -> Panel) -> some View {
        overlay {
            ZStack(alignment: .bottom) {
                if let value = item.wrappedValue {
                    Color.black.opacity(0.6)
                        .onTapGesture { item.wrappedValue = nil }
                        .accessibilityLabel("Close")
                        .transition(.opacity)
                    // As one group, or parts that are laid out late show up in place before the sheet gets there.
                    panel(value).geometryGroup().transition(UIAccessibility.isReduceMotionEnabled ? AnyTransition.opacity : .move(edge: .bottom))
                }
            }
            .ignoresSafeArea()
            .animation(.easeOut(duration: 0.22), value: item.wrappedValue != nil)
        }
    }

    func wdAlert(isPresented: Binding<Bool>, _ alert: WDAlertContent, onCancel: @escaping () -> Void = {},
                 onConfirm: @escaping () -> Void) -> some View {
        overlay {
            if isPresented.wrappedValue {
                AlertPanel(content: alert,
                           onCancel: { isPresented.wrappedValue = false; onCancel() },
                           // The action runs first: it may need what closing the alert clears.
                           onConfirm: { onConfirm(); isPresented.wrappedValue = false })
            }
        }
    }
}
