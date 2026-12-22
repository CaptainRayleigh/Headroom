import Foundation

enum APIError: LocalizedError {
    case signedOut
    case http(Int, String)
    case confirmEmail

    var errorDescription: String? {
        switch self {
        case .signedOut: "You're signed out."
        case .http(let code, let body): Self.message(code: code, body: body)
        case .confirmEmail: "Check your inbox to confirm the account, then sign in."
        }
    }

    private static func message(code: Int, body: String) -> String {
        if let data = body.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            for key in ["error_description", "msg", "message", "error"] {
                if let s = obj[key] as? String { return s }
            }
        }
        return "Request failed (HTTP \(code))."
    }
}

struct Session: Codable {
    var accessToken: String
    var refreshToken: String
    var expiresAt: Date
    var email: String?
}

/// A small Supabase client over URLSession: password auth, PostgREST and
/// one edge function. Keeps the refresh token in the keychain.
actor SupabaseAPI {
    private let base = Config.supabaseURL
    private let key = Config.publishableKey
    private let decoder = JSONDecoder()
    private(set) var session: Session?

    // MARK: Auth

    /// Restores the last session from the keychain, if any.
    func restore() async -> Session? {
        guard let token = Keychain.load() else { return nil }
        do {
            return try await refresh(using: token)
        } catch {
            // A refresh token that no longer works is useless; drop it.
            if case APIError.http(let code, _) = error, (400...499).contains(code) {
                Keychain.clear()
            }
            return nil
        }
    }

    func signIn(email: String, password: String) async throws -> Session {
        let body = try JSONSerialization.data(withJSONObject: ["email": email, "password": password])
        let data = try await send("auth/v1/token", query: [URLQueryItem(name: "grant_type", value: "password")],
                                  method: "POST", body: body, authorized: false)
        return try adopt(data)
    }

    func signUp(email: String, password: String) async throws -> Session {
        let body = try JSONSerialization.data(withJSONObject: ["email": email, "password": password])
        let data = try await send("auth/v1/signup", method: "POST", body: body, authorized: false)
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard obj?["access_token"] != nil else { throw APIError.confirmEmail }
        return try adopt(data)
    }

    func signOut() async {
        if session != nil {
            _ = try? await send("auth/v1/logout", method: "POST", body: nil)
        }
        session = nil
        Keychain.clear()
    }

    private func refresh(using token: String) async throws -> Session {
        let body = try JSONSerialization.data(withJSONObject: ["refresh_token": token])
        let data = try await send("auth/v1/token", query: [URLQueryItem(name: "grant_type", value: "refresh_token")],
                                  method: "POST", body: body, authorized: false)
        return try adopt(data)
    }

    private func adopt(_ data: Data) throws -> Session {
        struct TokenResponse: Decodable {
            struct User: Decodable { let email: String? }
            let access_token: String
            let refresh_token: String
            let expires_in: Double
            let user: User?
        }
        let t = try decoder.decode(TokenResponse.self, from: data)
        let s = Session(accessToken: t.access_token, refreshToken: t.refresh_token,
                        expiresAt: Date().addingTimeInterval(t.expires_in), email: t.user?.email)
        session = s
        Keychain.save(s.refreshToken)
        return s
    }

    private func validAccessToken() async throws -> String {
        guard let s = session else { throw APIError.signedOut }
        if s.expiresAt.timeIntervalSinceNow > 60 { return s.accessToken }
        return try await refresh(using: s.refreshToken).accessToken
    }

    // MARK: Data

    func claimOwner() async throws -> Bool {
        let data = try await send("rest/v1/rpc/claim_owner", method: "POST", body: Data("{}".utf8))
        return (try? decoder.decode(Bool.self, from: data)) ?? false
    }

    func rings() async throws -> [Ring] {
        let data = try await send("rest/v1/rpc/ring_summary", method: "POST", body: Data("{}".utf8))
        return try decoder.decode([Ring].self, from: data)
    }

    func settings() async throws -> AppSettings {
        let data = try await send("rest/v1/app_settings",
                                  query: [URLQueryItem(name: "select", value: "ring_display,currency_code,usd_rate,edge_strip")])
        return try decoder.decode([AppSettings].self, from: data).first ?? .fallback
    }

    func saveSettings(_ s: AppSettings) async throws {
        let body = try JSONEncoder().encode(s)
        _ = try await send("rest/v1/app_settings", query: [URLQueryItem(name: "singleton", value: "eq.true")],
                           method: "PATCH", body: body)
    }

    func models() async throws -> [TrackedModel] {
        let data = try await send("rest/v1/tracked_models", query: [
            URLQueryItem(name: "select", value: "id,display_name,provider,model_prefix,budget_usd,budget_period,input_usd_per_mtok,output_usd_per_mtok,color,sort_order,pinned,token_budget"),
            URLQueryItem(name: "order", value: "sort_order.asc,created_at.asc"),
        ])
        return try decoder.decode([TrackedModel].self, from: data)
    }

    func saveModel(_ m: TrackedModel) async throws {
        let body = try JSONEncoder().encode(m)
        _ = try await send("rest/v1/tracked_models", query: [URLQueryItem(name: "id", value: "eq.\(m.id.uuidString.lowercased())")],
                           method: "PATCH", body: body)
    }

    /// Adds tokens (negative to correct) to today's manual row for a provider.
    func logManualUsage(provider: String, tokens: Int64, costUSD: Double) async throws {
        let body = try JSONSerialization.data(withJSONObject: [
            "p_provider": provider, "p_tokens": tokens, "p_cost_usd": costUSD,
        ])
        _ = try await send("rest/v1/rpc/log_manual_usage", method: "POST", body: body)
    }

    /// Stores Claude Code's daily totals (absolute values per day).
    func setClaudeCodeUsage(_ days: [LocalDayUsage]) async throws {
        let body = try JSONEncoder().encode(["p_days": days])
        _ = try await send("rest/v1/rpc/set_claude_code_usage", method: "POST", body: body)
    }

    func addModel(_ m: NewTrackedModel) async throws {
        let body = try JSONEncoder().encode(m)
        _ = try await send("rest/v1/tracked_models", method: "POST", body: body)
    }

    func deleteModel(_ id: UUID) async throws {
        _ = try await send("rest/v1/tracked_models", query: [URLQueryItem(name: "id", value: "eq.\(id.uuidString.lowercased())")],
                           method: "DELETE")
    }

    func syncRuns() async throws -> [SyncRun] {
        let data = try await send("rest/v1/sync_runs", query: [
            URLQueryItem(name: "select", value: "*"),
            URLQueryItem(name: "order", value: "started_at.desc"),
            URLQueryItem(name: "limit", value: "6"),
        ])
        return try decoder.decode([SyncRun].self, from: data)
    }

    /// Asks the edge function to pull fresh usage from the providers now.
    func syncNow() async throws -> SyncResponse {
        let data = try await send("functions/v1/sync-usage", method: "POST", body: Data("{\"source\":\"app\"}".utf8))
        return try decoder.decode(SyncResponse.self, from: data)
    }

    // MARK: Transport

    private func send(_ path: String, query: [URLQueryItem] = [], method: String = "GET",
                      body: Data? = nil, authorized: Bool = true) async throws -> Data {
        var comps = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { comps.queryItems = query }
        var req = URLRequest(url: comps.url!)
        req.httpMethod = method
        req.timeoutInterval = 70
        req.setValue(key, forHTTPHeaderField: "apikey")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if authorized {
            req.setValue("Bearer \(try await validAccessToken())", forHTTPHeaderField: "Authorization")
        }
        req.httpBody = body
        let (data, response) = try await URLSession.shared.data(for: req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            throw APIError.http(code, String(data: data, encoding: .utf8) ?? "")
        }
        return data
    }
}
