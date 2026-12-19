import AppKit
import SwiftUI

/// A service's mark. Uses your own image if you drop one at
/// ~/Library/Application Support/TokenRings/logos/<provider>.png
/// (openai.png, anthropic.png, perplexity.png); otherwise draws a simple
/// vector mark in the service's colors.
struct ServiceLogo: View {
    let service: Service
    var size: CGFloat = 18

    var body: some View {
        if let image = LogoFiles.image(for: service) {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
        } else {
            Canvas { ctx, canvas in
                let s = min(canvas.width, canvas.height)
                switch service {
                case .openai: Self.drawOpenAI(ctx, s)
                case .anthropic: Self.drawClaude(ctx, s)
                case .perplexity: Self.drawPerplexity(ctx, s)
                }
            }
            .frame(width: size, height: size)
        }
    }

    /// Six interlocking loops turned 60° apart.
    private static func drawOpenAI(_ ctx: GraphicsContext, _ s: CGFloat) {
        let c = CGPoint(x: s / 2, y: s / 2)
        let w = s * 0.27, h = s * 0.56
        for k in 0..<6 {
            var t = CGAffineTransform(translationX: c.x, y: c.y)
            t = t.rotated(by: CGFloat(k) * .pi / 3)
            let rect = CGRect(x: -w / 2 + s * 0.11, y: -h / 2 - s * 0.03, width: w, height: h)
            let path = Path(roundedRect: rect, cornerRadius: w / 2).applying(t)
            ctx.stroke(path, with: .color(.white), lineWidth: s * 0.06)
        }
    }

    /// A spark of rounded rays of uneven length.
    private static func drawClaude(_ ctx: GraphicsContext, _ s: CGFloat) {
        let c = CGPoint(x: s / 2, y: s / 2)
        let lengths: [CGFloat] = [0.50, 0.40, 0.47, 0.36, 0.49, 0.42, 0.46, 0.37, 0.50, 0.41, 0.45, 0.38]
        var path = Path()
        for (i, len) in lengths.enumerated() {
            let a = CGFloat(i) / CGFloat(lengths.count) * 2 * .pi - .pi / 2
            path.move(to: CGPoint(x: c.x + cos(a) * s * 0.06, y: c.y + sin(a) * s * 0.06))
            path.addLine(to: CGPoint(x: c.x + cos(a) * s * len * 0.92, y: c.y + sin(a) * s * len * 0.92))
        }
        ctx.stroke(path, with: .color(Color(hex: "#D97757")),
                   style: StrokeStyle(lineWidth: s * 0.11, lineCap: .round))
    }

    /// A spine with a fold above and two open panels below.
    private static func drawPerplexity(_ ctx: GraphicsContext, _ s: CGFloat) {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * s, y: y * s) }
        var path = Path()
        // Spine.
        path.move(to: p(0.5, 0.04)); path.addLine(to: p(0.5, 0.96))
        // Top fold: two triangles meeting at the spine.
        path.move(to: p(0.2, 0.1)); path.addLine(to: p(0.5, 0.38)); path.addLine(to: p(0.8, 0.1))
        path.move(to: p(0.2, 0.1)); path.addLine(to: p(0.2, 0.38)); path.addLine(to: p(0.8, 0.38)); path.addLine(to: p(0.8, 0.1))
        // Lower panels.
        path.move(to: p(0.5, 0.38)); path.addLine(to: p(0.2, 0.64)); path.addLine(to: p(0.2, 0.86)); path.addLine(to: p(0.5, 0.62))
        path.move(to: p(0.5, 0.38)); path.addLine(to: p(0.8, 0.64)); path.addLine(to: p(0.8, 0.86)); path.addLine(to: p(0.5, 0.62))
        ctx.stroke(path, with: .color(Color(hex: "#20B8CD")),
                   style: StrokeStyle(lineWidth: s * 0.075, lineCap: .round, lineJoin: .round))
    }
}

/// Optional logo images the user supplies.
@MainActor
enum LogoFiles {
    static let folder = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/TokenRings/logos", isDirectory: true)
    private static var cache: [Service: NSImage?] = [:]

    static func image(for service: Service) -> NSImage? {
        if let hit = cache[service] { return hit }
        let image = ["png", "pdf", "jpg"].lazy
            .map { folder.appendingPathComponent("\(service.rawValue).\($0)") }
            .first { FileManager.default.fileExists(atPath: $0.path) }
            .flatMap { NSImage(contentsOf: $0) }
        cache[service] = image
        return image
    }
}
