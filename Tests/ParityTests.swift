import CryptoKit
import Foundation
import XCTest
@testable import Platecard

/// Runs the shared cross-platform fixtures (fixtures/parity/*.json) against the Swift engine.
/// The web suite (web/tests/engine/parity.test.ts) runs the same files, so a pass on both sides
/// means an iPhone and a browser give the same answer for the same menu line.
final class ParityTests: XCTestCase {

    // MARK: Fixture shapes

    struct Profile: Decodable { let allergens: [String]; let severe: Bool }
    struct ReasonJSON: Decodable, Equatable, CustomStringConvertible {
        let allergen: String?; let source: String; let evidence: String
        var description: String { "\(allergen ?? "-")/\(source): \(evidence)" }
    }
    struct Case: Decodable {
        let line: String; let pack: String; let profile: Profile
        let expectedVerdict: String; let expectedReasons: [ReasonJSON]
        let expectedDishId: String?; let expectedGloss: String?
    }
    struct Merge: Decodable {
        let line: String; let pack: String; let profile: Profile
        let recipe: [String]?; let fromWikipedia: Bool?; let candidates: [String]?; let dishId: String?; let englishName: String?
        let expectedVerdict: String; let expectedReasons: [ReasonJSON]
        let expectedDishId: String?; let expectedGloss: String?; let expectedGlossIsSuggested: Bool
    }
    struct FoldCase: Decodable { let input: String; let folded: String; let isCJK: Bool }
    struct DishKey: Decodable { let name: String; let lang: String; let id: String }
    struct ParserCase: Decodable { let raw: [String]; let headings: String?; let expected: [String] }
    struct CandidateJSON: Decodable { let id: String; let distance: Double }
    struct CandidateCase: Decodable { let line: String; let pack: String; let expected: [CandidateJSON]; let match: String? }

    struct CasesFile: Decodable { let count: Int; let cases: [Case] }
    struct MergesFile: Decodable { let count: Int; let merges: [Merge] }
    struct FoldFile: Decodable { let count: Int; let fold: [FoldCase] }
    struct KeysFile: Decodable { let count: Int; let keys: [DishKey] }
    struct ParserFile: Decodable { let count: Int; let parser: [ParserCase] }
    struct CandidatesFile: Decodable { let count: Int; let candidates: [CandidateCase] }

    private func load<T: Decodable>(_ name: String, as: T.Type) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(contentsOf: TestData.fixtureURL("parity/\(name)")))
    }

    private func engine(_ pack: String) -> VerdictEngine { pack == "ja" ? TestData.jaEngine : TestData.esEngine }

    private func profile(_ p: Profile) -> AllergyProfile {
        AllergyProfile(allergens: Set(p.allergens.compactMap(AllergenID.init(rawValue:))), severe: p.severe)
    }

    private func name(_ v: Verdict) -> String {
        switch v { case .avoid: "avoid"; case .ask: "ask"; case .noneListed: "noneListed" }
    }

    private func json(_ rs: [Reason]) -> [ReasonJSON] {
        rs.map { ReasonJSON(allergen: $0.allergen?.rawValue, source: $0.source.rawValue, evidence: $0.evidence) }
    }

    // MARK: Tests

    func testVerdictCases() throws {
        let file = try load("cases.json", as: CasesFile.self)
        XCTAssertEqual(file.cases.count, file.count)
        XCTAssertGreaterThan(file.count, 0)
        for c in file.cases {
            XCTAssertEqual(c.profile.allergens.count, profile(c.profile).allergens.count, "unknown allergen id in \(c.line)")
            let r = engine(c.pack).evaluate(line: c.line, profile: profile(c.profile))
            XCTAssertEqual(name(r.verdict), c.expectedVerdict, c.line)
            XCTAssertEqual(json(r.reasons), c.expectedReasons, c.line)
            XCTAssertEqual(r.dish?.id, c.expectedDishId, c.line)
            XCTAssertEqual(r.gloss, c.expectedGloss, c.line)
        }
    }

    func testMergeCases() throws {
        let file = try load("merges.json", as: MergesFile.self)
        XCTAssertEqual(file.merges.count, file.count)
        for c in file.merges {
            let e = engine(c.pack)
            let p = profile(c.profile)
            let rules = e.evaluate(line: c.line, profile: p)
            let m: LineResult
            if let recipe = c.recipe {
                m = e.mergeRecipe(rules, ingredients: recipe, profile: p, fromWikipedia: c.fromWikipedia ?? false)
            } else {
                let dishId = try XCTUnwrap(c.dishId, c.line)
                let candidates = c.candidates ?? e.matcher.candidates(for: c.line).map(\.dish.id)
                m = e.merge(rules, model: ModelLineMatch(dishId: dishId, englishName: c.englishName ?? ""),
                            candidates: candidates, route: .onDevice, profile: p)
            }
            XCTAssertEqual(name(m.verdict), c.expectedVerdict, c.line)
            XCTAssertEqual(json(m.reasons), c.expectedReasons, c.line)
            XCTAssertEqual(m.dish?.id, c.expectedDishId, c.line)
            XCTAssertEqual(m.gloss, c.expectedGloss, c.line)
            XCTAssertEqual(m.glossIsSuggested, c.expectedGlossIsSuggested, c.line)
        }
    }

    func testFoldIsByteIdentical() throws {
        let file = try load("fold.json", as: FoldFile.self)
        XCTAssertEqual(file.fold.count, file.count)
        for c in file.fold {
            XCTAssertEqual(Array(Normalizer.fold(c.input).utf8), Array(c.folded.utf8), c.input)
            XCTAssertEqual(Normalizer.isCJK(c.input), c.isCJK, c.input)
        }
    }

    func testDishKeysMatchContractB() throws {
        let file = try load("dish-keys.json", as: KeysFile.self)
        XCTAssertEqual(file.keys.count, file.count)
        for k in file.keys {
            XCTAssertEqual(DishDictionary.docID(name: k.name, lang: k.lang), k.id, k.name)
        }
    }

    func testParserCases() throws {
        let file = try load("parser.json", as: ParserFile.self)
        XCTAssertEqual(file.parser.count, file.count)
        let all = TestData.ja.headings + TestData.es.headings
        for c in file.parser {
            XCTAssertEqual(MenuLineParser.dishLines(from: c.raw, headings: c.headings == "all" ? all : []), c.expected)
        }
    }

    func testCandidateOrderAndDistances() throws {
        let file = try load("candidates.json", as: CandidatesFile.self)
        XCTAssertEqual(file.candidates.count, file.count)
        for c in file.candidates {
            let e = engine(c.pack)
            let got = e.matcher.candidates(for: c.line)
            XCTAssertEqual(got.map(\.dish.id), c.expected.map(\.id), c.line)
            for (g, x) in zip(got, c.expected) {
                XCTAssertEqual(g.distance, x.distance, accuracy: 1e-9, "\(c.line) \(x.id)")
            }
            XCTAssertEqual(e.matcher.match(c.line)?.dish.id, c.match, c.line)
        }
    }
}
