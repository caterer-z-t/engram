import SwiftUI

struct SyncView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @State private var username = ""
    @State private var password = ""
    @State private var problem: String?
    @State private var connecting = false

    var body: some View {
        NavigationStack {
            Form {
                if store.sync == .off { signIn } else { status }
            }
            .themedBackground()
            .navigationTitle("Sync")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
        }
    }

    @ViewBuilder
    private var signIn: some View {
        Section {
            TextField("Mac address, like my-mac.local", text: $address)
                .keyboardType(.URL)
            TextField("Username", text: $username)
            SecureField("Password", text: $password)
        } footer: {
            Text("In lueur on your Mac, open Sync Settings and turn on syncing. It shows the address to use here.")
        }
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        Section {
            Button(connecting ? "Connecting…" : "Connect") { connect() }
                .disabled(connecting || address.isEmpty || username.isEmpty || password.isEmpty)
        } footer: {
            if let problem { Text(problem).foregroundStyle(.red) }
        }
    }

    @ViewBuilder
    private var status: some View {
        Section {
            LabeledContent("Mac", value: store.address)
            if let last = store.lastSync {
                LabeledContent("Last synced") { Text(last, style: .time) }
            }
            Button(store.sync == .syncing ? "Syncing…" : "Sync now") { Task { await store.syncNow() } }
                .disabled(store.sync == .syncing)
        } footer: {
            if case .failed(let message) = store.sync { Text(message).foregroundStyle(.red) }
        }
        Section {
            Button("Disconnect", role: .destructive) { store.disconnect() }
        } footer: {
            Text("Your cards stay on this device.")
        }
    }

    private func connect() {
        connecting = true
        problem = nil
        Task {
            do {
                try await store.connect(address: address, username: username, password: password)
                password = ""
                dismiss()
            } catch {
                problem = error.localizedDescription
            }
            connecting = false
        }
    }
}
