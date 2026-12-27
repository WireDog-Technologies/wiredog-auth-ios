import SwiftUI
import WAuthCore

/// The signature of the app (design board 02).
struct CodeCard: View {
    let entry: Entry
    let date: Date
    var hidden = false
    var copied = false
    var selected = false
    var showNext = true
    /// For counter codes, which have no timer.
    var onNewCode: (() -> Void)? = nil
    /// A tap on the code itself. Without it the digits take no taps of their own, as in AutoFill.
    var onCopy: (() -> Void)? = nil

    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var codeSize: CGFloat = 42

    private var code: String? { entry.code(at: date) }
    private var timed: Bool { entry.otpKind != .hotp }
    private var seconds: Int { OTP.secondsLeft(at: date, period: max(entry.period, 1)) }
    private var soon: Bool { timed && seconds <= 5 }

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize { stacked } else { regular }
        }
        .padding(.top, 10)
        .padding(.horizontal, 14)
        .padding(.bottom, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(copied ? WD.green.opacity(0.14) : .clear)
        .background(WD.card)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(copied ? WD.green : selected ? WD.blue : WD.border,
                              lineWidth: selected ? 2 : copied ? 1.5 : 1)
        }
        .contentShape(Rectangle())
    }

    private var regular: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                icon
                VStack(alignment: .leading, spacing: 0) {
                    title(16)
                    if !entry.subtitle.isEmpty {
                        Text(verbatim: entry.subtitle).wdFont(14).foregroundStyle(WD.text2).lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                if timed {
                    Text("\(seconds)s")
                        .wdFont(15, soon ? .bold : .regular)
                        .foregroundStyle(soon ? WD.yellow : WD.textSoft)
                        .frame(maxHeight: 36, alignment: .top)
                }
            }
            HStack(alignment: .bottom) {
                tappable(digits(codeSize))
                Spacer(minLength: 8)
                trailing
            }
            if timed { CountdownBlocks(seconds: seconds, period: entry.period) }
        }
    }

    /// The largest text sizes: everything stacks and nothing is cut off.
    private var stacked: some View {
        VStack(alignment: .leading, spacing: 10) {
            icon
            title(16)
            if !entry.subtitle.isEmpty { Text(verbatim: entry.subtitle).wdFont(14).foregroundStyle(WD.text2) }
            if timed { Text("\(seconds) seconds left").wdFont(14, soon ? .bold : .regular).foregroundStyle(soon ? WD.yellow : WD.textSoft) }
            tappable(digits(codeSize)).frame(maxWidth: .infinity, alignment: .leading)
            trailing
            if timed { CountdownBlocks(seconds: seconds, period: entry.period) }
        }
    }

    @ViewBuilder private var icon: some View {
        if copied {
            Circle().fill(WD.green).frame(width: 36, height: 36)
                .overlay { WDIcon(.check, 20, weight: .bold).foregroundStyle(WD.ink) }
        } else {
            SiteIcon(entry)
        }
    }

    private func title(_ size: CGFloat) -> some View {
        HStack(spacing: 6) {
            Text(verbatim: entry.title).wdFont(size, .semibold).lineLimit(typeSize.isAccessibilitySize ? nil : 1)
            if entry.pinned { WDIcon(.pin, 13).foregroundStyle(WD.text2) }
        }
    }

    @ViewBuilder private func tappable(_ content: some View) -> some View {
        if let onCopy {
            content.contentShape(Rectangle()).onTapGesture(perform: onCopy)
        } else {
            content
        }
    }

    @ViewBuilder private func digits(_ size: CGFloat) -> some View {
        // Only a usable entry has a sensible number of digits to draw.
        if hidden && entry.isUsable {
            HStack(spacing: 8) {
                ForEach(0..<entry.digits, id: \.self) { i in
                    Circle().fill(WD.text2).frame(width: 14, height: 14)
                        .padding(.leading, i == entry.digits / 2 ? 10 : 0)
                }
            }
            .frame(minHeight: size * 1.1)
        } else if let code {
            let cut = code.count / 2
            HStack(spacing: size * 0.3) {
                Text(verbatim: String(code.prefix(cut)))
                Text(verbatim: String(code.dropFirst(cut)))
            }
            .font(.custom(WD.monoFontName, fixedSize: size))
            .fontWeight(soon ? .bold : .regular)
            .foregroundStyle(soon ? WD.yellow : .white)
            .lineLimit(1)
            .minimumScaleFactor(0.4)
        } else {
            Text("Update the app to use this code").wdFont(14).foregroundStyle(WD.yellow)
                .frame(minHeight: size * 1.1)
        }
    }

    @ViewBuilder private var trailing: some View {
        if copied {
            HStack(spacing: 4) {
                WDIcon(.check, 14, weight: .bold)
                Text("Copied").wdFont(14, .semibold)
            }
            .foregroundStyle(WD.green)
        } else if hidden {
            tappable(Text("Tap to show").wdFont(13).foregroundStyle(WD.text2))
        } else if !timed, let onNewCode {
            Button(action: onNewCode) { IconLabel(title: "New code", icon: .retry, size: 16) }
                .buttonStyle(WDButtonStyle(kind: .tonal, compact: true))
        } else if showNext, let next = entry.nextCode(at: date) {
            VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: 0) {
                Text("Next").wdFont(13)
                Text(verbatim: OTP.split(next)).wdMono(15)
            }
            .foregroundStyle(WD.text2)
        }
    }

    /// Site, account, the digits one by one, then the time left. Not announced every second.
    var spokenLabel: String {
        var parts = [entry.title, entry.subtitle]
        if hidden {
            parts.append(String(localized: "Code hidden"))
        } else if let code {
            parts.append(code.map(String.init).joined(separator: " "))
        }
        if timed { parts.append(String(localized: "\(seconds) seconds left")) }
        return parts.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

/// Six blocks, each a sixth of the code's life. They step once a second, with no animation.
struct CountdownBlocks: View {
    let seconds: Int
    let period: Int
    var height: CGFloat = 4

    var body: some View {
        let lit = Int((Double(seconds) * 6 / Double(max(period, 1))).rounded(.up))
        HStack(spacing: 4) {
            ForEach(0..<6, id: \.self) { i in
                Capsule()
                    .fill(i < lit ? (seconds <= 5 ? WD.yellow : WD.blue) : WD.divider)
                    .frame(height: height)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Redraws its content on each new second.
struct EverySecond<Content: View>: View {
    @ViewBuilder var content: (Date) -> Content

    var body: some View {
        TimelineView(.periodic(from: Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded(.down)), by: 1)) {
            content($0.date)
        }
    }
}
