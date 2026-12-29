#if DEBUG
import AppKit

/// Uses the Mac's deck list as a person would, with clicks and drops sent to the
/// window. Run with LUEUR_TEST=classes and an LUEUR_PROFILE that has no cards.
@MainActor
enum DeckListTest {
    static func run(_ store: Store) async throws {
        setvbuf(stdout, nil, _IONBF, 0)
        struct Added: Decodable { let id: Int }
        func add(_ name: String, isClass: Bool = false) async throws -> Int {
            try await store.engine.call("add_deck", ["name": name, "class": isClass], as: Added.self).id
        }
        let mcat = try await add("MCAT", isClass: true)
        let (biology, calculus) = (try await add("Biology"), try await add("Calculus"))
        try await store.engine.call("color_deck", ["id": mcat, "color": "green"])
        try await store.engine.call("color_deck", ["id": calculus, "color": "blue"])
        await store.refresh()
        try await pause()

        let (window, table) = try list()
        func check(_ ok: Bool, _ what: String) throws {
            if !ok { throw EngineError(message: what, kind: "") }
            print("  \(what)")
        }
        // Rows: Classes, MCAT, hint, Decks, Biology, Calculus. (No Default: it is empty.)
        try check(table.numberOfRows == 6, "the list has \(table.numberOfRows) rows")
        try await picture(window, "mac-classes-before")
        try await drop("lueur-deck:\(biology)", window, table, row: 1)
        try check(store.deck(biology)?.path == "MCAT::Biology", "dropping a deck on a class puts it in")
        try await drop("lueur-deck:\(calculus)", window, table, row: 2)
        try check(store.deck(calculus)?.path == "MCAT::Calculus", "dropping one on a deck in a class puts it in too")
        try await drop("some other text", window, table, row: 1)
        try check(store.error == nil, "other text is ignored")
        try await picture(window, "mac-classes")
        // Now Classes, MCAT, Biology, Calculus, Decks, hint.
        try await drop("lueur-deck:\(biology)", window, table, row: 5)
        try check(store.deck(biology)?.path == "Biology", "dropping it under Decks takes it out")

        // Clicks only count in the window that is in front.
        for _ in 0..<10 where !window.isKeyWindow {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            try await Task.sleep(for: .milliseconds(300))
        }
        try await pause()
        // Now Classes, MCAT, Calculus, Decks, Biology.
        try await click(window, table, row: 4)
        if window.isKeyWindow {
            try check(store.testSelection == biology, "clicking a deck opens it")
            try await click(window, table, row: 1, x: 22)
            try check(store.closed == [mcat], "clicking the arrow closes the class")
            try await click(window, table, row: 1, x: 22)
            try check(store.closed.isEmpty, "and opens it again")
            let before = window.isKeyWindow
            let dragged = try await dragOut(window, table, row: 4)
            if dragged == nil, !before || !window.isKeyWindow {
                print("  NOT CHECKED: picking up a deck, since another app came to the front")
            } else {
                try check(dragged == "lueur-deck:\(biology)", "dragging a deck picks it up (got \(dragged ?? "nothing"))")
            }
        } else {
            print("  NOT CHECKED: clicks and picking up a deck, since another app stayed in front")
        }
        // Classes go into classes the same way.
        let exam = try await add("Exam 1", isClass: true)
        await store.refresh()
        try await pause()
        // Now Classes, Exam 1, hint, MCAT, Calculus, Decks, Biology.
        try await drop("lueur-deck:\(exam)", window, table, row: 3)
        try check(store.deck(exam)?.path == "MCAT::Exam 1", "dropping a class on a class puts it in")
        // Now Classes, MCAT, Calculus, Exam 1, hint, Decks, Biology.
        try await drop("lueur-deck:\(biology)", window, table, row: 4)
        try check(store.deck(biology)?.path == "MCAT::Exam 1::Biology", "and the inner class takes decks")
        try await drop("lueur-deck:\(mcat)", window, table, row: 3)
        try check(store.deck(mcat)?.path == "MCAT" && store.error == nil, "a class can't go inside itself")
        store.testSelection = biology
        try await pause()
        try await picture(window, "mac-classes-nested")
        store.closed = [exam]
        try await pause()
        try check(table.numberOfRows == 6, "closing the inner class hides only its decks")
        store.closed = []
        store.sheet = store.deck(mcat).map { .color($0) }
        try await pause()
        try await picture(window.attachedSheet ?? window, "mac-color")
    }

    private static func pause() async throws { try await Task.sleep(for: .seconds(1.5)) }

    private static func list() throws -> (NSWindow, NSTableView) {
        func tables(_ v: NSView) -> [NSTableView] { (v as? NSTableView).map { [$0] } ?? v.subviews.flatMap(tables) }
        for window in NSApp.windows where window.isVisible {
            if let table = window.contentView.flatMap({ tables($0).first }) { return (window, table) }
        }
        throw EngineError(message: "no deck list", kind: "")
    }

    private static func point(_ table: NSTableView, _ row: Int, _ x: CGFloat?) -> NSPoint {
        let r = table.rect(ofRow: row)
        return table.convert(NSPoint(x: x.map { r.minX + $0 } ?? r.midX, y: r.midY), to: nil)
    }

    private static func post(_ type: NSEvent.EventType, _ at: NSPoint, _ window: NSWindow) {
        NSEvent.mouseEvent(
            with: type, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
        ).map { NSApp.postEvent($0, atStart: false) }
    }

    private static func click(_ window: NSWindow, _ table: NSTableView, row: Int, x: CGFloat? = nil) async throws {
        let at = point(table, row, x)
        post(.leftMouseDown, at, window)
        post(.leftMouseUp, at, window)
        try await pause()
    }

    /// Start dragging a row, and return the text it carries. The drag itself is
    /// caught before it starts, since it would follow the real mouse.
    private static func dragOut(_ window: NSWindow, _ table: NSTableView, row: Int) async throws -> String? {
        let start = class_getInstanceMethod(NSView.self, #selector(NSView.beginDraggingSession(with:event:source:)))!
        var caught: [NSDraggingItem] = []
        let block: @convention(block) (NSView, NSArray, NSEvent, AnyObject) -> NSDraggingSession? = { _, items, _, _ in
            caught = items as? [NSDraggingItem] ?? []
            return nil
        }
        let original = method_setImplementation(start, imp_implementationWithBlock(block))
        defer { method_setImplementation(start, original) }
        let at = point(table, row, nil)
        post(.leftMouseDown, at, window)
        for step in 1...8 { post(.leftMouseDragged, NSPoint(x: at.x + CGFloat(step) * 3, y: at.y + CGFloat(step) * 3), window) }
        post(.leftMouseUp, NSPoint(x: at.x + 24, y: at.y + 24), window)
        try await pause()
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.writeObjects(caught.compactMap { $0.item as? NSPasteboardWriting })
        return board.string(forType: .string)
    }

    private static func drop(_ text: String, _ window: NSWindow, _ table: NSTableView, row: Int) async throws {
        let at = point(table, row, nil)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.setString(text, forType: .string)
        let info = Drop(window, at, board)
        // AppKit offers a drop to the frontmost view under the mouse that takes it.
        func takers(_ v: NSView) -> [NSView] {
            let here = !v.registeredDraggedTypes.isEmpty && v.bounds.contains(v.convert(at, from: nil)) ? [v] : []
            return here + v.subviews.flatMap(takers)
        }
        let taker = (window.contentView.map(takers) ?? []).last { !$0.draggingEntered(info).isEmpty }
        guard let taker else { throw EngineError(message: "nothing takes a drop on row \(row)", kind: "") }
        if taker.prepareForDragOperation(info), taker.performDragOperation(info) { taker.concludeDragOperation(info) }
        try await pause()
    }

    static func picture(_ window: NSWindow, _ name: String) async throws {
        // Reads this app's own window from the screen, so lists come out too.
        typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let folder = ProcessInfo.processInfo.environment["LUEUR_OUT"],
              let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"),
              let image = unsafeBitCast(symbol, to: Capture.self)(.null, 8, UInt32(window.windowNumber), 1)?.takeRetainedValue()
        else { return }
        let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        try png?.write(to: URL(filePath: folder).appending(path: "\(name).png"))
    }

    private final class Drop: NSObject, NSDraggingInfo {
        let draggingDestinationWindow: NSWindow?
        let draggingLocation: NSPoint
        nonisolated let draggingPasteboard: NSPasteboard
        let draggingSourceOperationMask: NSDragOperation = [.copy, .move, .generic]
        let draggedImageLocation = NSPoint.zero
        let draggedImage: NSImage? = nil
        let draggingSource: Any? = nil
        let draggingSequenceNumber = Int.random(in: 1...1_000_000)
        var draggingFormation = NSDraggingFormation.default
        var animatesToDestination = false
        var numberOfValidItemsForDrop = 1
        let springLoadingHighlight = NSSpringLoadingHighlight.none

        init(_ window: NSWindow, _ at: NSPoint, _ board: NSPasteboard) {
            (draggingDestinationWindow, draggingLocation, draggingPasteboard) = (window, at, board)
        }
        func slideDraggedImage(to screenPoint: NSPoint) {}
        func enumerateDraggingItems(
            options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass],
            searchOptions: [NSPasteboard.ReadingOptionKey: Any], using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void
        ) {}
        func resetSpringLoading() {}
    }
}
#endif
