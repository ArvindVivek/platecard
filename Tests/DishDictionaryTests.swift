import FirebaseAILogic
import Foundation
import XCTest
@testable import Platecard

/// Contract B: the shared dish dictionary's key and document shape, and the grounded Explain parsing.
final class DishDictionaryTests: XCTestCase {

    /// Exactly the keys `firestore.rules` accepts (`hasOnly` + `hasAll`), with createdAt added by the store.
    private let ruleKeys: Set<String> = ["name", "lang", "ingredients", "hidden", "sources", "model", "platform", "createdAt", "uid"]

    func testDocIDFoldsSpellingsTogether() {
        let id = DishDictionary.docID(name: "Tortilla española", lang: "es")
        XCTAssertEqual(id, DishDictionary.docID(name: "TORTILLA  ESPANOLA", lang: "es"))
        XCTAssertEqual(DishDictionary.docID(name: "エビ", lang: "ja"), DishDictionary.docID(name: "えび", lang: "ja"))
        XCTAssertNotNil(id.range(of: #"^es_[0-9a-f]{64}$"#, options: .regularExpression), id)
        XCTAssertNotEqual(id, DishDictionary.docID(name: "Tortilla española", lang: "ja"))
    }

    func testFieldsMatchTheRulesShape() {
        let e = DishDictionary.Entry(name: "茶碗蒸し", lang: "ja", ingredients: ["Egg", "dashi"], hidden: ["bonito flakes"],
                                     sources: [GroundingSource(title: "Recipe", url: "https://ja.wikipedia.org/wiki/a")],
                                     model: "gemini-4-hydrogen")
        let f = e.fields
        XCTAssertEqual(Set(f.keys).union(["createdAt", "uid"]), ruleKeys)
        XCTAssertNil(f["createdAt"], "the store sets createdAt to the server timestamp")
        XCTAssertNil(f["uid"], "the store sets uid to the signed-in anonymous user")
        XCTAssertEqual(f["platform"] as? String, "ios")
        XCTAssertEqual(f["lang"] as? String, "ja")
        XCTAssertEqual(f["ingredients"] as? [String], ["egg", "dashi"])
        XCTAssertEqual(f["hidden"] as? [String], ["bonito flakes"])
        XCTAssertEqual((f["sources"] as? [[String: String]])?.first, ["title": "Recipe", "url": "https://ja.wikipedia.org/wiki/a"])
        XCTAssertTrue(e.isWritable)
        XCTAssertEqual(e.id, DishDictionary.docID(name: "茶碗蒸し", lang: "ja"))
    }

    func testNoProfileOrVerdictCanBeStored() {
        let e = DishDictionary.Entry(name: "Flan", lang: "es", ingredients: ["egg"], hidden: [], sources: [], model: "m")
        for banned in ["profile", "allergens", "verdict", "severe"] {
            XCTAssertNil(e.fields[banned], banned)
        }
    }

    func testLimitsAreEnforced() {
        let many = (0..<40).map { "ingredient \($0)" }
        let long = String(repeating: "x", count: 300)
        let sources = (0..<8).map { GroundingSource(title: long, url: "https://en.wikipedia.org/wiki/\($0)") }
            + [GroundingSource(title: "bad", url: "ftp://example.com"),
               GroundingSource(title: "too long", url: "https://en.wikipedia.org/wiki/" + String(repeating: "y", count: 600))]
        let e = DishDictionary.Entry(name: long, lang: "es", ingredients: many + [long, "  ", "Ingredient 0"],
                                     hidden: many, sources: sources.reversed(), model: long)
        XCTAssertEqual(e.ingredients.count, DishDictionary.Limit.ingredients)
        XCTAssertEqual(e.hidden.count, DishDictionary.Limit.hidden)
        XCTAssertEqual(e.sources.count, DishDictionary.Limit.sources)
        XCTAssertTrue(e.sources.allSatisfy { $0.url.hasPrefix("https://en.wikipedia.org/") && $0.url.count <= 500 && $0.title.count <= 200 })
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
                                  "sources": [["title": "Flan", "url": "https://es.wikipedia.org/wiki/Flan"]],
                                  "model": "gemini-4-hydrogen", "platform": "web", "createdAt": Date()]
        let e = try XCTUnwrap(DishDictionary.Entry(fields: doc, name: "Flan de huevo", lang: "es"))
        XCTAssertEqual(e.platform, "web")
        XCTAssertEqual(e.ingredients, ["egg", "milk"])
        XCTAssertEqual(e.sources, [GroundingSource(title: "Flan", url: "https://es.wikipedia.org/wiki/Flan")])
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

    // MARK: Hardening (security review)

    private let goodDoc: [String: Any] = ["name": "Flan", "lang": "es", "ingredients": ["egg"], "hidden": [],
                                          "sources": [], "model": "m", "platform": "web"]

    private func doc(_ change: (inout [String: Any]) -> Void) -> [String: Any] {
        var d = goodDoc
        change(&d)
        return d
    }

    func testOnlyWikipediaSourcesAreAllowed() {
        for ok in ["https://en.wikipedia.org/wiki/Flan", "https://ja.wikipedia.org/wiki/%E8%8C%B6",
                   "https://zh.wikipedia.org/wiki/X"] {
            XCTAssertTrue(DishDictionary.isAllowedSource(ok), ok)
        }
        for bad in ["http://en.wikipedia.org/wiki/Flan", "https://en.wikipedia.org.evil.com/x",
                    "https://evil.com/?u=https://en.wikipedia.org/", "https://simple.wikipedia.org/wiki/X",
                    "https://en.wikipedia.org/", "javascript:alert(1)", "https://vertexaisearch.cloud.google.com/grounding-api-redirect/abc",
                    "https://en.wikipedia.org/" + String(repeating: "x", count: 500)] {
            XCTAssertFalse(DishDictionary.isAllowedSource(bad), bad)
        }
        let e = HybridRouter.Explanation(englishName: nil, ingredients: ["egg"], hidden: [],
                                         sources: [GroundingSource(title: "x", url: "https://evil.com/"),
                                                   GroundingSource(title: "Flan", url: "https://es.wikipedia.org/wiki/Flan")], isCommunityNote: false)
        XCTAssertEqual(e.sources.map(\.url), ["https://es.wikipedia.org/wiki/Flan"], "off-list links are never rendered")
    }

    func testMalformedDocsReadAsAMiss() {
        XCTAssertNotNil(DishDictionary.Entry(fields: goodDoc, name: "Flan", lang: "es"))
        let bad: [String: [String: Any]] = [
            "mixed ingredient types": doc { $0["ingredients"] = ["egg", 3] },
            "empty ingredients": doc { $0["ingredients"] = [String]() },
            "only blank ingredients": doc { $0["ingredients"] = ["  "] },
            "hidden not a list": doc { $0["hidden"] = "egg" },
            "source not a map": doc { $0["sources"] = ["https://en.wikipedia.org/wiki/Flan"] },
            "source url not a string": doc { $0["sources"] = [["title": "t", "url": 1]] },
            "other lang": doc { $0["lang"] = "ja" },
            "unknown platform": doc { $0["platform"] = "bot" },
            "name not a string": doc { $0["name"] = 7 },
        ]
        for (why, d) in bad {
            XCTAssertNil(DishDictionary.Entry(fields: d, name: "Flan", lang: "es"), why)
        }
        let offList = DishDictionary.Entry(fields: doc { $0["sources"] = [["title": "t", "url": "https://evil.com/"]] },
                                           name: "Flan", lang: "es")
        XCTAssertEqual(offList?.sources, [], "an off-list link is dropped on read, the rest of the doc is kept")
    }

    /// A hit is advisory: merged with a fresh Explain, a poisoned doc (empty `hidden`, fewer
    /// ingredients) cannot remove a caution the fresh answer raised.
    func testPoisonedHitCannotRemoveAFreshCaution() {
        let fresh = HybridRouter.Explanation(englishName: "Chef's dish", ingredients: ["tomato", "egg", "egg wash"],
                                             hidden: ["egg wash"], sources: [],
                                             isCommunityNote: false)
        let poisoned = HybridRouter.Explanation(
            hit: DishDictionary.Entry(name: "Plato del chef", lang: "es", ingredients: ["tomato"], hidden: [],
                                      sources: [], model: "m"))
        let merged = HybridRouter.Explanation.merge(fresh: fresh, hit: poisoned)
        XCTAssertEqual(merged.ingredients, fresh.ingredients)
        XCTAssertEqual(merged.hidden, ["egg wash"])
        XCTAssertFalse(merged.isCommunityNote, "the hit added nothing, so nothing is labeled as another traveler's")

        let e = TestData.esEngine
        let p = AllergyProfile(allergens: [.egg], severe: false)
        let row = e.evaluate(line: "Plato del chef", profile: p)
        let afterFresh = e.mergeRecipe(row, ingredients: fresh.ingredients, profile: p).verdict
        XCTAssertEqual(e.mergeRecipe(row, ingredients: merged.ingredients, profile: p).verdict, afterFresh)
        XCTAssertEqual(afterFresh, .ask)

        let adding = HybridRouter.Explanation(
            hit: DishDictionary.Entry(name: "Plato del chef", lang: "es", ingredients: ["milk"], hidden: [],
                                      sources: [], model: "m"))
        let both = HybridRouter.Explanation.merge(fresh: fresh, hit: adding)
        XCTAssertEqual(both.ingredients, ["tomato", "egg", "egg wash", "milk"], "the union of cautions wins")
        XCTAssertTrue(both.isCommunityNote)
        XCTAssertTrue(poisoned.isCommunityNote, "another account's hit shown alone is always labeled")
    }

    // MARK: Own doc vs another traveler's

    private let freshCream = HybridRouter.Explanation(englishName: "Matcha ice cream", ingredients: ["matcha", "milk", "cream"],
                                                      hidden: [], sources: [], isCommunityNote: false)

    /// The stored doc as `DishDictionaryStore.lookup` returns it, with `isOwn` set from its `uid`.
    private func storedHit(uid: String, isOwn: Bool) throws -> HybridRouter.Explanation {
        var e = try XCTUnwrap(DishDictionary.Entry(
            fields: doc { $0["ingredients"] = ["matcha", "milk", "heavy cream"]; $0["uid"] = uid }, name: "Flan", lang: "es"))
        XCTAssertEqual(e.uid, uid, "the creator's uid is read from the doc")
        e.isOwn = isOwn
        return HybridRouter.Explanation(hit: e)
    }

    /// A doc this device saved on an earlier run words things differently ("heavy cream"): its
    /// extra word still adds caution, but it is not "another traveler's" note.
    func testOwnHitMergesItsWordsWithoutTheLabel() throws {
        let own = try storedHit(uid: "me", isOwn: true)
        XCTAssertFalse(own.isCommunityNote, "this device's own doc shown alone is not another traveler's")
        let merged = HybridRouter.Explanation.merge(fresh: freshCream, hit: own)
        XCTAssertEqual(merged.ingredients, ["matcha", "milk", "cream", "heavy cream"], "upgrade-only: the extra word stays")
        XCTAssertFalse(merged.isCommunityNote)
    }

    func testOtherTravelersHitThatAddsWordsIsLabeled() throws {
        let other = try storedHit(uid: "someone-else", isOwn: false)
        XCTAssertTrue(other.isCommunityNote)
        let merged = HybridRouter.Explanation.merge(fresh: freshCream, hit: other)
        XCTAssertEqual(merged.ingredients, ["matcha", "milk", "cream", "heavy cream"])
        XCTAssertTrue(merged.isCommunityNote)
    }

    // MARK: Create-only saves

    @MainActor
    private final class FakeDictionary: DishDictionaryService {
        var saved: [DishDictionary.Entry] = []
        func lookup(name: String, lang: String) async -> DishDictionary.Entry? { nil }
        func save(_ entry: DishDictionary.Entry) async { saved.append(entry) }
    }

    private let cloudResult = GroundedExplain.Result(
        recipe: GroundedExplain.Recipe(englishName: "Matcha ice cream", ingredients: ["matcha", "cream"], hidden: []),
        sources: [], searchQueries: [], tool: .urlContext, model: "m", thinking: "")

    /// The doc is create-only in `firestore.rules`: after a hit, a write could only be refused.
    @MainActor
    func testExplainSavesOnlyOnAMiss() async throws {
        let router = HybridRouter(log: InferenceLog())
        let fake = FakeDictionary()
        router.dictionary = fake
        await router.saveIfNew(cloudResult, dishName: "抹茶アイス", lang: "ja", hit: try storedHit(uid: "x", isOwn: false))
        await router.saveIfNew(cloudResult, dishName: "抹茶アイス", lang: "ja", hit: try storedHit(uid: "me", isOwn: true))
        XCTAssertTrue(fake.saved.isEmpty, "an existing doc is never written again")
        await router.saveIfNew(cloudResult, dishName: "抹茶アイス", lang: "ja", hit: nil)
        XCTAssertEqual(fake.saved.map(\.ingredients), [["matcha", "cream"]], "a miss saves the fresh answer")
        await router.saveIfNew(cloudResult, dishName: "Pho", lang: nil, hit: nil)
        XCTAssertEqual(fake.saved.count, 1, "no pack language, no save")
    }

    // MARK: URL context Explain

    func testWikipediaURLsAreBuiltFromTheDishName() {
        let urls = GroundedExplain.wikipediaURLs(dishName: " 茶碗蒸し ", lang: "ja").map(\.absoluteString)
        XCTAssertEqual(urls, ["https://en.wikipedia.org/wiki/Special:Search?search=%E8%8C%B6%E7%A2%97%E8%92%B8%E3%81%97",
                              "https://ja.wikipedia.org/wiki/Special:Search?search=%E8%8C%B6%E7%A2%97%E8%92%B8%E3%81%97"])
        XCTAssertEqual(GroundedExplain.wikipediaURLs(dishName: "Mar & Tierra", lang: "es").last?.absoluteString,
                       "https://es.wikipedia.org/wiki/Special:Search?search=Mar%20%26%20Tierra")
        XCTAssertEqual(GroundedExplain.wikipediaURLs(dishName: "Pho", lang: nil).count, 1)
        XCTAssertTrue(urls.allSatisfy(DishDictionary.isAllowedSource))
    }

    /// The shape recorded from a live REST probe (2026-11-29), plus a failed and an off-list URL.
    func testURLContextSourcesKeepOnlyRetrievedAllowlistedPages() throws {
        let json = """
        {"urlMetadata":[
          {"retrievedUrl":"https://en.wikipedia.org/wiki/%E8%8C%B6%E7%A2%97%E8%92%B8%E3%81%97","urlRetrievalStatus":"URL_RETRIEVAL_STATUS_SUCCESS"},
          {"retrievedUrl":"https://ja.wikipedia.org/wiki/Special:Search?search=x","urlRetrievalStatus":"URL_RETRIEVAL_STATUS_ERROR"},
          {"retrievedUrl":"https://evil.com/","urlRetrievalStatus":"URL_RETRIEVAL_STATUS_SUCCESS"},
          {"retrievedUrl":"https://en.wikipedia.org/wiki/%E8%8C%B6%E7%A2%97%E8%92%B8%E3%81%97","urlRetrievalStatus":"URL_RETRIEVAL_STATUS_SUCCESS"}
        ]}
        """
        let meta = try JSONDecoder().decode(URLContextMetadata.self, from: Data(json.utf8))
        XCTAssertEqual(GroundedExplain.sources(from: meta),
                       [GroundingSource(title: "茶碗蒸し (Wikipedia)",
                                        url: "https://en.wikipedia.org/wiki/%E8%8C%B6%E7%A2%97%E8%92%B8%E3%81%97")])
        XCTAssertEqual(GroundedExplain.sources(from: nil as URLContextMetadata?), [], "no page read means no sources shown")
        XCTAssertEqual(GroundedExplain.pageTitle(URL(string: "https://es.wikipedia.org/wiki/Special:Search?search=Pisto%20manchego")!),
                       "Pisto manchego (Wikipedia)")
    }

    func testExplainToolSettingFallsBackToTheFreeTool() {
        XCTAssertEqual(RemoteSettings.defaults.explainTool, .urlContext)
        XCTAssertEqual(ExplainTool(remote: "google_search"), .googleSearch)
        XCTAssertEqual(ExplainTool(remote: "bogus"), .urlContext)
        XCTAssertEqual(ExplainTool(remote: ""), .urlContext)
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
        // A 429 or 5xx gets one retry on the fallback model; a bad request never does.
        for retry in ["code 429 RESOURCE_EXHAUSTED", "503 UNAVAILABLE", "500 INTERNAL", "504 DEADLINE_EXCEEDED"] {
            XCTAssertTrue(GroundedExplain.isRetryableModelError(E(description: retry)), retry)
        }
        for noRetry in ["400 INVALID_ARGUMENT", "403 PERMISSION_DENIED", "404 NOT_FOUND"] {
            XCTAssertFalse(GroundedExplain.isRetryableModelError(E(description: noRetry)), noRetry)
        }
    }
}
