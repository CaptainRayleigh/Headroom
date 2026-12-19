import Foundation
import SwiftUI

/// Decodes a Postgres numeric that PostgREST may send as a number or a string.
struct Num: Codable, Hashable {
    var value: Double
    init(_ value: Double) { self.value = value }
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let d = try? c.decode(Double.self) { value = d; return }
        if let s = try? c.decode(String.self), let d = Double(s) { value = d; return }
        value = 0
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(value)
    }
}

/// One row of public.ring_summary().
struct Ring: Codable, Identifiable, Hashable {
    let id: UUID
    let display_name: String
    let provider: String
    let color: String
    let pinned: Bool
    let sort_order: Int
    let budget_period: String
    let period_start: String
    let budget_usd: Num
    let spent_usd: Num
    let left_usd: Num
    let used_ratio: Num
    let input_tokens: Int64
    let output_tokens: Int64
    let total_tokens: Int64
    let requests: Int64
    let cost_is_estimate: Bool

    var ratio: Double { max(0, used_ratio.value) }
    var tint: Color { Color(hex: color) }
    var monogram: String {
        let words = display_name.split(separator: " ").filter { $0.first?.isLetter == true }
        // "Claude Sonnet 5" → "S": the word that tells rings apart.
        let pick = words.count > 1 ? words[1] : (words.first ?? "?")
        return String(pick.prefix(1)).uppercased()
    }
}

/// A row of public.tracked_models.
struct TrackedModel: Codable, Identifiable, Hashable {
    var id: UUID
    var display_name: String
    var provider: String
    var model_prefix: String
    var budget_usd: Num
    var budget_period: String
    var input_usd_per_mtok: Num
    var output_usd_per_mtok: Num
    var color: String
    var sort_order: Int
    var pinned: Bool
}

/// A new row for public.tracked_models (id and timestamps come from the database).
struct NewTrackedModel: Encodable {
    var display_name: String
    var provider: String
    var model_prefix: String
    var budget_usd: Double
    var budget_period: String
    var input_usd_per_mtok: Double
    var output_usd_per_mtok: Double
    var color: String
    var sort_order: Int
}

enum RingDisplay: String, Codable, CaseIterable, Identifiable {
    case percent
    case money_percent
    case tokens
    var id: String { rawValue }
    var label: String {
        switch self {
        case .percent: "Percent"
        case .money_percent: "Money & %"
        case .tokens: "Tokens"
        }
    }
}

/// The single row of public.app_settings.
struct AppSettings: Codable, Hashable {
    var ring_display: RingDisplay
    var currency_code: String
    var usd_rate: Num
    var edge_strip: Bool

    static let fallback = AppSettings(ring_display: .percent, currency_code: "USD", usd_rate: Num(1), edge_strip: true)
}

struct SyncRun: Codable, Identifiable, Hashable {
    let id: Int64
    let provider: String
    let started_at: String
    let finished_at: String?
    let ok: Bool?
    let rows_written: Int
    let data_refreshed_at: String?
    let error: String?
}

struct SyncResponse: Decodable {
    struct Result: Decodable {
        let provider: String
        let ok: Bool
        let rows: Int
        let skipped: String?
        let error: String?
    }
    let ok: Bool
    let results: [Result]
}

extension Color {
    init(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        let v = UInt64(s, radix: 16) ?? 0xE8735A
        self.init(
            red: Double((v >> 16) & 0xFF) / 255,
            green: Double((v >> 8) & 0xFF) / 255,
            blue: Double(v & 0xFF) / 255
        )
    }
}

/// Number formatting shared by the strip, the menu and settings.
struct Formats {
    var settings: AppSettings

    func money(_ usd: Double) -> String {
        let f = NumberFormatter()
        f.numberStyle = .currency
        f.currencyCode = settings.currency_code
        f.maximumFractionDigits = 2
        f.minimumFractionDigits = 2
        return f.string(from: NSNumber(value: usd * settings.usd_rate.value)) ?? "\(usd)"
    }

    func percent(_ ratio: Double) -> String {
        "\(Int((ratio * 100).rounded()))%"
    }

    func tokens(_ n: Int64) -> String {
        let d = Double(n)
        switch d {
        case 1_000_000_000...: return String(format: "%.1fB", d / 1e9)
        case 1_000_000...: return String(format: "%.1fM", d / 1e6)
        case 1_000...: return String(format: "%.0fK", d / 1e3)
        default: return "\(n)"
        }
    }

    /// The short label under a ring.
    func ringLabel(_ r: Ring) -> String {
        switch settings.ring_display {
        case .percent: percent(r.ratio)
        case .money_percent: money(r.spent_usd.value)
        case .tokens: tokens(r.total_tokens)
        }
    }
}
