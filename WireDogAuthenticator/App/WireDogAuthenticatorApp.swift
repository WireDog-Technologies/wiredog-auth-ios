import SwiftUI

/// Setup keys and backup passwords are typed here, so only Apple's keyboards are allowed.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     shouldAllowExtensionPointIdentifier identifier: UIApplication.ExtensionPointIdentifier) -> Bool {
        identifier != .keyboard
    }
}

@main
struct WireDogAuthenticatorApp: App {
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate
    #if DEMO_DATA
    @State private var model = Demo.screen.map(Demo.makeModel) ?? AppModel()
    #else
    @State private var model = AppModel()
    #endif
    @State private var router = Router()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .environment(router)
                .preferredColorScheme(.dark)
                .tint(WD.blue)
                #if DEMO_DATA
                .task { if let screen = Demo.screen { Demo.open(screen, model: model, router: router) } }
                #endif
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Add a code") { if !model.erasing && !router.locked { router.flow = .add(typing: false) } }.keyboardShortcut("n")
            }
        }
    }
}
