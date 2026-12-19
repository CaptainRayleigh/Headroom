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
        await store.refreshLocal()
        if let c = store.rings.first(where: { $0.provider == "anthropic" }) {
            print("claude-code period=\(c.period_start) new=\(c.total_tokens) in=\(c.input_tokens) out=\(c.output_tokens) cacheRead=\(c.cache_read_tokens) replies=\(c.requests)")
        }

        let size = IslandView.size(for: .ready)
        store.islandOpen = true
        store.hovered = nil
        render(IslandView().environmentObject(store), size: size,
               background: .darkGray, to: dir.appendingPathComponent("island-open.png"))
        for ring in store.rings {
            store.hovered = ring.id
            render(IslandView().environmentObject(store), size: size, background: .darkGray,
                   to: dir.appendingPathComponent("island-hover-\(ring.provider).png"))
        }
        store.hovered = nil
        let icon = tokenRingsIcon()
        if let tiff = icon.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) {
            try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("menubar-icon.png"))
        }

        render(DisplayTab().environmentObject(store).padding(16), size: NSSize(width: 640, height: 420),
               background: .windowBackgroundColor, to: dir.appendingPathComponent("settings-sidebar.png"))
        render(ModelsTab().environmentObject(store).padding(16), size: NSSize(width: 640, height: 420),
               background: .windowBackgroundColor, to: dir.appendingPathComponent("settings-models.png"))

        let signedOut = Store()
        signedOut.phase = .signedOut
        signedOut.islandOpen = true
        render(IslandView().environmentObject(signedOut), size: IslandView.size(for: .signedOut),
               background: .darkGray, to: dir.appendingPathComponent("island-signed-out.png"))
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
