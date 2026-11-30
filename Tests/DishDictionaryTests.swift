import Foundation
import XCTest
@testable import Platecard

/// Contract B: the shared dish dictionary's key and document shape, and the grounded Explain parsing.
final class DishDictionaryTests: XCTestCase {

    /// Exactly the keys `firestore.rules` accepts (`hasOnly` + `hasAll`), with createdAt added by the store.
    private let ruleKeys: Set<String> = ["name", "lang", "ingredients", "hidden", "sources", "model", "platform", "createdAt"]

    func testDocIDFoldsSpellingsTogether() {
        let id = DishDictionary.docID(name: "Tortilla española", lang: "es")
        XCTAssertEqual(id, DishDictionary.docID(name: "TORTILLA  ESPANOLA", lang: "es"))
        XCTAssertEqual(DishDictionary.docID(name: "エビ", lang: "ja"), DishDictionary.docID(name: "えび", lang: "ja"))
        XCTAssertNotNil(id.range(of: #"^es_[0-9a-f]{64}$"#, options: .regularExpression), id)
        XCTAssertNotEqual(id, DishDictionary.docID(name: "Tortilla española", lang: "ja"))
    }

    func testFieldsMatchTheRulesShape() {
        let e = DishDictionary.Entry(name: "茶碗蒸し", lang: "ja", ingredients: ["Egg", "dashi"], hidden: ["bonito flakes"],
                                     sources: [GroundingSource(title: "Recipe", url: "https://example.com/a")],
                                     model: "gemini-4-hydrogen")
        let f = e.fields
        XCTAssertEqual(Set(f.keys).union(["createdAt"]), ruleKeys)
        XCTAssertNil(f["createdAt"], "the store sets createdAt to the server timestamp")
        XCTAssertEqual(f["platform"] as? String, "ios")
        XCTAssertEqual(f["lang"] as? String, "ja")
        XCTAssertEqual(f["ingredients"] as? [String], ["egg", "dashi"])
        XCTAssertEqual(f["hidden"] as? [String], ["bonito flakes"])
        XCTAssertEqual((f["sources"] as? [[String: String]])?.first, ["title": "Recipe", "url": "https://example.com/a"])
        XCTAssertTrue(e.isWritable)
        XCTAssertEqual(e.id, DishDictionary.docID(name: "茶碗蒸し", lang: "ja"))
    }

    func testNoProfileOrVerdictCanBeStored() {
        let e = DishDictionary.Entry(name: "Flan", lang: "es", ingredients: ["egg"], hidden: [], sources: [], model: "m")
        for banned in ["profile", "allergens", "verdict", "uid", "severe"] {
            XCTAssertNil(e.fields[banned], banned)
        }
    }

    func testLimitsAreEnforced() {
        let many = (0..<40).map { "ingredient \($0)" }
        let long = String(repeating: "x", count: 300)
        let sources = (0..<8).map { GroundingSource(title: long, url: "https://example.com/\($0)") }
            + [GroundingSource(title: "bad", url: "ftp://example.com"),
               GroundingSource(title: "too long", url: "https://example.com/" + String(repeating: "y", count: 600))]
        let e = DishDictionary.Entry(name: long, lang: "es", ingredients: many + [long, "  ", "Ingredient 0"],
                                     hidden: many, sources: sources.reversed(), model: long)
        XCTAssertEqual(e.ingredients.count, DishDictionary.Limit.ingredients)
        XCTAssertEqual(e.hidden.count, DishDictionary.Limit.hidden)
        XCTAssertEqual(e.sources.count, DishDictionary.Limit.sources)
        XCTAssertTrue(e.sources.allSatisfy { $0.url.hasPrefix("https://") && $0.url.count <= 500 && $0.title.count <= 200 })
        XCTAssertEqual(e.name.count, DishDictionary.Limit.name)
        XCTAssertEqual(e.model.count, DishDictionary.Limit.model)
        XCTAssertTrue(e.ingredients.allSatisfy { $0.count <= DishDictionary.Limit.word && !$0.isEmpty })
    }

    func testOnlyPackLanguagesWithIngredientsAreWritable() {
        XCTAssertFalse(DishDictionary.Entry(name: "Pho", lang: "vi", ingredients: ["beef"], hidden: [], sources: [], model: "m").isWritable)
        XCTAssertFalse(DishDictionary.Entry(name: "Flan", lang: "es", ingredients: [], hidden: [], sources: [], model: "m").isWritable)
    }

    func testReadingAWebDocumentRoundTrips() throws {
        let doc: [String: Any] = ["name": "Flan de huevo", "lang": "es", "ingredients": ["egg", "milk"], "hidden": ["caramel"],
                                  "sources": [["title": "Flan", "url": "https://example.com/flan"]],
                                  "model": "gemini-4-hydrogen", "platform": "web", "createdAt": Date()]
        let e = try XCTUnwrap(DishDictionary.Entry(fields: doc, name: "Flan de huevo", lang: "es"))
        XCTAssertEqual(e.platform, "web")
        XCTAssertEqual(e.ingredients, ["egg", "milk"])
        XCTAssertEqual(e.sources, [GroundingSource(title: "Flan", url: "https://example.com/flan")])
        XCTAssertNil(DishDictionary.Entry(fields: ["name": "x"], name: "x", lang: "es"), "no ingredients means a bad doc")
    }

    /// A saved recipe goes through the same upgrade-only merge as a cloud one: it can raise caution
    /// to ASK, never to AVOID, and never lowers a verdict.
    func testDictionaryHitCanOnlyRaiseCaution() {
        let e = TestData.esEngine
        let p = AllergyProfile(allergens: [.egg], severe: false)
        let unknown = e.evaluate(line: "Plato del chef", profile: p)
        let raised = e.mergeRecipe(unknown, ingredients: ["egg", "milk"], profile: p)
        XCTAssertEqual(raised.verdict, .ask)
        let avoid = e.evaluate(line: "Flan de huevo", profile: p)
        XCTAssertEqual(avoid.verdict, .avoid)
        XCTAssertEqual(e.mergeRecipe(avoid, ingredients: [], profile: p).verdict, .avoid)
    }

    // MARK: Grounded Explain parsing

    func testParseToleratesFencesAndText() {
        let r = GroundedExplain.parse("```json\n{\"englishName\":\"Egg custard\",\"ingredients\":[\"egg\"],\"hidden\":[\"dashi\"]}\n```")
        XCTAssertEqual(r, GroundedExplain.Recipe(englishName: "Egg custard", ingredients: ["egg"], hidden: ["dashi"]))
        XCTAssertNil(GroundedExplain.parse("no json here"))
        XCTAssertNil(GroundedExplain.parse("{\"englishName\": 3}"))
    }

    func testErrorClassifiers() {
        struct E: Error, CustomStringConvertible { let description: String }
        XCTAssertTrue(GroundedExplain.isThinkingLevelError(E(description: "Thinking level MINIMAL is not supported for this model.")))
        XCTAssertFalse(GroundedExplain.isThinkingLevelError(E(description: "RESOURCE_EXHAUSTED")))
        XCTAssertTrue(GroundedExplain.isQuotaError(E(description: "code 429 RESOURCE_EXHAUSTED")))
        XCTAssertFalse(GroundedExplain.isQuotaError(E(description: "INVALID_ARGUMENT")))
    }
}
