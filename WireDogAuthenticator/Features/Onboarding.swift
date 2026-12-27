import SwiftUI

/// Every optional step can be skipped.
struct OnboardingScreen: View {
    private enum Step { case welcome, lock, backup, setup }

    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var step = Step.welcome

    var body: some View {
        switch step {
        case .welcome: welcome
        case .lock: lock
        case .backup: backup
        case .setup:
            BackupSetupSteps(showsSteps: true) { model.onboarded = true }
        }
    }

    private var welcome: some View {
        let ownList = UIDevice.current.userInterfaceIdiom == .pad
        return ActionScreen {
            Image("LogoDog").resizable().scaledToFit().frame(height: 154).accessibilityHidden(true)
            Text("WireDog\nAuthenticator").wdFont(34, .bold).multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Text("Secure 2FA codes.\nNo account needed.")
                .wdFont(20).multilineTextAlignment(.center).padding(.horizontal, 32)
            if ownList {
                HStack(alignment: .top, spacing: 12) {
                    WDIcon(.devices, 22).foregroundStyle(WD.blue)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("This device keeps its own list.").wdFont(15, .semibold)
                        Text("Codes don't sync between devices yet. You can copy them over from another device.")
                            .wdFont(15).foregroundStyle(WD.textSoft)
                    }
                }
                .bannerBackground(.info)
                .padding(.horizontal, 20)
            }
        } actions: {
            if ownList {
                Button("Copy codes from another device") { router.flow = .moveReceive }.buttonStyle(.wdPrimary)
                Button("Start with an empty list") { step = .lock }.buttonStyle(.wdSecondary)
            } else {
                Button("Get started") { step = DeviceAuth.canLock ? .lock : .backup }.buttonStyle(.wdPrimary)
                Button("Move from my old device") { router.flow = .moveReceive }.buttonStyle(.wdSecondary)
            }
            LinkButton(title: "Restore or import") { router.flow = .importCodes }
            // Under every way in, since each one is a way of continuing.
            // The addresses are filled in on a tap: a link with its address put in by "\()" looks right but doesn't open.
            Text("By continuing you agree to the [Terms](terms) and the [Privacy Policy](privacy).")
                .environment(\.openURL, OpenURLAction { link in
                    .systemAction(link.relativeString == "terms" ? Links.terms : Links.privacy)
                })
                .wdFont(13)
                .foregroundStyle(WD.text2)
                .tint(WD.blue)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var lock: some View {
        VStack(spacing: 0) {
            StepBar(step: 1)
            ActionScreen {
                Hero(icon: DeviceAuth.icon, title: "Use \(DeviceAuth.name) to open your codes?",
                     message: "Keeps your codes private if someone picks up your unlocked device.")
            } actions: {
                Button("Turn on \(DeviceAuth.name)") {
                    Task {
                        if await DeviceAuth.ask(String(localized: "Turn on app lock")) {
                            model.appLock = true
                            step = .backup
                        }
                    }
                }
                .buttonStyle(.wdPrimary)
                LinkButton(title: "Not now") { step = .backup }
            }
        }
    }

    private var backup: some View {
        VStack(spacing: 0) {
            StepBar(step: 2)
            ActionScreen {
                Hero(icon: .cloud, title: "Back up your codes",
                     message: "If you lose this device and have no backup, nobody can get your codes back, including us.")
            } actions: {
                Button("Set up backup") { step = .setup }.buttonStyle(.wdPrimary)
                LinkButton(title: "Not now") { model.onboarded = true }
            }
        }
    }
}
