#if DEBUG
import AppKit

/// Makes example decks and takes the pictures used in docs/. Run a
/// debug build with LUEUR_TEST=site, LUEUR_OUT and LUEUR_SAMPLE set, and an
/// LUEUR_PROFILE that has no cards, so no real ones show.
@MainActor
enum SitePictures {
    static func run(_ store: Store) async throws {
        struct Added: Decodable { let id: Int }
        func deck(_ name: String, in parent: Int = 0, isClass: Bool = false, _ color: String = "") async throws -> Int {
            let id = try await store.engine.call(
                "add_deck", ["name": name, "parent": parent, "class": isClass], as: Added.self).id
            if !color.isEmpty { try await store.engine.call("color_deck", ["id": id, "color": color]) }
            return id
        }
        let types = try await store.engine.call("notetypes", as: [CardType].self)
        func add(_ type: CardType?, _ deck: Int, _ fields: [String]) async throws {
            try await store.engine.call(
                "save_note", ["notetype": type?.id ?? 0, "deck": deck, "fields": fields, "tags": ""])
        }
        let basic = types.first { $0.name == "Basic" }
        let choice = types.first { $0.quiz == "choice" }

        let mcat = try await deck("MCAT", isClass: true, "green")
        let passages = try await deck("Passages", in: mcat, "purple")
        let biology = try await deck("Biology", in: mcat)
        let physics = try await deck("Physics", in: mcat, "blue")
        let spanish = try await deck("Spanish", isClass: true, "orange")
        let verbs = try await deck("Verbs", in: spanish)
        let calculus = try await deck("Calculus", "blue")

        let sampleFile = URL(filePath: ProcessInfo.processInfo.environment["LUEUR_SAMPLE"] ?? "")
        let sample = try Data(contentsOf: sampleFile)
        var passage = try JSONSerialization.jsonObject(with: sample) as? [String: Any] ?? [:]
        passage["Title"] = "Enzyme inhibition"
        try await store.engine.call("add_passage", ["deck": passages, "fields": passage])
        try await add(choice, biology, [
            "Which organelle makes most of a cell's ATP?<br>A) Nucleus<br>B) Mitochondrion<br>C) Ribosome<br>D) Lysosome<br>Answer: B<br>Explanation: Oxidative phosphorylation happens on its inner membrane.", "",
        ])
        for (front, back) in [
            ("What does helicase do?", "Unwinds the DNA double helix"),
            ("Where does glycolysis happen?", "In the cytoplasm"),
            ("What carries amino acids to the ribosome?", "tRNA"),
            ("Which blood cells carry oxygen?", "Red blood cells"),
        ] { try await add(basic, biology, [front, back]) }
        try await add(basic, physics, ["What is the unit of force?", "The newton"])
        try await add(basic, physics, ["Work done by a constant force?", "Force × distance × cos θ"])
        try await add(basic, verbs, ["to speak", "hablar"])
        try await add(basic, verbs, ["to eat", "comer"])
        try await add(basic, calculus, ["Derivative of sin x?", "cos x"])
        await store.refresh()

        let theme = Theme.shared
        theme.mode = .light
        try await show(store, biology)
        try await picture("mac-deck")
        try await show(store, passages, studying: true)
        try await picture("mac-passage")
        store.testStudying = false
        for (name, sheet, quiz) in [("mac-new-card", Store.Sheet.add, "passage"), ("mac-occlusion", .add, "occlusion"), ("mac-appearance", .appearance, "")] {
            UserDefaults.standard.set(types.first { $0.quiz == quiz }?.id ?? 0, forKey: "addType")
            store.sheet = sheet
            if name == "mac-occlusion" {
                try await Task.sleep(for: .seconds(2.5))
                let image = try Data(contentsOf: sampleFile.deletingLastPathComponent().appending(path: "../docs/img/cell.svg"))
                _ = try await MathTest.web(sheet: true).callAsyncJavaScript("""
                    await usePicture([new File([image], "cell.svg", { type: "image/svg+xml" })]);
                    await new Promise(r => setTimeout(r, 800));
                    const top = document.querySelector(".occlusion .picture svg"), r = top.getBoundingClientRect();
                    for (const [a, b, c, d] of [[.05, .15, .27, .25], [.785, .155, .93, .25], [.69, .84, .965, .935], [.03, .83, .255, .93]])
                      for (const [type, x, y] of [["pointerdown", a, b], ["pointermove", c, d], ["pointerup", c, d]])
                        top.dispatchEvent(new PointerEvent(type, { bubbles: true, cancelable: true, pointerId: 1, clientX: r.left + x * r.width, clientY: r.top + y * r.height }));
                    """, arguments: ["image": String(decoding: image, as: UTF8.self)], contentWorld: .page)
            }
            try await picture(name)
            store.sheet = nil
            try await Task.sleep(for: .seconds(1))
        }
        theme.mode = .dark
        try await show(store, biology)
        try await picture("mac-dark")
        theme.reset()
    }

    private static func show(_ store: Store, _ deck: Int, studying: Bool = false) async throws {
        store.testStudying = false
        store.testSelection = nil
        try await Task.sleep(for: .seconds(1))
        store.testSelection = deck
        store.testStudying = studying
    }

    private static func picture(_ name: String) async throws {
        try await Task.sleep(for: .seconds(2.5))
        guard let main = NSApp.windows.first(where: { $0.isVisible && $0.sheetParent == nil }) else { return }
        try await DeckListTest.picture(main.attachedSheet ?? main, name)
    }
}
#endif
