import Foundation
import SystemConfiguration

/// The sync hub: a small server that keeps running after lueur closes, so the
/// iPhone and iPad can sync whenever this Mac is awake.
enum Hub {
    static let port = Profile.hubPort
    static let address = "127.0.0.1:\(port)"
    // lueur was first called Engram. These names are where the hub and its cards
    // already are, so they stay.
    private static let label = "io.github.caterer-z-t.engram.hub" + Profile.suffix
    private static let folder = URL.applicationSupportDirectory.appending(path: "Engram Hub" + Profile.suffix)
    private static let program = folder.appending(path: "engram-hub")
    private static let agent = URL.libraryDirectory.appending(path: "LaunchAgents/\(label).plist")
    private static let bundled = Bundle.main.bundleURL.appending(path: "Contents/MacOS/lueur-hub")

    /// What to type on the iPhone and iPad.
    static var publicAddress: String {
        let name = SCDynamicStoreCopyLocalHostName(nil) as String? ?? "this-mac"
        let host = "\(name).local"
        return port == 27701 ? host : "\(host):\(port)"
    }

    static func hasCards(for user: String) -> Bool {
        FileManager.default.fileExists(atPath: folder.appending(path: "data/\(user)/collection.anki2").path)
    }

    /// Start the hub now and at every login.
    static func start(username: String, password: String) async throws {
        guard username.wholeMatch(of: /[A-Za-z0-9_-]+/) != nil else {
            throw EngineError(message: "Use only letters, numbers, - and _ in the username.", kind: "")
        }
        let files = FileManager.default
        try files.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try files.createDirectory(at: agent.deletingLastPathComponent(), withIntermediateDirectories: true)
        try await unload()
        try installProgram()
        // Passed on standard input, so it never shows up in the process list.
        let hash = try await run(program.path, ["hash-password"], input: password)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let log = folder.appending(path: "hub.log").path
        let plist: [String: Any] = [
            "Label": label,
            "ProgramArguments": [program.path, "serve"],
            "EnvironmentVariables": [
                "SYNC_USER1": "\(username):\(hash)", "PASSWORDS_HASHED": "1",
                "SYNC_BASE": folder.appending(path: "data").path, "SYNC_PORT": "\(port)",
            ],
            "RunAtLoad": true, "KeepAlive": true,
            "StandardOutPath": log, "StandardErrorPath": log,
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try? files.removeItem(at: agent)
        guard files.createFile(atPath: agent.path, contents: data, attributes: [.posixPermissions: 0o600]) else {
            throw EngineError(message: "Couldn't save the hub's settings.", kind: "")
        }
        try await load()
    }

    /// Stop the hub. The cards it holds stay in its folder.
    static func stop() async throws {
        try await unload()
        try? FileManager.default.removeItem(at: agent)
    }

    /// After lueur is updated, move the running hub to the new version too.
    static func update() async throws {
        let files = FileManager.default
        guard files.fileExists(atPath: agent.path),
              !files.contentsEqual(atPath: program.path, andPath: bundled.path) else { return }
        try await unload()
        try installProgram()
        try await load()
    }

    private static func installProgram() throws {
        try? FileManager.default.removeItem(at: program)
        try FileManager.default.copyItem(at: bundled, to: program)
        // In a downloaded lueur, files are marked as downloaded. You have allowed
        // lueur by the time it runs, but macOS would stop this copy of its hub.
        removexattr(program.path, "com.apple.quarantine", 0)
    }

    private static func load() async throws {
        // launchd can need a moment to let go of the previous one.
        for attempt in 1... {
            do {
                try await run("/bin/launchctl", ["bootstrap", "gui/\(getuid())", agent.path])
                break
            } catch where attempt < 5 {
                try await Task.sleep(for: .milliseconds(500))
            }
        }
        for _ in 0..<40 {
            if let (_, reply) = try? await URLSession.shared.data(from: URL(string: "http://\(address)/health")!),
               (reply as? HTTPURLResponse)?.statusCode == 200 { return }
            try await Task.sleep(for: .milliseconds(250))
        }
        throw EngineError(message: "The hub didn't start. Its log is at \(folder.path)/hub.log.", kind: "")
    }

    private static func unload() async throws {
        _ = try? await run("/bin/launchctl", ["bootout", "gui/\(getuid())/\(label)"])
    }

    @discardableResult
    private static func run(_ program: String, _ args: [String], input: String = "") async throws -> String {
        try await Task.detached {
            let process = Process()
            process.executableURL = URL(filePath: program)
            process.arguments = args
            let (stdin, stdout) = (Pipe(), Pipe())
            process.standardInput = stdin
            process.standardOutput = stdout
            process.standardError = FileHandle.nullDevice
            try process.run()
            try stdin.fileHandleForWriting.write(contentsOf: Data(input.utf8))
            try stdin.fileHandleForWriting.close()
            let out = try stdout.fileHandleForReading.readToEnd() ?? Data()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else {
                throw EngineError(message: "\(URL(filePath: program).lastPathComponent) failed.", kind: "")
            }
            return String(decoding: out, as: UTF8.self)
        }.value
    }
}

/// Desktop Anki's profiles on this Mac.
enum AnkiProfiles {
    static func all() -> [URL] {
        let root = URL.applicationSupportDirectory.appending(path: "Anki2")
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return folders
            .filter { FileManager.default.fileExists(atPath: $0.appending(path: "collection.anki2").path) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
}
