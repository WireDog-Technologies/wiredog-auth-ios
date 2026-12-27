import StoreKit
import SwiftUI
import WAuthCore

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.requestReview) private var requestReview

    @State private var lockWindow = LockWindow()
    @State private var failedToUnlock = false
    /// Not the clock on the wall, which anyone holding the device can set back.
    @State private var leftAt: ContinuousClock.Instant?

    var body: some View {
        @Bindable var model = model
        ZStack {
            WD.bg.ignoresSafeArea()
            if model.erasing {
                ErasingScreen()
            } else if let problem = model.problem {
                ProblemScreen(problem: problem)
            } else if !model.onboarded {
                OnboardingScreen()
            } else {
                MainScreen()
            }
        }
        .foregroundStyle(.white)
        // Also stops keyboard shortcuts, which the lock window alone does not.
        .disabled(router.locked)
        // The offer waits until the person has finished adding.
        .fullScreenCover(item: flow(swipeable: false), onDismiss: flowClosed, content: flowScreen)
        .sheet(item: flow(swipeable: true), onDismiss: flowClosed) { flow in
            flowScreen(flow).presentationDragIndicator(.visible)
        }
        .saveFailedAlert($model.saveFailed)
        .onAppear {
            offerAutoFill()
            if model.appLock && model.onboarded && !model.erasing {
                router.locked = true
                syncCover(scenePhase)
                Task { await unlock() }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background:
                if model.appLock && leftAt == nil { leftAt = .now }
                if model.appLock && model.lockDelay == 0 && !model.erasing { router.locked = true }
                model.revealed = []
                router.leftApp()
            case .active:
                if let leftAt, model.appLock, !model.erasing, leftAt.duration(to: .now) >= .seconds(model.lockDelay) {
                    router.locked = true
                }
                leftAt = nil
                model.appBecameActive()
                if !router.locked { model.noteUse() }
                if router.locked && !failedToUnlock && !DeviceAuth.isAsking { Task { await unlock() } }
            default:
                break
            }
            syncCover(phase)
        }
        .onChange(of: router.locked) { _, locked in
            syncCover(scenePhase)
            if !locked && scenePhase == .active { model.noteUse() }
        }
        .onChange(of: router.settingsOpen) { _, open in if !open { askForReview() } }
        .onChange(of: failedToUnlock) { _, _ in syncCover(scenePhase) }
    }

    private func flowScreen(_ flow: Flow) -> some View {
        FlowScreen(flow: flow)
            .disabled(router.locked)
            // Handed down by name: on a Mac a presented screen can miss the shared objects.
            .environment(model)
            .environment(router)
            .foregroundStyle(.white)
    }

    /// The open flow, if it is shown this way. On an iPhone, Edit is a sheet that can be swiped away.
    private func flow(swipeable: Bool) -> Binding<Flow?> {
        func matches(_ flow: Flow?) -> Bool {
            guard let flow else { return false }
            if case .edit = flow { return swipeable == (UIDevice.current.userInterfaceIdiom == .phone) }
            return !swipeable
        }
        return Binding {
            matches(router.flow) ? router.flow : nil
        } set: { new in
            // A sheet that is closing must not close the flow that took its place.
            if new != nil || matches(router.flow) { router.flow = new }
        }
    }

    private func flowClosed() {
        offerAutoFill()
        if model.takeJustAdded() { askForReview() }
    }

    /// Only after the person has finished something: added a code, or left Settings. Never on opening the app, when
    /// they are here for a code and in a hurry. `ReviewGate` decides whether it is time at all.
    private func askForReview() {
        Task {
            try? await Task.sleep(for: .seconds(1))
            guard scenePhase == .active, !router.locked, router.flow == nil, !router.settingsOpen,
                  router.deleting == nil, model.takeReviewMoment() else { return }
            requestReview()
        }
    }

    private func offerAutoFill() {
        Task {
            guard model.onboarded, model.problem == nil, await model.takeAutoFillOffer(), router.flow == nil else { return }
            router.flow = .autoFillOffer
        }
    }

    private func unlock() async {
        guard router.locked else { return }
        if await DeviceAuth.ask(String(localized: "Open your codes")) {
            router.locked = false
            failedToUnlock = false
        } else {
            failedToUnlock = true
        }
    }

    private func syncCover(_ phase: ScenePhase) {
        if router.locked {
            lockWindow.show(LockedScreen(failed: failedToUnlock) { Task { await unlock() } }, takesInput: true)
        } else if phase != .active && model.hideInSwitcher && !DeviceAuth.isAsking {
            lockWindow.show(PrivacyCover())
        } else {
            lockWindow.hide()
        }
    }
}

/// One column on a phone or a narrow window, two on an iPad or a Mac.
private struct MainScreen: View {
    @Environment(Router.self) private var router
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        layout
            .codeOverlays()
    }

    @ViewBuilder private var layout: some View {
        if sizeClass == .regular {
            HStack(spacing: 0) {
                Group {
                    if router.settingsOpen { SettingsHome() } else { CodeListScreen(twoColumns: true) }
                }
                .frame(width: 380)
                Rectangle().fill(WD.divider).frame(width: 1).ignoresSafeArea()
                Group {
                    if router.settingsOpen {
                        // The first page sits at the root of the right-hand column, so it has no back button.
                        NavigationStack(path: detailPath) {
                            PageScreen(page: router.path.first ?? .backup, root: true)
                                .navigationDestination(for: Page.self) { PageScreen(page: $0) }
                        }
                        .id(router.path.first ?? .backup)
                    } else {
                        DetailScreen()
                    }
                }
                .frame(maxWidth: .infinity)
            }
        } else {
            NavigationStack(path: compactPath) {
                CodeListScreen(twoColumns: false)
                    .toolbar(.hidden, for: .navigationBar)
                    .navigationDestination(for: CompactPage.self) { page in
                        switch page {
                        case .settings: SettingsHome().screen()
                        case .page(let page): PageScreen(page: page)
                        }
                    }
            }
        }
    }

    private var detailPath: Binding<[Page]> {
        Binding {
            Array(router.path.dropFirst())
        } set: { new in
            router.path = [router.path.first ?? .backup] + new
        }
    }

    private enum CompactPage: Hashable { case settings, page(Page) }

    private var compactPath: Binding<[CompactPage]> {
        Binding {
            router.settingsOpen ? [.settings] + router.path.map(CompactPage.page) : []
        } set: { new in
            router.settingsOpen = !new.isEmpty
            router.path = new.compactMap { if case .page(let page) = $0 { return page } else { return nil } }
        }
    }
}

extension View {
    /// A pushed screen: the app's background, and no system navigation bar.
    func screen() -> some View {
        self
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(WD.bg.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
    }
}

struct PageScreen: View {
    let page: Page
    /// The first page of the right-hand column has nowhere to go back to.
    var root = false

    var body: some View {
        Group {
            switch page {
            case .backup: BackupSettingsScreen()
            case .appLock: AppLockScreen()
            case .lockDelay: LockDelayScreen()
            case .trash: TrashScreen()
            case .imports: ImportScreen()
            case .importSteps(let source): ImportStepsScreen(source: source)
            case .export: ExportScreen()
            case .exportEncrypted: ExportEncryptedScreen()
            case .help: HelpScreen()
            case .article(let topic): ArticleScreen(topic: topic)
            case .more: MoreScreen()
            case .about: AboutScreen()
            case .licenses: LicensesScreen()
            case .license(let license): LicenseScreen(license: license)
            }
        }
        .wdColumn()
        .screen()
        .environment(\.isRootPage, root)
    }
}

struct FlowScreen: View {
    let flow: Flow
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Group {
            switch flow {
            case .add(let typing): AddCodeFlow(typing: typing)
            case .edit(let id): EditScreen(id: id)
            case .reveal(let id, let qr): RevealScreen(id: id, qr: qr)
            case .backupSetup: BackupSetupFlow()
            case .changePassword: ChangePasswordScreen()
            case .moveSend: MoveSendFlow()
            case .moveReceive: MoveReceiveFlow()
            case .restore: RestoreFlow()
            case .importCodes: ImportFlow()
            case .help: HelpFlow()
            case .autoFillOffer: AutoFillOfferScreen()
            case .erase: EraseScreen()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(WD.bg.ignoresSafeArea())
        // A full-screen task covers the root view, so it needs the alert itself.
        .saveFailedAlert($model.saveFailed)
    }
}

private extension View {
    func saveFailedAlert(_ isPresented: Binding<Bool>) -> some View {
        wdAlert(isPresented: isPresented,
                WDAlertContent(title: "Couldn't save",
                               message: "Your change wasn't saved. Your codes are as they were. Check that the device has free space.",
                               confirmTitle: "OK", cancelTitle: nil, destructive: false)) {}
    }
}

private struct IsRootPageKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var isRootPage: Bool {
        get { self[IsRootPageKey.self] }
        set { self[IsRootPageKey.self] = newValue }
    }
}

/// The bar of a page inside Settings.
struct PageBar: View {
    var title: LocalizedStringKey = ""
    var back: LocalizedStringKey = "Settings"
    @Environment(Router.self) private var router
    @Environment(\.isRootPage) private var isRoot
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavBar(title: title, backTitle: isRoot ? nil : back, onBack: isRoot ? nil : { dismiss() })
    }
}
