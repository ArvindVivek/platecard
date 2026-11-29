import Foundation

/// The fixed allergen table: the only authority on which words name or imply an allergen.
/// The model never edits it and never overrides it.
struct AllergenTable: Sendable {
    struct Hit: Equatable, Sendable {
        let entry: SynonymEntry
    }

    private struct Compiled: Sendable {
        let entry: SynonymEntry
        let folded: String
    }

    let version: Int
    let entries: [SynonymEntry]
    private let compiled: [Compiled]

    init(file: AllergenTableFile) {
        version = file.version
        entries = file.terms
        compiled = file.terms.map { Compiled(entry: $0, folded: Normalizer.fold($0.term)) }
    }

    static func load(from data: Data) throws -> AllergenTable {
        AllergenTable(file: try JSONDecoder().decode(AllergenTableFile.self, from: data))
    }

    static func bundled(_ bundle: Bundle = .main) throws -> AllergenTable {
        guard let url = bundle.url(forResource: "allergens", withExtension: "json") else {
            throw PlatecardError.missingResource("allergens.json")
        }
        return try load(from: Data(contentsOf: url))
    }

    /// Every table term found in `text`. Japanese terms match as substrings; Latin-script terms
    /// match whole words on folded text, so "pan" hits "pan con tomate" but not "panna".
    func scan(_ text: String) -> [Hit] {
        let folded = Normalizer.fold(text)
        let padded = " " + Self.wordSpaced(folded) + " "
        var hits: [Hit] = []
        for c in compiled where !c.folded.isEmpty {
            let found: Bool
            if c.entry.wordBoundary {
                found = padded.contains(" " + Self.wordSpaced(c.folded) + " ")
            } else {
                found = folded.contains(c.folded)
            }
            if found { hits.append(Hit(entry: c.entry)) }
        }
        return hits
    }

    /// Replaces every character that is not a letter or digit with a space, then collapses spaces.
    static func wordSpaced(_ s: String) -> String {
        let mapped = s.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : " " }
        return String(mapped).split(separator: " ").joined(separator: " ")
    }
}

enum PlatecardError: Error, Equatable {
    case missingResource(String)
    case modelUnavailable
    case offline
    case cloudNotConfigured
    case badModelOutput
}
