import SwiftUI
import WAuthCore

/// Moving codes: the old device's side.
struct MoveSendFlow: View {
    private enum Step {
        case scan, check(Transfer.Offer), confirm(Transfer.Offer), show([String])
    }

    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var step = Step.scan
    @State private var tooMany = false

    var body: some View {
        content
            .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
            .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    @ViewBuilder private var content: some View {
        switch step {
        case .scan:
            VStack(spacing: 8) {
                SheetBar(title: "Move to a new device", closeIcon: true, onCancel: { router.flow = nil })
                if model.live.isEmpty {
                    Hero(icon: .qr, color: WD.text2, title: "No codes to move").frame(maxHeight: .infinity)
                } else {
                    ScannerArea(instruction: "Scan the code on your new device.") { text in
                        guard case .scan = step, let offer = Transfer.Offer(text) else { return }
                        step = .check(offer)
                    }
                    Banner(kind: .warning, text: tooMany ? "There are too many codes to move this way. Export an encrypted file instead."
                                                         : "Only scan a device you're holding.", margin: 20)
                        .padding(.bottom, 12)
                }
            }
            .background(WD.scannerBackground)
        case .check(let offer):
            ActionScreen {
                Hero(icon: DeviceAuth.icon, title: "Check that it's you",
                     message: "\(DeviceAuth.name) comes first, so nobody else can move your codes.")
            } actions: {
                Button {
                    Task {
                        if await router.unlock(String(localized: "Move your codes")) { step = .confirm(offer) }
                    }
                } label: {
                    IconLabel(title: "Use \(DeviceAuth.name)", icon: DeviceAuth.icon)
                }
                .buttonStyle(.wdPrimary)
                Button("Cancel") { router.flow = nil }.buttonStyle(.wdSecondary)
            }
        case .confirm(let offer):
            WD.scannerBackground.ignoresSafeArea()
                .overlay {
                    AlertPanel(content: WDAlertContent(
                        title: "Move \(model.live.count) codes to this new device?",
                        message: "Only scan a device you're holding. Anyone who gets these codes can use them.",
                        confirmTitle: "Move codes"),
                        onCancel: { router.flow = nil },
                        onConfirm: {
                            Task {
                                guard await router.stillUnlocked(String(localized: "Move your codes")) else { return }
                                if let parts = try? Transfer.parts(for: model.records, offer: offer) {
                                    step = .show(parts)
                                } else {
                                    tooMany = true
                                    step = .scan
                                }
                            }
                        })
                }
        case .show(let parts):
            MovingPictures(parts: parts) { router.flow = nil }
        }
    }
}

private struct MovingPictures: View {
    let parts: [String]
    var onDone: () -> Void

    var body: some View {
        ActionScreen {
            Text("Point your new device here").wdFont(24, .bold)
            TimelineView(.periodic(from: .now, by: 0.5)) { context in
                let index = Int(context.date.timeIntervalSinceReferenceDate * 2) % max(parts.count, 1)
                VStack(spacing: 14) {
                    QRCard(text: parts[index], side: 310)
                    Text("Picture \(index + 1) of \(parts.count)").wdFont(17, .semibold)
                }
            }
            Text("Keep this up until your new device says it has every code.")
                .wdFont(15).foregroundStyle(WD.textSoft).multilineTextAlignment(.center).padding(.horizontal, 40)
        } actions: {
            // There is no way back from the new device, so the person says when it's finished.
            Button("Done") { onDone() }.buttonStyle(.wdSecondary)
        }
    }
}

/// Moving codes: the new device's side.
struct MoveReceiveFlow: View {
    private enum Step { case show, scan, done(Int), stopped }

    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var step = Step.show
    @State private var receiver = Transfer.Receiver(offer: Transfer.Offer())
    @State private var lastPart = Date()
    @State private var failed = false

    var body: some View {
        content
            .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
            .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    @ViewBuilder private var content: some View {
        switch step {
        case .show:
            VStack(spacing: 0) {
                NavBar(backTitle: "Back", onBack: { router.flow = nil })
                ActionScreen(centered: false) {
                    Text("Move from my old device").wdFont(28, .bold).multilineTextAlignment(.center)
                    QRCard(text: receiver.offer.text)
                    Text("Scan this with your old device").wdFont(17, .semibold)
                    VStack(alignment: .leading, spacing: 14) {
                        NumberedStep(number: 1, text: "Open WireDog Auth on your old device.")
                        NumberedStep(number: 2, text: "Go to Settings, then Move to a new device.")
                        NumberedStep(number: 3, text: "Scan this code.")
                    }
                    .padding(.horizontal, 24)
                    Text("Works offline. Nothing is sent to us.").wdFont(13).foregroundStyle(WD.text2)
                } actions: {
                    Button("Next: scan your old device") { step = .scan }.buttonStyle(.wdPrimary)
                }
            }
        case .scan:
            VStack(spacing: 12) {
                SheetBar(title: "Getting your codes", closeIcon: true, onCancel: { step = .stopped })
                ScannerArea(instruction: "") { text in receive(text) }
                if receiver.total > 0 {
                    Text("\(receiver.codesSoFar) of \(receiver.codeCount) codes").wdFont(24, .bold)
                    ProgressBar(fraction: Double(receiver.received) / Double(receiver.total)).padding(.horizontal, 28)
                }
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(receiver.total > 0 && context.date.timeIntervalSince(lastPart) > 3
                         ? "The camera lost the picture. Point at your old device again."
                         : "Keep pointing at your old device.")
                        .wdFont(16)
                        .foregroundStyle(WD.textSoft)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                }
                if failed {
                    Banner(kind: .error, text: "Those codes couldn't be opened. Start again on both devices.", margin: 20)
                }
                Button("Cancel") { step = .stopped }.buttonStyle(.wdSecondary)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 12)
            }
            .background(WD.scannerBackground)
        case .done(let count):
            ActionScreen {
                Hero(icon: .checkCircle, color: WD.green, title: "\(count) codes moved",
                     message: "Check one before you erase your old device. Your old device still has its codes too.")
            } actions: {
                Button("See my codes") { finish() }.buttonStyle(.wdPrimary)
                if !model.backup.isOn {
                    LinkButton(title: "Set up backup") {
                        model.onboarded = true
                        router.openBackupSetup(hasSecrets: model.hasSecrets)
                    }
                }
            }
        case .stopped:
            ActionScreen {
                Hero(icon: .close, color: WD.text2, title: "Move stopped",
                     message: "No codes were added to this device. They are all still on your old device.")
            } actions: {
                Button("Start again") {
                    receiver = Transfer.Receiver(offer: Transfer.Offer())
                    failed = false
                    step = .show
                }
                .buttonStyle(.wdPrimary)
                LinkButton(title: "Not now") { router.flow = nil }
            }
        }
    }

    private func receive(_ text: String) {
        guard case .scan = step, receiver.accept(text) else { return }
        lastPart = Date()
        guard receiver.isComplete else { return }
        guard let records = try? receiver.records() else {
            failed = true
            receiver = Transfer.Receiver(offer: receiver.offer)
            return
        }
        if let result = model.addIncoming(records) {
            step = .done(result.added.count + result.alreadyHere.count)
        }
    }

    private func finish() {
        model.onboarded = true
        router.flow = nil
    }
}

struct NumberedStep: View {
    let number: Int
    let text: LocalizedStringKey

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(verbatim: "\(number)")
                .wdFont(14, .bold)
                .frame(width: 26, height: 26)
                .background(WD.secondary, in: Circle())
            Text(text).wdFont(17).foregroundStyle(WD.textSoft)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}
