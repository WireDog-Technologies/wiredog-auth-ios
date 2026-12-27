import SwiftUI

enum BannerKind {
    case info, warning, error, success

    var tint: Color {
        switch self {
        case .info: return WD.blue
        case .warning: return WD.yellow
        case .error: return WD.red
        case .success: return WD.green
        }
    }

    var iconColor: Color { self == .error ? WD.redText : tint }

    var icon: Icon {
        switch self {
        case .info: return .info
        case .warning, .error: return .warning
        case .success: return .checkCircle
        }
    }
}

extension View {
    func bannerBackground(_ kind: BannerKind) -> some View {
        self
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(kind.tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(kind.tint.opacity(0.45), lineWidth: 1) }
    }
}

struct Banner: View {
    let kind: BannerKind
    let text: LocalizedStringKey
    var margin: CGFloat = 16

    var body: some View {
        HStack(spacing: 10) {
            WDIcon(kind.icon, 20).foregroundStyle(kind.iconColor)
            Text(text).wdFont(14).fixedSize(horizontal: false, vertical: true)
        }
        .bannerBackground(kind)
        .padding(.horizontal, margin)
        .accessibilityElement(children: .combine)
    }
}

struct ProgressBar: View {
    let fraction: Double

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(WD.secondary)
                Capsule().fill(WD.blue).frame(width: proxy.size.width * min(max(fraction, 0), 1))
            }
        }
        .frame(height: 8)
        .accessibilityElement()
        .accessibilityValue("\(Int(fraction * 100)) percent")
    }
}

/// What the app switcher shows instead of codes, and AutoFill while it asks for Face ID.
struct PrivacyCover: View {
    var body: some View {
        ZStack {
            WD.bg.ignoresSafeArea()
            Image("LogoDog").resizable().scaledToFit().frame(height: 158).accessibilityHidden(true)
        }
    }
}

/// Large circle with an icon, used on explanation and empty screens.
struct HeroCircle: View {
    let icon: Icon
    var color: Color = WD.blue
    var background: Color? = nil

    var body: some View {
        WDIcon(icon, 40)
            .foregroundStyle(color)
            .frame(width: 96, height: 96)
            .background(background ?? color.opacity(0.16), in: Circle())
    }
}

/// Circle, title and explanation, centered. Used by setup, result and problem screens.
struct Hero: View {
    var icon: Icon? = nil
    var color: Color = WD.blue
    let title: LocalizedStringKey
    var message: LocalizedStringKey? = nil

    var body: some View {
        VStack(spacing: 14) {
            if let icon { HeroCircle(icon: icon, color: color, background: color == WD.text2 ? WD.card : nil) }
            Text(title).wdFont(28, .bold).accessibilityAddTraits(.isHeader)
            if let message {
                Text(message).wdFont(17).lineSpacing(3).foregroundStyle(WD.textSoft)
            }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 16)
    }
}

/// A screen with its content in the middle and buttons at the bottom. Scrolls when the text is large.
struct ActionScreen<Content: View, Actions: View>: View {
    var centered = true
    @ViewBuilder var content: Content
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { proxy in
                ScrollView {
                    VStack(spacing: 16) { content }
                        .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: centered ? .center : .top)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            VStack(spacing: 8) { actions }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 12)
        }
        .wdColumn()
    }
}
