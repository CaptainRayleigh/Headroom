import SwiftUI

/// What the menu bar item shows: a template ring for the fullest budget,
/// and its percentage.
struct MenuLabel: View {
    @EnvironmentObject var store: Store

    var body: some View {
        if let r = store.hottest {
            Image(nsImage: menuBarRingImage(ratio: r.ratio))
            Text(store.formats.percent(r.ratio))
        } else {
            Image(nsImage: menuBarRingImage(ratio: 0))
        }
    }
}

/// The popover under the menu bar item.
struct MenuContent: View {
    @EnvironmentObject var store: Store

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            switch store.phase {
            case .starting:
                ProgressView().frame(maxWidth: .infinity)
            case .signedOut:
                SignInForm()
            case .notOwner:
                notOwner
            case .ready:
                ringList
            }
            if let e = store.error {
                Text(e).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            footer
        }
        .padding(14)
        .frame(width: 320)
    }

    private var header: some View {
        HStack {
            Text("TokenRings").font(.headline)
            Spacer()
            if let t = store.lastLoaded {
                Text("Updated \(t, style: .relative) ago")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var ringList: some View {
        VStack(spacing: 10) {
            if store.rings.isEmpty {
                Text("No models yet. Add one in Settings → Models.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            ForEach(store.rings) { r in
                HStack(spacing: 12) {
                    RingGauge(ratio: r.ratio, tint: r.tint, monogram: r.monogram, size: 30, lineWidth: 3)
                        .environment(\.colorScheme, .dark)
                        .padding(4)
                        .background(Circle().fill(Color(hex: "#0B1110")))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(r.display_name).font(.system(size: 13, weight: .medium))
                        Text("\(store.formats.money(r.spent_usd.value)) of \(store.formats.money(r.budget_usd.value))\(r.cost_is_estimate ? " (est.)" : "")")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    Spacer()
                    Text(store.formats.percent(r.ratio))
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(r.ratio >= 1 ? .red : .primary)
                }
            }
        }
    }

    private var notOwner: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("This account isn't the owner")
                .font(.callout.weight(.semibold))
            Text("Another account already owns this TokenRings database. Sign in with that one.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Button("Sign out") { Task { await store.signOut() } }
        }
    }

    private var footer: some View {
        HStack {
            if store.phase == .ready {
                Button {
                    Task { await store.syncNow() }
                } label: {
                    if store.isSyncing {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Refresh now", systemImage: "arrow.clockwise")
                    }
                }
                .disabled(store.isSyncing)
            }
            Spacer()
            Button("Settings…") { SettingsWindow.shared.show(store: store) }
            Button("Quit") { NSApp.terminate(nil) }
        }
        .controlSize(.small)
    }
}

/// Email and password sign-in, with account creation for the first run.
struct SignInForm: View {
    @EnvironmentObject var store: Store
    @Local private var email = ""
    @Local private var password = ""
    @Local private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Sign in to your TokenRings database")
                .font(.callout)
                .foregroundStyle(.secondary)
            TextField("Email", text: $email)
                .textContentType(.username)
            SecureField("Password", text: $password)
                .textContentType(.password)
                .onSubmit { go(create: false) }
            HStack {
                Button("Sign in") { go(create: false) }
                    .keyboardShortcut(.defaultAction)
                Button("Create account") { go(create: true) }
                if busy { ProgressView().controlSize(.small) }
            }
            .disabled(busy || email.isEmpty || password.count < 6)
            if let n = store.notice {
                Text(n).font(.caption).foregroundStyle(.secondary)
            }
            Text("The first account to sign in becomes the owner. Nobody else can read your usage.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .textFieldStyle(.roundedBorder)
    }

    private func go(create: Bool) {
        busy = true
        Task {
            await store.signIn(email: email.trimmingCharacters(in: .whitespaces), password: password, create: create)
            busy = false
            if store.phase == .ready { password = "" }
        }
    }
}
