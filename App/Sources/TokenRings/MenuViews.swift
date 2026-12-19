import SwiftUI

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
