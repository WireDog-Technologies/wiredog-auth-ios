import AuthenticationServices

/// Whether code AutoFill is on, and the two ways to change it. Code AutoFill starts with iOS 18.
@MainActor
enum AutoFillSettings {
    static var isSupported: Bool {
        if #available(iOS 18.0, *) { return true }
        return false
    }

    static func isOn() async -> Bool { await ASCredentialIdentityStore.shared.state().isEnabled }

    /// Asks in a system prompt, without leaving the app.
    static func turnOn() async {
        guard #available(iOS 18.0, *) else { return }
        // Keeps the app switcher cover from hiding the prompt.
        DeviceAuth.isAsking = true
        defer { DeviceAuth.isAsking = false }
        let asked = ContinuousClock.now
        let on = await ASSettingsHelper.requestToTurnOnCredentialProviderExtension()
        // A "no" this fast wasn't a person's: nothing was shown, so go to the system page instead.
        if !on && asked.duration(to: .now) < .seconds(1) { openSystemPage() }
    }

    /// The system page where AutoFill is turned on or off.
    static func openSystemPage() {
        Task { try? await ASSettingsHelper.openCredentialProviderAppSettings() }
    }
}
