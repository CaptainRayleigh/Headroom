import AppKit
import ServiceManagement
import SwiftUI

/// The settings window, opened from the widget's right-click menu. It uses
/// the notch widget's dark palette so the two feel like one app.
@MainActor
final class SettingsWindow {
    static let shared = SettingsWindow()
    private var window: NSWindow?

    func show(store: Store) {
        if window == nil {
            let host = NSHostingController(rootView: SettingsView().environmentObject(store))
            let w = NSWindow(contentViewController: host)
            w.title = "Headroom Settings"
            w.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.appearance = NSAppearance(named: .darkAqua)
            w.backgroundColor = NSColor(Palette.window)
            w.isMovableByWindowBackground = true
            w.isReleasedWhenClosed = false
            w.setContentSize(SettingsView.size)
            w.center()
            window = w
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}

/// Colors shared with the notch widget (from the Figma design).
enum Palette {
    static let window = Color(hex: "#0B0D10")
    static let card = Color(hex: "#111419")
    static let field = Color(hex: "#181C22")
    static let line = Color(hex: "#272C33")
    static let track = Color(hex: "#292D34")
    static let title = Color(hex: "#F8F9FB")
    static let text = Color(hex: "#D3D8DF")
    static let muted = Color(hex: "#9BA4B2")
    static let label = Color(hex: "#B1B8C2")
    static let neutralSurface = Color(hex: "#1B1F26")
    static let neutralBorder = Color(hex: "#333A44")
    static let danger = Color(hex: "#FF6B6B")
}

enum SettingsSection: String, CaseIterable, Identifiable {
    case services, sources, general, account
    var id: String { rawValue }
    var title: String {
        switch self {
        case .services: "Services"
        case .sources: "Sources"
        case .general: "General"
        case .account: "Account"
        }
    }
    var symbol: String {
        switch self {
        case .services: "chart.bar.fill"
        case .sources: "arrow.triangle.2.circlepath"
        case .general: "gearshape.fill"
        case .account: "person.crop.circle.fill"
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject var store: Store
    @Local var section: SettingsSection = .services
    @Namespace private var tabs

    static let size = NSSize(width: 600, height: 580)

    init(section: SettingsSection = .services) {
        _section = Local(wrappedValue: section)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(Palette.line).frame(height: 1)
            ScrollView {
                Group {
                    switch section {
                    case .services: ServicesPane()
                    case .sources: SourcesPane()
                    case .general: GeneralPane()
                    case .account: AccountPane()
                    }
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.never)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Palette.window)
        .foregroundStyle(Palette.text)
        .environment(\.colorScheme, .dark)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Text("Settings")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Palette.title)
                Spacer()
                if store.isSyncing { ProgressView().controlSize(.small) }
            }
            HStack(spacing: 8) {
                ForEach(SettingsSection.allCases) { s in
                    let active = s == section
                    Button {
                        withAnimation(.spring(duration: 0.35, bounce: 0.18)) { section = s }
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: s.symbol).font(.system(size: 11, weight: .semibold))
                            Text(s.title).font(.system(size: 12, weight: active ? .semibold : .medium))
                        }
                        .foregroundStyle(Color(hex: active ? "#F7F5F3" : "#B4BBC5"))
                        .padding(.horizontal, 14)
                        .frame(height: 32)
                        .background {
                            if active {
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(Palette.neutralSurface)
                                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .strokeBorder(Palette.neutralBorder, lineWidth: 1))
                                    .matchedGeometryEffect(id: "section", in: tabs)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 38)
        .padding(.bottom, 16)
    }
}

// MARK: Building blocks

/// A rounded card on the window background.
struct Card<Content: View>: View {
    var padding: CGFloat = 18
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Palette.card))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Palette.line, lineWidth: 1))
    }
}

/// Small uppercase label, as in "TOKENS USED".
struct Eyebrow: View {
    let text: String
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 10, weight: .semibold))
            .tracking(1.3)
            .foregroundStyle(Palette.label)
    }
}

/// A dark text field box.
struct FieldBox<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content
            .textFieldStyle(.plain)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Palette.title)
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Palette.field))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Palette.line, lineWidth: 1))
    }
}

/// A pill button in the widget's style; `tint` colors it for a service.
struct PillButtonStyle: ButtonStyle {
    var surface: Color = Palette.neutralSurface
    var border: Color = Palette.neutralBorder
    var foreground: Color = Color(hex: "#F7F5F3")

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(foreground)
            .padding(.horizontal, 14)
            .frame(height: 32)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(surface))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(border, lineWidth: 1))
            .opacity(configuration.isPressed ? 0.75 : 1)
            .contentShape(Rectangle())
    }
}

/// The widget's progress bar.
struct BudgetBar: View {
    var ratio: Double
    var tint: Color
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 3).fill(Palette.track)
                RoundedRectangle(cornerRadius: 3)
                    .fill(ratio >= 1 ? Palette.danger : tint)
                    .frame(width: max(6, g.size.width * min(ratio, 1)))
            }
        }
        .frame(height: 6)
        .animation(.smooth(duration: 0.5), value: ratio)
    }
}

// MARK: Number fields

/// A number field that updates its value on every keystroke, so Save reacts
/// while typing. It groups digits again once you leave the field.
struct NumberField: View {
    let placeholder: String
    @Binding var value: Double
    var decimals = false
    var negative = false
    var onSubmit: () -> Void = {}
    @Local private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField(placeholder, text: $text)
            .monospacedDigit()
            .focused($focused)
            .onSubmit(onSubmit)
            .onAppear { text = format(value) }
            .onChange(of: text) { _, t in
                guard focused else { return }
                let v = Self.parse(t, decimals: decimals, negative: negative)
                if v != value { value = v }
            }
            .onChange(of: value) { _, v in
                // Set from outside (a plan was picked, or the field was cleared).
                if Self.parse(text, decimals: decimals, negative: negative) != v { text = format(v) }
            }
            .onChange(of: focused) { _, f in
                if !f { text = format(value) }
            }
    }

    private func format(_ v: Double) -> String {
        v == 0 ? "" : v.formatted(.number.precision(.fractionLength(0...(decimals ? 4 : 0))).locale(Locale(identifier: "en_US")))
    }

    /// Reads "10,000,000", "10 000 000", "10M" or "250k".
    static func parse(_ raw: String, decimals: Bool, negative: Bool) -> Double {
        var s = raw.lowercased().filter { !$0.isWhitespace && $0 != "," && $0 != "_" }
        var scale = 1.0
        if !decimals, let last = s.last, let k = ["k": 1e3, "m": 1e6, "b": 1e9][last] {
            scale = k
            s.removeLast()
        }
        guard s.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == "." || $0 == "-") }), let v = Double(s) else { return 0 }
        let n = min(max(v * scale, negative ? -1e12 : 0), 1e12)
        return decimals ? n : n.rounded()
    }
}

extension Binding where Value == Int64 {
    @MainActor var asDouble: Binding<Double> {
        Binding<Double>(get: { Double(wrappedValue) }, set: { wrappedValue = Int64($0) })
    }
}

// MARK: Services

struct ServicesPane: View {
    @EnvironmentObject var store: Store
    @Local private var problem: String?

    private var models: [TrackedModel] {
        store.models.sorted { Service(provider: $0.provider).tabOrder < Service(provider: $1.provider).tabOrder }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Pick your plan to set a token budget, or type your own. The widget fills up against it and starts over at the end of each period.")
                .font(.system(size: 12))
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(models) { m in
                ServiceCard(model: m, ring: store.rings.first { $0.id == m.id })
                    .id(m.id)
            }
            let missing = Service.allCases.filter { s in !store.models.contains { $0.provider == s.rawValue } }
            if !missing.isEmpty {
                HStack(spacing: 8) {
                    ForEach(missing) { s in
                        Button("Add \(s.name)") { add(s) }
                            .buttonStyle(PillButtonStyle(surface: s.surface, border: s.border, foreground: s.accent))
                    }
                }
            }
            if let p = problem ?? store.error {
                Text(p)
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.danger)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .task { await store.detectPlan() }
    }

    private func add(_ s: Service) {
        let plan = (s == .anthropic ? store.claudePlan : nil) ?? Plan.all(for: s)[0]
        Task {
            problem = await store.add(NewTrackedModel(
                display_name: s.name, provider: s.rawValue, model_prefix: "",
                budget_usd: 20, budget_period: "month", input_usd_per_mtok: 0,
                output_usd_per_mtok: 0, color: s.brandColor,
                sort_order: s.tabOrder, token_budget: plan.budget("month")))
        }
    }
}

/// One service: its usage, its plan and budget, and manual logging.
struct ServiceCard: View {
    @EnvironmentObject var store: Store
    @Local private var draft: TrackedModel
    @Local private var showLog = false
    @Local private var showAdvanced = false
    @Local private var logTokens: Int64 = 0
    @Local private var logged: String?
    @Local private var problem: String?
    @Local private var saving = false
    let ring: Ring?

    init(model: TrackedModel, ring: Ring?) {
        _draft = Local(wrappedValue: model)
        self.ring = ring
    }

    private var service: Service { Service(provider: draft.provider) }
    private var saved: TrackedModel? { store.models.first { $0.id == draft.id } }
    private var dirty: Bool { saved.map { $0 != draft } ?? false }
    private var canSave: Bool { dirty && !saving && draft.token_budget > 0 && draft.display_name.count <= 60 }
    private var plan: Plan? { Plan.matching(service, budget: draft.token_budget, period: draft.budget_period) }

    var body: some View {
        Card {
            header
            if let r = ring {
                VStack(alignment: .leading, spacing: 7) {
                    BudgetBar(ratio: r.ratio, tint: service.accent)
                    HStack {
                        Text("\(store.formats.exact(r.total_tokens)) / \(store.formats.exact(r.token_budget)) tokens")
                            .foregroundStyle(Palette.text)
                        Spacer()
                        Text("\(store.formats.exact(r.tokens_left)) remaining")
                            .foregroundStyle(Palette.muted)
                    }
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
                }
            }
            Rectangle().fill(Palette.line).frame(height: 1)
            planRow
            budgetRow
            note
            disclosure("Log usage by hand", isOn: $showLog)
            if showLog { logRow }
            disclosure("Advanced", isOn: $showAdvanced)
            if showAdvanced { advanced }
        }
        .onChange(of: saved) { old, new in
            // Pick up changes made elsewhere unless there are unsaved edits here.
            if let new, draft == old { draft = new }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(nsImage: BrandMarks.image(service))
                .renderingMode(.template)
                .resizable()
                .frame(width: 18, height: 18)
                .foregroundStyle(service.accent)
                .frame(width: 36, height: 36)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(service.surface))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(service.border, lineWidth: 1))
            VStack(alignment: .leading, spacing: 2) {
                Text(saved?.display_name ?? draft.display_name)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.title)
                Text(sourceText)
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.muted)
            }
            Spacer()
            if let r = ring {
                Text("\(store.formats.percent(r.ratio)) used")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(r.ratio >= 1 ? Palette.danger : service.accent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(service.surface))
            }
        }
    }

    private var sourceText: String {
        guard let r = ring else { return service.company }
        if r.is_sample == true { return "Sample numbers · log your own to replace them" }
        if r.has_local_data { return "From Claude Code logs on this Mac" + (r.has_manual_data ? " + logged by hand" : "") }
        if r.has_api_data { return "From the \(service.company) usage API" }
        if r.has_manual_data { return "Logged by hand" }
        switch service {
        case .anthropic: return "Waiting for Claude Code usage"
        case .openai: return "No usage yet · log it by hand below"
        case .perplexity: return "No usage API · log it by hand below"
        }
    }

    // MARK: Plan and budget

    private var planRow: some View {
        HStack(alignment: .bottom, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Eyebrow(text: "Plan")
                Menu {
                    ForEach(Plan.all(for: service)) { p in
                        Button("\(p.name) · \(store.formats.tokens(p.budget(draft.budget_period))) tokens a \(draft.budget_period)") { choose(p) }
                    }
                } label: {
                    FieldBox {
                        HStack {
                            Text(plan?.name ?? "Custom")
                            Spacer()
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(Palette.muted)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .accessibilityLabel("\(service.name) plan, \(plan?.name ?? "Custom")")
            }
            .frame(maxWidth: .infinity)
            VStack(alignment: .leading, spacing: 8) {
                Eyebrow(text: "Resets every")
                periodPicker
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var periodPicker: some View {
        HStack(spacing: 0) {
            ForEach([("day", "Day"), ("week", "Week"), ("month", "Month")], id: \.0) { value, title in
                let active = draft.budget_period == value
                Button { setPeriod(value) } label: {
                    Text(title)
                        .font(.system(size: 12, weight: active ? .semibold : .medium))
                        .foregroundStyle(active ? Palette.title : Palette.label)
                        .frame(maxWidth: .infinity)
                        .frame(height: 28)
                        .background {
                            if active {
                                RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Palette.neutralBorder)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Palette.field))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Palette.line, lineWidth: 1))
    }

    private var budgetRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Eyebrow(text: "Token budget")
            HStack(spacing: 8) {
                FieldBox {
                    NumberField(placeholder: "Tokens, e.g. 10M", value: $draft.token_budget.asDouble, onSubmit: save)
                }
                Button(saving ? "Saving…" : dirty ? "Save" : "Saved") { save() }
                    .buttonStyle(PillButtonStyle(surface: canSave ? service.surface : Palette.neutralSurface,
                                                 border: canSave ? service.border : Palette.neutralBorder,
                                                 foreground: canSave ? service.accent : Palette.muted))
                    .disabled(!canSave)
            }
        }
    }

    @ViewBuilder private var note: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let problem {
                Text("Couldn't save: \(problem)").foregroundStyle(Palette.danger)
            } else if draft.token_budget <= 0 {
                Text("Enter a budget above zero.").foregroundStyle(Palette.danger)
            } else {
                Text(plan == nil ? "Your own budget. Pick a plan to use an estimate instead." : Plan.basis(service))
            }
            if service == .anthropic, let mine = store.claudePlan, mine != plan {
                HStack(spacing: 8) {
                    Text("Claude Code on this Mac is signed in with \(mine.name).")
                    Button("Use \(mine.name)") { choose(mine) }
                        .buttonStyle(.plain)
                        .fontWeight(.semibold)
                        .foregroundStyle(service.accent)
                }
            }
        }
        .font(.system(size: 11))
        .foregroundStyle(Palette.muted)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func choose(_ p: Plan) { draft.token_budget = p.budget(draft.budget_period) }

    /// A plan's budget follows the period; a custom one stays as typed.
    private func setPeriod(_ period: String) {
        let p = plan
        draft.budget_period = period
        if let p { choose(p) }
    }

    // MARK: Fold-outs

    private func disclosure(_ title: String, isOn: Binding<Bool>) -> some View {
        Button {
            withAnimation(.snappy(duration: 0.2)) { isOn.wrappedValue.toggle() }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .bold))
                    .rotationEffect(.degrees(isOn.wrappedValue ? 90 : 0))
                Text(title).font(.system(size: 12, weight: .medium))
                Spacer()
            }
            .foregroundStyle(Palette.label)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var logRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                FieldBox {
                    NumberField(placeholder: "Tokens to add today", value: $logTokens.asDouble, negative: true, onSubmit: log)
                }
                Button("Add") { log() }
                    .buttonStyle(PillButtonStyle(foreground: logTokens == 0 ? Palette.muted : Color(hex: "#F7F5F3")))
                    .disabled(logTokens == 0)
            }
            Text(logged ?? (service == .perplexity
                 ? "Perplexity has no usage API. Copy the numbers from your Perplexity API dashboard. A negative number takes back tokens logged today."
                 : "For usage Headroom can't see. A negative number takes back tokens logged today."))
                .font(.system(size: 11))
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func log() {
        let t = logTokens
        guard t != 0 else { return }
        logTokens = 0
        Task {
            if let p = await store.logUsage(draft.provider, tokens: t) {
                logged = "Couldn't log that: \(p)"
                logTokens = t
            } else {
                logged = t > 0 ? "Added \(store.formats.exact(t)) tokens to today."
                               : "Took back up to \(store.formats.exact(-t)) tokens logged today."
            }
        }
    }

    private var advanced: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    Eyebrow(text: "Name")
                    FieldBox { TextField(service.name, text: $draft.display_name).onSubmit(save) }
                }
                // Filters and rates only apply to usage pulled from a provider API.
                if service.hasUsageAPI, !Demo.isOn {
                    VStack(alignment: .leading, spacing: 8) {
                        Eyebrow(text: "Only models starting with")
                        FieldBox { TextField("All models", text: $draft.model_prefix).onSubmit(save) }
                    }
                }
            }
            if service == .openai, !Demo.isOn {
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        Eyebrow(text: "Input $ / M tokens")
                        FieldBox { NumberField(placeholder: "0", value: $draft.input_usd_per_mtok.value, decimals: true, onSubmit: save) }
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Eyebrow(text: "Output $ / M tokens")
                        FieldBox { NumberField(placeholder: "0", value: $draft.output_usd_per_mtok.value, decimals: true, onSubmit: save) }
                    }
                }
            }
        }
    }

    private func save() {
        guard canSave else { return }
        draft.model_prefix = draft.model_prefix.trimmingCharacters(in: .whitespaces)
        draft.display_name = draft.display_name.trimmingCharacters(in: .whitespaces)
        if draft.display_name.isEmpty { draft.display_name = service.name }
        let m = draft
        saving = true
        Task {
            problem = await store.save(m)
            saving = false
        }
    }
}

// MARK: Sources

struct SourcesPane: View {
    @EnvironmentObject var store: Store

    private var monthUsage: (tokens: Int64, replies: Int64) {
        let start = Calendar.current.dateInterval(of: .month, for: Date())?.start ?? Date()
        let cutoff = ClaudeCodeLogs.dayString(start)
        let days = store.localUsage.filter { $0.day >= cutoff }
        return (days.reduce(0) { $0 + $1.input + $1.cache_write + $1.output },
                days.reduce(0) { $0 + $1.requests })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Card {
                sourceHeader(.anthropic, "Claude Code logs", status: store.lastLocalScan == nil ? "Not found" : "Live")
                Text("Headroom reads Claude Code's session logs on this Mac every minute. Only daily totals leave the Mac. Chats in the Claude app aren't included.")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 24) {
                    stat("This month", store.formats.exact(monthUsage.tokens) + " tokens")
                    stat("Replies", store.formats.exact(monthUsage.replies))
                    if let t = store.lastLocalScan {
                        stat("Last read", t.formatted(.relative(presentation: .named)))
                    }
                }
                Text("~/.claude/projects")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Palette.label)
            }
            Card {
                sourceHeader(.openai, "Provider usage APIs", status: store.syncRuns.isEmpty ? "Off" : "On")
                Text("ChatGPT (OpenAI) and Claude (Anthropic) API usage can sync every 30 minutes. Add OPENAI_ADMIN_KEY or ANTHROPIC_ADMIN_KEY as Edge Function secrets in Supabase to turn each one on. If Claude Code runs on the same Console account as the Anthropic key, its usage would count twice.")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                if !store.syncRuns.isEmpty {
                    VStack(spacing: 6) {
                        ForEach(store.syncRuns) { run in runRow(run) }
                    }
                }
                if let n = store.notice {
                    Text(n).font(.system(size: 11)).foregroundStyle(Palette.muted)
                }
            }
            Card {
                sourceHeader(.perplexity, "Perplexity", status: "Manual")
                Text("Perplexity doesn't offer a usage API. Log its tokens under Services → Perplexity → Log usage by hand.")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button {
                    Task {
                        await store.refreshLocal()
                        await store.syncNow()
                    }
                } label: {
                    Label("Refresh now", systemImage: "arrow.clockwise")
                }
                .buttonStyle(PillButtonStyle())
                .disabled(store.isSyncing)
                Spacer()
            }
        }
    }

    private func sourceHeader(_ s: Service, _ title: String, status: String) -> some View {
        HStack(spacing: 12) {
            Image(nsImage: BrandMarks.image(s))
                .renderingMode(.template)
                .resizable()
                .frame(width: 16, height: 16)
                .foregroundStyle(s.accent)
                .frame(width: 32, height: 32)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(s.surface))
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Palette.title)
            Spacer()
            Text(status)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(status == "Live" || status == "On" ? s.accent : Palette.label)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(status == "Live" || status == "On" ? s.surface : Palette.neutralSurface))
        }
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Eyebrow(text: label)
            Text(value)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Palette.title)
                .monospacedDigit()
        }
    }

    private func runRow(_ run: SyncRun) -> some View {
        HStack(spacing: 8) {
            Circle()
                .fill(run.ok == true ? Color(hex: "#7AE3D2") : (run.ok == false ? Palette.danger : Palette.muted))
                .frame(width: 6, height: 6)
            Text(Service(provider: run.provider).company)
            Text(run.started_at.prefix(16).replacingOccurrences(of: "T", with: " "))
                .foregroundStyle(Palette.muted)
                .monospacedDigit()
            Spacer()
            Text(run.error ?? "\(run.rows_written) rows")
                .lineLimit(1)
                .truncationMode(.tail)
                .foregroundStyle(run.error == nil ? Palette.muted : Palette.danger)
                .help(run.error ?? "")
        }
        .font(.system(size: 11))
    }
}

// MARK: General

struct GeneralPane: View {
    @EnvironmentObject var store: Store
    @Local private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @Local private var loginError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Card {
                Toggle(isOn: Binding(get: { launchAtLogin }, set: setLaunchAtLogin)) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Open at login")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Palette.title)
                        Text("Start Headroom when you log in, so the widget is always in the notch.")
                            .font(.system(size: 12))
                            .foregroundStyle(Palette.muted)
                    }
                }
                .toggleStyle(.switch)
                .tint(Color(hex: "#7AE3D2"))
                if let loginError {
                    Text(loginError).font(.system(size: 11)).foregroundStyle(Palette.danger)
                }
            }
            Card {
                Text("Using the widget")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Palette.title)
                VStack(alignment: .leading, spacing: 8) {
                    tip("cursorarrow.rays", "Move the pointer onto the notch to open it. It closes when you move away.")
                    tip("hand.point.up.left", "Hover or click a tab to switch between Claude, ChatGPT and Perplexity.")
                    tip("contextualmenu.and.cursorarrow", "Right-click the widget for Refresh, Settings and Quit.")
                }
            }
            HStack {
                Text("Headroom \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev")")
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.muted)
                Spacer()
                Button("Quit Headroom") { NSApp.terminate(nil) }
                    .buttonStyle(PillButtonStyle(foreground: Palette.danger))
            }
        }
    }

    private func tip(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 12))
                .foregroundStyle(Palette.label)
                .frame(width: 18)
            Text(text)
                .font(.system(size: 12))
                .foregroundStyle(Palette.text)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = "macOS didn't allow this: \(error.localizedDescription)"
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}

// MARK: Account

struct AccountPane: View {
    @EnvironmentObject var store: Store

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Card {
                if Demo.isOn {
                    Text("Demo mode")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Palette.title)
                    Text("ChatGPT and Perplexity show sample numbers, and nothing is saved. Claude shows your real Claude Code usage. Open Headroom without --demo to use your account.")
                        .font(.system(size: 12))
                        .foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                } else if store.phase == .ready || store.phase == .notOwner {
                    HStack(spacing: 12) {
                        Image(systemName: "person.crop.circle.fill")
                            .font(.system(size: 28))
                            .foregroundStyle(Palette.label)
                        VStack(alignment: .leading, spacing: 2) {
                            Eyebrow(text: "Signed in as")
                            Text(store.email ?? "—")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Palette.title)
                        }
                        Spacer()
                        Button("Sign out") { Task { await store.signOut() } }
                            .buttonStyle(PillButtonStyle())
                    }
                    Text("Budgets and usage totals are stored in your own Supabase project. Only this account can read them.")
                        .font(.system(size: 12))
                        .foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    SignInForm()
                }
            }
            if let e = store.error {
                Text(e).font(.system(size: 11)).foregroundStyle(Palette.danger)
            }
        }
    }
}

extension Color {
    var hexString: String {
        let c = NSColor(self).usingColorSpace(.sRGB) ?? .white
        return String(format: "#%02X%02X%02X",
                      Int((c.redComponent * 255).rounded()),
                      Int((c.greenComponent * 255).rounded()),
                      Int((c.blueComponent * 255).rounded()))
    }
}
