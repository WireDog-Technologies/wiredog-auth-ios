import SwiftUI

/// Rounded card of rows. The 1 pt spacing over the border color draws the dividers.
struct ListGroup<Content: View>: View {
    var margin: CGFloat = 16
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 1) { content }
            .background(WD.border)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .padding(.horizontal, margin)
    }
}

extension View {
    func listRow(minHeight: CGFloat = 52, fill: Color = WD.card) -> some View {
        self
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .leading)
            // A plain `.background` reaches into the safe area, which redraws the last row of a bottom sheet.
            .background(fill, ignoresSafeAreaEdges: [])
            .contentShape(Rectangle())
    }
}

/// 30 pt rounded square behind a row icon.
struct IconTile: View {
    let icon: Icon
    var color: Color = WD.blue

    var body: some View {
        WDIcon(icon, 18)
            .foregroundStyle(color)
            .frame(width: 30, height: 30)
            .background(WD.secondary, in: RoundedRectangle(cornerRadius: 7))
    }
}

/// A row with an icon, a title, an optional second line, value and chevron. Tappable when it has an action.
struct Row: View {
    var icon: Icon? = nil
    var iconColor: Color = WD.blue
    let title: LocalizedStringKey
    var subtitle: LocalizedStringKey? = nil
    var value: LocalizedStringKey? = nil
    var accessory: Icon? = .chevronRight
    var destructive = false
    var selected = false
    var action: (() -> Void)? = nil

    var body: some View {
        if let action {
            Button(action: action) { content }.buttonStyle(.plain)
        } else {
            content
        }
    }

    private var content: some View {
        HStack(spacing: 12) {
            if let icon { IconTile(icon: icon, color: destructive ? WD.redText : iconColor) }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).wdFont(17).multilineTextAlignment(.leading)
                    .foregroundStyle(destructive ? WD.redText : .white)
                if let subtitle { Text(subtitle).wdFont(13).foregroundStyle(WD.text2).multilineTextAlignment(.leading) }
            }
            Spacer(minLength: 0)
            if let value { Text(value).wdFont(16).foregroundStyle(WD.text2) }
            if let accessory { WDIcon(accessory, 16).foregroundStyle(selected ? WD.blue : WD.text2) }
        }
        // The open page is highlighted. A picked choice has only its check mark.
        .listRow(fill: selected && accessory == .chevronRight ? WD.secondary : WD.card)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct ToggleRow: View {
    let title: LocalizedStringKey
    var icon: Icon? = nil
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            HStack(spacing: 12) {
                if let icon { IconTile(icon: icon) }
                Text(title).wdFont(17)
            }
        }
        .toggleStyle(WDToggleStyle())
        .listRow(minHeight: 52)
    }
}

struct SectionHeader: View {
    let title: LocalizedStringKey

    var body: some View {
        Text(title)
            .textCase(.uppercase)
            .wdFont(13)
            .kerning(0.65)
            .foregroundStyle(WD.text2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 32)
            .padding(.top, 14)
            .padding(.bottom, 8)
            .accessibilityAddTraits(.isHeader)
    }
}

struct Footnote: View {
    let text: LocalizedStringKey
    var centered = false

    var body: some View {
        Text(text)
            .wdFont(13)
            .lineSpacing(2)
            .foregroundStyle(WD.text2)
            .multilineTextAlignment(centered ? .center : .leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
            .padding(.horizontal, 32)
            .padding(.top, 8)
            .padding(.bottom, 8)
    }
}
