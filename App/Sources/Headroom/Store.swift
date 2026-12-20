import Foundation
import SwiftUI

/// App state shared by the menu bar, the edge strip and settings.
@MainActor
final class Store: ObservableObject {
    enum Phase: Equatable {
        case starting
        case signedOut
        case notOwner
        case ready
    }

    @Published var phase: Phase = .starting
    @Published var email: String?
    @Published var rings: [Ring] = []
    @Published var settings: AppSettings = .fallback
    @Published var models: [TrackedModel] = []
    @Published var syncRuns: [SyncRun] = []
    @Published var lastLoaded: Date?
    @Published var isSyncing = false
    @Published var error: String?
    @Published var notice: String?

    /// Whether the notch widget is open.
    @Published var islandOpen = false
    /// The service whose tab is selected in the notch widget.
    @Published var selected: Service = .anthropic
    /// The open widget's height, notch included, measured from its content.
    @Published var widgetHeight: CGFloat = 290
    /// The notch the widget hangs from.
    @Published var notch: NotchGeometry?

    /// Claude Code usage read from this Mac's logs, per local day.
    @Published var localUsage: [LocalDayUsage] = []
    /// When the Claude Code logs were last read, if they exist.
    @Published var lastLocalScan: Date?
    private let logs = ClaudeCodeLogs()
    private var uploaded: [LocalDayUsage] = []

    let api = SupabaseAPI()
    private var poller: Task<Void, Never>?

    var formats: Formats { Formats(settings: settings) }

    /// The ring with the highest share of its budget used, for the menu bar.
    var hottest: Ring? { rings.max { $0.ratio < $1.ratio } }

    func start() {
        if Demo.isOn {
            email = "demo"
            rings = Demo.rings
            models = Demo.models
            lastLoaded = Date()
            phase = .ready
            startPolling()
            return
        }
        Task {
            if let s = await api.restore() {
                email = s.email
                await afterSignIn()
            } else {
                phase = .signedOut
            }
        }
    }

    // MARK: Auth

    func signIn(email: String, password: String, create: Bool) async {
        error = nil
        notice = nil
        do {
            let s = create
                ? try await api.signUp(email: email, password: password)
                : try await api.signIn(email: email, password: password)
            self.email = s.email
            await afterSignIn()
        } catch APIError.confirmEmail {
            notice = APIError.confirmEmail.errorDescription
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func afterSignIn() async {
        do {
            if try await api.claimOwner() {
                phase = .ready
                await reload()
                startPolling()
            } else {
                phase = .notOwner
            }
        } catch {
            self.error = error.localizedDescription
            phase = .signedOut
        }
    }

    func signOut() async {
        poller?.cancel()
        await api.signOut()
        rings = []
        models = []
        syncRuns = []
        email = nil
        phase = .signedOut
    }

    // MARK: Data

    private func startPolling() {
        poller?.cancel()
        poller = Task { [weak self] in
            await self?.refreshLocal()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Config.pollInterval))
                await self?.refreshLocal()
                await self?.reload()
            }
        }
    }

    /// Re-reads Claude Code's logs and, when the totals changed, stores them.
    func refreshLocal() async {
        guard await logs.isAvailable else { return }
        let since = Calendar.current.date(byAdding: .day, value: -40, to: Date()) ?? Date()
        let days = await logs.scan(since: since)
        localUsage = days
        lastLocalScan = Date()
        if Demo.isOn {
            withAnimation(.snappy) { rings = rings.map(applyLocal) }
            lastLoaded = Date()
            return
        }
        guard phase == .ready else { return }
        let changed = days.filter { !uploaded.contains($0) }
        guard !changed.isEmpty else { return }
        do {
            try await api.setClaudeCodeUsage(changed)
            uploaded = days
            await reload()
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// Demo mode: puts this Mac's real Claude Code totals on the Claude ring.
    private func applyLocal(_ ring: Ring) -> Ring {
        guard ring.provider == "anthropic" else { return ring }
        let cutoff = ring.period_start
        let inPeriod = localUsage.filter { $0.day >= cutoff }
        guard !inPeriod.isEmpty else { return ring }
        var r = ring
        r.input_tokens = inPeriod.reduce(0) { $0 + $1.input + $1.cache_write }
        r.output_tokens = inPeriod.reduce(0) { $0 + $1.output }
        r.cache_read_tokens = inPeriod.reduce(0) { $0 + $1.cache_read }
        r.requests = inPeriod.reduce(0) { $0 + $1.requests }
        r.total_tokens = r.input_tokens + r.output_tokens
        r.tokens_left = max(r.token_budget - r.total_tokens, 0)
        r.token_ratio = Num(Double(r.total_tokens) / Double(r.token_budget))
        r.last_activity = inPeriod.first?.day
        r.has_local_data = true
        r.has_api_data = false
        r.spent_usd = Num(0)
        r.left_usd = r.budget_usd
        return r
    }

    func reload() async {
        guard phase == .ready, !Demo.isOn else { return }
        do {
            async let r = api.rings()
            async let s = api.settings()
            async let m = api.models()
            async let runs = api.syncRuns()
            let (rr, ss, mm, rn) = try await (r, s, m, runs)
            withAnimation(.snappy) {
                rings = rr
                settings = ss
                models = mm
                syncRuns = rn
            }
            lastLoaded = Date()
            error = nil
        } catch APIError.signedOut {
            phase = .signedOut
        } catch {
            self.error = error.localizedDescription
        }
    }

    func syncNow() async {
        if Demo.isOn { notice = "Demo mode: nothing to sync."; return }
        isSyncing = true
        defer { isSyncing = false }
        do {
            let res = try await api.syncNow()
            let parts = res.results.map { r in
                if let s = r.skipped { return "\(r.provider.capitalized): \(s)" }
                if let e = r.error { return "\(r.provider.capitalized): \(e)" }
                return "\(r.provider.capitalized): \(r.rows) day rows"
            }
            notice = parts.joined(separator: "\n")
            await reload()
        } catch {
            self.error = error.localizedDescription
        }
    }

    func update(_ change: (inout AppSettings) -> Void) {
        var s = settings
        change(&s)
        settings = s
        if Demo.isOn { return }
        Task {
            do { try await api.saveSettings(s) } catch { self.error = error.localizedDescription }
        }
    }

    /// Logs usage by hand, for services without a usage API (or no key yet).
    func logUsage(_ provider: String, tokens: Int64, costUSD: Double) async {
        if Demo.isOn {
            rings = rings.map { r in
                guard r.provider == provider else { return r }
                var r = r
                r.input_tokens = max(r.input_tokens + tokens, 0)
                r.total_tokens = r.input_tokens + r.output_tokens
                r.tokens_left = max(r.token_budget - r.total_tokens, 0)
                r.token_ratio = Num(Double(r.total_tokens) / Double(r.token_budget))
                r.spent_usd = Num(max(r.spent_usd.value + costUSD, 0))
                r.left_usd = Num(max(r.budget_usd.value - r.spent_usd.value, 0))
                r.has_manual_data = true
                return r
            }
            return
        }
        do {
            try await api.logManualUsage(provider: provider, tokens: tokens, costUSD: costUSD)
            await reload()
        } catch { self.error = error.localizedDescription }
    }

    func save(_ model: TrackedModel) async {
        if Demo.isOn {
            models = models.map { $0.id == model.id ? model : $0 }
            rings = rings.map { r in
                guard r.id == model.id else { return r }
                var r = r
                r.display_name = model.display_name
                r.token_budget = model.token_budget
                r.budget_period = model.budget_period
                r.tokens_left = max(model.token_budget - r.total_tokens, 0)
                r.token_ratio = Num(Double(r.total_tokens) / Double(max(model.token_budget, 1)))
                return r
            }
            return
        }
        do {
            try await api.saveModel(model)
            await reload()
        } catch { self.error = error.localizedDescription }
    }

    func add(_ model: NewTrackedModel) async {
        do {
            try await api.addModel(model)
            await reload()
        } catch { self.error = error.localizedDescription }
    }

    func delete(_ id: UUID) async {
        do {
            try await api.deleteModel(id)
            await reload()
        } catch { self.error = error.localizedDescription }
    }
}
