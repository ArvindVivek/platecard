import CryptoKit
import Foundation

/// One web source returned by Google Search grounding, shown under a typical recipe.
struct GroundingSource: Codable, Equatable, Hashable, Sendable {
    let title: String
    let url: String
}

/// The shared dish dictionary (contract B, docs/14-contracts.md): what a dish usually contains,
/// written after a successful cloud Explain and read before the next one, on iOS and on the web.
/// It stores words about dishes only, never a profile, an allergen choice or a verdict.
/// This file is the pure part (key, shape, limits); `DishDictionaryStore` talks to Firestore.
enum DishDictionary {
    static let collection = "dishes"
    /// Packs that can write: the rules only accept these `lang` values.
    static let languages: Set<String> = ["ja", "es"]

    /// Same caps as the web client (`web/src/ai/dictionary.ts` LIMITS) and `firestore.rules`,
    /// so a document either side writes passes the rules and reads the same on the other side.
    enum Limit {
        static let ingredients = 20
        static let hidden = 10
        static let sources = 5
        static let word = 60
        static let name = 200
        static let title = 200
        static let url = 500
        static let model = 100
    }

    /// `${lang}_${sha256hex(utf8(fold(name)))}`: two spellings that fold the same share one doc.
    static func docID(name: String, lang: String) -> String {
        let digest = SHA256.hash(data: Data(Normalizer.fold(name).utf8))
        return "\(lang)_" + digest.map { String(format: "%02x", $0) }.joined()
    }

    struct Entry: Equatable, Sendable {
        let name: String
        let lang: String
        let ingredients: [String]
        let hidden: [String]
        let sources: [GroundingSource]
        let model: String
        let platform: String

        var id: String { DishDictionary.docID(name: name, lang: lang) }

        /// Builds a clean entry from a cloud recipe, cut to the rule limits. Platform is always iOS here.
        init(name: String, lang: String, ingredients: [String], hidden: [String],
             sources: [GroundingSource], model: String, platform: String = "ios") {
            self.name = String(name.prefix(Limit.name))
            self.lang = lang
            self.ingredients = Entry.words(ingredients, max: Limit.ingredients)
            self.hidden = Entry.words(hidden, max: Limit.hidden)
            let usable = sources.filter { s in Entry.isWebURL(s.url) && s.url.count <= Limit.url }
            self.sources = usable.prefix(Limit.sources).map { s in
                GroundingSource(title: String(s.title.prefix(Limit.title)), url: s.url)
            }
            self.model = String(model.prefix(Limit.model))
            self.platform = platform
        }

        /// Reads a stored document. Returns nil for anything malformed so a bad doc is ignored.
        init?(fields d: [String: Any], name fallbackName: String, lang: String) {
            guard let ingredients = d["ingredients"] as? [String] else { return nil }
            let hidden = d["hidden"] as? [String] ?? []
            let sources = (d["sources"] as? [[String: Any]] ?? []).compactMap { s -> GroundingSource? in
                guard let t = s["title"] as? String, let u = s["url"] as? String else { return nil }
                return GroundingSource(title: t, url: u)
            }
            self.init(name: d["name"] as? String ?? fallbackName, lang: lang, ingredients: ingredients,
                      hidden: hidden, sources: sources, model: d["model"] as? String ?? "",
                      platform: d["platform"] as? String == "web" ? "web" : "ios")
        }

        /// Every field except `createdAt`, which the store sets to the server timestamp.
        var fields: [String: Any] {
            [
                "name": name, "lang": lang, "ingredients": ingredients, "hidden": hidden,
                "sources": sources.map { ["title": $0.title, "url": $0.url] },
                "model": model, "platform": platform,
            ]
        }

        /// Whether this entry is worth saving and allowed by the rules.
        var isWritable: Bool {
            DishDictionary.languages.contains(lang) && !name.isEmpty && !ingredients.isEmpty
        }

        private static func words(_ xs: [String], max: Int) -> [String] {
            var seen = Set<String>()
            return Array(xs.map { String($0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().prefix(Limit.word)) }
                .filter { !$0.isEmpty && seen.insert($0).inserted }
                .prefix(max))
        }

        private static func isWebURL(_ s: String) -> Bool {
            s.range(of: #"^https?://.+"#, options: .regularExpression) != nil
        }
    }
}
