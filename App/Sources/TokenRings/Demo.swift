import Foundation

/// Sample data for `--demo`: lets you try the strip and menus without a
/// Supabase account or provider keys. Nothing is read from or written to
/// the database in this mode.
enum Demo {
    static var isOn: Bool { CommandLine.arguments.contains("--demo") }

    static let rings: [Ring] = [
        ring("Claude Opus 5", "#E8735A", 0, budget: 50, spent: 10.5, tokens: 1_240_000),
        ring("Claude Sonnet 5", "#B88CF5", 1, budget: 25, spent: 18.25, tokens: 3_900_000),
        ring("Claude Haiku 5", "#4FD1A5", 2, budget: 10, spent: 5.2, tokens: 6_100_000),
    ]

    static var models: [TrackedModel] {
        rings.map { r in
            TrackedModel(id: r.id, display_name: r.display_name, provider: r.provider,
                         model_prefix: r.display_name.lowercased().replacingOccurrences(of: " ", with: "-"),
                         budget_usd: r.budget_usd, budget_period: r.budget_period,
                         input_usd_per_mtok: Num(0), output_usd_per_mtok: Num(0),
                         color: r.color, sort_order: r.sort_order, pinned: r.pinned)
        }
    }

    private static func ring(_ name: String, _ color: String, _ order: Int,
                             budget: Double, spent: Double, tokens: Int64) -> Ring {
        Ring(id: UUID(), display_name: name, provider: "anthropic", color: color, pinned: false,
             sort_order: order, budget_period: "month", period_start: "2026-12-01",
             budget_usd: Num(budget), spent_usd: Num(spent), left_usd: Num(max(budget - spent, 0)),
             used_ratio: Num(spent / budget), input_tokens: tokens * 4 / 5, output_tokens: tokens / 5,
             total_tokens: tokens, requests: tokens / 2_000, cost_is_estimate: false)
    }
}
