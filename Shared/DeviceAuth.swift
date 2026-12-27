import LocalAuthentication

/// Face ID, Touch ID or the device passcode.
enum DeviceAuth {
    /// True while the system prompt is up, so the app switcher cover doesn't flash behind it.
    @MainActor static var isAsking = false

    static var biometryType: LABiometryType {
        let context = LAContext()
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        return context.biometryType
    }

    static var name: String {
        switch biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        case .opticID: return "Optic ID"
        default: return String(localized: "your passcode")
        }
    }

    static var icon: Icon {
        switch biometryType {
        case .faceID: return .faceID
        case .touchID: return .touchID
        default: return .passcode
        }
    }

    static var canLock: Bool { LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) }

    /// The system offers the passcode by itself when a face or fingerprint fails.
    @MainActor static func ask(_ reason: String) async -> Bool {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            // A device with no passcode can't be asked. Refusing would lock the user out of their own codes.
            return (error as? LAError)?.code == .passcodeNotSet
        }
        isAsking = true
        defer { isAsking = false }
        return (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }
}
