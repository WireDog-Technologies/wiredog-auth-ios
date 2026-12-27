import Observation
import SwiftUI
import WAuthCore

@Observable
final class PickerState {
    /// Every address the system sent for the page or app. Sometimes none.
    var sites: [String] = []
}

/// The code for this site first, then all of them.
struct PickerView: View {
    let state: PickerState
    var choose: (Entry) -> Void
    var cancel: () -> Void

    @State private var entries: [Entry] = []
    @State private var query = ""
    @State private var unlocked = false
    @State private var unreadable = false
    @FocusState private var searching: Bool

    var body: some View {
        VStack(spacing: 8) {
            SheetBar(title: "Codes", onCancel: cancel)
            if unreadable {
                Hero(icon: .warning, color: WD.redText, title: "Your codes can't be opened",
                     message: "Open WireDog Auth to fix this.")
                    .frame(maxHeight: .infinity)
            } else if !unlocked {
                Spacer()
                Image("LogoDog").resizable().scaledToFit().frame(height: 144).accessibilityHidden(true)
                Spacer()
                Button { Task { await unlock() } } label: {
                    IconLabel(title: "Unlock with \(DeviceAuth.name)", icon: DeviceAuth.icon)
                }
                .buttonStyle(.wdPrimary)
                .padding(20)
            } else {
                SearchField(text: $query, focused: $searching).padding(.horizontal, 16)
                list
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(WD.bg.ignoresSafeArea())
        .foregroundStyle(.white)
        .task { await unlock() }
    }

    private var list: some View {
        let suggested = query.isEmpty ? entries.filter { matched($0) != nil } : []
        // Named after the address that matched, which need not be the first one sent.
        let site = suggested.first.flatMap(matched) ?? state.sites.first
        let rest = entries.filter { entry in
            guard !suggested.contains(where: { $0.id == entry.id }) else { return false }
            return query.isEmpty || entry.issuer.localizedCaseInsensitiveContains(query)
                || entry.account.localizedCaseInsensitiveContains(query)
        }
        return ScrollView {
            LazyVStack(spacing: 8) {
                if let site, !suggested.isEmpty {
                    SectionHeader(title: "Suggested for \(site)")
                    ForEach(suggested) { card($0) }
                } else if let site, query.isEmpty {
                    Banner(kind: .info, text: "No code matches \(site). Only use a code if you trust this site.", margin: 0)
                }
                if !rest.isEmpty {
                    SectionHeader(title: "All codes")
                    ForEach(rest) { card($0) }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
    }

    private func card(_ entry: Entry) -> some View {
        Button { choose(entry) } label: {
            EverySecond { date in
                CodeCard(entry: entry, date: date, hidden: AppGroup.defaults.bool(forKey: SettingsKey.hideCodes))
            }
        }
        .buttonStyle(.plain)
    }

    /// The first address sent that this code is for.
    private func matched(_ entry: Entry) -> String? { Website.match(state.sites, entry.autoFillSites) }

    private func unlock() async {
        if AppGroup.defaults.bool(forKey: SettingsKey.appLock),
           !(await DeviceAuth.ask(String(localized: "Open your codes"))) { return }
        guard !AppGroup.isErasing else {
            unreadable = true
            return
        }
        let store = AppGroup.makeStore()
        do {
            try store.load()
        } catch {
            unreadable = true
            return
        }
        entries = store.records.filter { $0.isLive && $0.otpKind == .totp && $0.isUsable }.sorted(by: Merge.order)
        unlocked = true
    }
}
