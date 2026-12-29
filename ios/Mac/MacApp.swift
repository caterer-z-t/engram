import SwiftUI

@main
struct LueurApp: App {
    @NSApplicationDelegateAdaptor private var delegate: Delegate
    @StateObject private var store = Store()

    var body: some Scene {
        Window("lueur", id: "main") {
            DeckListView()
                .environmentObject(store)
                .themedApp()
                .frame(minWidth: 760, minHeight: 520)
                .task {
                    delegate.store = store
                    await store.becomeActive()
                    await store.attempt { try await Hub.update() }
                    await store.backUp()
                    #if DEBUG
                    await SelfTest.run(store)
                    #endif
                }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    // The first one arrives before the cards are open.
                    if store.opened { Task { await store.becomeActive() } }
                }
        }
        .defaultSize(width: 1000, height: 720)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Card…") { store.sheet = .add }.keyboardShortcut("n")
                Button("New Deck…") { store.deckAction = .add(nil) }.keyboardShortcut("n", modifiers: [.command, .shift])
                Button("New Class…") { store.deckAction = .addClass(nil) }
                Divider()
                Button("Import…") { store.importing = true }.keyboardShortcut("o")
                CopyFromAnki(store: store)
            }
            CommandGroup(after: .textEditing) {
                Button("Statistics…") { store.sheet = .stats(nil) }.keyboardShortcut("i")
                Button("Find Cards…") { store.sheet = .browse }.keyboardShortcut("f")
            }
            CommandGroup(after: .appSettings) {
                Button("Appearance…") { store.sheet = .appearance }.keyboardShortcut(",")
                Button("Sync Settings…") { store.sheet = .sync }
                Button("Sync Now") { Task { await store.syncNow() } }.keyboardShortcut("y")
            }
        }
    }

    /// Sends the last changes to the hub before quitting.
    @MainActor
    final class Delegate: NSObject, NSApplicationDelegate {
        weak var store: Store?

        func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool { true }

        func applicationShouldTerminate(_ app: NSApplication) -> NSApplication.TerminateReply {
            guard let store, store.opened else { return .terminateNow }
            Task {
                let limit = Task {
                    try? await Task.sleep(for: .seconds(8))
                    if !Task.isCancelled { app.reply(toApplicationShouldTerminate: true) }
                }
                await store.syncNow()
                guard !limit.isCancelled else { return }
                limit.cancel()
                app.reply(toApplicationShouldTerminate: true)
            }
            return .terminateLater
        }
    }
}

/// One menu item, or a submenu when Anki has several profiles.
struct CopyFromAnki: View {
    let store: Store
    private let profiles = AnkiProfiles.all()

    var body: some View {
        if profiles.count == 1 {
            Button("Copy Cards from Anki…") { copy(profiles[0]) }
        } else if !profiles.isEmpty {
            Menu("Copy Cards from Anki") {
                ForEach(profiles, id: \.self) { p in Button(p.lastPathComponent) { copy(p) } }
            }
        }
    }

    private func copy(_ profile: URL) {
        Task { await store.copyAnki(profile) }
    }
}
