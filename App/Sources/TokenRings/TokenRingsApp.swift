import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = Store()
    private var strip: EdgeStripController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        strip = EdgeStripController(store: store)
        store.start()
        if let dir = Snapshot.directory {
            Task { await Snapshot.run(store: store, to: dir) }
        }
    }
}

@main
struct TokenRingsApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra {
            MenuContent().environmentObject(delegate.store)
        } label: {
            MenuLabel().environmentObject(delegate.store)
        }
        .menuBarExtraStyle(.window)
    }
}
