import SwiftUI
import UniformTypeIdentifiers

struct DeckListView: View {
    @EnvironmentObject private var store: Store
    @State private var selected: Int?
    @State private var name = ""
    @State private var newLimit = 20
    @State private var reviewLimit = 200
    @State private var group = ""

    var body: some View {
        NavigationSplitView {
            list
            .themedBackground()
            .navigationTitle("Decks")
            .refreshable { await store.syncNow() }
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    Menu("Add", systemImage: "plus") {
                        Button("New card", systemImage: "rectangle.badge.plus") { store.sheet = .add }
                        Button("New deck", systemImage: "plus.rectangle.on.rectangle") { store.deckAction = .add(nil) }
                        Button("New class", systemImage: "folder.badge.plus") { store.deckAction = .addClass(nil) }
                        Button("Import file", systemImage: "square.and.arrow.down") { store.importing = true }
                    }
                    Button("Find cards", systemImage: "magnifyingglass") { store.sheet = .browse }
                    Button { store.sheet = .sync } label: { SyncIcon(state: store.sync) }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if case .failed(let message) = store.sync {
                    Text("Not synced: \(message)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.bar)
                }
            }
        } detail: {
            if let deck = store.decks.first(where: { $0.id == selected }) {
                DeckView(deck: deck).id(deck.id)
            } else {
                ContentUnavailableView {
                    Label(isEmpty ? "No cards yet" : "Choose a deck", systemImage: "rectangle.stack")
                } actions: {
                    if isEmpty {
                        Button("Add a card") { store.sheet = .add }
                        #if os(macOS)
                        CopyFromAnki(store: store)
                        #endif
                    }
                }
                .themedBackground()
            }
        }
        .onChange(of: selected) { _, now in
            if now == nil {
                Task {
                    await store.refresh()
                    await store.syncNow()
                }
            }
        }
        .onChange(of: store.decks) {
            // Deleted here or on another device.
            if let selected, store.deck(selected) == nil { self.selected = nil }
        }
        #if DEBUG
        .onChange(of: store.testSelection) { selected = store.testSelection }
        .onChange(of: selected) { store.testSelection = selected }
        #endif
        .sheet(item: $store.sheet) { sheet in
            switch sheet {
            case .add: EditorView(noteID: nil, store: store)
            case .browse: BrowseView()
            case .sync: SyncView()
            case .appearance: AppearanceView()
            case .color(let deck): DeckColorView(deck: deck)
            case .stats(let deck): StatsView(deck: deck?.id ?? 0)
            }
        }
        .fileImporter(
            isPresented: $store.importing, allowedContentTypes: [UTType(filenameExtension: "apkg") ?? .data, .data]
        ) { result in Task { await store.importFile(result) } }
        .modifier(DeckAlerts(name: $name, newLimit: $newLimit, reviewLimit: $reviewLimit, group: $group))
        .alert(store.notice ?? "", isPresented: Binding { store.notice != nil } set: { if !$0 { store.notice = nil } }) {
            Button("OK") {}
        }
        .alert("Something went wrong", isPresented: .constant(store.error != nil)) {
            Button("OK") { store.error = nil }
        } message: {
            Text(store.error ?? "")
        }
        .alert("Which cards do you want to keep?", isPresented: .constant(store.conflict != nil), presenting: store.conflict) { reply in
            Button(Self.keepOther) { Task { await store.resolve(reply, keepThisDevice: false) } }
            Button(Self.keepThis, role: .destructive) {
                Task { await store.resolve(reply, keepThisDevice: true) }
            }
            Button("Decide later", role: .cancel) { store.conflict = nil }
        } message: { _ in
            Text("These cards and the ones on the hub can't be merged. The side you don't keep is replaced everywhere, including its review history.")
        }
    }
}

extension DeckListView {
    /// The decks, with two buttons below that a long list doesn't run into.
    @ViewBuilder
    private var list: some View {
        #if os(macOS)
        VStack(spacing: 0) {
            DeckList(selected: $selected)
            footers
        }
        #else
        DeckList(selected: $selected)
            .safeAreaInset(edge: .bottom, spacing: 0) { footers.background(.bar) }
        #endif
    }

    private var footers: some View {
        VStack(spacing: 0) {
            footer("Statistics", "chart.bar", .stats(nil))
            footer("Appearance", "paintpalette", .appearance)
        }
        .padding(.vertical, 4)
    }

    private func footer(_ name: String, _ icon: String, _ sheet: Store.Sheet) -> some View {
        Button { store.sheet = sheet } label: {
            Label(name, systemImage: icon)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
    }

    private var isEmpty: Bool { store.decks.allSatisfy { $0.total == 0 } }

    #if os(macOS)
    private static let keepOther = "Keep the hub's cards"
    private static let keepThis = "Keep this Mac's cards"
    #else
    private static let keepOther = "Keep the Mac's cards"
    private static let keepThis = "Keep this device's cards"
    #endif
}

/// The small dialogs for adding and changing decks.
private struct DeckAlerts: ViewModifier {
    @Binding var name: String
    @Binding var newLimit: Int
    @Binding var reviewLimit: Int
    @Binding var group: String
    @EnvironmentObject private var store: Store
    @State private var limitsFor: Deck?

    func body(content: Content) -> some View {
        content
            .onChange(of: kind) {
                switch store.deckAction {
                case .rename(let deck): name = deck.name
                case .limits(let deck): loadLimits(deck)
                case .add, .addClass, .addClassIn: name = ""
                case .delete, nil: break
                }
            }
            .alert(title, isPresented: showing(.add, .addClass, .rename)) {
                TextField("Name", text: $name)
                Button("Cancel", role: .cancel) {}
                // Only what to do is captured: the name is typed after this is built.
                Button("Save") { [action = store.deckAction] in save(action, name) }
            } message: {
                if kind == .addClass { Text("A class holds decks and other classes, like a folder.") }
            }
            .alert("Daily limits", isPresented: Binding { limitsFor != nil } set: { if !$0 { limitsFor = nil } }, presenting: limitsFor) { deck in
                TextField("New cards", value: $newLimit, format: .number)
                TextField("Reviews", value: $reviewLimit, format: .number)
                Button("Cancel", role: .cancel) {}
                Button("Save") { act("set_deck_limits", ["id": deck.id, "new": newLimit, "review": reviewLimit]) }
            } message: { _ in
                Text("New cards per day, then reviews per day. Applies to every deck using the \u{201C}\(group)\u{201D} settings.")
            }
            .confirmationDialog(
                deleting?.isClass == true ? "Delete this class from all your devices?" : "Delete this deck from all your devices?",
                isPresented: showing(.delete), titleVisibility: .visible, presenting: deleting
            ) { deck in
                if deck.isClass {
                    Button("Delete the class, keep what's in it") { act("remove_class", ["id": deck.id]) }
                    Button("Delete the class and everything in it", role: .destructive) { act("delete_deck", ["id": deck.id]) }
                } else {
                    Button("Delete \(deck.name)", role: .destructive) { act("delete_deck", ["id": deck.id]) }
                }
            } message: { deck in
                let cards = "\(deck.total) \(deck.total == 1 ? "card" : "cards")"
                if deck.isClass {
                    Text("Deleting everything in \(deck.name) includes its decks, any classes inside it and \(cards).")
                } else {
                    Text("Its \(cards) will be deleted too.")
                }
            }
    }

    private var title: String {
        switch store.deckAction {
        case .rename(let deck): deck.isClass ? "Rename class" : "Rename deck"
        case .addClass: "New class"
        case .addClassIn(let parent): "New class in \(parent.name)"
        case .add(let parent?): "New deck in \(parent.name)"
        default: "New deck"
        }
    }

    private func save(_ action: Store.DeckAction?, _ name: String) {
        switch action {
        case .rename(let deck): act("rename_deck", ["id": deck.id, "name": name])
        case .add(let parent):
            if let parent { store.closed.remove(parent.id) }
            act("add_deck", ["name": name, "parent": parent?.id ?? 0])
        case .addClassIn(let parent):
            store.closed.remove(parent.id)
            act("add_deck", ["name": name, "parent": parent.id, "class": true])
        case .addClass(let deck):
            Task {
                await store.attempt {
                    struct Added: Decodable { let id: Int }
                    let new = try await store.engine.call("add_deck", ["name": name, "class": true], as: Added.self)
                    if let deck { try await store.engine.call("move_deck", ["id": deck.id, "to": new.id]) }
                }
                store.changed()
            }
        default: break
        }
    }

    private enum Kind { case add, addClass, rename, limits, delete }

    private var kind: Kind? {
        switch store.deckAction {
        case .add: .add
        case .addClass, .addClassIn: .addClass
        case .rename: .rename
        case .limits: .limits
        case .delete: .delete
        case nil: nil
        }
    }

    private var deleting: Deck? {
        if case .delete(let deck) = store.deckAction { deck } else { nil }
    }

    private func showing(_ kinds: Kind...) -> Binding<Bool> {
        Binding { kind.map(kinds.contains) ?? false } set: { if !$0 { store.deckAction = nil } }
    }

    private func loadLimits(_ deck: Deck) {
        Task {
            await store.attempt {
                let now = try await store.engine.call("deck_limits", ["id": deck.id], as: DeckLimits.self)
                (newLimit, reviewLimit, group) = (now.new, now.review, now.group)
                limitsFor = deck
            }
            store.deckAction = nil
        }
    }

    private func act(_ op: String, _ args: [String: Any]) {
        Task {
            await store.attempt { try await store.engine.call(op, args) }
            store.changed()
        }
    }
}

private struct SyncIcon: View {
    let state: Store.SyncState

    var body: some View {
        switch state {
        case .syncing: ProgressView()
        case .failed: Label("Sync failed", systemImage: "exclamationmark.icloud")
        case .off: Label("Set up sync", systemImage: "icloud.slash")
        case .idle: Label("Sync", systemImage: "arrow.triangle.2.circlepath")
        }
    }
}
