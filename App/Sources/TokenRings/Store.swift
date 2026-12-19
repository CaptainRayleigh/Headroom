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

    /// Rings whose card is open on the edge strip because the pointer is on them.
    @Published var hovered: UUID?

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
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Config.pollInterval))
                await self?.reload()
            }
        }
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

    func togglePin(_ ring: Ring) {
        if Demo.isOn {
            rings = rings.map { r in
                guard r.id == ring.id else { return r }
                return Ring(id: r.id, display_name: r.display_name, provider: r.provider, color: r.color,
                            pinned: !r.pinned, sort_order: r.sort_order, budget_period: r.budget_period,
                            period_start: r.period_start, budget_usd: r.budget_usd, spent_usd: r.spent_usd,
                            left_usd: r.left_usd, used_ratio: r.used_ratio, input_tokens: r.input_tokens,
                            output_tokens: r.output_tokens, total_tokens: r.total_tokens,
                            requests: r.requests, cost_is_estimate: r.cost_is_estimate)
            }
            return
        }
        Task {
            do {
                try await api.setPinned(ring.id, !ring.pinned)
                await reload()
            } catch { self.error = error.localizedDescription }
        }
    }

    func save(_ model: TrackedModel) async {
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
