import SwiftUI
import WAuthCore

/// A built-in logo on its brand color, or the first letter on a tile color.
struct SiteIcon: View {
    private let name: String
    private let websites: [String]
    private let size: CGFloat

    init(_ entry: Entry, size: CGFloat = 36) {
        name = entry.title
        websites = entry.autoFillSites
        self.size = size
    }

    var body: some View {
        // Logos and colors from Simple Icons, CC0. The logos are their owners' trademarks.
        if let logo = SiteDirectory.shared.logo(websites: websites, name: name), let color = UInt32(logo.color, radix: 16) {
            Circle()
                .fill(Color(hex: color))
                .frame(width: size, height: size)
                .overlay {
                    Image("brand-" + logo.slug)
                        .resizable()
                        .scaledToFit()
                        .foregroundStyle(logo.ink ? WD.ink : .white)
                        .frame(width: size * 0.52, height: size * 0.52)
                }
                // A ring, so dark brand colors don't vanish into the card.
                .overlay { Circle().strokeBorder(WD.outline, lineWidth: Self.isDark(color) ? 1 : 0) }
                .accessibilityHidden(true)
        } else {
            Circle()
                .fill(Color(hex: Self.tile(for: name)))
                .frame(width: size, height: size)
                .overlay {
                    Text(verbatim: String(name.prefix(1)).uppercased())
                        .font(.system(size: size * 0.42, weight: .bold))
                        .foregroundStyle(.white)
                }
                .accessibilityHidden(true)
        }
    }

    static func tile(for name: String) -> UInt32 {
        let sum = name.lowercased().unicodeScalars.reduce(0) { $0 &+ Int($1.value) }
        return WD.tiles[sum % WD.tiles.count]
    }

    private static func isDark(_ hex: UInt32) -> Bool {
        let r = (hex >> 16) & 0xFF, g = (hex >> 8) & 0xFF, b = hex & 0xFF
        return r * 3 + g * 6 + b < 600
    }
}
