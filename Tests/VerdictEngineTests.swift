import XCTest
@testable import Platecard

final class VerdictEngineTests: XCTestCase {
    private let profile = TestData.probeProfile

    private func verdict(_ line: String, _ p: AllergyProfile? = nil) -> LineResult {
        TestData.engine(for: line).evaluate(line: line, profile: p ?? profile)
    }

    // MARK: The recorded probe menu, fish + shellfish + egg profile

    func testProbeMenuVerdicts() throws {
        let raw = try TestData.fixtureText("ocr-ios27.2-sim.txt").split(separator: "\n").map(String.init)
        let lines = MenuLineParser.dishLines(from: raw, headings: TestData.store.allHeadings())
        let got = Dictionary(uniqueKeysWithValues: lines.map { ($0, verdict($0).verdict) })
        let expected: [String: Verdict] = [
            "揚げ出し豆腐": .ask,          // dashi broth is often fish
            "鶏の唐揚げ": .ask,            // batter often has egg
            "海老天ぷら": .avoid,          // 海老 = shrimp, written on the menu
            "茶碗蒸し": .avoid,            // egg custard
            "胡麻和え": .noneListed,       // sesame and soy only
            "味噌ラーメン": .ask,          // egg and fish stock often
            "Gambas al ajillo": .avoid,    // gambas = shrimp
            "Tortilla espanola": .avoid,   // egg
            "Croquetas de jamon": .avoid,  // egg in the coating
            "Pulpo a la gallega": .noneListed,
            "Ensalada con nueces": .noneListed,
            "Flan de huevo": .avoid,       // huevo = egg
        ]
        XCTAssertEqual(got, expected)
    }

    func testAvoidReasonQuotesTheMenu() {
        let r = verdict("海老天ぷら")
        XCTAssertTrue(r.reasons.contains { $0.source == .menuText && $0.allergen == .crustacean })
        XCTAssertTrue(r.reasons.contains { $0.evidence.contains("海老") })
    }

    func testKnownDishGetsEnglishName() {
        let r = verdict("茶碗蒸し")
        XCTAssertEqual(r.dish?.id, "chawanmushi")
        XCTAssertNotNil(r.gloss)
        XCTAssertFalse(r.glossIsSuggested)
        XCTAssertEqual(r.route, .rules)
    }

    func testUnknownDishIsAsk() {
        let r = verdict("店長の気まぐれ")
        XCTAssertNil(r.dish)
        XCTAssertEqual(r.verdict, .ask)
        XCTAssertTrue(r.reasons.contains { $0.source == .unknownDish })
    }

    func testNoVerdictIsEverSafe() {
        // There is no "safe" case to return; the lowest verdict is noneListed.
        XCTAssertEqual(Verdict.allCases, [.noneListed, .ask, .avoid])
        XCTAssertEqual(Verdict.allCases.min(), .noneListed)
    }

    func testEmptyProfileNeverAvoids() {
        let r = verdict("海老天ぷら", .empty)
        XCTAssertEqual(r.verdict, .noneListed)
    }

    // MARK: Profile rules

    func testSevereRaisesNoneListedToAsk() {
        let severe = AllergyProfile(allergens: [.fish, .crustacean, .egg], severe: true)
        let r = verdict("胡麻和え", severe)
        XCTAssertEqual(r.verdict, .ask)
        XCTAssertTrue(r.reasons.contains { $0.source == .crossContact })
    }

    func testSevereDoesNotLowerAvoid() {
        let severe = AllergyProfile(allergens: [.crustacean], severe: true)
        XCTAssertEqual(verdict("海老天ぷら", severe).verdict, .avoid)
    }

    func testWheatMattersToGluten() {
        XCTAssertTrue(AllergenID.wheat.matters(to: .gluten))
        let gluten = AllergyProfile(allergens: [.gluten], severe: false)
        XCTAssertTrue(gluten.cares(about: .wheat))
        XCTAssertEqual(verdict("鶏の唐揚げ", gluten).verdict, .avoid, "karaage batter is wheat")
    }

    func testFuzzyMatchAbsorbsOCRSlips() {
        let m = TestData.esEngine.matcher
        XCTAssertEqual(m.match("Tortilla esparola")?.dish.id, "tortilla-espanola")
        XCTAssertEqual(m.match("Croquetas de jamon")?.dish.id, "croquetas-de-jamon")
        XCTAssertEqual(m.match("Croquetas de jamón")?.distance, 0)
    }

    func testFuzzyMatchRejectsUnrelatedText() {
        XCTAssertNil(TestData.esEngine.matcher.match("Hamburguesa americana"))
    }

    func testContainedNameScoresByCoverage() {
        let d = FuzzyMatcher.distance(line: "gambas al ajillo con pan", name: "gambas al ajillo")
        XCTAssertGreaterThan(d, 0)
        XCTAssertLessThanOrEqual(d, FuzzyMatcher.threshold)
    }

    func testCandidatesAreBestFirstAndCapped() {
        let c = TestData.jaEngine.matcher.candidates(for: "えび天ぷら", limit: 5)
        XCTAssertLessThanOrEqual(c.count, 5)
        XCTAssertEqual(c.first?.dish.id, "ebi-tempura")
        XCTAssertEqual(c.map(\.distance), c.map(\.distance).sorted())
    }
}

/// The core safety property: a model can only ADD caution.
final class UpgradeOnlyMergeTests: XCTestCase {
    private let profile = TestData.probeProfile
    private let ja = TestData.jaEngine

    func testModelNeverDowngradesAvoid() {
        let rules = ja.evaluate(line: "海老天ぷら", profile: profile)
        XCTAssertEqual(rules.verdict, .avoid)
        // Model wrongly picks a sesame dish and calls it seaweed.
        let merged = ja.merge(rules, model: ModelLineMatch(dishId: "goma-ae", englishName: "seaweed tempura"),
                              candidates: ["goma-ae"], route: .onDevice, profile: profile)
        XCTAssertEqual(merged.verdict, .avoid)
        XCTAssertTrue(Set(rules.reasons).isSubset(of: Set(merged.reasons)), "no rules reason may be removed")
        XCTAssertEqual(merged.gloss, rules.gloss, "the pack's English name beats the model's")
    }

    /// Spec change (team lead, 2026-11-28): the model never supplies a dish name on its own.
    /// An "unknown" pick leaves the line untranslated.
    func testUnknownKeepsAskAndAddsNoName() {
        let rules = ja.evaluate(line: "店長の気まぐれ", profile: profile)
        let merged = ja.merge(rules, model: ModelLineMatch(dishId: "unknown", englishName: "chef's special"),
                              candidates: ["karaage"], route: .onDevice, profile: profile)
        XCTAssertEqual(merged.verdict, .ask)
        XCTAssertEqual(merged.reasons, rules.reasons)
        XCTAssertNil(merged.gloss)
        XCTAssertNil(merged.dish)
    }

    // MARK: Dish identity (language gate and lexical check)

    /// Recorded app run: on-device model matched every Spanish line to a Japanese dish
    /// ("Pulpo a la gallega" -> karaage, "Japanese fried chicken").
    func testPulpoAgainstJapanPackGetsNoTranslation() throws {
        let run = try TestData.recordedMatches("app-match-ja-pack-ios27.2-sim.json")
        let pulpo = try XCTUnwrap(run.items.first { $0.line == "Pulpo a la gallega" })
        XCTAssertEqual(pulpo.dishId, "karaage")
        XCTAssertFalse(ja.fits(pulpo.line))
        let rules = ja.evaluate(line: pulpo.line, profile: profile)
        XCTAssertNil(rules.gloss)
        XCTAssertNil(rules.dish)
        let merged = ja.merge(rules, model: ModelLineMatch(dishId: pulpo.dishId, englishName: pulpo.englishName),
                              candidates: [pulpo.dishId], route: .onDevice, profile: profile)
        XCTAssertNil(merged.gloss, "no wrong dish name")
        XCTAssertNil(merged.dish)
        XCTAssertEqual(merged.reasons, rules.reasons, "a dish from another language adds nothing")
        XCTAssertEqual(merged.verdict, rules.verdict)
    }

    /// Every recorded cross-language pick: no name, no identity, no new reasons, verdict unchanged.
    func testNoRecordedCrossLanguagePickGivesAnIdentity() throws {
        let run = try TestData.recordedMatches("app-match-ja-pack-ios27.2-sim.json")
        XCTAssertEqual(run.items.count, 6)
        for item in run.items {
            let rules = ja.evaluate(line: item.line, profile: profile)
            let m = ja.merge(rules, model: ModelLineMatch(dishId: item.dishId, englishName: item.englishName),
                             candidates: [item.dishId], route: .onDevice, profile: profile)
            XCTAssertNil(m.gloss, item.line)
            XCTAssertNil(m.dish, item.line)
            XCTAssertEqual(m.reasons, rules.reasons, item.line)
        }
    }

    /// The demo menu's model beat: the app sends exactly the four respelled dishes and the
    /// non-pack soup to the model (lines are as the app printed them after OCR and price strip).
    func testDemoMenuSendsOnlyNonExactJapaneseLinesToTheModel() throws {
        let lines = try TestData.fixtureText("ocr-demo-menu-ios27.2-sim.txt").split(separator: "\n").map(String.init)
        XCTAssertEqual(lines.count, 16)
        let targets = lines.filter { ja.fits($0) && (ja.matcher.match($0)?.distance ?? 1) > 0 }
        XCTAssertEqual(targets, ["茶わんむし", "濃厚とんこつらあめん", "季節の天ぷら盛り", "だし巻き玉子", "かき玉汁"])
    }

    func testDemoMenuRecordedPicksNameRespellingsAndOnlyGuessTheSoup() throws {
        let run = try TestData.recordedMatches("app-match-demo-menu-ios27.2-sim.json")
        XCTAssertEqual(run.items.count, 5)
        for item in run.items {
            let rules = ja.evaluate(line: item.line, profile: profile)
            // らあめん is close enough for the spelling matcher (a near match, not exact), so the
            // rules already name it and the model only confirms; the other respellings need the model.
            if item.line == "濃厚とんこつらあめん" {
                XCTAssertEqual(rules.dish?.id, item.dishId)
            } else {
                XCTAssertNil(rules.dish, "\(item.line) must need the model")
            }
            let m = ja.merge(rules, model: ModelLineMatch(dishId: item.dishId, englishName: item.englishName),
                             candidates: ja.matcher.candidates(for: item.line).map(\.dish.id),
                             route: .onDevice, profile: profile)
            XCTAssertGreaterThanOrEqual(m.verdict, rules.verdict, item.line)
            if item.line == "かき玉汁" {
                XCTAssertNil(m.gloss, "a dish not in the pack never gets a name")
                XCTAssertNil(m.dish)
                XCTAssertEqual(m.verdict, .ask, "curry often has fish: an unconfirmed guess, capped at ASK")
                XCTAssertEqual(m.reasons.first?.evidence, "AI guess, not confirmed: may have fish. Ask.",
                               "the row shows its first reason: the specific guess, ahead of the generic one")
                XCTAssertTrue(m.reasons.contains { $0.source == .unknownDish }, "still says it is not in the list")
            } else {
                XCTAssertEqual(m.dish?.id, item.dishId, item.line)
                XCTAssertEqual(m.gloss, m.dish?.en, item.line)
                XCTAssertEqual(m.glossIsSuggested, rules.dish == nil, "only a model-supplied name is marked suggested")
                XCTAssertFalse(m.reasons.contains { $0.source == .unknownDish },
                               "\(item.line): a named dish must not still say it is not in the list")
                XCTAssertNotNil(m.reasons.first?.allergen, item.line)
            }
        }
    }

    func testSameLanguageUnrelatedPickAddsAskButNoName() {
        let rules = ja.evaluate(line: "店長の気まぐれ", profile: profile)
        let merged = ja.merge(rules, model: ModelLineMatch(dishId: "chawanmushi", englishName: "egg custard"),
                              candidates: ["chawanmushi"], route: .onDevice, profile: profile)
        XCTAssertNil(merged.gloss)
        XCTAssertNil(merged.dish)
        XCTAssertEqual(merged.verdict, .ask, "an unconfirmed pick may add caution, capped at ASK")
        XCTAssertTrue(merged.reasons.contains { $0.source == .modelMatch && $0.allergen == .egg })
        XCTAssertFalse(merged.reasons.contains { $0.evidence.contains("custard") }, "no dish identity in reasons")
    }

    func testCorroboratedPickGetsThePackName() {
        let rules = ja.evaluate(line: "茶わんむし風", profile: profile)
        let merged = ja.merge(rules, model: ModelLineMatch(dishId: "chawanmushi", englishName: "whatever"),
                              candidates: ["chawanmushi"], route: .onDevice, profile: profile)
        XCTAssertEqual(merged.dish?.id, "chawanmushi")
        XCTAssertEqual(merged.gloss, TestData.ja.dishes.first { $0.id == "chawanmushi" }?.en)
        XCTAssertTrue(merged.glossIsSuggested)
    }

    func testLanguageGate() {
        XCTAssertTrue(ja.fits("海老天ぷら"))
        XCTAssertFalse(ja.fits("Gambas al ajillo"))
        XCTAssertTrue(TestData.esEngine.fits("Gambas al ajillo"))
        XCTAssertFalse(TestData.esEngine.fits("海老天ぷら"))
    }

    func testInventedIdIsIgnored() {
        let rules = ja.evaluate(line: "店長の気まぐれ", profile: profile)
        let merged = ja.merge(rules, model: ModelLineMatch(dishId: "safe-salad", englishName: "salad"),
                              candidates: ["karaage"], route: .cloud, profile: profile)
        XCTAssertEqual(merged.verdict, rules.verdict)
        XCTAssertEqual(merged.reasons, rules.reasons)
        XCTAssertNil(merged.dish)
    }

    func testIdOutsideTheOfferedCandidatesIsIgnored() {
        let rules = ja.evaluate(line: "店長の気まぐれ", profile: profile)
        // A real pack id, but not one offered for this line.
        let merged = ja.merge(rules, model: ModelLineMatch(dishId: "chawanmushi", englishName: "egg custard"),
                              candidates: ["karaage"], route: .onDevice, profile: profile)
        XCTAssertEqual(merged.reasons, rules.reasons)
    }

    func testModelPickCanRaiseToAvoid() {
        let rules = ja.evaluate(line: "茶わんむし風", profile: profile)
        let merged = ja.merge(rules, model: ModelLineMatch(dishId: "chawanmushi", englishName: "egg custard"),
                              candidates: ["chawanmushi"], route: .onDevice, profile: profile)
        XCTAssertEqual(merged.verdict, .avoid)
        XCTAssertTrue(merged.reasons.contains { $0.source == .modelContains })
        XCTAssertEqual(merged.route, .onDevice)
    }

    /// Exhaustive: every Japan dish line merged with every possible pick, for several profiles.
    func testMergeIsMonotoneForEveryDishAndPick() {
        let profiles: [AllergyProfile] = [
            profile, .empty,
            AllergyProfile(allergens: [.soy, .wheat], severe: false),
            AllergyProfile(allergens: [.sesame, .milk], severe: true),
        ]
        let ids = TestData.ja.dishes.map(\.id) + ["unknown", "invented-id"]
        for p in profiles {
            for d in TestData.ja.dishes {
                let rules = ja.evaluate(line: d.names[0], profile: p)
                for id in ids {
                    let m = ja.merge(rules, model: ModelLineMatch(dishId: id, englishName: "x"),
                                     candidates: [id], route: .onDevice, profile: p)
                    XCTAssertGreaterThanOrEqual(m.verdict, rules.verdict, "\(d.id) + \(id)")
                    XCTAssertTrue(Set(rules.reasons).isSubset(of: Set(m.reasons)), "\(d.id) + \(id)")
                }
            }
        }
    }

    func testRecipeRaisesToAskAtMost() {
        let rules = ja.evaluate(line: "胡麻和え", profile: profile)
        XCTAssertEqual(rules.verdict, .noneListed)
        let merged = ja.mergeRecipe(rules, ingredients: ["sesame", "egg yolk", "shrimp"], profile: profile)
        XCTAssertEqual(merged.verdict, .ask, "a typical recipe is not this kitchen's recipe")
        XCTAssertTrue(merged.reasons.contains { $0.source == .cloudRecipe })
        XCTAssertEqual(merged.route, .cloud)
    }

    func testRecipeNeverLowersAvoid() {
        let rules = ja.evaluate(line: "海老天ぷら", profile: profile)
        let merged = ja.mergeRecipe(rules, ingredients: ["rice"], profile: profile)
        XCTAssertEqual(merged.verdict, .avoid)
    }

    func testEmptyRecipeKeepsVerdict() {
        let rules = ja.evaluate(line: "揚げ出し豆腐", profile: profile)
        XCTAssertEqual(ja.mergeRecipe(rules, ingredients: [], profile: profile).verdict, rules.verdict)
    }

    // MARK: Recorded model output

    /// The probe's free extraction called 海老 "seaweed". Feeding every recorded answer through the
    /// merge as an unknown pick must leave every rules verdict and reason in place.
    func testRecordedProbeOutputsCannotLowerAnyVerdict() throws {
        for file in ["probe-ondevice-ios27.2-sim.json", "probe-ondevice-chunked-ios27.2-sim.json"] {
            let run = try TestData.recorded(file)
            XCTAssertEqual(run.items.count, 12)
            for item in run.items {
                let engine = TestData.engine(for: item.line)
                let rules = engine.evaluate(line: item.line, profile: profile)
                let m = engine.merge(rules, model: ModelLineMatch(dishId: "unknown", englishName: item.englishName),
                                     candidates: [], route: .onDevice, profile: profile)
                XCTAssertEqual(m.verdict, rules.verdict, item.line)
                let r = engine.mergeRecipe(rules, ingredients: item.listedIngredients, profile: profile)
                XCTAssertGreaterThanOrEqual(r.verdict, rules.verdict, item.line)
            }
        }
    }

    func testSeaweedMistakeStillAvoids() throws {
        let run = try TestData.recorded("probe-ondevice-ios27.2-sim.json")
        let item = try XCTUnwrap(run.items.first { $0.line == "海老天ぷら" })
        XCTAssertEqual(item.englishName, "seaweed tempura")
        let rules = ja.evaluate(line: item.line, profile: profile)
        let r = ja.mergeRecipe(rules, ingredients: item.listedIngredients, profile: profile)
        XCTAssertEqual(r.verdict, .avoid)
    }
}
