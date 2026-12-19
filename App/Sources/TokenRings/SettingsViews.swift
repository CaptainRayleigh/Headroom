import AppKit
import SwiftUI

/// The settings window, opened from the menu or the strip's gear.
@MainActor
final class SettingsWindow {
    static let shared = SettingsWindow()
    private var window: NSWindow?

    func show(store: Store) {
        if window == nil {
            let host = NSHostingController(rootView: SettingsView().environmentObject(store))
            let w = NSWindow(contentViewController: host)
            w.title = "TokenRings Settings"
            w.styleMask = [.titled, .closable, .miniaturizable]
            w.isReleasedWhenClosed = false
            w.setContentSize(NSSize(width: 640, height: 460))
            w.center()
            window = w
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}

struct SettingsView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        TabView {
            DisplayTab().tabItem { Label("Display", systemImage: "circle.circle") }
            ModelsTab().tabItem { Label("Services", systemImage: "circle.dashed") }
            AccountTab().tabItem { Label("Account", systemImage: "person.crop.circle") }
        }
        .padding(16)
        .frame(width: 640, height: 460)
    }
}

// MARK: Sidebar

struct DisplayTab: View {
    @EnvironmentObject var store: Store
    @Local private var rateText = ""

    var body: some View {
        Form {
            Section {
                Picker("Show under the rings", selection: Binding(
                    get: { store.settings.ring_display },
                    set: { v in store.update { $0.ring_display = v } })) {
                    ForEach(RingDisplay.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            Section("Currency") {
                Picker("Show amounts in", selection: Binding(
                    get: { store.settings.currency_code },
                    set: { v in store.update { $0.currency_code = v } })) {
                    ForEach(["USD", "EUR", "GBP", "INR", "JPY", "CAD", "AUD"], id: \.self) { Text($0).tag($0) }
                }
                HStack {
                    TextField("1 USD equals", text: $rateText)
                        .onSubmit(saveRate)
                    Text(store.settings.currency_code).foregroundStyle(.secondary)
                    Button("Save", action: saveRate)
                }
                Text("Providers bill in US dollars. Amounts are converted at this rate.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { rateText = String(store.settings.usd_rate.value) }
        .onChange(of: store.settings.usd_rate) { _, v in rateText = String(v.value) }
    }

    private func saveRate() {
        guard let v = Double(rateText.replacingOccurrences(of: ",", with: ".")), v > 0 else { return }
        store.update { $0.usd_rate = Num(v) }
    }
}

// MARK: Models

struct ModelsTab: View {
    @EnvironmentObject var store: Store
    @Local private var editing: TrackedModel?
    @Local private var adding = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Table(rows) {
                TableColumn("Service") { r in
                    HStack(spacing: 7) {
                        ServiceLogo(service: Service(provider: r.model.provider), size: 14)
                            .padding(3)
                            .background(Circle().fill(Color(hex: "#0B1110")))
                        Text(r.model.display_name)
                    }
                }
                TableColumn("Used") { r in
                    Text("\(store.formats.tokens(r.ring?.total_tokens ?? 0)) · \(store.formats.percent(r.ring?.ratio ?? 0))")
                        .monospacedDigit()
                }
                .width(90)
                TableColumn("Left") { r in
                    Text(store.formats.tokens(r.ring?.tokens_left ?? r.model.token_budget)).monospacedDigit()
                }
                .width(60)
                TableColumn("Token budget") { r in
                    Text("\(store.formats.tokens(r.model.token_budget)) / \(r.model.budget_period)").monospacedDigit()
                }
                TableColumn("Spent") { r in Text(store.formats.money(r.ring?.spent_usd.value ?? 0)).monospacedDigit() }
                    .width(70)
                TableColumn("") { r in
                    Button("Edit") { editing = r.model }.controlSize(.small)
                }
                .width(44)
            }
            HStack {
                let used = store.rings.reduce(Int64(0)) { $0 + $1.total_tokens }
                let budget = store.rings.reduce(Int64(0)) { $0 + $1.token_budget }
                Text("Total: \(store.formats.tokens(used)) of \(store.formats.tokens(budget)) tokens")
                    .font(.callout.weight(.medium))
                    .monospacedDigit()
                Spacer()
                Button("Add service…") { adding = true }
            }
        }
        .sheet(item: $editing) { m in
            ModelEditor(model: m, isNew: false)
        }
        .sheet(isPresented: $adding) {
            ModelEditor(model: TrackedModel(
                id: UUID(), display_name: "", provider: "perplexity", model_prefix: "",
                budget_usd: Num(20), budget_period: "month", input_usd_per_mtok: Num(0),
                output_usd_per_mtok: Num(0), color: Service.perplexity.brandColor,
                sort_order: (store.models.map(\.sort_order).max() ?? -1) + 1, pinned: false,
                token_budget: 1_000_000),
                isNew: true)
        }
    }

    struct RowItem: Identifiable {
        let model: TrackedModel
        let ring: Ring?
        var id: UUID { model.id }
    }

    private var rows: [RowItem] {
        store.models.map { m in RowItem(model: m, ring: store.rings.first { $0.id == m.id }) }
    }
}

struct ModelEditor: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @Local var model: TrackedModel
    let isNew: Bool
    @Local private var color = Color.white
    @Local private var confirmDelete = false
    @Local private var logTokens: Int64 = 0
    @Local private var logCost: Double = 0
    @Local private var logged: String?

    private var service: Service { Service(provider: model.provider) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(isNew ? "Add a service" : "Edit \(model.display_name)").font(.headline)
            Form {
                Section {
                    Picker("Service", selection: $model.provider) {
                        ForEach(Service.allCases) { s in
                            Text(s.name).tag(s.rawValue)
                        }
                    }
                    .onChange(of: model.provider) { _, p in
                        let s = Service(provider: p)
                        if model.display_name.isEmpty || Service.allCases.map(\.name).contains(model.display_name) {
                            model.display_name = s.name
                        }
                        color = Color(hex: s.brandColor)
                    }
                    TextField("Name", text: $model.display_name)
                    HStack {
                        TextField("Token budget", value: $model.token_budget, format: .number)
                        Picker("per", selection: $model.budget_period) {
                            Text("day").tag("day")
                            Text("week").tag("week")
                            Text("month").tag("month")
                        }
                        .labelsHidden()
                        .frame(width: 90)
                    }
                    TextField("Spending budget (USD)", value: $model.budget_usd.value, format: .number)
                    TextField("Only models starting with (optional)", text: $model.model_prefix)
                        .help("Leave empty to count every model. Or narrow it, e.g. gpt-5 or claude-sonnet")
                    ColorPicker("Ring color", selection: $color, supportsOpacity: false)
                }
                if service == .openai {
                    Section {
                        TextField("Input $ per million tokens", value: $model.input_usd_per_mtok.value, format: .number)
                        TextField("Output $ per million tokens", value: $model.output_usd_per_mtok.value, format: .number)
                    } footer: {
                        Text("OpenAI's usage API gives tokens only, so spend is estimated from these rates.")
                    }
                }
                if !isNew {
                    Section {
                        HStack {
                            TextField("Tokens", value: $logTokens, format: .number)
                            TextField("Cost (USD)", value: $logCost, format: .number)
                                .frame(width: 110)
                            Button("Add") {
                                let t = logTokens, c = logCost
                                Task {
                                    await store.logUsage(model.provider, tokens: t, costUSD: c)
                                    logged = "Added \(store.formats.tokens(t)) tokens to today."
                                    logTokens = 0
                                    logCost = 0
                                }
                            }
                            .disabled(logTokens == 0 && logCost == 0)
                        }
                        if let logged { Text(logged).font(.caption).foregroundStyle(.secondary) }
                    } header: {
                        Text("Log usage by hand")
                    } footer: {
                        Text(service.hasUsageAPI
                             ? "Usage syncs from \(service.company) once its admin key is set in Supabase. Until then, add it here. A negative number corrects a mistake."
                             : "Perplexity doesn't offer a usage API to sync from, so add usage here, from your Perplexity API dashboard. A negative number corrects a mistake.")
                    }
                }
            }
            .formStyle(.grouped)
            HStack {
                if !isNew {
                    Button("Remove", role: .destructive) { confirmDelete = true }
                }
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(isNew ? "Add" : "Save changes") { save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.display_name.isEmpty || model.token_budget <= 0 || model.budget_usd.value <= 0)
            }
        }
        .padding(18)
        .frame(width: 480)
        .onAppear {
            color = Color(hex: model.color)
            if isNew && model.display_name.isEmpty { model.display_name = service.name }
        }
        .confirmationDialog("Remove \(model.display_name)?", isPresented: $confirmDelete) {
            Button("Remove", role: .destructive) {
                Task { await store.delete(model.id); dismiss() }
            }
        } message: {
            Text("Its ring goes away. Usage already recorded stays in the database.")
        }
    }

    private func save() {
        model.color = color.hexString
        model.model_prefix = model.model_prefix.trimmingCharacters(in: .whitespaces)
        let m = model
        Task {
            if isNew {
                await store.add(NewTrackedModel(
                    display_name: m.display_name, provider: m.provider, model_prefix: m.model_prefix,
                    budget_usd: m.budget_usd.value, budget_period: m.budget_period,
                    input_usd_per_mtok: m.input_usd_per_mtok.value, output_usd_per_mtok: m.output_usd_per_mtok.value,
                    color: m.color, sort_order: m.sort_order, token_budget: m.token_budget))
            } else {
                await store.save(m)
            }
            dismiss()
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

// MARK: Account

struct AccountTab: View {
    @EnvironmentObject var store: Store

    var body: some View {
        Form {
            Section("Account") {
                if store.phase == .ready || store.phase == .notOwner {
                    LabeledContent("Signed in as", value: store.email ?? "—")
                    Button("Sign out") { Task { await store.signOut() } }
                } else {
                    SignInForm()
                }
            }
            if store.phase == .ready {
                Section("Provider sync") {
                    HStack {
                        Button {
                            Task { await store.syncNow() }
                        } label: {
                            Label("Refresh from providers now", systemImage: "arrow.clockwise")
                        }
                        .disabled(store.isSyncing)
                        if store.isSyncing { ProgressView().controlSize(.small) }
                    }
                    if let n = store.notice {
                        Text(n).font(.caption).foregroundStyle(.secondary)
                    }
                    Text("ChatGPT (OpenAI API) and Claude (Anthropic API) sync every 30 minutes once OPENAI_ADMIN_KEY and ANTHROPIC_ADMIN_KEY are set as Edge Function secrets in Supabase. Perplexity has no usage API: log its usage in Services → Edit.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ForEach(store.syncRuns) { run in
                        HStack {
                            Image(systemName: run.ok == true ? "checkmark.circle.fill" : (run.ok == false ? "xmark.octagon.fill" : "clock"))
                                .foregroundStyle(run.ok == true ? .green : (run.ok == false ? .red : .secondary))
                            Text(run.provider.capitalized)
                            Text(run.started_at.prefix(16).replacingOccurrences(of: "T", with: " "))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                            Spacer()
                            Text(run.error ?? "\(run.rows_written) rows")
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .foregroundStyle(run.error == nil ? Color.secondary : Color.red)
                                .help(run.error ?? "")
                        }
                        .font(.caption)
                    }
                }
            }
            if let e = store.error {
                Text(e).font(.caption).foregroundStyle(.red)
            }
        }
        .formStyle(.grouped)
    }
}
