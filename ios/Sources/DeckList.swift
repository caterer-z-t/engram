import SwiftUI

/// The decks, with classes first. Decks and classes can be dragged into and out of classes.
struct DeckList: View {
    @Binding var selected: Int?
    @EnvironmentObject private var store: Store

    var body: some View {
        List(selection: $selected) {
            if store.decks.contains(where: \.isClass) {
                Section("Classes") { rows(classes) }
                Section("Decks") {
                    rows(loose)
                    if loose.isEmpty { DropHint(text: "Drag a deck here to take it out of its class", target: nil) }
                }
            } else {
                rows(store.decks)
            }
        }
        .modifier(DeckDropArea())
    }

    private func rows(_ decks: [Deck]) -> some View {
        ForEach(decks) { deck in
            DeckRow(deck: deck)
            if deck.isClass, deck.own == 0, !store.closed.contains(deck.id), !store.decks.contains(where: { $0.parent == deck.id }) {
                DropHint(text: "Drag decks here", target: deck)
            }
        }
    }

    private var loose: [Deck] { store.decks.filter { $0.parent == 0 && !$0.isClass } }

    /// Every class with what is in it, leaving out what is closed.
    private var classes: [Deck] {
        store.decks.filter { deck in
            let around = store.classes(of: deck)
            return (deck.isClass || !around.isEmpty) && !around.contains { store.closed.contains($0.id) }
        }
    }
}

private struct DeckRow: View {
    let deck: Deck
    @EnvironmentObject private var store: Store

    var body: some View {
        HStack(spacing: 10) {
            if deck.isClass {
                Button { toggle() } label: {
                    Image(systemName: "chevron.right")
                        .font(.caption.bold())
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isOpen ? "Hide decks in \(deck.name)" : "Show decks in \(deck.name)")
                .padding(.leading, -8)
                .padding(.trailing, -8)
            }
            DeckIcon(deck: deck)
            Text(deck.name).fontWeight(deck.isClass ? .semibold : .regular)
            Spacer()
            count(deck.new, .blue, "new")
            count(deck.learning, .red, "learning")
            count(deck.review, .green, "to review")
        }
        .padding(.leading, CGFloat(max(0, deck.level - 1)) * 20)
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .contextMenu { DeckMenu(deck: deck) }
        .draggable(DraggedDeck.text(deck))
        // Dropping on a deck puts it next to that deck.
        .modifier(DeckDrop(target: deck.isClass ? deck : store.deck(deck.parent)))
        .tag(deck.id)
    }

    private var isOpen: Bool { !store.closed.contains(deck.id) }

    private func toggle() {
        withAnimation { if isOpen { store.closed.insert(deck.id) } else { store.closed.remove(deck.id) } }
    }

    @ViewBuilder
    private func count(_ n: Int, _ color: Color, _ label: String) -> some View {
        if n > 0 {
            Text("\(n)")
                .monospacedDigit()
                .foregroundStyle(color)
                .accessibilityLabel("\(n) \(label)")
        }
    }
}

/// Stands in where there is no deck yet to drop on.
private struct DropHint: View {
    let text: String
    let target: Deck?

    var body: some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(.leading, CGFloat(target?.level ?? 0) * 20)
            .contentShape(Rectangle())
            .modifier(DeckDrop(target: target))
            .selectionDisabled()
    }
}

/// Decks are dragged as text, marked so that other dropped text is ignored.
private enum DraggedDeck {
    private static let prefix = "lueur-deck:"
    static func text(_ deck: Deck) -> String { prefix + String(deck.id) }
    static func id(_ text: String) -> Int? { text.hasPrefix(prefix) ? Int(text.dropFirst(prefix.count)) : nil }
}

/// Lets a row take dropped decks into `target`, or out of any class if nil.
private struct DeckDrop: ViewModifier {
    let target: Deck?
    #if os(macOS)
    @EnvironmentObject private var store: Store
    @State private var over = false

    func body(content: Content) -> some View {
        content
            .background(over ? Color.accentColor.opacity(0.25) : .clear, in: RoundedRectangle(cornerRadius: 6))
            .dropDestination(for: String.self) { items, _ in
                let decks = items.compactMap(DraggedDeck.id).compactMap(store.deck)
                for deck in decks { store.move(deck, to: target) }
                return !decks.isEmpty
            } isTargeted: { over = $0 }
    }
    #else
    @EnvironmentObject private var rows: DropRows
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .background(rows.over == id ? Color.accentColor.opacity(0.25) : .clear, in: RoundedRectangle(cornerRadius: 6))
            .background { DropMarker(id: id, target: target, rows: rows) }
    }
    #endif
}

#if os(macOS)
private struct DeckDropArea: ViewModifier {
    func body(content: Content) -> some View { content }
}
#else
/// Lists on iPhone and iPad keep drops from reaching their rows. So a clear layer
/// over the list takes them, and finds the row under the finger.
private struct DeckDropArea: ViewModifier {
    @EnvironmentObject private var store: Store
    @StateObject private var rows = DropRows()

    func body(content: Content) -> some View {
        content.environmentObject(rows).overlay { DropLayer(rows: rows, store: store) }
    }
}

@MainActor
private final class DropRows: ObservableObject {
    /// Marks where a row is.
    final class Marker: UIView {
        var id = UUID()
        var target: Deck?
    }

    let markers = NSHashTable<Marker>.weakObjects()
    @Published var over: UUID?

    func row(at session: UIDropSession) -> Marker? {
        // Rows span the list, so only the height matters. The nearest one counts,
        // up to a row's height away.
        func distance(_ m: Marker) -> CGFloat {
            let y = session.location(in: m).y
            return max(-y, y - m.bounds.height, 0)
        }
        return markers.allObjects.filter { $0.window != nil && distance($0) < 40 }.min { distance($0) < distance($1) }
    }
}

private struct DropMarker: UIViewRepresentable {
    let id: UUID
    let target: Deck?
    let rows: DropRows

    func makeUIView(context: Context) -> DropRows.Marker {
        let marker = DropRows.Marker()
        marker.isUserInteractionEnabled = false
        rows.markers.add(marker)
        return marker
    }

    func updateUIView(_ marker: DropRows.Marker, context: Context) { (marker.id, marker.target) = (id, target) }
}

private struct DropLayer: UIViewRepresentable {
    let rows: DropRows
    let store: Store

    func makeUIView(context: Context) -> Layer { Layer(rows: rows, store: store) }
    func updateUIView(_ layer: Layer, context: Context) {}

    final class Layer: UIView, UIDropInteractionDelegate {
        private let rows: DropRows
        private let store: Store

        init(rows: DropRows, store: Store) {
            (self.rows, self.store) = (rows, store)
            super.init(frame: .zero)
            addInteraction(UIDropInteraction(delegate: self))
        }
        required init?(coder: NSCoder) { fatalError() }

        /// Only there for drags. Everything else goes to the list below.
        override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
            switch event?.type {
            case nil, .touches, .motion, .remoteControl, .presses, .scroll, .hover, .transform: nil
            default: super.hitTest(point, with: event)
            }
        }

        func dropInteraction(_: UIDropInteraction, canHandle session: UIDropSession) -> Bool {
            session.localDragSession != nil && session.canLoadObjects(ofClass: NSString.self)
        }

        func dropInteraction(_: UIDropInteraction, sessionDidUpdate session: UIDropSession) -> UIDropProposal {
            let over = rows.row(at: session)?.id
            if rows.over != over { rows.over = over }
            return UIDropProposal(operation: over == nil ? .cancel : .move)
        }

        func dropInteraction(_: UIDropInteraction, sessionDidExit _: UIDropSession) { rows.over = nil }
        func dropInteraction(_: UIDropInteraction, sessionDidEnd _: UIDropSession) { rows.over = nil }

        func dropInteraction(_: UIDropInteraction, performDrop session: UIDropSession) {
            guard let row = rows.row(at: session) else { return }
            let target = row.target
            _ = session.loadObjects(ofClass: NSString.self) { [store] texts in
                for deck in texts.compactMap({ $0 as? String }).compactMap(DraggedDeck.id).compactMap(store.deck) {
                    store.move(deck, to: target)
                }
            }
        }
    }
}
#endif

/// A folder for a class or cards for a deck, in its color.
struct DeckIcon: View {
    let deck: Deck

    var body: some View {
        Image(systemName: deck.isClass ? "folder.fill" : "rectangle.stack.fill")
            .foregroundStyle(Theme.color(deck.tint, in: Theme.deckColors) ?? .secondary)
            .frame(width: 24)
            .accessibilityHidden(true)
    }
}

/// Everything that can be done to a deck or class.
struct DeckMenu: View {
    let deck: Deck
    @EnvironmentObject private var store: Store

    var body: some View {
        if deck.isClass {
            Button("New deck in this class…", systemImage: "plus.rectangle.on.rectangle") { store.deckAction = .add(deck) }
            Button("New class in this class…", systemImage: "folder.badge.plus") { store.deckAction = .addClassIn(deck) }
        }
        Button("Statistics", systemImage: "chart.bar") { store.sheet = .stats(deck) }
        Button("Color…", systemImage: "paintpalette") { store.sheet = .color(deck) }
        Menu("Move to class", systemImage: "folder") {
            ForEach(store.destinations(for: deck)) { target in
                Button(target.place) { store.move(deck, to: target) }
            }
            Button("New class…", systemImage: "folder.badge.plus") { store.deckAction = .addClass(deck) }
            if let parent = store.deck(deck.parent) {
                Button("Take out of \(parent.name)", systemImage: "folder.badge.minus") { store.move(deck, to: nil) }
            }
        }
        Button("Rename…", systemImage: "pencil") { store.deckAction = .rename(deck) }
        Button("Daily limits…", systemImage: "gauge.with.dots.needle.33percent") { store.deckAction = .limits(deck) }
        Button("Delete…", systemImage: "trash", role: .destructive) { store.deckAction = .delete(deck) }
    }
}

/// Picks a deck's color, which all devices share.
struct DeckColorView: View {
    let deck: Deck
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @State private var choice: String

    init(deck: Deck) {
        self.deck = deck
        _choice = State(initialValue: deck.color)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Swatches(standard: standard, swatches: Theme.deckColors, choice: $choice)
                    ColorPicker("Pick your own", selection: custom, supportsOpacity: false)
                } footer: {
                    if deck.isClass {
                        Text("Decks in this class use its color unless you give them their own.").foregroundStyle(.secondary)
                    } else if deck.parent != 0 {
                        Text("With no color of its own, this deck uses its class's color.").foregroundStyle(.secondary)
                    }
                }
            }
            .formStyle(.grouped)
            .themedBackground()
            .navigationTitle("Color for \(deck.name)")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() } }
            }
        }
        .sheetSize(420, 300)
        .presentationDetents([.medium, .large])
    }

    private var standard: String { deck.parent == 0 ? "No color" : "Same as its class" }

    private var custom: Binding<Color> {
        Binding { Theme.color(choice, in: Theme.deckColors) ?? .gray } set: { choice = $0.hex(scheme) }
    }

    private func save() {
        dismiss()
        guard choice != deck.color else { return }
        Task {
            await store.attempt { try await store.engine.call("color_deck", ["id": deck.id, "color": choice]) }
            store.changed()
        }
    }
}
