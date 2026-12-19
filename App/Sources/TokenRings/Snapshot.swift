import AppKit
import SwiftUI

/// `--demo --snapshot <dir>` renders the main views with demo data to PNGs
/// and quits. Handy for checking layout without clicking around.
@MainActor
enum Snapshot {
    static var directory: URL? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count else { return nil }
        return URL(fileURLWithPath: args[i + 1], isDirectory: true)
    }

    static func run(store: Store, to dir: URL) async {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? await Task.sleep(for: .milliseconds(300))

        let stripHeight = StripView.height(rows: store.rings.count)
        let fullWidth = EdgeStripController.stripWidth + EdgeStripController.cardSpace + 8

        store.hovered = nil
        render(StripView().environmentObject(store), size: NSSize(width: 68, height: stripHeight),
               background: .darkGray, to: dir.appendingPathComponent("strip-collapsed.png"))

        store.hovered = store.rings.dropFirst().first?.id
        render(StripView().environmentObject(store), size: NSSize(width: fullWidth, height: stripHeight),
               background: .darkGray, to: dir.appendingPathComponent("strip-hover.png"))
        store.hovered = nil

        for mode in RingDisplay.allCases {
            store.settings.ring_display = mode
            render(StripView().environmentObject(store), size: NSSize(width: 68, height: stripHeight),
                   background: .darkGray, to: dir.appendingPathComponent("strip-\(mode.rawValue).png"))
        }
        store.settings.ring_display = .percent

        render(MenuContent().environmentObject(store), size: NSSize(width: 320, height: 300),
               background: .windowBackgroundColor, to: dir.appendingPathComponent("menu.png"))
        render(DisplayTab().environmentObject(store).padding(16), size: NSSize(width: 640, height: 420),
               background: .windowBackgroundColor, to: dir.appendingPathComponent("settings-sidebar.png"))
        render(ModelsTab().environmentObject(store).padding(16), size: NSSize(width: 640, height: 420),
               background: .windowBackgroundColor, to: dir.appendingPathComponent("settings-models.png"))

        let signedOut = Store()
        signedOut.phase = .signedOut
        render(MenuContent().environmentObject(signedOut), size: NSSize(width: 320, height: 300),
               background: .windowBackgroundColor, to: dir.appendingPathComponent("menu-signed-out.png"))
        NSApp.terminate(nil)
    }

    private static func render<V: View>(_ view: V, size: NSSize, background: NSColor, to url: URL) {
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        window.backgroundColor = background
        window.contentView = host
        host.frame = NSRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
