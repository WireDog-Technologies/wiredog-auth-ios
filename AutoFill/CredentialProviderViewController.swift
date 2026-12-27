import AuthenticationServices
import SwiftUI
import WAuthCore

/// Offers codes to the keyboard and to Safari. It only reads the list, and only on iOS 18 and later.
final class CredentialProviderViewController: ASCredentialProviderViewController {
    private let state = PickerState()
    /// A code waiting for the person to unlock.
    private var pending: (any ASCredentialRequest)?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(WD.bg)
    }

    // Face ID can only be asked for once the screen is up. The system calls `prepareInterface…` before that.
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard let request = pending else { return }
        pending = nil
        Task {
            guard await DeviceAuth.ask(String(localized: "Fill in your code")) else { return cancel(.userCanceled) }
            complete(request)
        }
    }

    override func prepareOneTimeCodeCredentialList(for serviceIdentifiers: [ASCredentialServiceIdentifier]) {
        // The list can be empty, and then every code is shown with no warning.
        state.sites = serviceIdentifiers.map { identifier in
            identifier.type == .URL ? URL(string: identifier.identifier)?.host ?? identifier.identifier
                                    : identifier.identifier
        }
        present()
    }

    override func provideCredentialWithoutUserInteraction(for credentialRequest: any ASCredentialRequest) {
        // With app lock on, the person has to unlock first.
        guard !AppGroup.defaults.bool(forKey: SettingsKey.appLock) else {
            return cancel(.userInteractionRequired)
        }
        complete(credentialRequest)
    }

    override func prepareInterfaceToProvideCredential(for credentialRequest: any ASCredentialRequest) {
        pending = credentialRequest
        show(PrivacyCover())
    }

    private func complete(_ request: any ASCredentialRequest) {
        let store = AppGroup.makeStore()
        guard !AppGroup.isErasing, (try? store.load()) != nil,
              let id = request.credentialIdentity.recordIdentifier.flatMap(UUID.init(uuidString:)),
              let entry = store.records.first(where: { $0.id == id && $0.isLive }) else {
            return cancel(.credentialIdentityNotFound)
        }
        fill(entry)
    }

    private func fill(_ entry: Entry) {
        guard entry.otpKind == .totp, let code = entry.code(at: Date()) else { return cancel(.failed) }
        extensionContext.completeOneTimeCodeRequest(using: ASOneTimeCodeCredential(code: code))
    }

    private func cancel(_ code: ASExtensionError.Code) {
        extensionContext.cancelRequest(withError: ASExtensionError(code))
    }

    private func present() {
        show(PickerView(state: state, choose: { [weak self] in self?.fill($0) },
                        cancel: { [weak self] in self?.cancel(.userCanceled) }))
    }

    private func show<Content: View>(_ view: Content) {
        let host = UIHostingController(rootView: view)
        host.overrideUserInterfaceStyle = .dark
        addChild(host)
        host.view.frame = self.view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        self.view.addSubview(host.view)
        host.didMove(toParent: self)
    }
}
