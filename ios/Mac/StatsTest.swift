#if DEBUG
import AppKit

/// Checks the statistics screen, and takes pictures of it when LUEUR_OUT is set.
/// The first run makes cards. Reviews can then be put in from outside before a
/// second run, as real ones would take months. See ios/stats-sample.sh.
@MainActor
enum StatsTest {
    static func run(_ store: Store) async throws {
        struct Added: Decodable { let id: Int }
        if store.decks.allSatisfy({ $0.total == 0 }) {
            let types = try await store.engine.call("notetypes", as: [CardType].self)
            let basic = types.first { $0.name == "Basic" }?.id ?? 0
            for (name, color) in [("Biology", "green"), ("Physics", "blue")] {
                let deck = try await store.engine.call("add_deck", ["name": name], as: Added.self).id
                try await store.engine.call("color_deck", ["id": deck, "color": color])
                for i in 1...150 {
                    try await store.engine.call(
                        "save_note", ["notetype": basic, "deck": deck, "fields": ["\(name) \(i)", "Answer"], "tags": ""])
                }
            }
            return
        }
        let all = try await store.engine.call("stats", ["deck": 0], as: Stats.self)
        var parts = 0
        for deck in store.decks {
            let one = try await store.engine.call("stats", ["deck": deck.id], as: Stats.self)
            parts += one.history.reduce(0) { $0 + $1.review + $1.learning }
        }
        let total = all.history.reduce(0) { $0 + $1.review + $1.learning }
        print("  \(total) reviews, \(all.streak) days in a row, cards \(all.cards)")
        guard total == parts, total == all.all.answers.reduce(0, +) else {
            throw EngineError(message: "the decks' reviews should add up to \(total), not \(parts)", kind: "")
        }
        for (mode, name) in [(Theme.Mode.light, "stats-light"), (.dark, "stats-dark")] {
            Theme.shared.mode = mode
            store.sheet = .stats(nil)
            try await Task.sleep(for: .seconds(2.5))
            if let main = NSApp.windows.first(where: { $0.isVisible && $0.sheetParent == nil }), let sheet = main.attachedSheet {
                sheet.setContentSize(NSSize(width: 800, height: 1000))
                try await Task.sleep(for: .seconds(1))
                try await DeckListTest.picture(sheet, name)
            }
            store.sheet = nil
            try await Task.sleep(for: .seconds(1))
        }
        Theme.shared.reset()
    }
}
#endif
