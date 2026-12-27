import UIKit
import UniformTypeIdentifiers

enum Clipboard {
    /// Stays on this device (no Universal Clipboard) and clears itself after a minute.
    static func copy(_ code: String) {
        UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier: code]],
                                      options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(60)])
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        UIAccessibility.post(notification: .announcement, argument: String(localized: "Copied"))
    }
}
