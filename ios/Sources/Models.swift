import Foundation

struct Deck: Decodable, Identifiable, Hashable {
    let id: Int
    let name: String
    let level: Int
    let new: Int
    let learning: Int
    let review: Int
    let total: Int
    /// The full name, such as "MCAT::Biochem".
    let path: String
    /// Cards in the deck itself, not in the decks inside it.
    let own: Int
    /// The class this deck is in, or 0.
    let parent: Int
    /// Holds other decks.
    let isClass: Bool
    /// The deck's own color: a swatch's id, "#rrggbb" or "".
    let color: String
    /// The color to show, which is its class's when it has none of its own.
    let tint: String

    /// The full name as shown to people.
    var place: String { path.replacingOccurrences(of: "::", with: " \u{203A} ") }

    enum CodingKeys: String, CodingKey {
        case id, name, level, new, learning, review, total, path, own, parent, color, tint
        case isClass = "class"
    }
}

struct Counts: Decodable {
    let new: Int
    let learning: Int
    let review: Int
}

struct Card: Decodable {
    let id: Int
    let note: Int
    let ordinal: Int
    let states: [Int]
    let labels: [String]
    let question: String
    let answer: String
    let css: String
    let questionAudio: [String]
    let answerAudio: [String]

    enum CodingKeys: String, CodingKey {
        case id, note, ordinal, states, labels, question, answer, css
        case questionAudio = "question_audio"
        case answerAudio = "answer_audio"
    }
}

struct NextCard: Decodable {
    let counts: Counts
    let card: Card?
}

struct SyncReply: Decodable {
    let needs: String
    let message: String
    let mediaUsn: Int

    enum CodingKeys: String, CodingKey {
        case needs, message
        case mediaUsn = "media_usn"
    }
}

struct CardType: Decodable, Identifiable {
    let id: Int
    let name: String
    let fields: [String]
    let cloze: Bool
    /// "passage" or "choice" for the types with question boxes, "occlusion" for
    /// images with hidden parts, otherwise empty.
    let quiz: String
    /// For "occlusion", which fields hold the hidden parts and the image.
    let places: [Int]?
}

struct Note: Decodable {
    let id: Int
    let notetype: Int
    let names: [String]
    let fields: [String]
    let tags: String
}

struct SavedNote: Decodable { let id: Int; let duplicate: Bool }

struct FoundNote: Decodable, Identifiable {
    let id: Int
    let title: String
    let kind: String
    let deck: Int
}

struct SearchResult: Decodable {
    let total: Int
    let notes: [FoundNote]
}

struct DeckLimits: Decodable {
    let group: String
    let new: Int
    let review: Int
}

struct ImportResult: Decodable { let found: Int; let added: Int }
