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

    /// The only source links accepted on write, on read and for display: Wikipedia pages, the
    /// pages the `url_context` Explain reads. Same regex as the web client and `firestore.rules`.
    static let sourcePattern = #"^https://[a-z]{2,3}\.wikipedia\.org/."#

    static func isAllowedSource(_ url: String) -> Bool {
        url.count <= Limit.url && url.range(of: sourcePattern, options: .regularExpression) != nil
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
        /// The anonymous account that created a stored doc; nil on an entry built here to save.
        let uid: String?
        /// Set by `DishDictionaryStore.lookup` when `uid` is the signed-in account: this device
        /// (or an earlier run of it) wrote the doc, so it is not another traveler's note.
        var isOwn = false

        var id: String { DishDictionary.docID(name: name, lang: lang) }

        /// Builds a clean entry from a cloud recipe, cut to the rule limits. Platform is always iOS here.
        init(name: String, lang: String, ingredients: [String], hidden: [String],
             sources: [GroundingSource], model: String, platform: String = "ios", uid: String? = nil) {
            self.name = String(name.prefix(Limit.name))
            self.lang = lang
            self.ingredients = Entry.words(ingredients, max: Limit.ingredients)
            self.hidden = Entry.words(hidden, max: Limit.hidden)
            let usable = sources.filter { s in DishDictionary.isAllowedSource(s.url) }
            self.sources = usable.prefix(Limit.sources).map { s in
                GroundingSource(title: String(s.title.prefix(Limit.title)), url: s.url)
            }
            self.model = String(model.prefix(Limit.model))
            self.platform = platform
            self.uid = uid
        }

        /// Reads a stored document, which anyone signed in anonymously could have written, so it is
        /// validated element by element: a wrong type anywhere, a different `lang`, an unknown
        /// platform or no ingredients make the whole doc a miss. The caps and the source allowlist
        /// are reapplied by the sanitizing init (off-list links are dropped, not shown).
        init?(fields d: [String: Any], name fallbackName: String, lang: String) {
            func strings(_ v: Any?) -> [String]? {
                guard let xs = v as? [Any] else { return v == nil ? [] : nil }
                let out = xs.compactMap { $0 as? String }
                return out.count == xs.count ? out : nil
            }
            guard let ingredients = strings(d["ingredients"]), !ingredients.isEmpty,
                  let hidden = strings(d["hidden"]),
                  let rawSources = d["sources"] == nil ? [] : d["sources"] as? [Any],
                  d["lang"] as? String == lang,
                  let platform = d["platform"] as? String, ["web", "ios"].contains(platform),
                  let name = d["name"] as? String ?? (d["name"] == nil ? fallbackName : nil),
                  let model = d["model"] as? String ?? (d["model"] == nil ? "" : nil) else { return nil }
            var sources: [GroundingSource] = []
            for s in rawSources {
                guard let s = s as? [String: Any], let t = s["title"] as? String, let u = s["url"] as? String
                else { return nil }
                sources.append(GroundingSource(title: t, url: u))
            }
            self.init(name: name, lang: lang, ingredients: ingredients, hidden: hidden, sources: sources,
                      model: model, platform: platform, uid: d["uid"] as? String)
            if self.ingredients.isEmpty { return nil }
        }

        /// Every field except `createdAt` (the server timestamp) and `uid` (the anonymous user id),
        /// which the store adds on create.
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
    }
}

/// What `HybridRouter` needs from the shared dictionary, so it stays free of Firebase and tests
/// can swap in a fake. `DishDictionaryStore` is the Firestore implementation.
@MainActor
protocol DishDictionaryService: AnyObject {
    func lookup(name: String, lang: String) async -> DishDictionary.Entry?
    func save(_ entry: DishDictionary.Entry) async
}
