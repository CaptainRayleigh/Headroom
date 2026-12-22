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
    /// The plan Claude Code is signed in with, if it can be read.
    @Published var claudePlan: Plan?
    /// Demo mode's services and hand-logged usage, kept on this Mac.
    private var demo = Demo.State(models: [])

    let api = SupabaseAPI()
    private var poller: Task<Void, Never>?

    var formats: Formats { Formats(settings: settings) }

    /// The ring with the highest share of its budget used, for the menu bar.
    var hottest: Ring? { rings.max { $0.ratio < $1.ratio } }

    func start() {
        if Demo.isOn {
            email = "demo"
            demo = Demo.load()
            applyDemo()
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
            applyDemo()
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

    /// Demo mode: works out every ring again from the saved services.
    private func applyDemo() {
        withAnimation(.snappy) {
            models = demo.models
            rings = demo.models.map { Demo.ring($0, manual: demo.manual[$0.provider] ?? [:], local: localUsage) }
        }
        lastLoaded = Date()
    }

    private func changeDemo(_ change: (inout Demo.State) -> Void) {
        change(&demo)
        Demo.save(demo)
        applyDemo()
    }

    func detectPlan() async {
        let plan = await Task.detached { Plan.detectClaude() }.value
        if plan != claudePlan { claudePlan = plan }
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

    /// Adds hand-logged tokens to today; a negative number takes back what was
    /// logged today. Returns what went wrong, if anything.
    func logUsage(_ provider: String, tokens: Int64) async -> String? {
        if Demo.isOn {
            changeDemo { d in
                let today = ClaudeCodeLogs.dayString(Date())
                var days = d.manual[provider] ?? [:]
                let sum = max((days[today] ?? 0) + tokens, 0)
                guard sum > 0 || days[today] != nil else { return }
                days[today] = sum
                d.manual[provider] = days
            }
            return nil
        }
        return await write { try await self.api.logManualUsage(provider: provider, tokens: tokens, costUSD: 0) }
    }

    func save(_ model: TrackedModel) async -> String? {
        if Demo.isOn {
            changeDemo { d in d.models = d.models.map { $0.id == model.id ? model : $0 } }
            return nil
        }
        return await write { try await self.api.saveModel(model) }
    }

    func add(_ model: NewTrackedModel) async -> String? {
        if Demo.isOn {
            changeDemo { $0.models.append(Demo.model(model)) }
            return nil
        }
        return await write { try await self.api.addModel(model) }
    }

    /// Runs one change against the database, then loads the result.
    private func write(_ change: () async throws -> Void) async -> String? {
        do {
            try await change()
        } catch APIError.signedOut {
            phase = .signedOut
            return APIError.signedOut.errorDescription
        } catch {
            return error.localizedDescription
        }
        await reload()
        return nil
    }
}
