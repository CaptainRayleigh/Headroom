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

        // The design's notch (228 × 33), then this Mac's real one.
        let frame = NSRect(x: 0, y: 0, width: 1280, height: 800)
        let canvas = NSSize(width: 480, height: 340)
        store.islandOpen = true
        for (label, g) in [("design", NotchGeometry(screenFrame: frame, notchWidth: 228, notchHeight: 33, hasNotch: true)),
                           ("mac", NotchGeometry.current())] {
            store.notch = g
            for s in Service.allCases {
                store.selected = s
                render(NotchRoot().environmentObject(store), size: canvas, background: .darkGray,
                       to: dir.appendingPathComponent("notch-\(label)-\(s.rawValue).png"))
            }
        }
        store.selected = .anthropic

        for section in SettingsSection.allCases {
            render(SettingsView(section: section).environmentObject(store), size: SettingsView.size,
                   background: NSColor(Palette.window), to: dir.appendingPathComponent("settings-\(section.rawValue).png"))
        }

        let signedOut = Store()
        signedOut.phase = .signedOut
        signedOut.islandOpen = true
        signedOut.notch = NotchGeometry.current()
        render(NotchRoot().environmentObject(signedOut), size: NSSize(width: 480, height: 340),
               background: NSColor(white: 0.18, alpha: 1), to: dir.appendingPathComponent("notch-signed-out.png"))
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
