#if DEBUG
import AppKit
import WebKit

/// Writes cards with math and images in the Mac's editor, then studies them.
/// Run with LUEUR_TEST=math and an LUEUR_PROFILE that has no cards.
@MainActor
enum MathTest {
    static func run(_ store: Store) async throws {
        setvbuf(stdout, nil, _IONBF, 0)
        func check(_ ok: Bool, _ what: String) throws {
            if !ok { throw EngineError(message: what, kind: "") }
            print("  \(what)")
        }
        let types = try await store.engine.call("notetypes", as: [CardType].self)
        func type(_ name: String) -> Int { types.first { $0.name == name }?.id ?? 0 }
        UserDefaults.standard.set(type("Basic"), forKey: "addType")

        store.sheet = .add
        try await Task.sleep(for: .seconds(2.5))
        let editor = try web(sheet: true)
        func js(_ script: String) async throws -> String {
            try await editor.callAsyncJavaScript(script, contentWorld: .page) as? String ?? ""
        }
        _ = try await js("window.boxes = document.querySelectorAll('.field'); window.press = n => [...document.querySelectorAll('button')].find(b => b.textContent === n || b.title === n).click(); window.type = t => document.execCommand('insertText', false, t); window.rest = ms => new Promise(r => setTimeout(r, ms)); boxes[0].focus();")
        try check(try await js("press('Math'); type('E=mc'); press('Power'); type('2'); return boxes[0].textContent") == #"\(E=mc^{2}\)"#, "the Math buttons write LaTeX")
        try check(try await js("await rest(1500); const s = document.querySelectorAll('#preview svg'), h = s[0].getBoundingClientRect().height; return s.length + (h > 8 && h < 40 ? ' fits' : ' is ' + h)") == "1 fits", "the preview draws it, as large as the text")
        try check(try await js(#"boxes[1].focus(); type('It costs $5 or $6. \\frac{1'); type('} and $x_1$ '); await rest(600); return String(document.querySelector('#preview svg') !== null)"#) == "true", "dollar signs work as math")
        try await DeckListTest.picture(NSApp.windows.first { $0.isVisible && $0.sheetParent == nil }!.attachedSheet!, "math-editor")
        let read = try await js("return lueurRead().fields[1]")
        try check(read.hasPrefix(#"It costs $5 or $6. \frac{1} and \(x_1\)"#), "and prices are left alone: \(read)")
        try check(try await js(#"boxes[1].textContent = ''; boxes[1].focus(); type('\\(\\frac{1\\)'); await rest(800); return document.getElementById('trouble').textContent"#).hasPrefix("Check the math"), "a mistake in the math is pointed out")

        // A table from its button, and one typed with the long dashes that autocorrect makes.
        try check(try await js("boxes[1].textContent = ''; boxes[1].focus(); type('Compare:'); press('Table'); await rest(600); const t = document.querySelector('#preview table'); return [t.rows.length, t.rows[0].cells.length, boxes[1].innerText.includes('| --- |')].join(' ')") == "3 2 true", "the Table button starts a table, and the preview draws it")
        try check(try await js("boxes[1].textContent = ''; boxes[1].focus(); type('| A | B |'); document.execCommand('insertParagraph'); type('|—-|—|'); document.execCommand('insertParagraph'); type('| 1 | **2** |'); await rest(600); return document.querySelector('#preview table').rows[1].innerHTML") == "<td>1</td><td><b>2</b></td>", "so does one typed by hand")
        try await DeckListTest.picture(NSApp.windows.first { $0.isVisible && $0.sheetParent == nil }!.attachedSheet!, "markdown-editor")
        try check(try await js("return lueurRead().fields[1]").contains("| 1 | **2** |"), "and the card keeps what was typed")
        try check(try await js("boxes[1].textContent = ''; boxes[1].focus(); type('Plain - text'); await rest(400); return String(document.getElementById('preview').hidden)") == "true", "plain text has no preview")

        // A photo larger than a card needs, and a small one.
        _ = try await js("""
            boxes[1].textContent = 'Look: '; boxes[1].focus(); getSelection().modify('move', 'forward', 'line');
            window.photo = async (w, h, type) => { const c = document.createElement('canvas'); c.width = w; c.height = h;
              const g = c.getContext('2d'); g.fillStyle = '#2f80d0'; g.fillRect(0, 0, w, h); g.fillStyle = '#ffd75e'; g.beginPath(); g.arc(w/2, h/2, h/3, 0, 7); g.fill();
              return new File([await new Promise(r => c.toBlob(r, type))], 'x', { type }); };
            await addImages([await photo(4000, 3000, 'image/jpeg'), await photo(300, 200, 'image/png')]);
            """)
        let names = try await js("await rest(500); return [...boxes[1].querySelectorAll('img')].map(i => i.getAttribute('src') + ' ' + i.naturalWidth).join(',')")
        print("  images: \(names)")
        let saved = names.split(separator: ",").map { $0.split(separator: " ") }
        try check(saved.count == 2 && saved[0].last == "1600" && saved[1].last == "300", "images are added, and large ones made smaller")
        try check(saved.allSatisfy { FileManager.default.fileExists(atPath: store.media.appending(path: String($0[0])).path) }, "and stored with the cards")

        try check(try await js("const kept = boxes[1].innerHTML; press('Table'); await rest(600); const t = document.querySelector('#preview table'), ok = !!t && !t.querySelector('img') && t.rows[0].cells.length === 2; boxes[1].innerHTML = kept; return String(ok)") == "true", "a table after an image starts on its own line")

        // Save what was written, along with math in each other kind of card.
        let fields = try await editor.callAsyncJavaScript("return lueurRead().fields", contentWorld: .page) as? [String] ?? []
        store.sheet = nil
        struct Added: Decodable { let id: Int }
        let decks = try await ["Basic", "Choice", "Passage", "Cloze"].asyncMap {
            try await store.engine.call("add_deck", ["name": $0], as: Added.self).id
        }
        func save(_ type: Int, _ deck: Int, _ fields: [String]) async throws {
            try await store.engine.call("save_note", ["notetype": type, "deck": deck, "fields": fields, "tags": ""])
        }
        try await save(type("Basic"), decks[0], fields)
        let table = "<br>| Acid | pKa |<br>| --- | --- |<br>| **HF** | 3.2 |"
        let question = #"What is \(\ce{H2SO4}\)?"# + table + #"<br>A) \(\frac{1}{2}mv^2\)<br>B) An acid<br>Answer: B<br>Explanation: It gives up \(\ce{H+}\)."# + table
        try await save(type("Multiple Choice"), decks[1], [question, ""])
        try await save(type("Passage"), decks[2], ["Rates", #"The rate is \[v = \frac{V_{max}[S]}{K_m + [S]}\]"# + table, question, question, "", "", "", "", "", ""])
        try await save(type("Cloze"), decks[3], [#"[$]a^2[/$] and {{c1::\(b^2\)}}"# + table, ""])
        await store.refresh()
        let found = try await store.engine.call("search", ["text": "mc"], as: SearchResult.self)
        try check(found.notes.first?.title == "E=mc^{2}", "lists leave out the brackets")

        for ((deck, want), tables) in zip(zip(decks, [1, 2, 5, 1]), [0, 1, 3, 1]) {
            store.testStudying = false
            store.testSelection = nil
            try await Task.sleep(for: .seconds(1))
            store.testSelection = deck
            store.testStudying = true
            try await Task.sleep(for: .seconds(3))
            let card = try web(sheet: false)
            let state = try await card.callAsyncJavaScript("""
                return [document.querySelectorAll('#qa mjx-container svg').length, document.querySelectorAll('[data-mjx-error]').length,
                  getComputedStyle(document.getElementById('qa')).visibility, /\\\\\\(|\\[\\$/.test(document.getElementById('qa').innerText)].join(' ')
                """, contentWorld: .page) as? String ?? ""
            let name = store.deck(deck)?.name ?? ""
            print("  \(name): \(state)")
            try check(state == "\(want) 0 visible false", "\(name) cards draw their math")
            let drawn = try await card.callAsyncJavaScript("return document.querySelectorAll('#qa table.md').length + ' ' + document.getElementById('qa').innerText.includes('| ')", contentWorld: .page) as? String ?? ""
            try check(drawn == "\(tables) false", "\(name) cards draw their tables: \(drawn)")
            try await DeckListTest.picture(NSApp.windows.first { $0.isVisible && $0.sheetParent == nil }!, "math-\(name.lowercased())")
        }
    }

    static func web(sheet: Bool) throws -> WKWebView {
        func webs(_ v: NSView) -> [WKWebView] { (v as? WKWebView).map { [$0] } ?? v.subviews.flatMap(webs) }
        let main = NSApp.windows.first { $0.isVisible && $0.sheetParent == nil }
        let window = sheet ? main?.attachedSheet : main
        guard let web = window?.contentView?.superview.map(webs)?.last else { throw EngineError(message: "no web view", kind: "") }
        return web
    }
}

private extension Array {
    func asyncMap<T>(_ change: (Element) async throws -> T) async rethrows -> [T] {
        var out: [T] = []
        for item in self { out.append(try await change(item)) }
        return out
    }
}
#endif
