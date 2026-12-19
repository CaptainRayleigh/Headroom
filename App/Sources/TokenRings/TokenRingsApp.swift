import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = Store()
    private var island: IslandController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        island = IslandController(store: store)
        store.start()
        if let dir = Snapshot.directory {
            Task { await Snapshot.run(store: store, to: dir) }
        }
    }
}

@main
struct TokenRingsApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    // Everything lives in the menu bar island; this scene only satisfies SwiftUI.
    var body: some Scene {
        Settings { EmptyView() }
    }
}
