import Foundation

/// A subscription plan and the token budget it suggests.
///
/// None of the companies publishes token limits, so budgets are estimates: a
/// weekly figure for the $20 plan, scaled for the other plans. A plan is
/// never stored. It's recognized from the budget, so editing the budget by
/// hand simply makes it "Custom".
struct Plan: Identifiable, Hashable {
    let id: String
    let name: String
    let weekly: Int64

    static func all(for service: Service) -> [Plan] {
        switch service {
        case .anthropic:
            // Pro is rounded up from the busiest week seen in Claude Code's
            // logs on a Pro account (7.46M). Anthropic states Max is 5x and
            // Ultra (formerly Max 20x) 10x Pro's weekly usage.
            [Plan(id: "pro", name: "Pro", weekly: 7_500_000),
             Plan(id: "max", name: "Max", weekly: 37_500_000),
             Plan(id: "ultra", name: "Ultra", weekly: 75_000_000)]
        case .openai:
            // Plus is a starting point; the Pro tiers are scaled by price.
            [Plan(id: "plus", name: "Plus", weekly: 500_000),
             Plan(id: "pro100", name: "Pro 100", weekly: 2_500_000),
             Plan(id: "pro200", name: "Pro 200", weekly: 5_000_000),
             Plan(id: "pro500", name: "Pro 500", weekly: 12_500_000)]
        case .perplexity:
            // Pro is a starting point; Max is scaled by price.
            [Plan(id: "pro", name: "Pro", weekly: 250_000),
             Plan(id: "max", name: "Max", weekly: 2_500_000)]
        }
    }

    /// The budget for a period: a week, four weeks, or a seventh of a week.
    func budget(_ period: String) -> Int64 {
        switch period {
        case "day": Int64((Double(weekly) / 7 / 1_000).rounded()) * 1_000
        case "week": weekly
        default: weekly * 4
        }
    }

    static func matching(_ service: Service, budget: Int64, period: String) -> Plan? {
        all(for: service).first { $0.budget(period) == budget }
    }

    /// How the estimate was made, for the note under the budget.
    static func basis(_ service: Service) -> String {
        switch service {
        case .anthropic: "Estimate. Anthropic doesn't publish token limits, only that Max is 5× and Ultra 10× Pro each week."
        case .openai: "Estimate. OpenAI doesn't publish token limits, so the Pro plans are scaled by price."
        case .perplexity: "Estimate. Perplexity doesn't publish token limits, so Max is scaled by price."
        }
    }

    /// The Claude plan this Mac's Claude Code is signed in with. Reads only
    /// the plan type from ~/.claude.json; that file holds no password or key
    /// the app uses, and nothing from it is stored or sent.
    static func detectClaude() -> Plan? {
        struct File: Decodable {
            struct Account: Decodable {
                var organizationType: String?
                var organizationRateLimitTier: String?
            }
            var oauthAccount: Account?
        }
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude.json")
        guard let data = try? Data(contentsOf: url),
              let account = (try? JSONDecoder().decode(File.self, from: data))?.oauthAccount else { return nil }
        let id: String? = switch account.organizationType {
        case "claude_pro": "pro"
        case "claude_max": account.organizationRateLimitTier?.contains("20x") == true ? "ultra" : "max"
        case "claude_ultra": "ultra"
        default: nil
        }
        return all(for: .anthropic).first { $0.id == id }
    }
}
