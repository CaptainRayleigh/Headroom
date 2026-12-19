import AppKit
import Combine
import SwiftUI

/// The strip of rings pinned to the right edge of the screen. A borderless,
/// non-activating panel that floats on every Space; it widens only while a
/// card is showing, so it never blocks clicks it doesn't need.
@MainActor
final class EdgeStripController {
    static let stripWidth: CGFloat = 60
    static let cardSpace: CGFloat = 236

    private let store: Store
    private let panel: NSPanel
    private var bag = Set<AnyCancellable>()

    init(store: Store) {
        self.store = store
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.acceptsMouseMovedEvents = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

        let host = NSHostingView(rootView: StripView().environmentObject(store))
        host.sizingOptions = []
        panel.contentView = host

        Publishers.CombineLatest4(store.$phase, store.$settings, store.$rings, store.$hovered)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.layout() }
            .store(in: &bag)

        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in self?.layout() }
            .store(in: &bag)
    }

    private func layout() {
        let visible = store.phase == .ready && store.settings.edge_strip && !store.rings.isEmpty
        guard visible, let screen = NSScreen.main else {
            panel.orderOut(nil)
            return
        }
        let expanded = store.hovered != nil || store.rings.contains(where: \.pinned)
        let width = Self.stripWidth + (expanded ? Self.cardSpace : 0) + 8
        let height = StripView.height(rows: store.rings.count)
        let vf = screen.visibleFrame
        let frame = NSRect(x: vf.maxX - width, y: vf.midY - height / 2, width: width, height: height)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        if !panel.isVisible { panel.orderFrontRegardless() }
    }
}

struct StripView: View {
    @EnvironmentObject var store: Store

    static let rowHeight: CGFloat = 66
    static let gearHeight: CGFloat = 46
    static func height(rows: Int) -> CGFloat {
        CGFloat(rows) * rowHeight + gearHeight + 24
    }

    var body: some View {
        ZStack(alignment: .trailing) {
            StripBackground(cornerRadius: 24)
                .frame(width: EdgeStripController.stripWidth)
                .padding(.trailing, 8)

            VStack(spacing: 0) {
                ForEach(store.rings) { ring in
                    row(ring)
                }
                Button {
                    SettingsWindow.shared.show(store: store)
                } label: {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(.white.opacity(0.7))
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(Color.white.opacity(0.07)))
                }
                .buttonStyle(.plain)
                .frame(width: EdgeStripController.stripWidth, height: Self.gearHeight)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.trailing, 8)
                .help("TokenRings settings")
            }
            .padding(.vertical, 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        .environment(\.colorScheme, .dark)
    }

    private func row(_ ring: Ring) -> some View {
        let showCard = store.hovered == ring.id || ring.pinned
        return HStack(spacing: 10) {
            Spacer(minLength: 0)
            if showCard {
                RingCard(ring: ring, formats: store.formats) { store.togglePin(ring) }
                    .transition(.asymmetric(
                        insertion: .move(edge: .trailing).combined(with: .opacity),
                        removal: .opacity))
            }
            VStack(spacing: 4) {
                RingGauge(ratio: ring.ratio, tint: ring.tint, monogram: ring.monogram)
                Text(store.formats.ringLabel(ring))
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.8))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(width: EdgeStripController.stripWidth)
            .padding(.trailing, 8)
        }
        .frame(height: Self.rowHeight)
        .contentShape(Rectangle())
        .onHover { inside in
            if inside {
                withAnimation(.snappy(duration: 0.25)) { store.hovered = ring.id }
            } else if store.hovered == ring.id {
                withAnimation(.snappy(duration: 0.2)) { store.hovered = nil }
            }
        }
    }
}
