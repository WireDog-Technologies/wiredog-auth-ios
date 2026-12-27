import SwiftUI
import WAuthCore

/// The right-hand column on an iPad or a Mac (design board 09).
struct DetailScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router

    var body: some View {
        if let entry = model.entry(router.selected) {
            ScrollView {
                VStack(spacing: 14) {
                    SiteIcon(entry, size: 72)
                    Text(verbatim: entry.title).wdFont(28, .bold)
                    if !entry.subtitle.isEmpty { Text(verbatim: entry.subtitle).wdFont(17).foregroundStyle(WD.text2) }
                    EverySecond { date in large(entry, date) }
                    Button { model.copy(entry.id) } label: {
                        IconLabel(title: model.copiedID == entry.id ? "Copied" : "Copy code",
                                  icon: model.copiedID == entry.id ? .check : .copy)
                    }
                    .buttonStyle(.wdPrimary)
                    if entry.otpKind == .hotp {
                        Button { model.nextCounter(entry.id) } label: { IconLabel(title: "New code", icon: .retry) }
                            .buttonStyle(.wdTonal)
                    }
                    ListGroup(margin: 0) {
                        Row(icon: .edit, title: "Edit") { router.flow = .edit(entry.id) }
                        Row(icon: .qr, title: "Show QR code") { router.reveal(entry.id, qr: true) }
                        Row(icon: .trash, title: "Delete", accessory: nil, destructive: true) { router.deleting = entry.id }
                    }
                    .padding(.top, 4)
                }
                .frame(maxWidth: 376)
                .frame(maxWidth: .infinity)
                .padding(24)
                .padding(.top, 60)
            }
        } else {
            Hero(icon: .qr, color: WD.text2, title: "No code selected", message: "Choose a code on the left.")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder private func large(_ entry: Entry, _ date: Date) -> some View {
        let seconds = OTP.secondsLeft(at: date, period: max(entry.period, 1))
        VStack(spacing: 10) {
            if model.isHidden(entry.id) {
                Button("Tap to show") { model.revealed.insert(entry.id) }.wdFont(20).padding(.vertical, 20)
            } else if let code = entry.code(at: date) {
                Text(verbatim: OTP.split(code))
                    .wdMono(64)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .foregroundStyle(entry.otpKind == .totp && seconds <= 5 ? WD.yellow : .white)
            }
            if entry.otpKind == .totp {
                CountdownBlocks(seconds: seconds, period: entry.period, height: 6)
                HStack {
                    Text("\(seconds) seconds left")
                    Spacer()
                    if !model.isHidden(entry.id), let next = entry.nextCode(at: date) {
                        Text("Next")
                        Text(verbatim: OTP.split(next)).wdMono(16)
                    }
                }
                .wdFont(15)
                .foregroundStyle(WD.text2)
            }
        }
        .padding(.bottom, 4)
    }
}
