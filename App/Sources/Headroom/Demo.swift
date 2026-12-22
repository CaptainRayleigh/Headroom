import Foundation

/// `--demo`: runs without an account. Claude shows this Mac's real Claude
/// Code usage; the others show sample numbers until usage is logged by hand.
/// Services, budgets and logged usage are kept on this Mac.
enum Demo {
    static var isOn: Bool { CommandLine.arguments.contains("--demo") }

    struct State: Codable, Equatable {
        var models: [TrackedModel]
        /// Hand-logged tokens: provider → local day → tokens.
        var manual: [String: [String: Int64]] = [:]
    }

    private static let key = "demo.state"

    static func load() -> State {
        if let data = UserDefaults.standard.data(forKey: key),
           let s = try? JSONDecoder().decode(State.self, from: data) { return s }
        return State(models: Service.allCases.map { s in
            // The $20 plan of each service.
            let plan = Plan.all(for: s)[0]
            return model(NewTrackedModel(
                display_name: s.name, provider: s.rawValue, model_prefix: "", budget_usd: 20,
                budget_period: "month", input_usd_per_mtok: 0, output_usd_per_mtok: 0,
                color: s.brandColor, sort_order: s.tabOrder, token_budget: plan.budget("month")))
        })
    }

    static func save(_ state: State) {
        if let data = try? JSONEncoder().encode(state) { UserDefaults.standard.set(data, forKey: key) }
    }

    static func model(_ n: NewTrackedModel) -> TrackedModel {
        TrackedModel(id: UUID(), display_name: n.display_name, provider: n.provider, model_prefix: n.model_prefix,
                     budget_usd: Num(n.budget_usd), budget_period: n.budget_period,
                     input_usd_per_mtok: Num(n.input_usd_per_mtok), output_usd_per_mtok: Num(n.output_usd_per_mtok),
                     color: n.color, sort_order: n.sort_order, pinned: false, token_budget: n.token_budget)
    }

    /// The current period's first day, on this Mac's clock. Weeks start on
    /// Monday, as in the database.
    static func periodStart(_ period: String, now: Date = Date()) -> Date {
        var cal = Calendar(identifier: .iso8601)
        cal.timeZone = .current
        switch period {
        case "day": return cal.startOfDay(for: now)
        case "week": return cal.dateInterval(of: .weekOfYear, for: now)?.start ?? now
        default: return cal.dateInterval(of: .month, for: now)?.start ?? now
        }
    }

    /// What ring_summary() does in the database, for one service.
    static func ring(_ m: TrackedModel, manual: [String: Int64], local: [LocalDayUsage]) -> Ring {
        let start = periodStart(m.budget_period)
        let cutoff = ClaudeCodeLogs.dayString(start)
        let logs = m.provider == "anthropic" ? local.filter { $0.day >= cutoff } : []
        let byHand = manual.filter { $0.key >= cutoff }

        var input = logs.reduce(0) { $0 + $1.input + $1.cache_write } + byHand.values.reduce(0, +)
        var output = logs.reduce(0) { $0 + $1.output }
        // Sample numbers, only where nothing real exists.
        let sample = manual.isEmpty ? sampleTokens(m.provider, since: start) : 0
        input += sample * 4 / 5
        output += sample - sample * 4 / 5

        let total = input + output
        return Ring(id: m.id, display_name: m.display_name, provider: m.provider, color: m.color, pinned: m.pinned,
                    sort_order: m.sort_order, budget_period: m.budget_period, period_start: cutoff,
                    budget_usd: m.budget_usd, spent_usd: Num(0), left_usd: m.budget_usd, used_ratio: Num(0),
                    input_tokens: input, output_tokens: output, total_tokens: total,
                    requests: logs.reduce(0) { $0 + $1.requests }, cost_is_estimate: false,
                    token_budget: m.token_budget, tokens_left: max(m.token_budget - total, 0),
                    token_ratio: Num(Double(total) / Double(max(m.token_budget, 1))),
                    last_activity: (logs.map(\.day) + byHand.keys).max(),
                    has_api_data: false, has_manual_data: byHand.values.contains { $0 > 0 },
                    has_local_data: !logs.isEmpty, cache_read_tokens: logs.reduce(0) { $0 + $1.cache_read },
                    is_sample: sample > 0)
    }

    /// Sample usage grows through the month at a steady daily rate.
    private static func sampleTokens(_ provider: String, since start: Date) -> Int64 {
        let perDay: Int64 = switch provider {
        case "openai": 56_000
        case "perplexity": 19_000
        default: 0
        }
        let days = Calendar.current.dateComponents([.day], from: start, to: Date()).day ?? 0
        return perDay * Int64(days + 1)
    }
}
