import SwiftUI

/// The lock screen and the app switcher cover live in a window of their own, above sheets, alerts and pickers.
@MainActor
final class LockWindow {
    private var window: UIWindow?
    /// The app's own window, which gets the keyboard back after an unlock.
    private weak var previous: UIWindow?
    /// Windows kept from VoiceOver while locked. SwiftUI's own `accessibilityHidden` misses the rows of a list.
    private var silenced: [UIWindow] = []

    /// `takesInput` is for the lock screen: the keyboard and VoiceOver get it and not the app underneath.
    func show<Content: View>(_ content: Content, takesInput: Bool = false) {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        guard let scene else { return }
        if window == nil {
            let new = UIWindow(windowScene: scene)
            new.windowLevel = .alert + 1
            new.overrideUserInterfaceStyle = .dark
            new.accessibilityViewIsModal = true
            window = new
        }
        let host = UIHostingController(rootView: content)
        host.view.backgroundColor = UIColor(WD.bg)
        window?.rootViewController = host
        window?.isHidden = false
        guard takesInput, let window else { return }
        for other in scene.windows where other !== window && !other.accessibilityElementsHidden {
            other.accessibilityElementsHidden = true
            silenced.append(other)
        }
        if !window.isKeyWindow {
            previous = scene.keyWindow
            window.makeKey()
        }
    }

    func hide() {
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
        silenced.forEach { $0.accessibilityElementsHidden = false }
        silenced = []
        previous?.makeKey()
        previous = nil
    }
}
