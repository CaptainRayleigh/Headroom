import Foundation

/// Sample data for `--demo`: lets you try the strip and menus without a
/// Supabase account or provider keys. Nothing is read from or written to
/// the database in this mode.
enum Demo {
    static var isOn: Bool { CommandLine.arguments.contains("--demo") }

    static let rings: [Ring] = [
        ring("ChatGPT", "openai", "#10A37F", 0, tokens: 1_240_000, budget: 2_000_000, spent: 6.4, api: true),
        ring("Claude", "anthropic", "#D97757", 1, tokens: 1_460_000, budget: 10_000_000, spent: 11.8, api: true),
        ring("Perplexity", "perplexity", "#20B8CD", 2, tokens: 420_000, budget: 1_000_000, spent: 2.1, api: false),
    ]

    static var models: [TrackedModel] {
        rings.map { r in
            TrackedModel(id: r.id, display_name: r.display_name, provider: r.provider, model_prefix: "",
                         budget_usd: r.budget_usd, budget_period: r.budget_period,
                         input_usd_per_mtok: Num(0), output_usd_per_mtok: Num(0),
                         color: r.color, sort_order: r.sort_order, pinned: false,
                         token_budget: r.token_budget)
        }
    }

    private static func ring(_ name: String, _ provider: String, _ color: String, _ order: Int,
                             tokens: Int64, budget: Int64, spent: Double, api: Bool) -> Ring {
        let usd = 20.0
        return Ring(id: UUID(), display_name: name, provider: provider, color: color, pinned: false,
                    sort_order: order, budget_period: "month", period_start: "2026-12-01",
                    budget_usd: Num(usd), spent_usd: Num(spent), left_usd: Num(max(usd - spent, 0)),
                    used_ratio: Num(spent / usd), input_tokens: tokens * 4 / 5, output_tokens: tokens / 5,
                    total_tokens: tokens, requests: api ? tokens / 2_000 : 0, cost_is_estimate: false,
                    token_budget: budget, tokens_left: max(budget - tokens, 0),
                    token_ratio: Num(Double(tokens) / Double(budget)), last_activity: "2026-12-19",
                    has_api_data: api, has_manual_data: !api, has_local_data: false, cache_read_tokens: 0)
    }
}
