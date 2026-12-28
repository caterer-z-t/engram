import SwiftUI

@main
struct LueurApp: App {
    @StateObject private var store = Store()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            DeckListView()
                .environmentObject(store)
                .themedApp()
                .onChange(of: phase, initial: true) { _, now in
                    switch now {
                    case .active:
                        Theme.shared.applyMode()
                        Task { await store.becomeActive() }
                    case .background: Task { await store.syncNow() }
                    default: break
                    }
                }
        }
    }
}
