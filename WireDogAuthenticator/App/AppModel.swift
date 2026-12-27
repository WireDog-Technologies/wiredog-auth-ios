import Observation
import SwiftUI
import WAuthCore

/// Screens read this, and only the store below it.
@MainActor @Observable
final class AppModel {
    private let store: VaultStore
    private let keys: KeyStore
    private let defaults = AppGroup.defaults
    private(set) var install: UUID
    let backup: BackupService

    private(set) var records: [Entry] = []
    /// Set when the list can't be opened. The app then shows the problem screen and never an empty list.
    private(set) var problem: VaultError?
    var saveFailed = false { didSet { if saveFailed { reviewGate.noteProblem() } } }

    @ObservationIgnored private var reviewGate = ReviewGate(defaults: AppGroup.defaults)
    /// A code was just added, so the next return to the list is a good moment to ask for a rating.
    @ObservationIgnored private var justAdded = false

    /// From the moment the person confirms until everything is gone. Nothing is read or saved meanwhile.
    private(set) var erasing: Bool
    private(set) var eraseFailed = false
    private var eraseRunning = false

    var onboarded: Bool { didSet { defaults.set(onboarded, forKey: SettingsKey.onboarded) } }
    var appLock: Bool { didSet { defaults.set(appLock, forKey: SettingsKey.appLock) } }
    /// Seconds after leaving the app.
    var lockDelay: Int { didSet { defaults.set(lockDelay, forKey: SettingsKey.lockDelay) } }
    var hideCodes: Bool { didSet { defaults.set(hideCodes, forKey: SettingsKey.hideCodes); revealed = [] } }
    var hideInSwitcher: Bool { didSet { defaults.set(hideInSwitcher, forKey: SettingsKey.hideInSwitcher) } }
    var noticeHiddenUntil: Date { didSet { defaults.set(noticeHiddenUntil, forKey: SettingsKey.noticeHiddenUntil) } }

    /// Nil until the system has been asked, and below iOS 18.
    private(set) var autoFillOn: Bool?

    /// Codes shown by a tap while "hide codes" is on.
    var revealed: Set<UUID> = []
    private(set) var copiedID: UUID?
    private var copyTask: Task<Void, Never>?

    init(store: VaultStore = AppGroup.makeStore(), keys: KeyStore = KeychainStore()) {
        self.store = store
        self.keys = keys
        erasing = AppGroup.isErasing
        let install = installID(keys)
        self.install = install
        backup = BackupService(keys: keys, install: install)
        onboarded = defaults.bool(forKey: SettingsKey.onboarded)
        appLock = defaults.bool(forKey: SettingsKey.appLock)
        lockDelay = defaults.object(forKey: SettingsKey.lockDelay) as? Int ?? 60
        hideCodes = defaults.bool(forKey: SettingsKey.hideCodes)
        hideInSwitcher = defaults.object(forKey: SettingsKey.hideInSwitcher) as? Bool ?? true
        noticeHiddenUntil = defaults.object(forKey: SettingsKey.noticeHiddenUntil) as? Date ?? .distantPast
        load()
    }

    func load() {
        guard !erasing else { return }
        do {
            try store.load()
            problem = nil
            records = store.records
            // A list carried over by Apple's transfer skips the welcome screens.
            if !records.isEmpty { onboarded = true }
            let expired = Merge.expireTrash(records, install: install)
            if expired != records { commit(expired) }
        } catch {
            problem = error as? VaultError ?? .cannotOpen
            records = []
        }
    }

    // MARK: - Reading

    var live: [Entry] {
        let entries = records.filter(\.isLive)
        return entries.filter(\.pinned).sorted(by: Merge.order) + entries.filter { !$0.pinned }.sorted(by: Merge.order)
    }

    var trash: [Entry] {
        records.filter { !$0.purged && $0.trashed != nil }.sorted { ($0.trashed ?? 0) > ($1.trashed ?? 0) }
    }

    /// Any secret at all, in the list or in Trash.
    var hasSecrets: Bool { records.contains { !$0.purged } }

    func entry(_ id: UUID?) -> Entry? { records.first { $0.id == id && $0.isLive } }

    func search(_ text: String) -> [Entry] {
        let needle = text.trimmingCharacters(in: .whitespaces)
        guard !needle.isEmpty else { return live }
        return live.filter {
            $0.issuer.localizedCaseInsensitiveContains(needle) || $0.account.localizedCaseInsensitiveContains(needle)
        }
    }

    /// An entry in the list that already makes the same codes.
    func duplicate(of entry: Entry) -> Entry? {
        live.first { $0.codeIdentity == entry.codeIdentity }
    }

    // MARK: - Changing

    @discardableResult
    private func commit(_ new: [Entry]) -> Bool {
        guard !erasing else { return false }
        do {
            try store.save(new)
        } catch {
            saveFailed = true
            return false
        }
        // The first code AutoFill can use, however it arrived.
        if !records.contains(where: Self.canAutoFill) && new.contains(where: Self.canAutoFill) {
            defaults.set(true, forKey: SettingsKey.autoFillOfferDue)
        }
        records = new
        backup.schedule(new)
        AutoFillIdentities.update(new)
        return true
    }

    private func change(_ id: UUID, _ edit: (inout Entry) -> Void) {
        var new = records
        guard let i = new.firstIndex(where: { $0.id == id }) else { return }
        edit(&new[i])
        new[i].touch(by: install)
        commit(new)
    }

    /// Adds one code from a QR code or typed key, and returns it as stored.
    @discardableResult
    func add(_ entry: Entry) -> Entry? {
        var entry = entry
        entry.origin = install
        entry.position = (records.map(\.position).max() ?? 0) + 1
        guard commit(records + [entry]) else { return nil }
        justAdded = true
        return entry
    }

    /// Restore, transfer and import. Never changes or removes a code already here.
    func addIncoming(_ incoming: [Entry]) -> Merge.Addition? {
        let result = Merge.add(incoming, to: records, install: install)
        return commit(result.records) ? result : nil
    }

    func save(_ edited: Entry) {
        change(edited.id) {
            $0.issuer = edited.issuer; $0.account = edited.account; $0.note = edited.note; $0.websites = edited.websites
            $0.pinned = edited.pinned
        }
    }

    func moveToTrash(_ id: UUID) { change(id) { $0.trashed = Date().milliseconds; $0.pinned = false } }
    func putBack(_ id: UUID) { change(id) { $0.trashed = nil } }
    func nextCounter(_ id: UUID) { change(id) { $0.advanceCounter() } }

    func deleteForGood(_ id: UUID) {
        var new = records
        guard let i = new.firstIndex(where: { $0.id == id }) else { return }
        new[i].purge(by: install)
        commit(new)
    }

    /// The person's own order, after a drag in the list. Pinned codes stay above the rest.
    func reorder(from source: Int, to destination: Int) {
        guard let move = Merge.move(live, from: source, to: destination) else { return }
        change(move.id) { $0.position = move.position }
    }

    // MARK: - Copy and reveal

    func copy(_ id: UUID) {
        guard let entry = entry(id), let code = entry.code(at: Date()) else { return }
        Clipboard.copy(code)
        withoutAnimation { copiedID = id }
        copyTask?.cancel()
        copyTask = Task {
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { copiedID = nil }
        }
    }

    /// First tap shows a hidden code, the next one copies it.
    func tap(_ id: UUID) {
        if hideCodes && !revealed.contains(id) { revealed.insert(id) } else { copy(id) }
    }

    func isHidden(_ id: UUID) -> Bool { hideCodes && !revealed.contains(id) }

    private func withoutAnimation(_ body: () -> Void) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction, body)
    }

    // MARK: - Recovery

    /// Restoring over a list that can't be opened: the old file is kept aside, never deleted.
    func setAsideUnreadableList() -> Bool {
        do {
            try store.setAsideAndReset()
            records = []
            problem = nil
            return true
        } catch {
            saveFailed = true
            return false
        }
    }

    // MARK: - Erase

    /// The person confirmed. `ErasingScreen` takes over from here, now or at the next launch.
    func beginErase() {
        defaults.set(true, forKey: SettingsKey.erasing)
        eraseFailed = false
        erasing = true
    }

    /// Removes everything this app keeps on this device. The codes and keys go first. Runs again from the
    /// start after an interruption or an error.
    func finishErase() async {
        guard erasing, !eraseRunning else { return }
        eraseRunning = true
        eraseFailed = false
        defer { eraseRunning = false }

        await backup.stop()
        copyTask?.cancel()
        copiedID = nil
        records = []
        do {
            try store.erase()
            try ExportFile.removeTemporaryCopy()
            try await AutoFillIdentities.removeAll()
        } catch {
            eraseFailed = true
            return
        }

        appLock = false
        lockDelay = 60
        hideCodes = false
        hideInSwitcher = true
        noticeHiddenUntil = .distantPast
        saveFailed = false
        problem = nil
        // A new install from here on, so new backups never replace or rotate out the old files.
        install = installID(keys)
        backup.forget(install: install)
        reviewGate.reset()
        for key in defaults.dictionaryRepresentation().keys where key != SettingsKey.erasing {
            defaults.removeObject(forKey: key)
        }
        onboarded = false
        defaults.removeObject(forKey: SettingsKey.erasing)
        erasing = false
    }

    private static func canAutoFill(_ entry: Entry) -> Bool { entry.isLive && entry.otpKind == .totp }

    // MARK: - Rating

    /// The person can see their codes.
    func noteUse() { if !live.isEmpty { reviewGate.noteUse() } }

    /// True once after a code was added.
    func takeJustAdded() -> Bool {
        defer { justAdded = false }
        return justAdded
    }

    /// Whether to ask the system for its rating prompt now. Counts as asked, whether or not the system shows it.
    func takeReviewMoment() -> Bool {
        #if DEBUG
        // The system shows its prompt every time in test builds.
        return false
        #else
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        guard onboarded, !erasing, problem == nil, !live.isEmpty, backup.status != .failed,
              reviewGate.shouldAsk(version: version) else { return false }
        reviewGate.noteAsked(version: version)
        return true
        #endif
    }

    // MARK: - AutoFill

    /// Called when the app comes back, because the person may have changed the setting.
    func refreshAutoFill() async {
        guard AutoFillSettings.isSupported else { return }
        #if DEMO_DATA
        if Demo.screen != nil { autoFillOn = true; return }
        #endif
        let on = await AutoFillSettings.isOn()
        autoFillOn = on
        if on && problem == nil && !erasing { AutoFillIdentities.update(records) }
    }

    /// True once, when it is time to offer AutoFill. Never again after that.
    func takeAutoFillOffer() async -> Bool {
        guard !erasing, AutoFillSettings.isSupported, defaults.bool(forKey: SettingsKey.autoFillOfferDue),
              !defaults.bool(forKey: SettingsKey.autoFillOffered) else { return false }
        let on = await AutoFillSettings.isOn()
        defaults.set(true, forKey: SettingsKey.autoFillOffered)
        return !on
    }

    func appBecameActive() {
        guard !erasing else { return }
        Task { await refreshAutoFill() }
        if problem == .notReady { load() }
        // While the list can't be opened, `records` is empty and says nothing about what the user has.
        guard problem == nil else { return }
        if backup.isBehind { backup.schedule(records) }
        AutoFillIdentities.update(records)
    }
}
