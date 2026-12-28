import Foundation

struct EngineError: LocalizedError {
    let message: String
    let kind: String
    var errorDescription: String? { message }
}

private struct Reply<T: Decodable>: Decodable { let ok: T }

/// Calls Anki's engine off the main thread, one operation at a time.
final class Engine: @unchecked Sendable {
    private let handle: OpaquePointer
    private let queue = DispatchQueue(label: "lueur.engine", qos: .userInitiated)

    init() {
        handle = lueur_new(Locale.preferredLanguages.first ?? "en") ?? lueur_new("en")
    }

    deinit { lueur_free(handle) }

    @discardableResult
    func call(_ op: String, _ args: [String: Any] = [:]) async throws -> Data {
        let json = String(decoding: try JSONSerialization.data(withJSONObject: args), as: UTF8.self)
        return try await withCheckedThrowingContinuation { done in
            queue.async {
                done.resume(with: Result { try self.run(op, json) })
            }
        }
    }

    func call<T: Decodable>(_ op: String, _ args: [String: Any] = [:], as type: T.Type) async throws -> T {
        try JSONDecoder().decode(Reply<T>.self, from: try await call(op, args)).ok
    }

    private func run(_ op: String, _ json: String) throws -> Data {
        struct Failure: Decodable { let error: String?; let kind: String? }
        guard let raw = lueur_call(handle, op, json) else {
            throw EngineError(message: "The card engine returned nothing.", kind: "Empty")
        }
        defer { lueur_string_free(raw) }
        let data = Data(String(cString: raw).utf8)
        let failure = try JSONDecoder().decode(Failure.self, from: data)
        if let message = failure.error {
            throw EngineError(message: message, kind: failure.kind ?? "")
        }
        return data
    }
}
