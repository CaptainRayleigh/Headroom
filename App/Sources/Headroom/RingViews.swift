import SwiftUI

/// A budget ring: a faint track, an arc for the share used, and the service's logo.
struct RingGauge: View {
    var ratio: Double
    var tint: Color
    var service: Service
    var size: CGFloat = 36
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
            ServiceLogo(service: service, size: size * 0.56)
        }
        .frame(width: size, height: size)
        .animation(.smooth(duration: 0.6), value: ratio)
    }
}

/// A thin horizontal bar for the share of a budget used.
struct UsageBar: View {
    var ratio: Double
    var tint: Color

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.08))
                Capsule()
                    .fill(ratio >= 1 ? Color(hex: "#FF5A5F") : tint)
                    .frame(width: max(4, g.size.width * min(ratio, 1)))
            }
        }
        .frame(height: 5)
        .animation(.smooth(duration: 0.6), value: ratio)
    }
}
