import SwiftUI

enum HelpTopic: CaseIterable, Hashable {
    case codes, newDevice, lost, password, privacy

    var title: LocalizedStringKey {
        switch self {
        case .codes: return "My codes don't work"
        case .newDevice: return "I'm getting a new device"
        case .lost: return "I lost my device"
        case .password: return "I forgot my backup password"
        case .privacy: return "What WireDog can see"
        }
    }

    enum Block {
        case text(LocalizedStringKey), heading(LocalizedStringKey), step(Int, LocalizedStringKey)
    }

    /// The facts come from `scenarios.md`. All but the first article still need a copy review.
    var blocks: [Block] {
        switch self {
        case .codes:
            return [
                .text("Codes depend on the time. If your device's clock is even a minute off, websites turn them down."),
                .heading("Set the clock"),
                .step(1, "Open the Settings app."), .step(2, "Tap General, then Date & Time."),
                .step(3, "Turn on Set Automatically."),
                .heading("Only one site turns you down?"),
                .text("Check that you picked the right account. If it still fails, use that site's recovery codes, then set up 2FA there again."),
            ]
        case .newDevice:
            return [
                .text("Keep your old device until you've checked a code on the new one."),
                .heading("Move your codes"),
                .step(1, "On the new device, install the app and choose Move from my old device."),
                .step(2, "On the old device, go to Settings, then Move to a new device."),
                .step(3, "Scan, then check one code on a website."),
                .heading("No working camera?"),
                .text("On the old device, export an encrypted file. On the new one, choose Restore or import."),
            ]
        case .lost:
            return [
                .heading("If you have a backup somewhere else"),
                .step(1, "Install the app on another device."), .step(2, "Choose Restore or import, then your backup file."),
                .step(3, "Enter your backup password."),
                .heading("If you don't"),
                .text("Your codes can't be recovered, by us or anyone else. Sign in to each site with its recovery codes, or ask its support to reset 2FA."),
                .heading("If the device was stolen"),
                .text("Use Apple's Find My to lock or erase it, and reset 2FA on your important sites."),
            ]
        case .password:
            return [
                .text("Nobody can recover a backup password, including us."),
                .heading("If you still have your device"),
                .text("Go to Settings, then Backup, then Change backup password. A new backup is written with the new password."),
                .heading("If you've lost the device too"),
                .text("The backup can't be opened. Use each site's recovery codes."),
            ]
        case .privacy:
            return [
                .text("Nothing from this app. This version has no account, no server, no analytics and no crash reporting."),
                .text("Your codes stay on this device, and in the backup folder you choose. Backup files are encrypted with your password."),
                .text("If you choose a cloud folder, that company stores the encrypted file."),
                .text("If you turn on AutoFill, iOS keeps a list of your sites and account names on this device."),
            ]
        }
    }
}

struct HelpScreen: View {
    @Environment(Router.self) private var router

    var body: some View {
        VStack(spacing: 0) {
            PageBar(title: "Help")
            ScrollView { HelpList { router.open(.article($0)) } }
        }
    }
}

struct HelpList: View {
    var select: (HelpTopic) -> Void

    var body: some View {
        ListGroup {
            ForEach(HelpTopic.allCases, id: \.self) { topic in
                Row(title: topic.title) { select(topic) }
            }
        }
        .padding(.top, 4)
    }
}

struct ArticleScreen: View {
    let topic: HelpTopic

    var body: some View {
        VStack(spacing: 0) {
            PageBar(back: "Help")
            ArticleBody(topic: topic)
        }
    }
}

struct ArticleBody: View {
    let topic: HelpTopic

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(topic.title).wdFont(28, .bold).accessibilityAddTraits(.isHeader)
                ForEach(Array(topic.blocks.enumerated()), id: \.offset) { _, block in
                    switch block {
                    case .text(let text): Text(text).wdFont(17).lineSpacing(3).foregroundStyle(WD.textSoft)
                    case .heading(let text): Text(text).wdFont(17, .semibold).padding(.top, 8)
                    case .step(let number, let text): NumberedStep(number: number, text: text)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
    }
}

/// Help from a screen that has no Settings behind it, such as "codes can't be opened".
struct HelpFlow: View {
    @Environment(Router.self) private var router
    @State private var topic: HelpTopic?

    var body: some View {
        VStack(spacing: 0) {
            if let topic {
                NavBar(backTitle: "Help", onBack: { self.topic = nil })
                ArticleBody(topic: topic)
            } else {
                NavBar(title: "Help", backTitle: "Back", onBack: { router.flow = nil })
                ScrollView { HelpList { topic = $0 } }
            }
        }
        .wdColumn()
    }
}
