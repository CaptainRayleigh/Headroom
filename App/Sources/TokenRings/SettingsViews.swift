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
            DisplayTab().tabItem { Label("Sidebar", systemImage: "sidebar.right") }
            ModelsTab().tabItem { Label("Models", systemImage: "circle.dashed") }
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
                Toggle("Show the ring strip on the right edge of the screen", isOn: Binding(
                    get: { store.settings.edge_strip },
                    set: { v in store.update { $0.edge_strip = v } }))
                Picker("Show on the rings", selection: Binding(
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
                TableColumn("Model") { r in
                    HStack(spacing: 6) {
                        Circle().fill(Color(hex: r.model.color)).frame(width: 8, height: 8)
                        Text(r.model.display_name)
                    }
                }
                TableColumn("Used") { r in Text(store.formats.percent(r.ring?.ratio ?? 0)).monospacedDigit() }
                    .width(50)
                TableColumn("Spent") { r in Text(store.formats.money(r.ring?.spent_usd.value ?? 0)).monospacedDigit() }
                    .width(80)
                TableColumn("Left") { r in Text(store.formats.money(r.ring?.left_usd.value ?? r.model.budget_usd.value)).monospacedDigit() }
                    .width(80)
                TableColumn("Budget") { r in
                    Text("\(store.formats.money(r.model.budget_usd.value)) / \(r.model.budget_period)").monospacedDigit()
                }
                TableColumn("") { r in
                    Button("Edit") { editing = r.model }.controlSize(.small)
                }
                .width(44)
            }
            HStack {
                let spent = store.rings.reduce(0) { $0 + $1.spent_usd.value }
                let budget = store.rings.reduce(0) { $0 + $1.budget_usd.value }
                Text("Total: \(store.formats.money(spent)) of \(store.formats.money(budget))")
                    .font(.callout.weight(.medium))
                    .monospacedDigit()
                Spacer()
                Button("Add model…") { adding = true }
            }
        }
        .sheet(item: $editing) { m in
            ModelEditor(model: m, isNew: false)
        }
        .sheet(isPresented: $adding) {
            ModelEditor(model: TrackedModel(
                id: UUID(), display_name: "", provider: "anthropic", model_prefix: "claude-",
                budget_usd: Num(10), budget_period: "month", input_usd_per_mtok: Num(0),
                output_usd_per_mtok: Num(0), color: "#4FD1A5",
                sort_order: (store.models.map(\.sort_order).max() ?? -1) + 1, pinned: false),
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

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(isNew ? "Add a model" : "Edit \(model.display_name)").font(.headline)
            Form {
                TextField("Name", text: $model.display_name)
                Picker("Provider", selection: $model.provider) {
                    Text("Anthropic").tag("anthropic")
                    Text("OpenAI").tag("openai")
                }
                TextField("Model ID starts with", text: $model.model_prefix)
                    .help("Every model ID that starts with this counts toward the ring, e.g. claude-sonnet-5")
                HStack {
                    TextField("Budget (USD)", value: $model.budget_usd.value, format: .number)
                    Picker("per", selection: $model.budget_period) {
                        Text("day").tag("day")
                        Text("week").tag("week")
                        Text("month").tag("month")
                    }
                    .labelsHidden()
                    .frame(width: 90)
                }
                if model.provider == "openai" {
                    TextField("Input $ per million tokens", value: $model.input_usd_per_mtok.value, format: .number)
                    TextField("Output $ per million tokens", value: $model.output_usd_per_mtok.value, format: .number)
                    Text("OpenAI's usage API gives tokens only, so cost is estimated from these rates.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                ColorPicker("Ring color", selection: $color, supportsOpacity: false)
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
                    .disabled(model.display_name.isEmpty || model.model_prefix.isEmpty || model.budget_usd.value <= 0)
            }
        }
        .padding(18)
        .frame(width: 440)
        .onAppear { color = Color(hex: model.color) }
        .confirmationDialog("Remove \(model.display_name)?", isPresented: $confirmDelete) {
            Button("Remove", role: .destructive) {
                Task { await store.delete(model.id); dismiss() }
            }
        } message: {
            Text("Its ring goes away. Synced usage stays in the database.")
        }
    }

    private func save() {
        model.color = color.hexString
        let m = model
        Task {
            if isNew {
                await store.add(NewTrackedModel(
                    display_name: m.display_name, provider: m.provider, model_prefix: m.model_prefix,
                    budget_usd: m.budget_usd.value, budget_period: m.budget_period,
                    input_usd_per_mtok: m.input_usd_per_mtok.value, output_usd_per_mtok: m.output_usd_per_mtok.value,
                    color: m.color, sort_order: m.sort_order))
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
                    Text("Usage syncs every 30 minutes. Add ANTHROPIC_ADMIN_KEY and OPENAI_ADMIN_KEY as Edge Function secrets in Supabase to turn each provider on. Anthropic's usage data can lag by up to a few hours.")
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
