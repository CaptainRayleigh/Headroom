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

/// One row of public.ring_summary(): one service's usage this period.
struct Ring: Codable, Identifiable, Hashable {
    var id: UUID
    var display_name: String
    var provider: String
    var color: String
    var pinned: Bool
    var sort_order: Int
    var budget_period: String
    var period_start: String
    var budget_usd: Num
    var spent_usd: Num
    var left_usd: Num
    var used_ratio: Num
    var input_tokens: Int64
    var output_tokens: Int64
    var total_tokens: Int64
    var requests: Int64
    var cost_is_estimate: Bool
    var token_budget: Int64
    var tokens_left: Int64
    var token_ratio: Num
    var last_activity: String?
    var has_api_data: Bool
    var has_manual_data: Bool
    var has_local_data: Bool
    var cache_read_tokens: Int64
    /// Set only in demo mode; the database never sends it.
    var is_sample: Bool? = nil

    /// Share of the token budget used. Rings fill by tokens.
    var ratio: Double { max(0, token_ratio.value) }
    var tint: Color { Color(hex: color) }
    var service: Service { Service(provider: provider) }

    /// Where this period's numbers came from.
    var sourceLabel: String {
        var parts: [String] = []
        if has_local_data { parts.append("Claude Code logs") }
        if has_api_data { parts.append("Provider API") }
        if has_manual_data { parts.append("Logged manually") }
        return parts.isEmpty ? "No usage yet" : parts.joined(separator: " + ")
    }

    /// The day the budget starts over.
    var resetDate: Date? {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = TimeZone(identifier: "UTC")
        guard let start = f.date(from: period_start) else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        switch budget_period {
        case "day": return cal.date(byAdding: .day, value: 1, to: start)
        case "week": return cal.date(byAdding: .day, value: 7, to: start)
        default: return cal.date(byAdding: .month, value: 1, to: start)
        }
    }

    var lastActivityDate: Date? {
        guard let s = last_activity else { return nil }
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = TimeZone(identifier: "UTC")
        return f.date(from: s)
    }
}

/// The services Headroom knows about, keyed by the provider column.
enum Service: String, CaseIterable, Identifiable {
    case openai, anthropic, perplexity
    var id: String { rawValue }

    init(provider: String) { self = Service(rawValue: provider) ?? .anthropic }

    /// The product name people know.
    var name: String {
        switch self {
        case .openai: "ChatGPT"
        case .anthropic: "Claude"
        case .perplexity: "Perplexity"
        }
    }

    var company: String {
        switch self {
        case .openai: "OpenAI"
        case .anthropic: "Anthropic"
        case .perplexity: "Perplexity"
        }
    }

    var brandColor: String {
        switch self {
        case .openai: "#10A37F"
        case .anthropic: "#D97757"
        case .perplexity: "#20B8CD"
        }
    }

    /// Whether the sync function can pull usage for it with an admin key.
    var hasUsageAPI: Bool { self != .perplexity }

    /// Tab order in the notch widget (from the Figma design).
    var tabOrder: Int {
        switch self {
        case .anthropic: 0
        case .openai: 1
        case .perplexity: 2
        }
    }

    /// Notch widget colors from the Figma design: the progress fill and badge
    /// text, the selected tab and badge surface, and the selected tab's border.
    var accent: Color {
        switch self {
        case .anthropic: Color(hex: "#FFA184")
        case .openai: Color(hex: "#C5AFFB")
        case .perplexity: Color(hex: "#7AE3D2")
        }
    }

    var surface: Color {
        switch self {
        case .anthropic: Color(hex: "#30221F")
        case .openai: Color(hex: "#292238")
        case .perplexity: Color(hex: "#162F2E")
        }
    }

    var border: Color {
        switch self {
        case .anthropic: Color(hex: "#584039")
        case .openai: Color(hex: "#483B62")
        case .perplexity: Color(hex: "#28514D")
        }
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
    var token_budget: Int64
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
    var token_budget: Int64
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

    /// Exact count with grouping, e.g. 5,004,919.
    func exact(_ n: Int64) -> String {
        n.formatted(.number.grouping(.automatic).locale(Locale(identifier: "en_US")))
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
