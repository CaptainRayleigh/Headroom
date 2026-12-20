import Foundation

/// Where the app's Supabase project lives. The publishable key is safe to
/// ship in a client: every table is behind row level security, and only the
/// signed-in owner can read or change anything.
enum Config {
    static let supabaseURL = URL(string: "https://jlhcvvjlpojjkgmtorui.supabase.co")!
    static let publishableKey = "sb_publishable_MkQk_EMyc458vx1Exzu7dg_8kKSH0rB"

    /// How often the app re-reads the rings from Supabase. The database is
    /// refreshed from the providers by the cron job every 30 minutes.
    static let pollInterval: TimeInterval = 60
}
