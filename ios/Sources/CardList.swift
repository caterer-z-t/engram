import SwiftUI

/// Cards to edit or delete, newest first: all of them, or one deck's.
struct CardList: View {
    var deck: Deck?
    let text: String
    @EnvironmentObject private var store: Store
    @State private var found: SearchResult?
    @State private var problem: String?
    @State private var editing: FoundNote?
    @State private var deleting: FoundNote?
    /// The cards picked to move together, or nil when not picking.
    @State private var picked: Set<Int>?

    /// Anything that can change which cards belong in the list.
    private struct Query: Equatable {
        let text: String
        let edits: Int
        let synced: Date?
    }

    var body: some View {
        List(found?.notes ?? []) { note in
            HStack {
                Button { choose(note) } label: {
                    HStack(spacing: 12) {
                        if let picked {
                            Image(systemName: picked.contains(note.id) ? "checkmark.circle.fill" : "circle")
                                .font(.title3)
                                .foregroundStyle(picked.contains(note.id) ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                                .accessibilityHidden(true)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(note.title.isEmpty ? "(image or sound)" : note.title).lineLimit(2)
                            Text(caption(note)).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(picked?.contains(note.id) == true ? .isSelected : [])
                if picked == nil {
                    Menu { actions(note) } label: {
                        Label("More", systemImage: "ellipsis")
                            .labelStyle(.iconOnly)
                            .frame(minWidth: 32, minHeight: 32)
                            .contentShape(Rectangle())
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .foregroundStyle(.secondary)
                    .fixedSize()
                }
            }
            .swipeActions { Button("Delete") { deleting = note }.tint(.red) }
            .contextMenu { actions(note) }
        }
        .themedBackground()
        .overlay {
            if let problem {
                ContentUnavailableView("Can't search for that", systemImage: "magnifyingglass", description: Text(problem))
            } else if found?.total == 0 {
                if deck != nil, text.isEmpty {
                    ContentUnavailableView("No cards in this \(deck?.isClass == true ? "class" : "deck") yet", systemImage: "rectangle.stack")
                } else {
                    ContentUnavailableView("No cards found", systemImage: "magnifyingglass")
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if let found, found.total > found.notes.count {
                Text("Showing the newest \(found.notes.count) of \(found.total). Search to find the rest.")
                    .font(.footnote).foregroundStyle(.secondary)
                    .padding(8).frame(maxWidth: .infinity).background(.bar)
            }
        }
        .safeAreaInset(edge: .bottom) {
            if let picked {
                HStack {
                    Button("Cancel") { self.picked = nil }
                    Spacer()
                    Text("\(picked.count) selected").foregroundStyle(.secondary)
                    Spacer()
                    Menu("Move to deck") { destinations(for: picked) }
                        .fixedSize()
                        .disabled(picked.isEmpty)
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(.bar)
            }
        }
        .task(id: Query(text: text, edits: store.edits, synced: store.lastSync)) {
            // Wait for a pause in typing.
            if found != nil { try? await Task.sleep(for: .milliseconds(200)) }
            if !Task.isCancelled { await search() }
        }
        .sheet(item: $editing) { EditorView(noteID: $0.id, store: store) }
        .confirmationDialog(
            "Delete this card from all your devices?", isPresented: Binding { deleting != nil } set: { if !$0 { deleting = nil } },
            titleVisibility: .visible, presenting: deleting
        ) { note in
            Button("Delete", role: .destructive) {
                Task {
                    await store.attempt { try await store.engine.call("delete_note", ["id": note.id]) }
                    store.changed()
                }
            }
        } message: { note in
            Text(note.title)
        }
    }

    @ViewBuilder
    private func actions(_ note: FoundNote) -> some View {
        Button("Edit", systemImage: "pencil") { editing = note }
        Menu("Move to deck", systemImage: "folder") { destinations(for: [note.id]) }
        Button("Select several", systemImage: "checkmark.circle") { picked = [note.id] }
        Button("Delete…", systemImage: "trash", role: .destructive) { deleting = note }
    }

    /// The decks some cards could move to, leaving out one they are all in already.
    private func destinations(for ids: Set<Int>) -> some View {
        let from = Set((found?.notes ?? []).filter { ids.contains($0.id) }.map(\.deck))
        return ForEach(store.cardDecks.filter { from != [$0.id] }) { target in
            Button(target.place) {
                picked = nil
                Task {
                    await store.attempt { try await store.engine.call("move_notes", ["ids": Array(ids), "deck": target.id]) }
                    store.changed()
                }
            }
        }
    }

    private func choose(_ note: FoundNote) {
        guard var now = picked else { editing = note; return }
        if now.remove(note.id) == nil { now.insert(note.id) }
        picked = now
    }

    /// Says which deck a card is in where the list covers more than one.
    private func caption(_ note: FoundNote) -> String {
        guard note.deck != deck?.id, let home = store.deck(note.deck) else { return note.kind }
        return "\(note.kind) \u{00B7} \(home.name)"
    }

    private func search() async {
        var args: [String: Any] = ["text": text]
        if let deck { args["deck"] = deck.id }
        do {
            found = try await store.engine.call("search", args, as: SearchResult.self)
            problem = nil
        } catch {
            found = nil
            problem = error.localizedDescription
        }
    }
}
