import AppKit
import SwiftUI

/// A service's mark. Uses your own image if you drop one at
/// ~/Library/Application Support/Headroom/logos/<provider>.png
/// (openai.png, anthropic.png, perplexity.png); otherwise uses the brand
/// mark from the Figma design in the service's accent color.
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
            Image(nsImage: BrandMarks.image(service))
                .renderingMode(.template)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .foregroundStyle(service.accent)
                .frame(width: size, height: size)
        }
    }
}

/// Optional logo images the user supplies.
@MainActor
enum LogoFiles {
    static let folder = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Headroom/logos", isDirectory: true)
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
