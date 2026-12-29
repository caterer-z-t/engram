#if DEBUG
import AppKit
import WebKit

/// Covers parts of a picture in the Mac's editor, studies the cards, and edits them.
/// Run with LUEUR_TEST=occlusion and an LUEUR_PROFILE that has no cards.
@MainActor
enum OcclusionTest {
    static func run(_ store: Store) async throws {
        setvbuf(stdout, nil, _IONBF, 0)
        func check(_ ok: Bool, _ what: String) throws {
            if !ok { throw EngineError(message: what, kind: "") }
            print("  \(what)")
        }
        func main() throws -> NSWindow {
            guard let w = NSApp.windows.first(where: { $0.isVisible && $0.sheetParent == nil }) else { throw EngineError(message: "no window", kind: "") }
            return w
        }
        struct Added: Decodable { let id: Int }
        let types = try await store.engine.call("notetypes", as: [CardType].self)
        guard let type = types.first(where: { $0.quiz == "occlusion" }) else { throw EngineError(message: "no type", kind: "") }
        let deck = try await store.engine.call("add_deck", ["name": "Heart"], as: Added.self).id
        await store.refresh()
        UserDefaults.standard.set(type.id, forKey: "addType")
        UserDefaults.standard.set(deck, forKey: "addDeck")

        store.sheet = .add
        try await Task.sleep(for: .seconds(2.5))
        let editor = try MathTest.web(sheet: true)
        func js(_ script: String) async throws -> String {
            try await editor.callAsyncJavaScript(helpers + script, contentWorld: .page) as? String ?? ""
        }
        try check(try await js("return lueurRead().problem") == "Choose an image.", "it asks for an image first")
        _ = try await js("""
            const c = document.createElement('canvas'); c.width = 2400; c.height = 1500; const g = c.getContext('2d');
            g.fillStyle = '#e8f0ff'; g.fillRect(0, 0, 2400, 1500); g.fillStyle = '#c0392b'; g.beginPath(); g.arc(1200, 750, 450, 0, 7); g.fill();
            g.fillStyle = '#222'; g.font = '600 90px Helvetica'; g.fillText('Aorta', 500, 200); g.fillText('Atrium', 1500, 200); g.fillText('Ventricle', 1000, 1380);
            await usePicture([new File([await new Promise(r => c.toBlob(r, 'image/png'))], 'x', { type: 'image/png' })]); await rest(700);
            """)
        try check(try await js("return lueurRead().problem").hasPrefix("Cover at least one part"), "then for a part to hide")
        _ = try await js("drag(.19, .06, .34, .16); drag(.6, .06, .76, .16); drag(.4, .85, .62, .96); drag(.5, .5, .502, .502);")
        try check(try await js("return parts() + ' ' + document.querySelector('.occlusion .help').textContent") == "1,2,3 3 cards. Tap a part to change it.", "each drag hides a part, and a stray one doesn't")
        let first = try await js("return JSON.stringify(Object.values(lueurOcclusion.parse(lueurRead().fields[0])[0].p).slice(0, 4).map(Number))")
        try check(first == "[0.19,0.06,0.15,0.1]", "where it was drawn: \(first)")
        _ = try await js("drag(.68, .11, .68, .11); const s = document.querySelector('.occlusion select'); s.value = '1'; s.dispatchEvent(new Event('change'));")
        try check(try await js("return parts()") == "1,1,3", "two parts can share a card")
        _ = try await js("press('Undo')")
        try check(try await js("return parts()") == "1,2,3", "and that can be undone")
        // Move the third part, then make it larger by its corner.
        _ = try await js("drag(.5, .9, .55, .9); drag(.67, .96, .72, .99);")
        let moved = try await js("return JSON.stringify(Object.values(lueurOcclusion.parse(lueurRead().fields[0])[2].p).slice(0, 4).map(Number))")
        try check(moved == "[0.45,0.85,0.27,0.14]", "parts can be moved and resized: \(moved)")
        try await DeckListTest.picture(try main().attachedSheet!, "occlusion-editor")
        // Anki's own shapes and settings come back out as they went in.
        let anki = #"{{c1::image-occlusion:polygon:left=.1:top=.1:points=.1,.1 .3,.1 .2,.3:oi=1}}<br>{{c2,3::image-occlusion:ellipse:left=.5:top=.5:rx=.1:ry=.05:angle=1250:oi=1}}<br>{{c0::image-occlusion:text:left=.1:top=.8:text=a\:b\\c:scale=1:fs=.05:oi=1}}<br>"#
        try check(try await js("const t = String.raw`\(anki)`; return String(lueurOcclusion.write(lueurOcclusion.parse(t), true) === t)") == "true", "shapes made in Anki are kept as they are")

        let fields = try await editor.callAsyncJavaScript("return lueurRead().fields", contentWorld: .page) as? [String] ?? []
        let saved = try await store.engine.call(
            "save_note", ["notetype": type.id, "deck": deck, "fields": fields, "tags": ""], as: SavedNote.self)
        store.sheet = nil
        await store.refresh()
        try check(store.deck(deck)?.total == 3, "that makes three cards")

        store.testSelection = deck
        store.testStudying = true
        try await Task.sleep(for: .seconds(3))
        let card = try MathTest.web(sheet: false)
        func shown() async throws -> String {
            try await card.callAsyncJavaScript("""
                const box = document.getElementById('image-occlusion-container'), svg = box.querySelector('svg'), i = box.querySelector('img');
                const fits = Math.abs(svg.getBoundingClientRect().width - i.getBoundingClientRect().width) < 1 && i.clientWidth > 200;
                return [...svg.querySelectorAll('rect')].map(r => r.getAttribute('fill')).join(' ') + (fits ? ' fits ' : ' does not fit ') + getComputedStyle(i).visibility;
                """, contentWorld: .page) as? String ?? ""
        }
        let question = try await shown()
        try check(question == "#ffeba2 #ffeba2 #ff8e8e fits visible", "the question covers every part and marks one: \(question)")
        try await DeckListTest.picture(try main(), "occlusion-question")
        // The answer side, drawn on the same page.
        struct Next: Decodable { let card: Card? }
        guard let next = try await store.engine.call("next_card", as: Next.self).card else { throw EngineError(message: "no card", kind: "") }
        _ = try await card.callAsyncJavaScript(
            "lueurShow({ html, css, ordinal: 1, dark: false, look: { accent: '', canvas: '' }, changed: true })",
            arguments: ["html": next.answer, "css": next.css], contentWorld: .page)
        try await Task.sleep(for: .seconds(1))
        let answer = try await shown()
        try check(answer == "#ffeba2 #ffeba2 #ff8e8e00 fits visible", "the answer uncovers it: \(answer)")
        try await DeckListTest.picture(try main(), "occlusion-answer")
        _ = try await card.callAsyncJavaScript("document.getElementById('toggle').click()", contentWorld: .page)
        let peek = try await shown()
        try check(peek == "#ff8e8e00 fits visible", "and the others can be shown too")

        // Editing: a new part doesn't take over the number of a removed one.
        let page = EditorPage(store: store)
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 700, height: 600), styleMask: .titled, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = page.web
        window.orderBack(nil)
        page.load(names: type.fields, fields: fields, type: type, fresh: false)
        try await Task.sleep(for: .seconds(2.5))
        let after = try await page.web.callAsyncJavaScript(
            helpers + "drag(.55, .92, .55, .92); press('Remove'); drag(.1, .5, .3, .6); return parts()", contentWorld: .page) as? String ?? ""
        try check(after == "1,2,4", "a new part gets a new card: \(after)")
        let draft = try await page.read()
        try check(draft.fields[1] == fields[1] && draft.changed, "and the image stays")
        window.close()
        try await store.engine.call("save_note", ["id": saved.id, "fields": draft.fields, "tags": ""])
        await store.refresh()
        try check(store.deck(deck)?.total == 3, "the removed part's card is gone")
    }

    private static let helpers = """
        const rest = ms => new Promise(r => setTimeout(r, ms));
        const press = n => [...document.querySelectorAll('.occlusion button')].find(b => b.textContent === n).click();
        const parts = () => lueurOcclusion.parse(lueurRead().fields[0]).map(s => s.cards).join(',');
        const drag = (x1, y1, x2, y2) => {
          const top = document.querySelector('.occlusion .picture svg'), r = top.getBoundingClientRect();
          top.setPointerCapture = () => {};
          const send = (type, x, y) => {
            const cx = r.left + x * r.width, cy = r.top + y * r.height;
            const on = type === 'pointerdown' ? document.elementFromPoint(cx, cy) : top;
            (on && top.contains(on) ? on : top).dispatchEvent(new PointerEvent(type, { bubbles: true, cancelable: true, pointerId: 1, clientX: cx, clientY: cy }));
          };
          send('pointerdown', x1, y1); send('pointermove', (x1 + x2) / 2, (y1 + y2) / 2); send('pointermove', x2, y2); send('pointerup', x2, y2);
        };

        """
}
#endif
