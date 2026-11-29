import Foundation
import XCTest
@testable import Platecard

/// Shared loaders. Tests run hosted in the app, so `Bundle.main` holds the real bundled table and packs.
enum TestData {
    static let table: AllergenTable = try! AllergenTable.bundled()
    static let store = PackStore()
    static let ja: DestinationPack = try! store.loadBundled("ja")
    static let es: DestinationPack = try! store.loadBundled("es")
    static let jaEngine = VerdictEngine(table: table, pack: ja)
    static let esEngine = VerdictEngine(table: table, pack: es)

    /// The probe test profile from the spec: fish, shellfish, egg.
    static let probeProfile = AllergyProfile(allergens: [.fish, .crustacean, .egg], severe: false)

    private final class Marker {}
    static let testBundle = Bundle(for: Marker.self)

    static func fixtureURL(_ path: String) -> URL {
        testBundle.bundleURL.appendingPathComponent("fixtures").appendingPathComponent(path)
    }

    static func fixtureText(_ path: String) throws -> String {
        try String(contentsOf: fixtureURL(path), encoding: .utf8)
    }

    struct RecordedItem: Decodable { let line: String; let englishName: String; let listedIngredients: [String] }
    struct RecordedRun: Decodable { let source: String; let items: [RecordedItem] }

    static func recorded(_ name: String) throws -> RecordedRun {
        try JSONDecoder().decode(RecordedRun.self, from: Data(contentsOf: fixtureURL("model-outputs/\(name)")))
    }

    struct RecordedMatch: Decodable { let line: String; let dishId: String; let englishName: String }
    struct RecordedMatchRun: Decodable { let source: String; let items: [RecordedMatch] }

    static func recordedMatches(_ name: String) throws -> RecordedMatchRun {
        try JSONDecoder().decode(RecordedMatchRun.self, from: Data(contentsOf: fixtureURL("model-outputs/\(name)")))
    }

    /// Japanese lines go to the Japan pack and Latin lines to the Spain pack, as a traveler would switch.
    static func engine(for line: String) -> VerdictEngine {
        Normalizer.isCJK(line) ? jaEngine : esEngine
    }
}
