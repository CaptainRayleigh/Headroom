import AppKit
import SwiftUI

/// A panel that can take keyboard focus, for the sign-in fields.
final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// Where the widget hangs: the notch on a MacBook, or the top centre of a
/// screen without one.
struct NotchGeometry: Equatable {
    var screenFrame: NSRect
    var notchWidth: CGFloat
    var notchHeight: CGFloat
    var hasNotch: Bool

    static func current() -> NotchGeometry? {
        let screen = NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main
        guard let screen else { return nil }
        let f = screen.frame
        if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea,
           screen.safeAreaInsets.top > 0 {
            return NotchGeometry(screenFrame: f, notchWidth: f.width - left.width - right.width,
                                 notchHeight: screen.safeAreaInsets.top, hasNotch: true)
        }
        // No notch: a hover zone the same size, centred in the menu bar.
        let barHeight = max(f.maxY - screen.visibleFrame.maxY, 24)
        return NotchGeometry(screenFrame: f, notchWidth: 180, notchHeight: barHeight, hasNotch: false)
    }

    /// The notch itself, in screen coordinates.
    var notchRect: NSRect {
        NSRect(x: screenFrame.midX - notchWidth / 2, y: screenFrame.maxY - notchHeight,
               width: notchWidth, height: notchHeight)
    }
}

/// Hangs the token widget from the notch. It opens while the pointer is on
/// the notch and closes shortly after the pointer leaves the widget. The
/// window never changes size while open, so hovering can't make it jump.
@MainActor
final class NotchController: NSObject {
    static let shadowRoom: CGFloat = 40

    private let store: Store
    private let panel: NotchPanel
    private var tracker: Timer?
    private var leftAt: Date?
    private var monitors: [Any] = []
    private var geometry: NotchGeometry?

    init(store: Store) {
        self.store = store
        panel = NotchPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                           backing: .buffered, defer: false)
        super.init()
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .popUpMenu
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

        let host = NSHostingView(rootView: NotchRoot().environmentObject(store))
        host.sizingOptions = []
        panel.contentView = host

        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.place() }
        }
        place()

        let t = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.track() }
        }
        RunLoop.main.add(t, forMode: .common)
        tracker = t
    }

    /// Puts the (transparent) panel at the top centre of the notch screen.
    private func place() {
        guard let g = NotchGeometry.current() else { return }
        geometry = g
        store.notch = g
        let w = NotchWidget.size(height: 0).width + Self.shadowRoom * 2
        let h = NotchWidget.maxHeight + Self.shadowRoom * 1.5
        let frame = NSRect(x: g.screenFrame.midX - w / 2, y: g.screenFrame.maxY - h, width: w, height: h)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        panel.orderFrontRegardless()
    }

    /// The part of the screen the open widget covers.
    private var widgetRect: NSRect {
        let size = NotchWidget.size(height: store.widgetHeight)
        let f = panel.frame
        return NSRect(x: f.midX - size.width / 2, y: f.maxY - size.height, width: size.width, height: size.height)
    }

    private func track() {
        guard let g = geometry else { return }
        let mouse = NSEvent.mouseLocation
        let open = store.islandOpen
        if !open {
            panel.ignoresMouseEvents = true
            // The notch, plus a sliver below it so the pointer can arrive from any side.
            if g.notchRect.insetBy(dx: -4, dy: -4).contains(mouse) { setOpen(true) }
            return
        }
        let inside = widgetRect.insetBy(dx: -10, dy: -10).contains(mouse)
            || g.notchRect.insetBy(dx: -4, dy: -4).contains(mouse)
        panel.ignoresMouseEvents = !inside
        // The sign-in form stays open while you type.
        guard store.phase == .ready else { leftAt = nil; return }
        if inside {
            leftAt = nil
        } else if let t = leftAt {
            if Date().timeIntervalSince(t) > 0.4 { setOpen(false) }
        } else {
            leftAt = Date()
        }
    }

    private func setOpen(_ open: Bool) {
        guard open != store.islandOpen else { return }
        leftAt = nil
        if open {
            place()
            if store.phase != .ready {
                NSApp.activate()
                panel.makeKey()
            }
            Task { await store.refreshLocal() }
            // Close on a click elsewhere, or on Escape.
            if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
                MainActor.assumeIsolated { self?.setOpen(false) }
            }) { monitors.append(m) }
            if let m = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] e in
                guard e.keyCode == 53 else { return e }
                MainActor.assumeIsolated { self?.setOpen(false) }
                return nil
            }) { monitors.append(m) }
        } else {
            monitors.forEach(NSEvent.removeMonitor)
            monitors.removeAll()
            panel.ignoresMouseEvents = true
        }
        withAnimation(open ? .spring(duration: 0.42, bounce: 0.22) : .spring(duration: 0.3, bounce: 0)) {
            store.islandOpen = open
        }
    }
}

/// Fills the panel and pins the widget to its top centre.
struct NotchRoot: View {
    @EnvironmentObject var store: Store

    var body: some View {
        NotchWidget()
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .environment(\.colorScheme, .dark)
    }
}

/// The widget's spacing system, on an 8-point grid. Gaps are measured to
/// the visible edges of text (cap height to baseline), not to text boxes.
enum Grid {
    /// Inside the body, around everything: sides and bottom.
    static let inset: CGFloat = 24
    /// Between sections: controls, tabs, divider, numbers, bar.
    static let section: CGFloat = 16
    /// Inside a section: label to number, bar to details.
    static let item: CGFloat = 8

    static let control: CGFloat = 24
    static let tabHeight: CGFloat = 40
    static let barHeight: CGFloat = 8
    /// The thin usage bar under each tab.
    static let tabBarHeight: CGFloat = 4
    /// Cap height of the big number; the badge beside it is exactly this tall.
    static let figureHeight: CGFloat = NSFont.systemFont(ofSize: 30, weight: .semibold).capHeight.rounded()

    static let filletRadius: CGFloat = 16
    static let shoulderRadius: CGFloat = 24
    static let cornerRadius: CGFloat = 32
}

extension View {
    /// Trims a text line's box to its cap height and baseline, so spacing
    /// around it is what you see (CSS calls this leading-trim).
    func capTrim(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> some View {
        let f = NSFont.systemFont(ofSize: size, weight: weight)
        return padding(.top, -(f.ascender - f.capHeight)).padding(.bottom, f.descender)
    }
}

private struct ColumnHeight: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// The widget from the Figma design: an extension of the notch with tabs
/// for each service, the exact token count and a budget bar.
struct NotchWidget: View {
    @EnvironmentObject var store: Store

    static let bodyWidth: CGFloat = 424
    static let contentWidth: CGFloat = bodyWidth - Grid.inset * 2
    /// The panel never resizes, so it's tall enough for any state.
    static let maxHeight: CGFloat = 400

    static func size(height: CGFloat) -> NSSize {
        NSSize(width: bodyWidth + 1, height: height)
    }

    private var notchWidth: CGFloat { store.notch?.notchWidth ?? 228 }
    private var notchHeight: CGFloat { store.notch?.notchHeight ?? 33 }

    var body: some View {
        let open = store.islandOpen
        let size = Self.size(height: store.widgetHeight)
        let shape = NotchShape(progress: open ? 1 : 0, notchWidth: notchWidth,
                               notchHeight: notchHeight, bodyWidth: Self.bodyWidth,
                               height: size.height - 0.5)
        ZStack(alignment: .top) {
            shape
                .fill(LinearGradient(stops: [.init(color: Color(hex: "#050608"), location: 0.16),
                                             .init(color: Color(hex: "#101216"), location: 1)],
                                     startPoint: .top, endPoint: .bottom))
                // No outline while closed, so it blends into the real notch.
                .overlay(shape.stroke(Color(hex: "#394049").opacity(open ? 0.8 : 0), lineWidth: 1))
                .shadow(color: .black.opacity(open ? 0.48 : 0), radius: 16, x: 0, y: 15)
                .opacity(open || store.notch?.hasNotch == true ? 1 : 0)

            VStack(alignment: .leading, spacing: Grid.section) {
                controls
                content
            }
            .frame(width: Self.contentWidth, alignment: .leading)
            .background(GeometryReader { g in
                Color.clear.preference(key: ColumnHeight.self, value: g.size.height)
            })
            .padding(.top, notchHeight + Grid.section)
            .opacity(open ? 1 : 0)
            .scaleEffect(open ? 1 : 0.94, anchor: .top)
        }
        .frame(width: size.width, height: size.height)
        .onPreferenceChange(ColumnHeight.self) { h in
            let total = notchHeight + Grid.section + h + Grid.inset
            MainActor.assumeIsolated {
                if abs(store.widgetHeight - total) > 0.5 { store.widgetHeight = total }
            }
        }
        .contextMenu {
            Button("Refresh now") {
                Task {
                    await store.refreshLocal()
                    await store.syncNow()
                }
            }
            Button("Settings…") { SettingsWindow.shared.show(store: store) }
            Divider()
            Button("Quit Headroom") { NSApp.terminate(nil) }
        }
    }

    /// Settings on the left of the notch, quit on the right, on the content edges.
    private var controls: some View {
        HStack {
            WingButton(symbol: "gearshape.fill", help: "Settings") {
                SettingsWindow.shared.show(store: store)
            }
            Spacer()
            WingButton(symbol: "power", help: "Quit Headroom", hoverTint: Color(hex: "#FF8A80")) {
                NSApp.terminate(nil)
            }
        }
        .frame(height: Grid.control)
    }

    @ViewBuilder private var content: some View {
        switch store.phase {
        case .ready: TokenMonitor()
        case .signedOut: NotchSignIn()
        case .notOwner:
            VStack(alignment: .leading, spacing: Grid.item) {
                Text("This account isn't the owner")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(hex: "#F8F9FB"))
                    .capTrim(13, .semibold)
                Text("Sign in with the account that owns this Headroom database.")
                    .font(.system(size: 11))
                    .foregroundStyle(Color(hex: "#9BA4B2"))
                    .capTrim(11)
                Button("Sign out") { Task { await store.signOut() } }
                    .buttonStyle(PillButtonStyle())
                    .padding(.top, Grid.item)
            }
        case .starting:
            ProgressView().controlSize(.small).frame(maxWidth: .infinity).frame(height: Grid.tabHeight)
        }
    }
}

/// The notch outline: a tab the width of the notch that flares into a
/// rounded body. `progress` 0 is just the notch, 1 is fully open.
struct NotchShape: Shape {
    var progress: CGFloat
    var notchWidth: CGFloat
    var notchHeight: CGFloat
    var bodyWidth: CGFloat
    var height: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(progress, height) }
        set { progress = newValue.first; height = newValue.second }
    }

    /// The real notch's bottom corner radius.
    static let notchCorner: CGFloat = 9

    func path(in rect: CGRect) -> Path {
        let p = max(progress, 0)
        // Closed (or nearly): the notch itself, with its rounded bottom corners.
        if p < 0.04 {
            let cx = rect.midX, nw = notchWidth / 2, t = notchHeight
            let r = Self.notchCorner
            var path = Path()
            path.move(to: CGPoint(x: cx - nw, y: 0))
            path.addLine(to: CGPoint(x: cx + nw, y: 0))
            path.addLine(to: CGPoint(x: cx + nw, y: t - r))
            path.addQuadCurve(to: CGPoint(x: cx + nw - r, y: t), control: CGPoint(x: cx + nw, y: t))
            path.addLine(to: CGPoint(x: cx - nw + r, y: t))
            path.addQuadCurve(to: CGPoint(x: cx - nw, y: t - r), control: CGPoint(x: cx - nw, y: t))
            path.closeSubpath()
            return path
        }
        let cx = rect.midX
        let t = notchHeight
        let nw = notchWidth / 2
        let q = min(p, 1)
        let w = (notchWidth + (bodyWidth - notchWidth) * min(p, 1.05)) / 2
        let h = t + (height - t) * p
        let room = max(w - nw, 0)
        let fillet = min(Grid.filletRadius * q, room / 2)
        let rs = min(Grid.shoulderRadius * q, max(room - fillet, 0), max((h - t) / 2, 0))
        let rb = min(Grid.cornerRadius * q, w, max(h - t - rs, 0))

        var path = Path()
        path.move(to: CGPoint(x: cx - nw, y: 0))
        path.addLine(to: CGPoint(x: cx + nw, y: 0))
        path.addLine(to: CGPoint(x: cx + nw, y: t - fillet))
        path.addQuadCurve(to: CGPoint(x: cx + nw + fillet, y: t), control: CGPoint(x: cx + nw, y: t))
        path.addLine(to: CGPoint(x: cx + w - rs, y: t))
        path.addQuadCurve(to: CGPoint(x: cx + w, y: t + rs), control: CGPoint(x: cx + w, y: t))
        path.addLine(to: CGPoint(x: cx + w, y: h - rb))
        path.addQuadCurve(to: CGPoint(x: cx + w - rb, y: h), control: CGPoint(x: cx + w, y: h))
        path.addLine(to: CGPoint(x: cx - w + rb, y: h))
        path.addQuadCurve(to: CGPoint(x: cx - w, y: h - rb), control: CGPoint(x: cx - w, y: h))
        path.addLine(to: CGPoint(x: cx - w, y: t + rs))
        path.addQuadCurve(to: CGPoint(x: cx - w + rs, y: t), control: CGPoint(x: cx - w, y: t))
        path.addLine(to: CGPoint(x: cx - nw - fillet, y: t))
        path.addQuadCurve(to: CGPoint(x: cx - nw, y: t - fillet), control: CGPoint(x: cx - nw, y: t))
        path.closeSubpath()
        return path
    }
}

/// Tabs, the exact count for the selected service, and its budget bar.
struct TokenMonitor: View {
    @EnvironmentObject var store: Store
    @Namespace private var tabs

    private var rings: [Ring] { store.rings.sorted { $0.service.tabOrder < $1.service.tabOrder } }
    private var selected: Ring? {
        rings.first { $0.service == store.selected } ?? rings.first
    }
    private var tabWidth: CGFloat {
        let n = CGFloat(max(rings.count, 1))
        return (NotchWidget.contentWidth - Grid.item * (n - 1)) / n
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Grid.section) {
            tabRow
            Rectangle().fill(Color(hex: "#22262D")).frame(height: 1)
            if let r = selected {
                metrics(r)
                progress(r)
            } else {
                Text("No services yet. Add one in Settings → Services.")
                    .font(.system(size: 11))
                    .foregroundStyle(Color(hex: "#9BA4B2"))
                    .capTrim(11)
            }
        }
    }

    private var tabRow: some View {
        HStack(spacing: Grid.item) {
            ForEach(rings) { ring in tab(ring) }
        }
    }

    private func tab(_ ring: Ring) -> some View {
        let s = ring.service
        let active = selected?.id == ring.id
        return Button {
            select(s)
        } label: {
            VStack(spacing: Grid.item) {
                HStack(spacing: Grid.item) {
                    Image(nsImage: BrandMarks.image(s))
                        .renderingMode(.template)
                        .resizable()
                        .frame(width: 16, height: 16)
                        .foregroundStyle(active ? s.accent : Color(hex: "#B4BBC5"))
                    Text(ring.display_name)
                        .font(.system(size: 12, weight: active ? .semibold : .medium))
                        .lineLimit(1)
                }
                .foregroundStyle(Color(hex: active ? "#F7F5F3" : "#B4BBC5"))
                .frame(width: tabWidth, height: Grid.tabHeight)
                .background {
                    if active {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(s.surface)
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(s.border, lineWidth: 1))
                            .matchedGeometryEffect(id: "selection", in: tabs)
                    }
                }
                usageBar(ring, height: Grid.tabBarHeight)
            }
            .frame(width: tabWidth)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside { select(s) }
        }
        .accessibilityLabel("\(ring.display_name), \(store.formats.exact(ring.total_tokens)) of \(store.formats.exact(ring.token_budget)) tokens used")
    }

    private func select(_ s: Service) {
        guard store.selected != s else { return }
        withAnimation(.spring(duration: 0.35, bounce: 0.18)) { store.selected = s }
    }

    private func metrics(_ r: Ring) -> some View {
        VStack(alignment: .leading, spacing: Grid.item) {
            Text("TOKENS USED")
                .font(.system(size: 10, weight: .semibold))
                .tracking(1.3)
                .foregroundStyle(Color(hex: "#8E97A4"))
                .capTrim(10, .semibold)
            // Everything sits on the big number's baseline, the badge included,
            // so the gap down to the bar is the same under each of them.
            HStack(alignment: .lastTextBaseline, spacing: Grid.item) {
                Text(store.formats.exact(r.total_tokens))
                    .font(.system(size: 30, weight: .semibold))
                    .tracking(-1.1)
                    .foregroundStyle(Color(hex: "#F8F9FB"))
                    .contentTransition(.numericText())
                    .layoutPriority(1)
                Text("/ \(store.formats.exact(r.token_budget))")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color(hex: "#8E97A4"))
                Spacer(minLength: Grid.item)
                Text("\(store.formats.percent(r.ratio)) used")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(r.ratio >= 1 ? Color(hex: "#FF6B6B") : r.service.accent)
                    .padding(.horizontal, Grid.item)
                    .frame(height: Grid.figureHeight)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(r.service.surface))
                    .contentTransition(.numericText())
                    .alignmentGuide(.lastTextBaseline) { d in d[.bottom] }
            }
            .lineLimit(1)
            .capTrim(30, .semibold)
        }
    }

    /// How much of a service's budget is used; red once it's gone.
    private func usageBar(_ r: Ring, height: CGFloat) -> some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color(hex: "#22262D"))
                if r.total_tokens > 0 {
                    Capsule()
                        .fill(r.ratio >= 1 ? Color(hex: "#FF6B6B") : r.service.accent)
                        .frame(width: max(height, g.size.width * min(r.ratio, 1)))
                }
            }
        }
        .frame(height: height)
        .animation(.smooth(duration: 0.5), value: r.ratio)
    }

    private func progress(_ r: Ring) -> some View {
        VStack(alignment: .leading, spacing: Grid.item) {
            usageBar(r, height: Grid.barHeight)
            HStack(alignment: .lastTextBaseline) {
                Text(footnote(r))
                    .font(.system(size: 11))
                    .foregroundStyle(Color(hex: "#8E97A4"))
                Spacer()
                Text("\(store.formats.exact(r.tokens_left)) remaining")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color(hex: "#C9CFD8"))
                    .contentTransition(.numericText())
            }
            .lineLimit(1)
            .capTrim(11, .medium)
        }
    }

    /// Where the numbers come from and when the budget starts over.
    private func footnote(_ r: Ring) -> String {
        var parts: [String] = []
        if r.is_sample == true { parts.append("Sample") }
        else if r.has_local_data { parts.append("Claude Code") }
        else if r.has_api_data { parts.append("\(r.service.company) API") }
        else if r.has_manual_data { parts.append("Logged by hand") }
        else { parts.append("No usage yet") }
        if let d = r.resetDate { parts.append("resets \(d.formatted(.dateTime.month(.abbreviated).day()))") }
        return parts.joined(separator: " · ")
    }
}

/// Sign-in inside the widget, in the widget's own style and grid.
struct NotchSignIn: View {
    @EnvironmentObject var store: Store
    @Local private var email = ""
    @Local private var password = ""
    @Local private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: Grid.section) {
            VStack(alignment: .leading, spacing: Grid.item) {
                Text("Sign in to Headroom")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(hex: "#F8F9FB"))
                    .capTrim(13, .semibold)
                Text("The first account to sign in becomes the owner. Only it can read your usage.")
                    .font(.system(size: 11))
                    .foregroundStyle(Color(hex: "#8E97A4"))
                    .lineLimit(1)
                    .minimumScaleFactor(0.9)
                    .capTrim(11)
            }
            HStack(spacing: Grid.item) {
                FieldBox { TextField("Email", text: $email).textContentType(.username) }
                FieldBox {
                    SecureField("Password", text: $password)
                        .textContentType(.password)
                        .onSubmit { go(create: false) }
                }
            }
            HStack(spacing: Grid.item) {
                if let n = store.notice {
                    Text(n)
                        .font(.system(size: 11))
                        .foregroundStyle(Color(hex: "#8E97A4"))
                        .lineLimit(1)
                }
                Spacer()
                if busy { ProgressView().controlSize(.small) }
                Button("Create account") { go(create: true) }
                    .buttonStyle(PillButtonStyle())
                Button("Sign in") { go(create: false) }
                    .buttonStyle(PillButtonStyle(surface: Color(hex: "#F7F5F3"), border: Color(hex: "#F7F5F3"),
                                                 foreground: Color(hex: "#0B0D10")))
                    .keyboardShortcut(.defaultAction)
            }
            .disabled(busy || email.isEmpty || password.count < 6)
        }
    }

    private func go(create: Bool) {
        busy = true
        Task {
            await store.signIn(email: email.trimmingCharacters(in: .whitespaces), password: password, create: create)
            busy = false
            if store.phase == .ready { password = "" }
        }
    }
}

/// A small round icon button for the strip beside the notch.
struct WingButton: View {
    let symbol: String
    let help: String
    var hoverTint: Color = Color(hex: "#F8F9FB")
    let action: () -> Void
    @Local private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(hovering ? hoverTint : Color(hex: "#8A93A0"))
                .frame(width: Grid.control, height: Grid.control)
                .background(Circle().fill(Color(hex: hovering ? "#1E232B" : "#14171C")))
                .overlay(Circle().strokeBorder(Color(hex: "#262B32"), lineWidth: 1))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hovering = h } }
        .help(help)
        .accessibilityLabel(help)
    }
}
