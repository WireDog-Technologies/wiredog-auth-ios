import SwiftUI

/// Offered once, after the first code is added.
struct AutoFillOfferScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var working = false

    var body: some View {
        ActionScreen {
            Hero(icon: .autofill, title: "Turn on AutoFill",
                 message: "Your codes can appear above the keyboard, so you don't have to copy them.")
            Footnote(text: "You can change this later in Settings.", centered: true)
        } actions: {
            Button("Turn on") {
                working = true
                Task {
                    await AutoFillSettings.turnOn()
                    await model.refreshAutoFill()
                    router.flow = nil
                }
            }
            .buttonStyle(.wdPrimary)
            .disabled(working)
            LinkButton(title: "Not now") { router.flow = nil }
        }
    }
}
