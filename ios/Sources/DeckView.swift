import SwiftUI

/// A deck's cards, to look through and change, and the way into studying them.
struct DeckView: View {
    let deck: Deck
    @EnvironmentObject private var store: Store
    @AppStorage("addDeck") private var addDeck = 0
    @State private var text = ""
    @State private var studying = false

    var body: some View {
        NavigationStack {
            CardList(deck: deck, text: text)
                .searchable(text: $text, prompt: "Search this \(deck.isClass ? "class" : "deck")")
                .safeAreaInset(edge: .top) { header }
                .navigationTitle(deck.name)
                .inlineTitle()
                .toolbar {
                    ToolbarItemGroup(placement: .primaryAction) {
                        if !deck.isClass || deck.own > 0 {
                            Button("Add to this deck", systemImage: "rectangle.badge.plus") {
                                addDeck = deck.id
                                store.sheet = .add
                            }
                        }
                        Menu("Deck options", systemImage: "ellipsis.circle") { DeckMenu(deck: deck) }
                    }
                }
                .navigationDestination(isPresented: $studying) { ReviewView(deck: deck) }
        }
        .onChange(of: studying) { if !studying { store.changed() } }
        #if DEBUG
        .onChange(of: store.testStudying, initial: true) { if store.testStudying { studying = true } }
        #endif
    }

    private var header: some View {
        HStack {
            DeckIcon(deck: deck)
            VStack(alignment: .leading, spacing: 2) {
                // Decks deep in classes often share a name, so say which this is.
                if deck.level > 2, let parent = store.deck(deck.parent) {
                    Text(parent.place).font(.caption)
                }
                Text(due)
            }
            .foregroundStyle(.secondary)
            Spacer()
            Button { studying = true } label: { Text("Study").padding(.horizontal, 12) }
                .mainButton()
                .disabled(deck.total == 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private var due: String {
        let parts = [(deck.new, "new"), (deck.learning, "learning"), (deck.review, "to review")]
            .filter { $0.0 > 0 }.map { "\($0.0) \($0.1)" }
        return parts.isEmpty ? "Nothing due right now" : parts.joined(separator: ", ") + " today"
    }
}
