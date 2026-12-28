import SwiftUI

private struct EditedNote: Identifiable { let id: Int }

struct ReviewView: View {
    let deck: Deck
    @EnvironmentObject private var store: Store
    @State private var next: NextCard?
    @State private var showingAnswer = false
    @State private var busy = false
    @State private var shownAt = Date.now
    @State private var editing: EditedNote?
    @StateObject private var audio = AudioPlayer()

    var body: some View {
        VStack(spacing: 0) {
            if let card = next?.card {
                CardView(card: card, showingAnswer: showingAnswer, media: store.media) { side, index in
                    let files = side == "q" ? card.questionAudio : card.answerAudio
                    if files.indices.contains(index) { audio.play([files[index]], in: store.media) }
                }
                Divider()
                buttons(card).padding(12)
            } else if next != nil {
                ContentUnavailableView(
                    "Done for now", systemImage: "checkmark.circle",
                    description: Text("Nothing else is due in \(deck.name) today."))
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .themedBackground()
        .navigationTitle(deck.name)
        .inlineTitle()
        .toolbar {
            ToolbarItem(placement: .principal) {
                if let c = next?.counts, next?.card != nil {
                    HStack(spacing: 10) {
                        Text("\(c.new)").foregroundStyle(.blue)
                        Text("\(c.learning)").foregroundStyle(.red)
                        Text("\(c.review)").foregroundStyle(.green)
                    }
                    .monospacedDigit()
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(c.new) new, \(c.learning) learning, \(c.review) to review")
                }
            }
            ToolbarItemGroup(placement: .primaryAction) {
                if let card = next?.card {
                    Button("Edit card", systemImage: "pencil") { editing = EditedNote(id: card.note) }.disabled(busy)
                }
                Button("Undo", systemImage: "arrow.uturn.backward") { undo() }.disabled(busy)
            }
        }
        .sheet(item: $editing, onDismiss: { Task { await run {} } }) { EditorView(noteID: $0.id, store: store) }
        .task {
            await run { try await store.engine.call("select_deck", ["id": deck.id]) }
        }
        // A sync can change what is due. Leave a card that is being worked on alone.
        .onChange(of: store.lastSync) {
            if next?.card == nil { Task { await run {} } }
        }
        .onDisappear { audio.stop() }
    }

    @ViewBuilder
    private func buttons(_ card: Card) -> some View {
        if showingAnswer {
            HStack(spacing: 8) {
                ForEach(Array(zip(["Again", "Hard", "Good", "Easy"], card.labels).enumerated()), id: \.offset) { i, item in
                    Button { grade(card, i + 1) } label: {
                        VStack(spacing: 2) {
                            Text(item.1).font(.caption).foregroundStyle(.secondary)
                            Text(item.0)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: [])
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .disabled(busy)
        } else {
            Button {
                showingAnswer = true
                audio.play(card.answerAudio, in: store.media)
            } label: {
                Text("Show answer").frame(maxWidth: .infinity)
            }
            .mainButton()
            .keyboardShortcut(.space, modifiers: [])
        }
    }

    private func grade(_ card: Card, _ rating: Int) {
        let taken = Int(Date.now.timeIntervalSince(shownAt) * 1000)
        Task {
            await run {
                try await store.engine.call(
                    "answer", ["card": card.id, "states": card.states, "rating": rating, "taken_ms": taken])
            }
            // Share a finished deck right away; an iPad may stay on this screen.
            if next?.card == nil { await store.syncNow() }
        }
    }

    private func undo() {
        Task { await run { try await store.engine.call("undo") } }
    }

    /// Do something, then show whichever card is now due.
    private func run(_ work: () async throws -> Void) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        audio.stop()
        do {
            try await work()
        } catch {
            store.error = error.localizedDescription
        }
        do {
            let new = try await store.engine.call("next_card", as: NextCard.self)
            showingAnswer = false
            next = new
            shownAt = .now
            if let card = new.card { audio.play(card.questionAudio, in: store.media) }
            else { await store.refresh() }
        } catch {
            store.error = error.localizedDescription
        }
    }
}
