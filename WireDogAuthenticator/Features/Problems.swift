import SwiftUI
import WAuthCore

/// A list that can't be opened is never shown as an empty one.
struct ProblemScreen: View {
    let problem: VaultError
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router

    var body: some View {
        ActionScreen {
            switch problem {
            case .newerVersion:
                Hero(icon: .warning, color: WD.redText, title: "Update the app",
                     message: "Your codes were saved by a newer version. Nothing has been deleted.")
            case .notReady:
                Hero(icon: .lock, color: WD.text2, title: "Unlock your device",
                     message: "Your codes can be opened once the device is unlocked.")
            default:
                Hero(icon: .warning, color: WD.redText, title: "Your codes can't be opened",
                     message: "Something is wrong with the list on this device. Nothing has been deleted. You can bring your codes back from a backup.")
            }
        } actions: {
            if problem == .cannotOpen {
                Button("Restore from a backup") { router.flow = .restore }.buttonStyle(.wdPrimary)
            }
            Button("Try again") { model.load() }.buttonStyle(.wdSecondary)
            LinkButton(title: "Get help") { router.flow = .help }
            if problem == .cannotOpen {
                LinkButton(title: "Erase and start over") { router.flow = .erase }
            }
        }
    }
}

struct LockedScreen: View {
    let failed: Bool
    var unlock: () -> Void

    var body: some View {
        ActionScreen {
            Image("LogoDog").resizable().scaledToFit().frame(height: 144).accessibilityHidden(true)
            Hero(title: "Your codes are locked",
                 message: failed ? "\(DeviceAuth.name) didn't recognize you. Your codes are safe." : nil)
        } actions: {
            Button(action: unlock) {
                IconLabel(title: failed ? "Try \(DeviceAuth.name) again" : "Unlock with \(DeviceAuth.name)",
                          icon: DeviceAuth.icon)
            }
            .buttonStyle(.wdPrimary)
            // The system prompt offers the passcode by itself.
            if failed && DeviceAuth.biometryType != .none {
                Button("Use device passcode", action: unlock).buttonStyle(.wdSecondary)
            }
        }
        .foregroundStyle(.white)
        .background(WD.bg.ignoresSafeArea())
    }
}
