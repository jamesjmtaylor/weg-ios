import SwiftUI

@main
struct WEGApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            CatalogRootView()
        }
    }
}
