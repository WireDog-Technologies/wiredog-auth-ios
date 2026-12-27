import AuthenticationServices
import WAuthCore

/// Tells iOS which sites have a code, so the keyboard can offer it. The list stays on the device, in the
/// system's AutoFill store, and is only filled once the user turns AutoFill on for this app.
@MainActor
enum AutoFillIdentities {
    private static var updating: Task<Void, Never>?

    static func update(_ records: [Entry]) {
        #if DEMO_DATA
        // Demo codes never reach the system's AutoFill list.
        if Demo.screen != nil { return }
        #endif
        guard #available(iOS 18.0, *) else { return }
        let identities: [ASOneTimeCodeCredentialIdentity] = records.flatMap { entry in
            guard entry.isLive, entry.isUsable, entry.otpKind == .totp else { return [ASOneTimeCodeCredentialIdentity]() }
            return entry.autoFillSites.map { domain in
                ASOneTimeCodeCredentialIdentity(
                    serviceIdentifier: ASCredentialServiceIdentifier(identifier: domain, type: .domain),
                    label: entry.account.isEmpty ? entry.title : entry.account,
                    recordIdentifier: entry.id.uuidString)
            }
        }
        // One at a time, so an older list never lands on top of a newer one.
        let previous = updating
        updating = Task {
            await previous?.value
            guard await ASCredentialIdentityStore.shared.state().isEnabled else { return }
            try? await ASCredentialIdentityStore.shared.replaceCredentialIdentities(identities)
        }
    }

    static func removeAll() async throws {
        #if DEMO_DATA
        if Demo.screen != nil { return }
        #endif
        await updating?.value
        guard await ASCredentialIdentityStore.shared.state().isEnabled else { return }
        _ = try await ASCredentialIdentityStore.shared.removeAllCredentialIdentities()
    }
}
