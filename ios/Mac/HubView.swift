import SwiftUI

/// Sync settings on the Mac, which is the hub the other devices connect to.
struct SyncView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var username = ""
    @State private var password = ""
    @State private var again = ""
    @State private var problem: String?
    @State private var busy = false
    @State private var stopping = false

    var body: some View {
        NavigationStack {
            Form {
                if store.sync == .off { setUp } else { status }
            }
            .formStyle(.grouped)
            .themedBackground()
            .navigationTitle("Sync")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
            }
        }
        .sheetSize(480, 400)
    }

    @ViewBuilder
    private var setUp: some View {
        Section {
            TextField("Username", text: $username)
            SecureField("Password", text: $password)
            SecureField("Password again", text: $again)
        } header: {
            Text("Sync with your iPhone and iPad")
        } footer: {
            Text("Make up a sign-in for your own devices. Your cards stay on your devices and travel only over your home network, which isn't encrypted, so don't reuse a password.")
                .foregroundStyle(.secondary)
        }
        Section {
            Button(busy ? "Turning on…" : "Turn on syncing") { turnOn() }
                .disabled(busy || username.isEmpty || password.isEmpty || again.isEmpty)
        } footer: {
            if let problem { Text(problem).foregroundStyle(.red) }
        }
    }

    @ViewBuilder
    private var status: some View {
        Section {
            LabeledContent("Mac address") { Text(Hub.publicAddress).textSelection(.enabled) }
            LabeledContent("Username", value: store.username)
        } header: {
            Text("Enter these in lueur on your iPhone or iPad")
        } footer: {
            Text("Use the password you chose here. Your devices sync when they're on the same Wi-Fi as this Mac and it's awake, even if lueur is closed on the Mac.")
                .foregroundStyle(.secondary)
        }
        Section {
            if let last = store.lastSync {
                LabeledContent("Last synced") { Text(last, style: .time) }
            }
            Button(store.sync == .syncing ? "Syncing…" : "Sync now") { Task { await store.syncNow() } }
                .disabled(store.sync == .syncing)
            Button("Turn off syncing…", role: .destructive) { stopping = true }
        } footer: {
            if case .failed(let message) = store.sync { Text(message).foregroundStyle(.red) }
        }
        .confirmationDialog("Turn off syncing?", isPresented: $stopping) {
            Button("Turn off", role: .destructive) {
                Task {
                    await store.attempt { try await Hub.stop() }
                    store.disconnect()
                }
            }
        } message: {
            Text("Every device keeps its cards. To change the password, turn syncing off and on again, then sign in again on your other devices.")
        }
    }

    private func turnOn() {
        guard password == again else { problem = "The passwords don't match."; return }
        busy = true
        problem = nil
        Task {
            do {
                try await store.startHub(username: username, password: password)
                password = ""
                again = ""
            } catch {
                problem = error.localizedDescription
            }
            busy = false
        }
    }
}
