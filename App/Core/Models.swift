// Frozen data contracts for Platecard (spec section 4).
// Pure Swift, no Firebase and no FoundationModels, so every rule here is unit-tested offline.
import Foundation

/// FDA top 9 plus EU 14. `wheat` is a subset of `gluten`: a wheat hit also matters to a gluten profile.
enum AllergenID: String, Codable, CaseIterable, Sendable, Identifiable, Comparable {
    case gluten, wheat, crustacean, mollusc, egg, fish, peanut,
         soy, milk, treeNut, celery, mustard, sesame, sulfite, lupin

    var id: String { rawValue }

    static func < (a: AllergenID, b: AllergenID) -> Bool {
        allCases.firstIndex(of: a)! < allCases.firstIndex(of: b)!
    }

    /// True when a hit on `self` matters to someone avoiding `profileAllergen`.
    func matters(to profileAllergen: AllergenID) -> Bool {
        self == profileAllergen || (self == .wheat && profileAllergen == .gluten)
    }
}

struct AllergyProfile: Codable, Equatable, Sendable {
    var allergens: Set<AllergenID>
    /// "Severe (airborne or trace)": lines with no listed allergens are raised to ASK about cross-contact.
    var severe: Bool

    static let empty = AllergyProfile(allergens: [], severe: false)

    /// Does a hit on `allergen` matter to this profile?
    func cares(about allergen: AllergenID) -> Bool {
        allergens.contains { allergen.matters(to: $0) }
    }
}

/// `direct` means the word names the allergen (AVOID); `implies` means the dish usually contains it (ASK).
enum Strength: String, Codable, Sendable { case direct, implies }

struct SynonymEntry: Codable, Equatable, Sendable {
    let term: String
    let lang: String            // "ja", "es", "en"
    let allergens: [AllergenID]
    let strength: Strength
    let wordBoundary: Bool      // false for Japanese (substring match), true for Latin-script languages
    let en: String              // English meaning shown in the reason, e.g. "shrimp"
}

struct AllergenTableFile: Codable, Sendable {
    let version: Int
    let terms: [SynonymEntry]
}

struct PackDish: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let names: [String]         // local spellings: kanji, kana, accented and unaccented forms
    let romaji: String?
    let en: String
    let contains: [AllergenID]
    let often: [AllergenID]
    let noteEn: String          // explains every `often` allergen in plain English
}

struct StaffPhrases: Codable, Equatable, Sendable {
    let contains: String        // "{allergen}" placeholder
    let sharedOil: String
    let without: String
    let yes: String
    let no: String
    let unsure: String
    let allergenNames: [String: String]   // AllergenID.rawValue -> local word

    func allergenName(_ a: AllergenID) -> String { allergenNames[a.rawValue] ?? a.englishName }
    func fill(_ template: String, _ a: AllergenID) -> String {
        template.replacingOccurrences(of: "{allergen}", with: allergenName(a))
    }
}

struct DestinationPack: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let lang: String
    let version: Int
    let updated: String
    let country: String         // "Japan", "Spain"
    let headings: [String]      // menu headings to skip, e.g. "お品書き", "MENU DEL DÍA"
    let dishes: [PackDish]
    let phrases: StaffPhrases
}

/// Never a "safe" verdict. The best a dish can get is `noneListed`, shown as "No listed allergens — still ask".
enum Verdict: Int, Comparable, Codable, Sendable, CaseIterable {
    case noneListed = 0, ask = 1, avoid = 2
    static func < (a: Verdict, b: Verdict) -> Bool { a.rawValue < b.rawValue }
}

struct Reason: Codable, Equatable, Hashable, Sendable {
    let allergen: AllergenID?
    let source: Source
    let evidence: String
    enum Source: String, Codable, Sendable {
        // modelContains / modelMatch: a dish the model picked from the candidates (contains / often).
        case menuText, packContains, packOften, impliedTerm, unknownDish, modelContains, modelMatch, cloudRecipe, crossContact
    }
}

enum Route: String, Codable, Sendable { case rules, onDevice, cloud }

struct LineResult: Identifiable, Equatable, Sendable {
    let id: UUID
    let raw: String
    var gloss: String?
    var glossIsSuggested: Bool
    var dish: PackDish?
    var verdict: Verdict
    var reasons: [Reason]
    var route: Route

    /// The reasons with one entry per sentence, in order. Several allergens of one kind share one
    /// sentence ("Usually made with egg and wheat."), so a list of reasons shows this, not `reasons`.
    var distinctReasons: [Reason] {
        var seen = Set<String>()
        return reasons.filter { seen.insert($0.evidence).inserted }
    }
}

struct InferenceEvent: Codable, Identifiable, Equatable, Sendable {
    var id: UUID = UUID()
    let task: String
    let route: Route
    let model: String
    let ms: Int
    let payload: String?        // exact text sent to the cloud; nil for on-device calls
    let at: Date
}

/// What the model returns for one menu line (mirrors the @Generable type in AI/).
struct ModelLineMatch: Equatable, Sendable {
    let dishId: String          // a candidate id, or "unknown"
    let englishName: String
}

extension AllergenID {
    var englishName: String {
        switch self {
        case .gluten: "Gluten"
        case .wheat: "Wheat"
        case .crustacean: "Shellfish (shrimp, crab)"
        case .mollusc: "Mollusks (squid, octopus, clams)"
        case .egg: "Egg"
        case .fish: "Fish"
        case .peanut: "Peanut"
        case .soy: "Soy"
        case .milk: "Milk"
        case .treeNut: "Tree nuts"
        case .celery: "Celery"
        case .mustard: "Mustard"
        case .sesame: "Sesame"
        case .sulfite: "Sulfites"
        case .lupin: "Lupin"
        }
    }

    /// Short name for chips and reasons.
    var shortName: String {
        switch self {
        case .crustacean: "shellfish"
        case .mollusc: "mollusks"
        case .treeNut: "tree nuts"
        case .sulfite: "sulfites"
        default: rawValue.lowercased()
        }
    }

    /// SF Symbol for the onboarding grid, only where the picture is the food itself.
    /// SF Symbols has no egg, shrimp, nut, milk, grain, or bean, and a stand-in (a tortoise for
    /// shellfish) misleads, so every other allergen gets a text-only tile.
    var symbol: String? {
        switch self {
        case .fish: "fish"
        case .sulfite: "wineglass"  // sulfites are best known from wine labels
        default: nil
        }
    }
}
