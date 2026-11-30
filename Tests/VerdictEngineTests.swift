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

    func testEggDropSoupIsAvoidFromTheTableAlone() {
        // かき玉汁 is not a pack dish; 玉 means egg here and the table must say so without the model.
        let r = verdict("かき玉汁")
        XCTAssertEqual(r.verdict, .avoid)
        XCTAssertEqual(r.reasons.first?.evidence, "Menu says かき玉 = egg")
    }

    func testEggCompoundsHitAndOnionDoesNot() {
        let eggOnly = AllergyProfile(allergens: [.egg], severe: false)
        for line in ["かきたまうどん", "玉とじ丼", "カツ卵とじ", "温玉のせ", "味玉ラーメン", "目玉焼き", "天津飯", "親子煮"] {
            XCTAssertTrue(verdict(line, eggOnly).reasons.contains { $0.allergen == .egg }, line)
        }
        // A bare 玉 is never a term: 玉ねぎ is onion and 玉こんにゃく is konjac.
        for line in ["玉ねぎ", "玉ねぎのサラダ", "玉こんにゃく"] {
            XCTAssertFalse(verdict(line, eggOnly).reasons.contains { $0.allergen == .egg }, line)
        }
    }

    func testDashiDishesAskAFishAllergicUser() {
        // Bonito dashi is the base of all of these, in every common spelling.
        let fishOnly = AllergyProfile(allergens: [.fish], severe: false)
        for line in ["茶碗蒸し", "茶わん蒸し", "茶わんむし", "ちゃわんむし", "だし巻き玉子", "かき玉汁",
                     "揚げ出し豆腐", "みそ汁", "味噌汁", "お吸い物", "きつねうどん", "ざるそば", "天ぷら蕎麦"] {
            let r = verdict(line, fishOnly)
            XCTAssertGreaterThanOrEqual(r.verdict, .ask, line)
            XCTAssertTrue(r.reasons.contains { $0.allergen == .fish }, line)
        }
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

    /// The demo menu's model beat: the app sends exactly the four respelled dishes and the two
    /// non-pack lines to the model (lines are as the app printed them after OCR and price strip).
    func testDemoMenuSendsOnlyNonExactJapaneseLinesToTheModel() throws {
        let lines = try TestData.fixtureText("ocr-demo-menu-ios27.2-sim.txt").split(separator: "\n").map(String.init)
        XCTAssertEqual(lines.count, 17)
        let targets = lines.filter { ja.fits($0) && (ja.matcher.match($0)?.distance ?? 1) > 0 }
        XCTAssertEqual(targets, ["茶わんむし", "濃厚とんこつらぁめん", "季節の天ぷら盛り", "だし巻き玉子", "かき玉汁", "季節の炊き合わせ"])
    }

    func testDemoMenuRecordedPicksNameRespellingsAndOnlyGuessTheUnknownLines() throws {
        let run = try TestData.recordedMatches("app-match-demo-menu-ios27.2-sim.json")
        XCTAssertEqual(run.items.count, 6)
        // Picks that share too little with their line: they may add caution but never a name.
        let guesses: Set<String> = ["季節の天ぷら盛り", "かき玉汁", "季節の炊き合わせ"]
        for item in run.items {
            let rules = ja.evaluate(line: item.line, profile: profile)
            // OCR kept the small ぁ this time, which puts らぁめん past the spelling matcher's
            // threshold, so every line here needs the model to be named.
            XCTAssertNil(rules.dish, "\(item.line) must need the model")
            let m = ja.merge(rules, model: ModelLineMatch(dishId: item.dishId, englishName: item.englishName),
                             candidates: ja.matcher.candidates(for: item.line).map(\.dish.id),
                             route: .onDevice, profile: profile)
            XCTAssertGreaterThanOrEqual(m.verdict, rules.verdict, item.line)
            if guesses.contains(item.line) {
                XCTAssertNil(m.gloss, "\(item.line): an unconfirmed pick never gets a name")
                XCTAssertNil(m.dish, item.line)
            } else {
                XCTAssertEqual(m.dish?.id, item.dishId, item.line)
                XCTAssertEqual(m.gloss, m.dish?.en, item.line)
                XCTAssertEqual(m.glossIsSuggested, rules.dish == nil, "only a model-supplied name is marked suggested")
                XCTAssertFalse(m.reasons.contains { $0.source == .unknownDish },
                               "\(item.line): a named dish must not still say it is not in the list")
                XCTAssertNotNil(m.reasons.first?.allergen, item.line)
            }
            switch item.line {
            case "かき玉汁":
                // The table settles egg-drop soup; the curry guess cannot soften or lead it.
                XCTAssertEqual(rules.verdict, .avoid)
                XCTAssertEqual(m.verdict, .avoid)
                XCTAssertEqual(m.reasons.first?.evidence, "Menu says かき玉 = egg")
            case "季節の炊き合わせ":
                XCTAssertEqual(rules.verdict, .ask, "no table term and not in the list")
                XCTAssertEqual(m.verdict, .ask, "an unconfirmed guess is capped at ASK")
                XCTAssertTrue(m.reasons.first?.evidence.hasPrefix("AI guess, not confirmed: may have") ?? false,
                              "the row shows its first reason: the specific guess, ahead of the generic one")
                XCTAssertTrue(m.reasons.contains { $0.source == .unknownDish }, "still says it is not in the list")
            default: break
            }
        }
    }

    /// The dish sheet folds the per-allergen AI guesses into one sentence; the engine keeps one
    /// reason per allergen (chips and the staff card need each).
    func testDishSheetShowsOneAIGuessRowForSeveralAllergens() {
        let rules = ja.evaluate(line: "季節の炊き合わせ", profile: profile)
        let m = ja.merge(rules, model: ModelLineMatch(dishId: "tempura-moriawase", englishName: "Assorted tempura"),
                         candidates: ["tempura-moriawase"], route: .onDevice, profile: profile)
        let guesses = m.reasons.filter(\.isAIGuess)
        XCTAssertGreaterThan(guesses.count, 1, "the fixture must guess several allergens")
        let shown = m.shownReasons.filter { $0.source == .modelMatch }.map(\.evidence)
        XCTAssertEqual(shown, ["AI guess, not confirmed: may have \(VerdictEngine.list(guesses.compactMap(\.allergen))). Ask."])
        XCTAssertEqual(m.shownReasons.first, m.shownReasons.first { $0.source == .modelMatch }, "the guess still leads")
        XCTAssertTrue(m.shownReasons.contains { $0.source == .unknownDish })
        XCTAssertEqual(m.reasons.count, m.distinctReasons.count, "engine output unchanged")
    }

    /// The real cloud run (Gemini via Firebase AI Logic) on the demo menu: the four respellings
    /// are named, and "unknown" leaves the rules' verdict exactly as it was.
    func testCloudRecordedPicksNameAllRespellingsAndLeaveUnknownsToTheRules() throws {
        let run = try TestData.recordedMatches("app-match-demo-menu-cloud-gemini-4-hydrogen.json")
        XCTAssertEqual(run.items.count, 6)
        for item in run.items {
            let rules = ja.evaluate(line: item.line, profile: profile)
            let m = ja.merge(rules, model: ModelLineMatch(dishId: item.dishId, englishName: item.englishName),
                             candidates: ja.matcher.candidates(for: item.line).map(\.dish.id),
                             route: .cloud, profile: profile)
            if item.dishId == "unknown" {
                XCTAssertNil(m.gloss, item.line)
                XCTAssertEqual(m.verdict, rules.verdict, item.line)
                XCTAssertEqual(m.reasons.first?.evidence, rules.reasons.first?.evidence, item.line)
            } else {
                XCTAssertEqual(m.dish?.id, item.dishId, item.line)
                XCTAssertTrue(m.glossIsSuggested, item.line)
                XCTAssertGreaterThanOrEqual(m.verdict, rules.verdict, item.line)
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

    // MARK: Reason wording (the row title names the dish, so reasons never do)

    func testDishReasonTemplatesJoinAllergensAndNeverNameTheDish() {
        let all = AllergyProfile(allergens: [.crustacean, .wheat, .egg, .soy, .fish], severe: false)
        let r = ja.evaluate(line: "海老天ぷら", profile: all)
        let note = "The dipping sauce (tentsuyu) is made from soy sauce and fish stock, and the frying oil is often shared with fish items."
        XCTAssertEqual(r.reasons.filter { $0.source == .packContains }.map(\.evidence),
                       Array(repeating: "Usually made with shellfish, wheat and egg.", count: 3))
        XCTAssertEqual(r.reasons.filter { $0.source == .packOften }.map(\.evidence),
                       Array(repeating: "Often made with soy and fish. \(note)", count: 2))
        XCTAssertEqual(r.distinctReasons.map(\.evidence), ["Menu says 海老 = shrimp", "天ぷら (tempura) usually has wheat", "天ぷら (tempura batter) usually has egg",
                                                           "Usually made with shellfish, wheat and egg.",
                                                           "Often made with soy and fish. \(note)"])
        XCTAssertFalse(r.reasons.contains { [.packContains, .packOften].contains($0.source) && $0.evidence.contains(r.dish?.en ?? "-") }, "dish reasons never name the dish")
        XCTAssertEqual(Set(r.reasons.compactMap(\.allergen)), Set(all.allergens), "every allergen keeps its own reason")
    }

    func testListJoin() {
        XCTAssertEqual(VerdictEngine.list([.egg]), "egg")
        XCTAssertEqual(VerdictEngine.list([.egg, .wheat]), "egg and wheat")
        XCTAssertEqual(VerdictEngine.list([.egg, .wheat, .soy]), "egg, wheat and soy")
    }

    func testModelMatchReasonsSayAISuggested() {
        let rules = ja.evaluate(line: "茶わんむし風", profile: profile)
        let merged = ja.merge(rules, model: ModelLineMatch(dishId: "chawanmushi", englishName: "egg custard"),
                              candidates: ["chawanmushi"], route: .onDevice, profile: profile)
        XCTAssertTrue(merged.reasons.contains { $0.source == .modelContains && $0.evidence == "AI-suggested match. Usually made with egg and fish." })
    }

    func testRecipeReasonCreditsItsSource() {
        let rules = ja.evaluate(line: "胡麻和え", profile: profile)
        let ai = ja.mergeRecipe(rules, ingredients: ["egg yolk", "shrimp", "egg"], profile: profile)
        XCTAssertEqual(ai.distinctReasons.filter { $0.source == .cloudRecipe }.map(\.evidence),
                       ["Usually made with egg and shellfish, per the AI."])
        XCTAssertEqual(ai.reasons.filter { $0.source == .cloudRecipe }.compactMap(\.allergen), [.egg, .crustacean],
                       "one reason per allergen, first-seen order, no repeats")
        let wiki = ja.mergeRecipe(rules, ingredients: ["egg"], profile: profile, fromWikipedia: true)
        XCTAssertEqual(wiki.reasons.last?.evidence, "Usually made with egg, per Wikipedia.")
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
