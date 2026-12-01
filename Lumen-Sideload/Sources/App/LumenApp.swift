import SwiftUI

@main
struct LumenApp: App {
    @StateObject private var library = AppLibrary()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(library)
                .tint(Theme.accent)
                .preferredColorScheme(.light)
        }
    }
}
