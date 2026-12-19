import AppKit
import SwiftUI

/// A panel that can take keyboard focus, for the sign-in fields.
final class IslandPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// The TokenRings icon in the menu bar. Clicking it drops a small black
/// island out of the menu bar with one ring per service.
///
/// The panel is sized once when it opens and never changes size while the
/// pointer is inside, so hovering can't make it jump.
@MainActor
final class IslandController: NSObject {
    private let store: Store
    private let item: NSStatusItem
    private let panel: IslandPanel
    private var monitors: [Any] = []
    private var tracker: Timer?
    private var leftAt: Date?

    init(store: Store) {
        self.store = store
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        panel = IslandPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        super.init()
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .popUpMenu
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        let host = NSHostingView(rootView: IslandView(close: { [weak self] in self?.close() })
            .environmentObject(store))
        host.sizingOptions = []
        panel.contentView = host

        if let button = item.button {
            button.image = tokenRingsIcon()
            button.target = self
            button.action = #selector(toggle)
            button.setAccessibilityLabel("TokenRings")
            button.toolTip = "TokenRings"
        }
    }

    @objc private func toggle() {
        store.islandOpen ? close() : open()
    }

    func open() {
        guard let button = item.button, let window = button.window,
              let screen = window.screen ?? NSScreen.main else { return }
        let size = IslandView.size(for: store.phase)
        let anchor = window.convertToScreen(button.convert(button.bounds, to: nil))
        let x = min(max(anchor.midX - size.width / 2, screen.frame.minX + 6),
                    screen.frame.maxX - size.width - 6)
        let top = screen.visibleFrame.maxY
        panel.setFrame(NSRect(x: x, y: top - size.height, width: size.width, height: size.height), display: true)
        panel.orderFrontRegardless()
        if store.phase != .ready {
            NSApp.activate()
            panel.makeKey()
        }
        button.highlight(true)
        Task { await store.refreshLocal() }
        withAnimation(.spring(duration: 0.42, bounce: 0.24)) { store.islandOpen = true }

        // Close shortly after the pointer leaves the island and the icon.
        leftAt = nil
        tracker?.invalidate()
        let t = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.trackPointer() }
        }
        RunLoop.main.add(t, forMode: .common)
        tracker = t

        // Close on a click anywhere else, or on Escape.
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] e in
            if e.keyCode == 53 {
                MainActor.assumeIsolated { self?.close() }
                return nil
            }
            return e
        }) { monitors.append(m) }
    }

    /// Closes the island once the pointer has been outside it, and outside
    /// the menu bar icon, for a moment. The sign-in form stays put, so the
    /// pointer can wander while you type.
    private func trackPointer() {
        guard store.islandOpen, store.phase == .ready else { leftAt = nil; return }
        let mouse = NSEvent.mouseLocation
        var keep = panel.frame.insetBy(dx: -8, dy: -8)
        if let button = item.button, let window = button.window {
            keep = keep.union(window.convertToScreen(button.convert(button.bounds, to: nil)).insetBy(dx: -4, dy: -4))
        }
        if keep.contains(mouse) {
            leftAt = nil
        } else if let t = leftAt {
            if Date().timeIntervalSince(t) > 0.4 { close() }
        } else {
            leftAt = Date()
        }
    }

    func close() {
        guard store.islandOpen else { return }
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
        tracker?.invalidate()
        tracker = nil
        item.button?.highlight(false)
        withAnimation(.spring(duration: 0.28, bounce: 0)) {
            store.islandOpen = false
            store.hovered = nil
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self, !self.store.islandOpen else { return }
            self.panel.orderOut(nil)
        }
    }
}

/// The island itself: it grows out of the menu bar when opened.
struct IslandView: View {
    @EnvironmentObject var store: Store
    var close: () -> Void = {}

    static func size(for phase: Store.Phase) -> NSSize {
        switch phase {
        case .ready: NSSize(width: 300, height: 214)
        case .signedOut: NSSize(width: 300, height: 200)
        default: NSSize(width: 300, height: 140)
        }
    }

    private var shape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(topLeadingRadius: 10, bottomLeadingRadius: 28,
                               bottomTrailingRadius: 28, topTrailingRadius: 10, style: .continuous)
    }

    var body: some View {
        let open = store.islandOpen
        let full = Self.size(for: store.phase)
        content
            .frame(width: full.width, height: full.height, alignment: .top)
            .opacity(open ? 1 : 0)
            .frame(width: open ? full.width : 110, height: open ? full.height : 10, alignment: .top)
            .background(shape.fill(Color.black))
            .clipShape(shape)
            .opacity(open ? 1 : 0)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private var content: some View {
        switch store.phase {
        case .ready: IslandRings(close: close)
        case .signedOut:
            SignInForm()
                .padding(.horizontal, 18)
                .padding(.top, 16)
        case .notOwner:
            VStack(spacing: 8) {
                Text("This account isn't the owner").font(.callout.weight(.semibold))
                Text("Sign in with the account that owns this TokenRings database.")
                    .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Button("Sign out") { Task { await store.signOut() } }
            }
            .padding(18)
        case .starting:
            ProgressView().padding(.top, 50)
        }
    }
}

/// The three rings, a detail line for the hovered one, and a few actions.
struct IslandRings: View {
    @EnvironmentObject var store: Store
    var close: () -> Void

    private var hoveredRing: Ring? { store.rings.first { $0.id == store.hovered } }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 26) {
                ForEach(store.rings) { ring in
                    ringItem(ring)
                }
            }
            .padding(.top, 18)

            detail
                .frame(height: 60)
                .padding(.top, 10)

            Spacer(minLength: 0)

            footer
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
        }
        .foregroundStyle(.white)
    }

    private func ringItem(_ ring: Ring) -> some View {
        let lit = store.hovered == ring.id
        return VStack(spacing: 5) {
            RingGauge(ratio: ring.ratio, tint: ring.tint, service: ring.service, size: 48, lineWidth: 4)
                .scaleEffect(lit ? 1.08 : 1)
            Text(store.formats.ringLabel(ring))
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(lit ? 1 : 0.7))
        }
        .opacity(store.hovered == nil || lit ? 1 : 0.45)
        .contentShape(Rectangle())
        .onHover { inside in
            withAnimation(.snappy(duration: 0.2)) {
                if inside { store.hovered = ring.id } else if store.hovered == ring.id { store.hovered = nil }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(ring.display_name): \(store.formats.tokens(ring.total_tokens)) of \(store.formats.tokens(ring.token_budget)) tokens used")
    }

    @ViewBuilder private var detail: some View {
        if let r = hoveredRing {
            VStack(spacing: 3) {
                Text(r.display_name)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(r.tint)
                Text("\(store.formats.tokens(r.total_tokens)) / \(store.formats.tokens(r.token_budget)) tokens")
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text(subline(r))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.white.opacity(0.5))
            }
            .id(r.id)
            .transition(.opacity)
        } else {
            let used = store.rings.reduce(Int64(0)) { $0 + $1.total_tokens }
            let budget = store.rings.reduce(Int64(0)) { $0 + $1.token_budget }
            VStack(spacing: 3) {
                Text("\(store.formats.tokens(used)) / \(store.formats.tokens(budget)) tokens")
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text("Hover a ring for details")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.white.opacity(0.5))
            }
            .transition(.opacity)
        }
    }

    private func subline(_ r: Ring) -> String {
        var parts = ["\(store.formats.tokens(r.tokens_left)) left"]
        if let d = r.resetDate { parts.append("resets \(d.formatted(.dateTime.month(.abbreviated).day()))") }
        parts.append(r.has_local_data ? "from Claude Code" : r.sourceLabel.lowercased())
        return parts.joined(separator: " · ")
    }

    private var footer: some View {
        HStack(spacing: 6) {
            if let t = store.lastLoaded {
                Text("Updated \(t, style: .relative) ago")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.4))
            }
            Spacer()
            iconButton(store.isSyncing ? "hourglass" : "arrow.clockwise", "Refresh") {
                Task {
                    await store.refreshLocal()
                    await store.syncNow()
                }
            }
            .disabled(store.isSyncing)
            iconButton("gearshape.fill", "Settings") {
                close()
                SettingsWindow.shared.show(store: store)
            }
            iconButton("power", "Quit TokenRings") { NSApp.terminate(nil) }
        }
    }

    private func iconButton(_ symbol: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.7))
                .frame(width: 24, height: 24)
                .background(Circle().fill(Color.white.opacity(0.1)))
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

/// The menu bar icon: three small rings, drawn as a template so it follows
/// the menu bar's light or dark look.
@MainActor
func tokenRingsIcon() -> NSImage {
    let ring = Circle().stroke(Color.black, lineWidth: 1.6).frame(width: 8.5, height: 8.5)
    let view = ZStack {
        ring.offset(x: 0, y: -3.6)
        ring.offset(x: -4, y: 3)
        ring.offset(x: 4, y: 3)
    }
    .frame(width: 18, height: 18)

    let renderer = ImageRenderer(content: view)
    renderer.scale = 2
    let image = renderer.nsImage ?? NSImage(systemSymbolName: "circle.circle", accessibilityDescription: nil)!
    image.isTemplate = true
    image.accessibilityDescription = "TokenRings"
    return image
}
