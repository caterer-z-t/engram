import SwiftUI

/// Lets a test build keep its cards, sign-in and hub apart from the real ones.
enum Profile {
    #if DEBUG
    static let name = ProcessInfo.processInfo.environment["LUEUR_PROFILE"]
    #else
    static let name: String? = nil
    #endif
    static let suffix = name.map { "-\($0)" } ?? ""
    static let hubPort = name == nil ? 27701 : 27998
    static let defaults = name.flatMap { UserDefaults(suiteName: "lueur-\($0)") } ?? .standard
}

@MainActor
final class Store: ObservableObject {
    enum SyncState: Equatable {
        case off, idle, syncing, failed(String)
    }

    @Published var decks: [Deck] = []
    @Published var error: String?
    @Published var sync: SyncState
    @Published var lastSync: Date?
    /// Set when this device and the Mac have both changed in ways that can't be merged.
    @Published var conflict: SyncReply?
    /// What the main screen is showing on top of itself.
    @Published var sheet: Sheet?
    @Published var deckAction: DeckAction?
    @Published var importing = false
    @Published var notice: String?
    /// Classes whose decks are hidden in the list on this device.
    @Published var closed: Set<Int> { didSet { Profile.defaults.set(Array(closed), forKey: "closedClasses") } }
    /// Goes up with every change to cards or decks made here.
    @Published private(set) var edits = 0
    #if DEBUG
    /// Lets a test open a deck.
    @Published var testSelection: Int?
    /// Lets a test start studying it.
    @Published var testStudying = false
    #endif

    enum Sheet: Identifiable {
        case add, browse, sync, appearance, color(Deck)
        /// For one deck or class, or for everything when nil.
        case stats(Deck?)
        var id: String { "\(self)" }
    }

    enum DeckAction {
        /// A new deck, inside a class if given.
        case add(Deck?)
        /// A new class, with a deck to put in it if given.
        case addClass(Deck?)
        /// A new class inside another.
        case addClassIn(Deck)
        case rename(Deck), limits(Deck), delete(Deck)
    }

    let engine = Engine()
    let media: URL
    private let folder: URL
    private(set) var opened = false

    @Published private(set) var address: String
    @Published private(set) var username: String

    init() {
        // The app's first name. Cards are already kept there, so it stays.
        folder = URL.applicationSupportDirectory.appending(path: "Engram" + Profile.suffix)
        media = folder.appending(path: "collection.media")
        address = Profile.defaults.string(forKey: "syncAddress") ?? ""
        username = Profile.defaults.string(forKey: "syncUsername") ?? ""
        closed = Set(Profile.defaults.array(forKey: "closedClasses") as? [Int] ?? [])
        sync = Keychain.syncKey == nil ? .off : .idle
    }

    func becomeActive() async {
        do {
            if !opened {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try await engine.call("open", ["folder": folder.path(percentEncoded: false)])
                try await engine.call("add_card_types")
                opened = true
            }
            try await loadDecks()
        } catch {
            self.error = error.localizedDescription
        }
        await syncNow()
    }

    func loadDecks() async throws {
        decks = try await engine.call("decks", as: [Deck].self)
    }

    func refresh() async {
        do { try await loadDecks() } catch { self.error = error.localizedDescription }
    }

    /// Do something and report a failure, if any.
    func attempt(_ work: () async throws -> Void) async {
        do { try await work() } catch { self.error = error.localizedDescription }
    }

    /// Call after changing cards or decks.
    func changed() {
        edits += 1
        Task {
            await refresh()
            await syncNow()
        }
    }

    // MARK: Classes

    func deck(_ id: Int) -> Deck? { decks.first { $0.id == id } }

    /// Where cards can go. A class is for decks, unless it has cards already.
    var cardDecks: [Deck] {
        let usual = decks.filter { !$0.isClass || $0.own > 0 }
        return usual.isEmpty ? decks : usual
    }

    /// The classes a deck is in, nearest first.
    func classes(of deck: Deck) -> [Deck] {
        var out: [Deck] = []
        var next = self.deck(deck.parent)
        while let found = next, out.count < 100 {
            out.append(found)
            next = self.deck(found.parent)
        }
        return out
    }

    /// The classes a deck could move into.
    func destinations(for deck: Deck) -> [Deck] {
        decks.filter { $0.isClass && $0.id != deck.parent && $0.id != deck.id && !classes(of: $0).contains(deck) }
    }

    /// Put a deck into a class, or take it out of its class when given nil.
    func move(_ deck: Deck, to target: Deck?) {
        guard deck.parent != target?.id ?? 0, target.map({ destinations(for: deck).contains($0) }) ?? true else { return }
        if let target { closed.remove(target.id) }
        Task {
            await attempt { try await engine.call("move_deck", ["id": deck.id, "to": target?.id ?? 0]) }
            changed()
        }
    }

    /// Add cards from a file or from desktop Anki, then say what happened.
    func bringIn(_ op: String, _ args: [String: Any]) async {
        await attempt {
            let out = try await engine.call(op, args, as: ImportResult.self)
            notice = out.added == 0 && out.found > 0
                ? "You already have all \(out.found) of these cards."
                : "Added \(out.added) \(out.added == 1 ? "card" : "cards")."
        }
        changed()
    }

    func copyAnki(_ profile: URL) async {
        await bringIn("copy_anki", [
            "profile": profile.path(percentEncoded: false), "folder": folder.path(percentEncoded: false),
        ])
    }

    func importFile(_ result: Result<URL, Error>) async {
        await attempt {
            let url = try result.get()
            let allowed = url.startAccessingSecurityScopedResource()
            defer { if allowed { url.stopAccessingSecurityScopedResource() } }
            guard url.pathExtension.lowercased() == "apkg" else {
                throw EngineError(message: "lueur can import .apkg files. In Anki, export as Anki Deck Package.", kind: "")
            }
            await bringIn("import", ["path": url.path(percentEncoded: false)])
        }
    }

    func backUp() async {
        await attempt {
            try await engine.call("backup", ["folder": folder.appending(path: "backups").path(percentEncoded: false)])
        }
    }

    // MARK: Sync

    /// Accepts "my-mac.local", "192.168.1.5:27701" or a full address.
    static func endpoint(from typed: String) -> String? {
        var s = typed.trimmingCharacters(in: .whitespaces)
        if !s.contains("://") { s = "http://" + s }
        guard var parts = URLComponents(string: s), let host = parts.host, !host.isEmpty else { return nil }
        if parts.port == nil, parts.scheme == "http" { parts.port = 27701 }
        if !parts.path.hasSuffix("/") { parts.path += "/" }
        return parts.string
    }

    /// `sendCards` is for a hub that was just created, which has nothing to keep.
    func connect(address typed: String, username: String, password: String, sendCards: Bool = false) async throws {
        guard let endpoint = Self.endpoint(from: typed) else {
            throw EngineError(message: "That address doesn't look right. Try my-mac.local.", kind: "")
        }
        struct Login: Decodable { let key: String }
        let login = try await engine.call(
            "login", ["username": username, "password": password, "endpoint": endpoint], as: Login.self)
        Keychain.syncKey = login.key
        Profile.defaults.set(endpoint, forKey: "syncAddress")
        Profile.defaults.set(username, forKey: "syncUsername")
        address = endpoint
        self.username = username
        sync = .idle
        Task { await syncNow(sendCards: sendCards) }
    }

    #if os(macOS)
    func startHub(username: String, password: String) async throws {
        let new = !Hub.hasCards(for: username)
        try await Hub.start(username: username, password: password)
        try await connect(address: Hub.address, username: username, password: password, sendCards: new)
    }
    #endif

    func disconnect() {
        Keychain.syncKey = nil
        sync = .off
    }

    private var auth: [String: Any]? {
        guard let key = Keychain.syncKey, !address.isEmpty else { return nil }
        return ["key": key, "endpoint": address]
    }

    func syncNow(sendCards: Bool = false) async {
        guard opened, sync != .syncing, conflict == nil, let auth else { return }
        #if os(iOS)
        // Lets a sync that starts as the app closes run to the end.
        let background = UIApplication.shared.beginBackgroundTask()
        defer { UIApplication.shared.endBackgroundTask(background) }
        #endif
        sync = .syncing
        do {
            let reply = try await askToSync(auth)
            switch sendCards && reply.needs != "nothing" ? "upload" : reply.needs {
            case "download": try await fullSync(reply, upload: false)
            case "upload": try await fullSync(reply, upload: true)
            case "choice":
                conflict = reply
                sync = .idle
                return
            default: break
            }
            try await finishSync()
        } catch {
            fail(error)
        }
    }

    /// The hub serves one device at a time, and turns away a second that arrives
    /// while it is busy. That takes moments, so try again before giving up.
    private func askToSync(_ auth: [String: Any]) async throws -> SyncReply {
        for _ in 0..<4 {
            do {
                return try await engine.call("sync", auth, as: SyncReply.self)
            } catch let error as EngineError where error.kind == "SyncOtherError" {
                // Not the same wait everywhere, or two devices would keep colliding.
                try await Task.sleep(for: .milliseconds(Int.random(in: 500...2500)))
            }
        }
        return try await engine.call("sync", auth, as: SyncReply.self)
    }

    func resolve(_ reply: SyncReply, keepThisDevice: Bool) async {
        conflict = nil
        sync = .syncing
        do {
            try await fullSync(reply, upload: keepThisDevice)
            try await finishSync()
        } catch {
            fail(error)
        }
    }

    private func fullSync(_ reply: SyncReply, upload: Bool) async throws {
        guard var args = auth else { return }
        args["upload"] = upload
        args["media_usn"] = reply.mediaUsn
        try await engine.call("full_sync", args)
    }

    private func finishSync() async throws {
        try await loadDecks()
        struct Media: Decodable { let active: Bool }
        while try await engine.call("media_status", as: Media.self).active {
            try await Task.sleep(for: .milliseconds(500))
        }
        lastSync = .now
        sync = .idle
    }

    private func fail(_ error: Error) {
        if (error as? EngineError)?.kind == "SyncAuthError" {
            disconnect()
            #if os(macOS)
            self.error = "The hub no longer accepts this sign-in. Turn syncing on again in Sync Settings."
            #else
            self.error = "Your Mac no longer accepts this sign-in. Connect again in Sync settings."
            #endif
        } else {
            sync = .failed(error.localizedDescription)
        }
    }
}
