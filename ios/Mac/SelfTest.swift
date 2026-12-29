#if DEBUG
import AppKit
import WebKit

/// Steps the Mac plays in ios/test.sh, run with LUEUR_TEST=<step> and
/// LUEUR_PROFILE set so that real cards are never involved.
@MainActor
enum SelfTest {
    private static let env = ProcessInfo.processInfo.environment

    static func run(_ store: Store) async {
        guard let step = env["LUEUR_TEST"], Profile.name != nil else { return }
        do {
            switch step {
            case "begin":
                try await store.startHub(username: "tester", password: "not-a-real-password")
                try await add(["First passage", "Second passage"], store)
            case "middle":
                try expect(try await count("rated:1", store), 2, "reviews from the iPhone and iPad")
                try await add(["Added on the Mac 1", "Added on the Mac 2"], store)
            case "end":
                try expect(try await count("\"Title:Written on the phone\"", store), 1, "passages written on the iPhone")
                try expect(try await count("\"note:Multiple Choice\" rated:1", store), 1, "questions written and studied on the iPad")
                try expect(try await count("Edited", store), 0, "cards deleted on the iPhone and iPad")
                try await settle(store)
                let mcat = store.decks.first { $0.name == "MCAT" }
                try expect(store.decks.filter { $0.parent == mcat?.id && $0.tint == "green" }.count, 3, "green decks and class in the class")
                try expect(store.decks.filter { ["MCAT::Exam 2", "Exam 1::CARS"].contains($0.path) }.count, 2, "classes nested on the iPhone and iPad")
                try expect(try await count("\"deck:MCAT::Biology\"", store), 3, "cards moved on the iPhone")
                try await Hub.stop()
                store.disconnect()
            case "pictures": try await pictures(store)
            case "classes": try await DeckListTest.run(store)
            case "math": try await MathTest.run(store)
            case "occlusion": try await OcclusionTest.run(store)
            case "stats": try await StatsTest.run(store)
            case "site": try await SitePictures.run(store)
            case "folders": try await SitePictures.folders(store)
            default: throw EngineError(message: "unknown step", kind: "")
            }
            print("Mac \(step): ok")
            exit(0)
        } catch {
            print("Mac \(step): FAILED: \(error.localizedDescription)")
            exit(1)
        }
    }

    /// Draw the main screens to PNG files in LUEUR_OUT, to look at by eye.
    private static func pictures(_ store: Store) async throws {
        for profile in AnkiProfiles.all() {
            await store.copyAnki(profile)
            print("Copied from Anki: \(store.notice ?? store.error ?? "nothing")")
            store.notice = nil
        }
        print("Address: \(Hub.publicAddress)")
        try await draw("empty-selection")
        try await add(["Enzyme kinetics"], store, sync: false)
        await store.refresh()
        store.testSelection = 1
        try await draw("deck")
        store.testStudying = true
        try await draw("study")
        try await store.engine.call("select_deck", ["id": 1])
        let types = try await store.engine.call("notetypes", as: [CardType].self)
        struct Added: Decodable { let id: Int }
        let deck = try await store.engine.call("add_deck", ["name": "Quiz"], as: Added.self).id
        let question = "Which organelle makes most of a cell's ATP?<br>A) Nucleus<br>B) Mitochondrion<br>C) Ribosome<br>D) Lysosome<br>Answer: B<br>Explanation: Oxidative phosphorylation happens on its inner membrane."
        try await store.engine.call("save_note", [
            "notetype": types.first { $0.quiz == "choice" }?.id ?? 0, "deck": deck,
            "fields": [question, "Example"], "tags": "",
        ])
        await store.refresh()
        store.testStudying = false
        store.testSelection = deck
        try await Task.sleep(for: .seconds(1))
        store.testStudying = true
        try await draw("choice")
        let theme = Theme.shared
        for (mode, accent, background) in [(Theme.Mode.light, "purple", "paper"), (.dark, "#ffe08a", "mint")] {
            (theme.mode, theme.accent, theme.background) = (mode, accent, background)
            store.testStudying = false
            store.testSelection = nil
            try await Task.sleep(for: .seconds(1))
            store.testSelection = deck
            store.testStudying = true
            try await draw("choice-\(mode)")
        }
        store.testSelection = nil
        for sheet in [Store.Sheet.appearance, .add, .browse, .sync] {
            store.sheet = sheet
            try await draw("\(sheet)")
            store.sheet = nil
            try await Task.sleep(for: .seconds(1))
        }
    }

    private static func draw(_ name: String) async throws {
        try await Task.sleep(for: .seconds(2.5))
        guard let main = NSApp.windows.first(where: { $0.isVisible && $0.sheetParent == nil }),
              let view = (main.attachedSheet ?? main).contentView?.superview,
              let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: image)
        let folder = URL(filePath: env["LUEUR_OUT"] ?? "/tmp")
        try image.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "\(name).png"))
        func webs(_ v: NSView) -> [WKWebView] { (v as? WKWebView).map { [$0] } ?? v.subviews.flatMap(webs) }
        for web in webs(view) {
            let html = try await web.evaluateJavaScript("document.body.className + ' | ' + document.body.innerText.slice(0, 80)")
            print("\(name) page: \(html)")
            let shot = try await web.takeSnapshot(configuration: nil)
            let rep = shot.tiffRepresentation.flatMap { NSBitmapImageRep(data: $0) }
            try rep?.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "\(name)-web.png"))
        }
    }

    private static func add(_ titles: [String], _ store: Store, sync: Bool = true) async throws {
        let sample = try Data(contentsOf: URL(filePath: env["LUEUR_SAMPLE"] ?? ""))
        var fields = try JSONSerialization.jsonObject(with: sample) as? [String: Any] ?? [:]
        for title in titles {
            fields["Title"] = title
            try await store.engine.call("add_passage", ["deck": 1, "fields": fields])
        }
        guard sync else { return }
        // Wait out the sync that connecting started, then send these.
        try await settle(store)
        await store.syncNow()
        try await settle(store)
    }

    private static func settle(_ store: Store) async throws {
        for _ in 0..<100 where store.sync == .syncing { try await Task.sleep(for: .milliseconds(100)) }
        guard store.sync == .idle, store.conflict == nil else {
            throw EngineError(message: "sync ended as \(store.sync), conflict \(store.conflict != nil)", kind: "")
        }
    }

    private static func count(_ search: String, _ store: Store) async throws -> Int {
        try await settle(store)
        return try await store.engine.call("search", ["text": search], as: SearchResult.self).total
    }

    private static func expect(_ got: Int, _ want: Int, _ what: String) throws {
        if got != want { throw EngineError(message: "expected \(want) \(what), got \(got)", kind: "") }
    }
}
#endif
