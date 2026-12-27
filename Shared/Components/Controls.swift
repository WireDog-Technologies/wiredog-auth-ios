import SwiftUI

// From WireDog Private Messenger, with localizable titles.

struct WDButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, tonal, destructive }

    var kind: Kind
    /// 40 pt tall, 15 pt text, hugging its label.
    var compact = false

    @Environment(\.isEnabled) var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(WDButtonLabelStyle())
            .wdFont(compact ? 15 : 17, .semibold)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(kind == .destructive ? WD.ink : .white)
            .padding(.horizontal, compact ? 16 : 8)
            .frame(maxWidth: compact ? nil : .infinity)
            .frame(minHeight: compact ? 40 : 50)
            .background { background }
            .overlay {
                if kind == .secondary {
                    RoundedRectangle(cornerRadius: 8).strokeBorder(WD.outline, lineWidth: 1.5)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
            .opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.4)
    }

    @ViewBuilder private var background: some View {
        switch kind {
        case .primary: WD.primaryGradient
        case .secondary: Color.clear
        case .tonal: WD.secondary
        case .destructive: WD.red
        }
    }
}

private struct WDButtonLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            configuration.icon
            configuration.title
        }
    }
}

extension ButtonStyle where Self == WDButtonStyle {
    static var wdPrimary: WDButtonStyle { .init(kind: .primary) }
    static var wdSecondary: WDButtonStyle { .init(kind: .secondary) }
    static var wdTonal: WDButtonStyle { .init(kind: .tonal) }
    static var wdDestructive: WDButtonStyle { .init(kind: .destructive) }
}

struct IconLabel: View {
    let title: LocalizedStringKey
    let icon: Icon
    var size: CGFloat = 20

    var body: some View {
        Label { Text(title) } icon: { WDIcon(icon, size) }
    }
}

/// Red gradient text link, for quiet choices such as "Not now".
struct LinkButton: View {
    let title: LocalizedStringKey
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .wdFont(16, .semibold)
                .foregroundStyle(WD.linkGradient)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// The design's 51 x 31 switch.
struct WDToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 12) {
            configuration.label
            Spacer(minLength: 0)
            Capsule()
                .fill(configuration.isOn ? WD.green : WD.divider)
                .frame(width: 51, height: 31)
                .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                    Circle().fill(.white).frame(width: 27, height: 27).padding(2)
                }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(.easeInOut(duration: 0.18)) { configuration.isOn.toggle() }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(configuration.isOn ? Text("On") : Text("Off"))
        .accessibilityAction { configuration.isOn.toggle() }
    }
}

enum FieldState {
    case normal, focused, valid, invalid

    var borderColor: Color {
        switch self {
        case .normal: return WD.border
        case .focused: return WD.blue
        case .valid: return WD.green
        case .invalid: return WD.red
        }
    }
}

extension View {
    func wdField(_ state: FieldState = .normal) -> some View {
        self
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(WD.secondary, in: RoundedRectangle(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(state.borderColor, lineWidth: 1) }
    }
}

struct SearchField: View {
    @Binding var text: String
    var focused: FocusState<Bool>.Binding
    var hint: String? = nil

    var body: some View {
        HStack(spacing: 8) {
            WDIcon(.search, 18).foregroundStyle(WD.text2)
            TextField("Search", text: $text)
                .wdFont(16)
                .focused(focused)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            if !text.isEmpty {
                Button { text = "" } label: {
                    WDIcon(.close, 16).foregroundStyle(WD.text2).frame(width: 32, height: 32).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            } else if let hint {
                Text(verbatim: hint).wdFont(13).foregroundStyle(WD.text2)
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 44)
        .background(WD.secondary, in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8).strokeBorder(focused.wrappedValue ? WD.blue : WD.border, lineWidth: 1)
        }
    }
}
