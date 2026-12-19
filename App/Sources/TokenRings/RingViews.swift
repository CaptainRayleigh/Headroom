import SwiftUI

/// A budget ring: a faint track, an arc for the share used, and a monogram.
struct RingGauge: View {
    var ratio: Double
    var tint: Color
    var monogram: String
    var size: CGFloat = 34
    var lineWidth: CGFloat = 3.5

    private var over: Bool { ratio >= 1 }
    private var arc: Color { over ? Color(hex: "#FF5A5F") : tint }

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.white.opacity(0.10), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(max(ratio, 0.002), 1))
                .stroke(arc, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: arc.opacity(0.45), radius: 3)
            Text(monogram)
                .font(.system(size: size * 0.36, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.92))
        }
        .frame(width: size, height: size)
        .animation(.smooth(duration: 0.6), value: ratio)
    }
}

/// The card that slides out of the edge strip for one ring.
struct RingCard: View {
    let ring: Ring
    let formats: Formats
    var onPin: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(ring.display_name)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 8)
                Button(action: onPin) {
                    Image(systemName: ring.pinned ? "pin.fill" : "pin")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(ring.pinned ? ring.tint : .white.opacity(0.5))
                        .rotationEffect(.degrees(ring.pinned ? 0 : 45))
                }
                .buttonStyle(.plain)
                .help(ring.pinned ? "Unpin" : "Keep this card open")
            }
            HStack(alignment: .firstTextBaseline, spacing: 18) {
                stat(formats.money(ring.spent_usd.value), "Spent")
                stat(formats.money(ring.left_usd.value), "Left")
            }
            Text("\(formats.tokens(ring.total_tokens)) tokens · \(periodLabel)\(ring.cost_is_estimate ? " · est." : "")")
                .font(.system(size: 10.5))
                .foregroundStyle(.white.opacity(0.45))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(width: 220, alignment: .leading)
        .background(StripBackground(cornerRadius: 18))
    }

    private var periodLabel: String {
        switch ring.budget_period {
        case "day": "today"
        case "week": "this week"
        default: "this month"
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value)
                .font(.system(size: 19, weight: .medium, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
            Text(label)
                .font(.system(size: 10.5))
                .foregroundStyle(.white.opacity(0.5))
        }
    }
}

/// The dark glassy surface used by the strip and its cards.
struct StripBackground: View {
    var cornerRadius: CGFloat
    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(Color(hex: "#0B1110").opacity(0.94))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.35), radius: 14, x: -2, y: 6)
    }
}

/// The small ring drawn in the menu bar (a template image, so it follows the
/// menu bar's light or dark appearance).
@MainActor
func menuBarRingImage(ratio: Double) -> NSImage {
    let view = ZStack {
        Circle().stroke(Color.black.opacity(0.3), lineWidth: 2.2)
        Circle()
            .trim(from: 0, to: min(max(ratio, 0.02), 1))
            .stroke(Color.black, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
            .rotationEffect(.degrees(-90))
    }
    .frame(width: 14, height: 14)
    .padding(1)

    let renderer = ImageRenderer(content: view)
    renderer.scale = 2
    let image = renderer.nsImage ?? NSImage(systemSymbolName: "circle", accessibilityDescription: nil)!
    image.isTemplate = true
    return image
}
