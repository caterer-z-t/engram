import SwiftUI
import WebKit

/// Adds a card, or edits one when given a note.
struct EditorView: View {
    let noteID: Int?
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @StateObject private var page: EditorPage
    @ObservedObject private var theme = Theme.shared
    @Environment(\.colorScheme) private var scheme
    @State private var types: [CardType] = []
    @AppStorage("addType") private var typeID = 0
    @AppStorage("addDeck") private var deckID = 0
    @State private var tags = ""
    @State private var savedTags = ""
    @State private var message: String?
    @State private var problem: String?
    @State private var discarding = false
    @State private var busy = false

    init(noteID: Int?, store: Store) {
        self.noteID = noteID
        _page = StateObject(wrappedValue: EditorPage(store: store))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                VStack(spacing: 8) {
                    if noteID == nil {
                        HStack {
                            Picker("Type", selection: $typeID) {
                                ForEach(types) { Text($0.name).tag($0.id) }
                            }
                            Picker("Deck", selection: $deckID) {
                                ForEach(store.cardDecks) { Text($0.place).tag($0.id) }
                            }
                        }
                    }
                    TextField("Tags, separated by spaces", text: $tags)
                        .textFieldStyle(.roundedBorder)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                Divider()
                WebHost(web: page.web)
                if let message {
                    Divider()
                    Text(message).font(.callout).foregroundStyle(.secondary).padding(8)
                }
            }
            .themedBackground()
            .navigationTitle(noteID == nil ? "New card" : "Edit card")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(noteID == nil ? "Done" : "Cancel") { close() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(noteID == nil ? "Add" : "Save") { save() }
                        .disabled(busy)
                        .keyboardShortcut(.return, modifiers: .command)
                }
            }
        }
        .sheetSize(720, 680)
        .interactiveDismissDisabled()
        #if os(iOS)
        .background(StillSheet())
        #endif
        .task { await load() }
        .onChange(of: theme.look(scheme), initial: true) { page.look = theme.look(scheme) }
        .onChange(of: typeID) { if noteID == nil { blank() } }
        .alert("Not saved yet", isPresented: Binding { problem != nil } set: { _ in problem = nil }) {
            Button("OK") {}
        } message: {
            Text(problem ?? "")
        }
        .confirmationDialog("Discard what you typed?", isPresented: $discarding, titleVisibility: .visible) {
            Button("Discard", role: .destructive) { dismiss() }
        }
    }

    private func load() async {
        do {
            types = try await store.engine.call("notetypes", as: [CardType].self)
            if let noteID {
                let note = try await store.engine.call("note", ["id": noteID], as: Note.self)
                tags = note.tags
                savedTags = tags
                let type = types.first { $0.id == note.notetype }
                page.load(names: note.names, fields: note.fields, type: type, fresh: false)
            } else {
                if !store.cardDecks.contains(where: { $0.id == deckID }) { deckID = store.cardDecks.first?.id ?? 1 }
                if types.contains(where: { $0.id == typeID }) { blank() }
                else { typeID = (types.first { $0.quiz == "passage" } ?? types.first)?.id ?? 0 }
            }
        } catch {
            problem = error.localizedDescription
        }
    }

    private func blank() {
        guard let type = types.first(where: { $0.id == typeID }) else { return }
        page.load(names: type.fields, fields: [], type: type, fresh: true)
    }

    private func save() {
        busy = true
        Task {
            defer { busy = false }
            do {
                let draft = try await page.read()
                if let found = draft.problem { problem = found; return }
                var args: [String: Any] = ["fields": draft.fields, "tags": tags]
                if let noteID { args["id"] = noteID } else {
                    args["notetype"] = typeID
                    args["deck"] = deckID
                }
                let saved = try await store.engine.call("save_note", args, as: SavedNote.self)
                store.changed()
                if noteID != nil { dismiss(); return }
                // Stay open for the next card, keeping the deck, type and tags.
                message = saved.duplicate ? "Added. Another card starts the same way." : "Added."
                savedTags = tags
                blank()
            } catch {
                problem = error.localizedDescription
            }
        }
    }

    private func close() {
        Task {
            let changed = (try? await page.read())?.changed ?? false
            if changed || (noteID != nil && tags != savedTags) { discarding = true } else { dismiss() }
        }
    }
}

#if os(iOS)
/// Stops a sheet from giving way when it is pulled. It would follow the finger
/// while a part of an image is being covered, and the box would come out short.
private struct StillSheet: UIViewControllerRepresentable {
    func makeUIViewController(context _: Context) -> UIViewController { Finder() }
    func updateUIViewController(_: UIViewController, context _: Context) {}

    private final class Finder: UIViewController {
        // The gesture is only there once the sheet is up.
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            var next = view.superview
            while let above = next {
                for gesture in above.gestureRecognizers ?? []
                where gesture is UIPanGestureRecognizer && !(above is UIScrollView) { gesture.isEnabled = false }
                next = above.superview
            }
        }
    }
}
#endif

/// The web page holding the card's fields.
@MainActor
final class EditorPage: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandlerWithReply {
    struct Draft { let fields: [String]; let changed: Bool; let problem: String? }

    let web: WKWebView
    private let engine: Engine
    private var pending: [String: Any]?
    private var ready = false
    var look = Theme.Look() { didSet { paint() } }

    init(store: Store) {
        engine = store.engine
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(MediaHandler(folder: store.media), forURLScheme: "lueur")
        web = WKWebView(frame: .zero, configuration: config)
        super.init()
        config.userContentController.addScriptMessageHandler(WeakHandler(self), contentWorld: .page, name: "media")
        web.navigationDelegate = self
        #if DEBUG
        web.isInspectable = true
        #endif
        #if os(macOS)
        web.uiDelegate = self
        #endif
        web.loadHTMLString(
            bundled("editor", "html").replacingOccurrences(of: "/*PARSE*/", with: bundled("parse", "js") + "\n" + mathScript + "\n" + occlusionScript + "\n" + markdownScript),
            baseURL: MediaHandler.page)
    }

    func load(names: [String], fields: [String], type: CardType?, fresh: Bool) {
        pending = ["names": names, "fields": fields, "quiz": type?.quiz ?? "", "cloze": type?.cloze ?? false,
                   "places": type?.places ?? [], "fresh": fresh]
        flush()
    }

    private func paint() {
        guard ready else { return }
        web.callAsyncJavaScript("lueurLook(look)", arguments: ["look": look.script], in: nil, in: .page)
    }

    private func flush() {
        guard ready, let note = pending else { return }
        pending = nil
        web.callAsyncJavaScript("lueurLoad(note)", arguments: ["note": note], in: nil, in: .page)
    }

    func read() async throws -> Draft {
        let out = try await web.callAsyncJavaScript("return lueurRead()", contentWorld: .page) as? [String: Any]
        guard let out, let fields = out["fields"] as? [String] else {
            throw EngineError(message: "The editor isn't ready. Try again.", kind: "")
        }
        return Draft(fields: fields, changed: out["changed"] as? Bool ?? true, problem: out["problem"] as? String)
    }

    func webView(_: WKWebView, didFinish _: WKNavigation!) {
        ready = true
        paint()
        flush()
    }

    /// Stores an image and answers with the name to use for it.
    func userContentController(
        _: WKUserContentController, didReceive message: WKScriptMessage
    ) async -> (Any?, String?) {
        struct Saved: Decodable { let name: String }
        guard let parts = message.body as? [String], parts.count == 2 else { return (nil, "bad message") }
        do {
            let saved = try await engine.call("add_media", ["name": parts[0], "base64": parts[1]], as: Saved.self)
            return (saved.name, nil)
        } catch {
            return (nil, error.localizedDescription)
        }
    }

    #if os(macOS)
    /// The Mac leaves choosing files to the app. An iPhone or iPad offers photos, the camera and files by itself.
    func webView(
        _ web: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame _: WKFrameInfo
    ) async -> [URL]? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.prompt = "Add"
        guard let window = web.window else { return nil }
        return await panel.beginSheetModal(for: window) == .OK ? panel.urls : nil
    }
    #endif

    /// The web view keeps its handlers alive, which would otherwise be a cycle.
    private final class WeakHandler: NSObject, WKScriptMessageHandlerWithReply {
        weak var target: EditorPage?
        init(_ target: EditorPage) { self.target = target }
        func userContentController(
            _ controller: WKUserContentController, didReceive message: WKScriptMessage
        ) async -> (Any?, String?) {
            await target?.userContentController(controller, didReceive: message) ?? (nil, "closed")
        }
    }
}
