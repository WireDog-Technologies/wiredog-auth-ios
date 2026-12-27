import SwiftUI

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

/// Design tokens, with the same names as WireDog Private Messenger. Dark theme only.
enum WD {
    /// The widest a form or settings screen gets on an iPad or a Mac.
    static let columnWidth: CGFloat = 560
    static let bg = Color(hex: 0x0F141A)
    static let card = Color(hex: 0x1A1F29)
    static let secondary = Color(hex: 0x242B36)
    static let border = Color(hex: 0x2B3640)
    static let divider = Color(hex: 0x3A4350)
    static let outline = Color(hex: 0x4A5563)
    static let blue = Color(hex: 0x4A91E3)
    static let green = Color(hex: 0x2ECC71)
    static let yellow = Color(hex: 0xF29C12)
    static let red = Color(hex: 0xE84C3C)
    /// Lighter red for text, so it passes contrast on dark backgrounds.
    static let redText = Color(hex: 0xFF6B5C)
    static let text2 = Color(hex: 0x8F949F)
    static let textSoft = Color(hex: 0xC9CDD6)
    /// Dark text used on blue, green and yellow fills.
    static let ink = Color(hex: 0x0B1017)
    static let alertBackground = Color(hex: 0x2A313D)
    static let scannerBackground = Color(hex: 0x05080B)

    static let primaryGradient = LinearGradient(
        stops: [.init(color: Color(hex: 0xFF0000), location: 0),
                .init(color: Color(hex: 0xE60000), location: 0.5),
                .init(color: Color(hex: 0x690202), location: 1)],
        startPoint: .top, endPoint: .bottom)

    static let linkGradient = LinearGradient(
        colors: [Color(hex: 0xFF5A4A), Color(hex: 0xFF1F1F)],
        startPoint: .top, endPoint: .bottom)

    static let monoFontName = "Iosevka Term Extended"

    /// Messenger's seven avatar colors, for letter tiles.
    static let tiles: [UInt32] = [0x6A4BC4, 0x2F6F9F, 0xA8501C, 0x8B3A6B, 0x9A5B14, 0x1F7A5C, 0x5A6372]
}

/// Design point sizes that still grow with Dynamic Type.
private struct WDFontModifier: ViewModifier {
    @ScaledMetric private var size: CGFloat
    private let weight: Font.Weight
    private let mono: Bool

    init(size: CGFloat, weight: Font.Weight, mono: Bool) {
        _size = ScaledMetric(wrappedValue: size, relativeTo: .body)
        self.weight = weight
        self.mono = mono
    }

    func body(content: Content) -> some View {
        // The mono font has one weight, so no fake bold is applied to it.
        content.font(mono
            ? Font.custom(WD.monoFontName, fixedSize: size)
            : Font.system(size: size, weight: weight))
    }
}

extension View {
    func wdFont(_ size: CGFloat, _ weight: Font.Weight = .regular) -> some View {
        modifier(WDFontModifier(size: size, weight: weight, mono: false))
    }

    /// Codes, setup keys and password words.
    func wdMono(_ size: CGFloat) -> some View {
        modifier(WDFontModifier(size: size, weight: .regular, mono: true))
    }

    /// Centers a column of the usual width on large screens.
    func wdColumn() -> some View {
        frame(maxWidth: WD.columnWidth).frame(maxWidth: .infinity)
    }
}
