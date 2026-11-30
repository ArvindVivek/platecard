import { describe, expect, it } from "vitest";
import { distance, THRESHOLD } from "../../src/engine/fuzzyMatcher";
import { dishLines } from "../../src/engine/menuLineParser";
import { cares, distinctReasons, EMPTY_PROFILE, matters, Verdict, VERDICTS, type AllergyProfile } from "../../src/engine/models";
import { allergenList } from "../../src/engine/verdictEngine";
import {
  allHeadings, engineFor, esEngine, fixtureLines, isSubset, ja, jaEngine, probeProfile as profile,
  recorded, recordedMatches,
} from "./support";

function verdict(line: string, p?: AllergyProfile) {
  return engineFor(line).evaluate(line, p ?? profile);
}

describe("VerdictEngine", () => {
  // The recorded probe menu, fish + shellfish + egg profile

  it("testProbeMenuVerdicts", () => {
    const lines = dishLines(fixtureLines("ocr-ios27.2-sim.txt"), allHeadings());
    const got = Object.fromEntries(lines.map((l) => [l, verdict(l).verdict]));
    const expected: Record<string, Verdict> = {
      "揚げ出し豆腐": Verdict.ask, // dashi broth is often fish
      "鶏の唐揚げ": Verdict.ask, // batter often has egg
      "海老天ぷら": Verdict.avoid, // 海老 = shrimp, written on the menu
      "茶碗蒸し": Verdict.avoid, // egg custard
      "胡麻和え": Verdict.noneListed, // sesame and soy only
      "味噌ラーメン": Verdict.ask, // egg and fish stock often
      "Gambas al ajillo": Verdict.avoid, // gambas = shrimp
      "Tortilla espanola": Verdict.avoid, // egg
      "Croquetas de jamon": Verdict.avoid, // egg in the coating
      "Pulpo a la gallega": Verdict.noneListed,
      "Ensalada con nueces": Verdict.noneListed,
      "Flan de huevo": Verdict.avoid, // huevo = egg
    };
    expect(got).toEqual(expected);
  });

  it("testAvoidReasonQuotesTheMenu", () => {
    const r = verdict("海老天ぷら");
    expect(r.reasons.some((x) => x.source === "menuText" && x.allergen === "crustacean")).toBe(true);
    expect(r.reasons.some((x) => x.evidence.includes("海老"))).toBe(true);
  });

  it("testEggDropSoupIsAvoidFromTheTableAlone", () => {
    // かき玉汁 is not a pack dish; 玉 means egg here and the table must say so without the model.
    const r = verdict("かき玉汁");
    expect(r.verdict).toBe(Verdict.avoid);
    expect(r.reasons[0]?.evidence).toBe("Menu says かき玉 = egg");
  });

  it("testEggCompoundsHitAndOnionDoesNot", () => {
    const eggOnly: AllergyProfile = { allergens: ["egg"], severe: false };
    for (const line of ["かきたまうどん", "玉とじ丼", "カツ卵とじ", "温玉のせ", "味玉ラーメン", "目玉焼き", "天津飯", "親子煮"]) {
      expect(verdict(line, eggOnly).reasons.some((r) => r.allergen === "egg"), line).toBe(true);
    }
    // A bare 玉 is never a term: 玉ねぎ is onion and 玉こんにゃく is konjac.
    for (const line of ["玉ねぎ", "玉ねぎのサラダ", "玉こんにゃく"]) {
      expect(verdict(line, eggOnly).reasons.some((r) => r.allergen === "egg"), line).toBe(false);
    }
  });

  it("testDashiDishesAskAFishAllergicUser", () => {
    // Bonito dashi is the base of all of these, in every common spelling.
    const fishOnly: AllergyProfile = { allergens: ["fish"], severe: false };
    for (const line of ["茶碗蒸し", "茶わん蒸し", "茶わんむし", "ちゃわんむし", "だし巻き玉子", "かき玉汁",
      "揚げ出し豆腐", "みそ汁", "味噌汁", "お吸い物", "きつねうどん", "ざるそば", "天ぷら蕎麦"]) {
      const r = verdict(line, fishOnly);
      expect(r.verdict, line).toBeGreaterThanOrEqual(Verdict.ask);
      expect(r.reasons.some((x) => x.allergen === "fish"), line).toBe(true);
    }
  });

  it("testKnownDishGetsEnglishName", () => {
    const r = verdict("茶碗蒸し");
    expect(r.dish?.id).toBe("chawanmushi");
    expect(r.gloss).not.toBeNull();
    expect(r.glossIsSuggested).toBe(false);
    expect(r.route).toBe("rules");
  });

  it("testUnknownDishIsAsk", () => {
    const r = verdict("店長の気まぐれ");
    expect(r.dish).toBeNull();
    expect(r.verdict).toBe(Verdict.ask);
    expect(r.reasons.some((x) => x.source === "unknownDish")).toBe(true);
  });

  it("testNoVerdictIsEverSafe", () => {
    // There is no "safe" case to return; the lowest verdict is noneListed.
    expect(VERDICTS).toEqual([Verdict.noneListed, Verdict.ask, Verdict.avoid]);
    expect(Math.min(...VERDICTS)).toBe(Verdict.noneListed);
  });

  it("testEmptyProfileNeverAvoids", () => {
    const r = verdict("海老天ぷら", EMPTY_PROFILE);
    expect(r.verdict).toBe(Verdict.noneListed);
  });

  // Profile rules

  it("testSevereRaisesNoneListedToAsk", () => {
    const severe: AllergyProfile = { allergens: ["fish", "crustacean", "egg"], severe: true };
    const r = verdict("胡麻和え", severe);
    expect(r.verdict).toBe(Verdict.ask);
    expect(r.reasons.some((x) => x.source === "crossContact")).toBe(true);
  });

  it("testSevereDoesNotLowerAvoid", () => {
    const severe: AllergyProfile = { allergens: ["crustacean"], severe: true };
    expect(verdict("海老天ぷら", severe).verdict).toBe(Verdict.avoid);
  });

  it("testWheatMattersToGluten", () => {
    expect(matters("wheat", "gluten")).toBe(true);
    const gluten: AllergyProfile = { allergens: ["gluten"], severe: false };
    expect(cares(gluten, "wheat")).toBe(true);
    expect(verdict("鶏の唐揚げ", gluten).verdict, "karaage batter is wheat").toBe(Verdict.avoid);
  });

  it("testFuzzyMatchAbsorbsOCRSlips", () => {
    const m = esEngine.matcher;
    expect(m.match("Tortilla esparola")?.dish.id).toBe("tortilla-espanola");
    expect(m.match("Croquetas de jamon")?.dish.id).toBe("croquetas-de-jamon");
    expect(m.match("Croquetas de jamón")?.distance).toBe(0);
  });

  it("testFuzzyMatchRejectsUnrelatedText", () => {
    expect(esEngine.matcher.match("Hamburguesa americana")).toBeNull();
  });

  it("testContainedNameScoresByCoverage", () => {
    const d = distance("gambas al ajillo con pan", "gambas al ajillo");
    expect(d).toBeGreaterThan(0);
    expect(d).toBeLessThanOrEqual(THRESHOLD);
  });

  it("testCandidatesAreBestFirstAndCapped", () => {
    const c = jaEngine.matcher.candidates("えび天ぷら", 5);
    expect(c.length).toBeLessThanOrEqual(5);
    expect(c[0]?.dish.id).toBe("ebi-tempura");
    const ds = c.map((x) => x.distance);
    expect(ds).toEqual([...ds].sort((a, b) => a - b));
  });
});

/** The core safety property: a model can only ADD caution. */
describe("UpgradeOnlyMerge", () => {
  const ja_ = jaEngine;

  it("testModelNeverDowngradesAvoid", () => {
    const rules = ja_.evaluate("海老天ぷら", profile);
    expect(rules.verdict).toBe(Verdict.avoid);
    // Model wrongly picks a sesame dish and calls it seaweed.
    const merged = ja_.merge(rules, { dishId: "goma-ae", englishName: "seaweed tempura" }, ["goma-ae"], "onDevice", profile);
    expect(merged.verdict).toBe(Verdict.avoid);
    expect(isSubset(rules.reasons, merged.reasons), "no rules reason may be removed").toBe(true);
    expect(merged.gloss, "the pack's English name beats the model's").toBe(rules.gloss);
  });

  /** Spec change (team lead, 2026-11-28): the model never supplies a dish name on its own.
   * An "unknown" pick leaves the line untranslated. */
  it("testUnknownKeepsAskAndAddsNoName", () => {
    const rules = ja_.evaluate("店長の気まぐれ", profile);
    const merged = ja_.merge(rules, { dishId: "unknown", englishName: "chef's special" }, ["karaage"], "onDevice", profile);
    expect(merged.verdict).toBe(Verdict.ask);
    expect(merged.reasons).toEqual(rules.reasons);
    expect(merged.gloss).toBeNull();
    expect(merged.dish).toBeNull();
  });

  // Dish identity (language gate and lexical check)

  /** Recorded app run: on-device model matched every Spanish line to a Japanese dish
   * ("Pulpo a la gallega" -> karaage, "Japanese fried chicken"). */
  it("testPulpoAgainstJapanPackGetsNoTranslation", () => {
    const run = recordedMatches("app-match-ja-pack-ios27.2-sim.json");
    const pulpo = run.items.find((i) => i.line === "Pulpo a la gallega");
    expect(pulpo).toBeDefined();
    if (!pulpo) return;
    expect(pulpo.dishId).toBe("karaage");
    expect(ja_.fits(pulpo.line)).toBe(false);
    const rules = ja_.evaluate(pulpo.line, profile);
    expect(rules.gloss).toBeNull();
    expect(rules.dish).toBeNull();
    const merged = ja_.merge(rules, { dishId: pulpo.dishId, englishName: pulpo.englishName }, [pulpo.dishId], "onDevice", profile);
    expect(merged.gloss, "no wrong dish name").toBeNull();
    expect(merged.dish).toBeNull();
    expect(merged.reasons, "a dish from another language adds nothing").toEqual(rules.reasons);
    expect(merged.verdict).toBe(rules.verdict);
  });

  /** Every recorded cross-language pick: no name, no identity, no new reasons, verdict unchanged. */
  it("testNoRecordedCrossLanguagePickGivesAnIdentity", () => {
    const run = recordedMatches("app-match-ja-pack-ios27.2-sim.json");
    expect(run.items.length).toBe(6);
    for (const item of run.items) {
      const rules = ja_.evaluate(item.line, profile);
      const m = ja_.merge(rules, { dishId: item.dishId, englishName: item.englishName }, [item.dishId], "onDevice", profile);
      expect(m.gloss, item.line).toBeNull();
      expect(m.dish, item.line).toBeNull();
      expect(m.reasons, item.line).toEqual(rules.reasons);
    }
  });

  /** The demo menu's model beat: the app sends exactly the four respelled dishes and the two
   * non-pack lines to the model (lines are as the app printed them after OCR and price strip). */
  it("testDemoMenuSendsOnlyNonExactJapaneseLinesToTheModel", () => {
    const lines = fixtureLines("ocr-demo-menu-ios27.2-sim.txt");
    expect(lines.length).toBe(17);
    const targets = lines.filter((l) => ja_.fits(l) && (ja_.matcher.match(l)?.distance ?? 1) > 0);
    expect(targets).toEqual(["茶わんむし", "濃厚とんこつらぁめん", "季節の天ぷら盛り", "だし巻き玉子", "かき玉汁", "季節の炊き合わせ"]);
  });

  it("testDemoMenuRecordedPicksNameRespellingsAndOnlyGuessTheUnknownLines", () => {
    const run = recordedMatches("app-match-demo-menu-ios27.2-sim.json");
    expect(run.items.length).toBe(6);
    // Picks that share too little with their line: they may add caution but never a name.
    const guesses = new Set(["季節の天ぷら盛り", "かき玉汁", "季節の炊き合わせ"]);
    for (const item of run.items) {
      const rules = ja_.evaluate(item.line, profile);
      // OCR kept the small ぁ this time, which puts らぁめん past the spelling matcher's
      // threshold, so every line here needs the model to be named.
      expect(rules.dish, `${item.line} must need the model`).toBeNull();
      const m = ja_.merge(
        rules, { dishId: item.dishId, englishName: item.englishName },
        ja_.matcher.candidates(item.line).map((c) => c.dish.id), "onDevice", profile,
      );
      expect(m.verdict, item.line).toBeGreaterThanOrEqual(rules.verdict);
      if (guesses.has(item.line)) {
        expect(m.gloss, `${item.line}: an unconfirmed pick never gets a name`).toBeNull();
        expect(m.dish, item.line).toBeNull();
      } else {
        expect(m.dish?.id, item.line).toBe(item.dishId);
        expect(m.gloss, item.line).toBe(m.dish?.en);
        expect(m.glossIsSuggested, "only a model-supplied name is marked suggested").toBe(rules.dish === null);
        expect(m.reasons.some((r) => r.source === "unknownDish"),
          `${item.line}: a named dish must not still say it is not in the list`).toBe(false);
        expect(m.reasons[0]?.allergen, item.line).not.toBeNull();
        expect(m.reasons[0]?.allergen, item.line).not.toBeUndefined();
      }
      switch (item.line) {
        case "かき玉汁":
          // The table settles egg-drop soup; the curry guess cannot soften or lead it.
          expect(rules.verdict).toBe(Verdict.avoid);
          expect(m.verdict).toBe(Verdict.avoid);
          expect(m.reasons[0]?.evidence).toBe("Menu says かき玉 = egg");
          break;
        case "季節の炊き合わせ":
          expect(rules.verdict, "no table term and not in the list").toBe(Verdict.ask);
          expect(m.verdict, "an unconfirmed guess is capped at ASK").toBe(Verdict.ask);
          expect(m.reasons[0]?.evidence.startsWith("AI guess, not confirmed: may have") ?? false,
            "the row shows its first reason: the specific guess, ahead of the generic one").toBe(true);
          expect(m.reasons.some((r) => r.source === "unknownDish"), "still says it is not in the list").toBe(true);
          break;
        default:
          break;
      }
    }
  });

  /** The real cloud run (Gemini via Firebase AI Logic) on the demo menu: the four respellings
   * are named, and "unknown" leaves the rules' verdict exactly as it was. */
  it("testCloudRecordedPicksNameAllRespellingsAndLeaveUnknownsToTheRules", () => {
    const run = recordedMatches("app-match-demo-menu-cloud-gemini-4-hydrogen.json");
    expect(run.items.length).toBe(6);
    for (const item of run.items) {
      const rules = ja_.evaluate(item.line, profile);
      const m = ja_.merge(
        rules, { dishId: item.dishId, englishName: item.englishName },
        ja_.matcher.candidates(item.line).map((c) => c.dish.id), "cloud", profile,
      );
      if (item.dishId === "unknown") {
        expect(m.gloss, item.line).toBeNull();
        expect(m.verdict, item.line).toBe(rules.verdict);
        expect(m.reasons[0]?.evidence, item.line).toBe(rules.reasons[0]?.evidence);
      } else {
        expect(m.dish?.id, item.line).toBe(item.dishId);
        expect(m.glossIsSuggested, item.line).toBe(true);
        expect(m.verdict, item.line).toBeGreaterThanOrEqual(rules.verdict);
      }
    }
  });

  it("testSameLanguageUnrelatedPickAddsAskButNoName", () => {
    const rules = ja_.evaluate("店長の気まぐれ", profile);
    const merged = ja_.merge(rules, { dishId: "chawanmushi", englishName: "egg custard" }, ["chawanmushi"], "onDevice", profile);
    expect(merged.gloss).toBeNull();
    expect(merged.dish).toBeNull();
    expect(merged.verdict, "an unconfirmed pick may add caution, capped at ASK").toBe(Verdict.ask);
    expect(merged.reasons.some((r) => r.source === "modelMatch" && r.allergen === "egg")).toBe(true);
    expect(merged.reasons.some((r) => r.evidence.includes("custard")), "no dish identity in reasons").toBe(false);
  });

  it("testCorroboratedPickGetsThePackName", () => {
    const rules = ja_.evaluate("茶わんむし風", profile);
    const merged = ja_.merge(rules, { dishId: "chawanmushi", englishName: "whatever" }, ["chawanmushi"], "onDevice", profile);
    expect(merged.dish?.id).toBe("chawanmushi");
    expect(merged.gloss).toBe(ja.dishes.find((d) => d.id === "chawanmushi")?.en);
    expect(merged.glossIsSuggested).toBe(true);
  });

  it("testLanguageGate", () => {
    expect(ja_.fits("海老天ぷら")).toBe(true);
    expect(ja_.fits("Gambas al ajillo")).toBe(false);
    expect(esEngine.fits("Gambas al ajillo")).toBe(true);
    expect(esEngine.fits("海老天ぷら")).toBe(false);
  });

  it("testInventedIdIsIgnored", () => {
    const rules = ja_.evaluate("店長の気まぐれ", profile);
    const merged = ja_.merge(rules, { dishId: "safe-salad", englishName: "salad" }, ["karaage"], "cloud", profile);
    expect(merged.verdict).toBe(rules.verdict);
    expect(merged.reasons).toEqual(rules.reasons);
    expect(merged.dish).toBeNull();
  });

  it("testIdOutsideTheOfferedCandidatesIsIgnored", () => {
    const rules = ja_.evaluate("店長の気まぐれ", profile);
    // A real pack id, but not one offered for this line.
    const merged = ja_.merge(rules, { dishId: "chawanmushi", englishName: "egg custard" }, ["karaage"], "onDevice", profile);
    expect(merged.reasons).toEqual(rules.reasons);
  });

  it("testModelPickCanRaiseToAvoid", () => {
    const rules = ja_.evaluate("茶わんむし風", profile);
    const merged = ja_.merge(rules, { dishId: "chawanmushi", englishName: "egg custard" }, ["chawanmushi"], "onDevice", profile);
    expect(merged.verdict).toBe(Verdict.avoid);
    expect(merged.reasons.some((r) => r.source === "modelContains")).toBe(true);
    expect(merged.route).toBe("onDevice");
  });

  /** Exhaustive: every Japan dish line merged with every possible pick, for several profiles. */
  it("testMergeIsMonotoneForEveryDishAndPick", () => {
    const profiles: AllergyProfile[] = [
      profile, EMPTY_PROFILE,
      { allergens: ["soy", "wheat"], severe: false },
      { allergens: ["sesame", "milk"], severe: true },
    ];
    const ids = [...ja.dishes.map((d) => d.id), "unknown", "invented-id"];
    for (const p of profiles) {
      for (const d of ja.dishes) {
        const rules = ja_.evaluate(d.names[0]!, p);
        for (const id of ids) {
          const m = ja_.merge(rules, { dishId: id, englishName: "x" }, [id], "onDevice", p);
          expect(m.verdict, `${d.id} + ${id}`).toBeGreaterThanOrEqual(rules.verdict);
          expect(isSubset(rules.reasons, m.reasons), `${d.id} + ${id}`).toBe(true);
        }
      }
    }
  });

  it("testRecipeRaisesToAskAtMost", () => {
    const rules = ja_.evaluate("胡麻和え", profile);
    expect(rules.verdict).toBe(Verdict.noneListed);
    const merged = ja_.mergeRecipe(rules, ["sesame", "egg yolk", "shrimp"], profile);
    expect(merged.verdict, "a typical recipe is not this kitchen's recipe").toBe(Verdict.ask);
    expect(merged.reasons.some((r) => r.source === "cloudRecipe")).toBe(true);
    expect(merged.route).toBe("cloud");
  });

  it("testRecipeReasonIsOneSentenceCreditingItsSource", () => {
    const rules = ja_.evaluate("胡麻和え", profile);
    const ai = ja_.mergeRecipe(rules, ["sesame", "egg yolk", "shrimp", "egg"], profile);
    const added = ai.reasons.filter((r) => r.source === "cloudRecipe");
    expect(added.map((r) => r.allergen), "one reason per allergen, first-seen order").toEqual(["egg", "crustacean"]);
    expect(new Set(added.map((r) => r.evidence))).toEqual(new Set(["Usually made with egg and shellfish, per the AI."]));
    expect(distinctReasons(ai).filter((r) => r.source === "cloudRecipe")).toHaveLength(1);
    const wiki = ja_.mergeRecipe(rules, ["egg"], profile, true);
    expect(wiki.reasons.find((r) => r.source === "cloudRecipe")?.evidence).toBe("Usually made with egg, per Wikipedia.");
  });

  it("testDishReasonsNeverNameTheDish", () => {
    const r = verdict("鶏の唐揚げ");
    const dish = r.dish!;
    for (const x of r.reasons) expect(x.evidence.includes(dish.en), x.evidence).toBe(false);
    expect(r.reasons.find((x) => x.source === "packOften")?.evidence.startsWith("Often made with egg.")).toBe(true);
    const m = ja_.merge(ja_.evaluate("茶わんむし", profile), { dishId: "chawanmushi", englishName: "" }, ["chawanmushi"], "onDevice", profile);
    expect(m.reasons.find((x) => x.source === "modelContains")?.evidence).toMatch(/^AI-suggested match\. Usually made with /);
  });

  it("allergensIn names the profile allergens one ingredient word holds", () => {
    expect(ja_.allergensIn("egg yolk", profile)).toEqual(["egg"]);
    expect(ja_.allergensIn("matcha", profile)).toEqual([]);
  });

  it("testAllergenListJoinsWithoutOxfordComma", () => {
    expect(allergenList([])).toBe("");
    expect(allergenList(["egg"])).toBe("egg");
    expect(allergenList(["egg", "wheat"])).toBe("egg and wheat");
    expect(allergenList(["egg", "wheat", "soy"])).toBe("egg, wheat and soy");
  });

  it("testRecipeNeverLowersAvoid", () => {
    const rules = ja_.evaluate("海老天ぷら", profile);
    const merged = ja_.mergeRecipe(rules, ["rice"], profile);
    expect(merged.verdict).toBe(Verdict.avoid);
  });

  it("testEmptyRecipeKeepsVerdict", () => {
    const rules = ja_.evaluate("揚げ出し豆腐", profile);
    expect(ja_.mergeRecipe(rules, [], profile).verdict).toBe(rules.verdict);
  });

  // Recorded model output

  /** The probe's free extraction called 海老 "seaweed". Feeding every recorded answer through the
   * merge as an unknown pick must leave every rules verdict and reason in place. */
  it("testRecordedProbeOutputsCannotLowerAnyVerdict", () => {
    for (const file of ["probe-ondevice-ios27.2-sim.json", "probe-ondevice-chunked-ios27.2-sim.json"]) {
      const run = recorded(file);
      expect(run.items.length).toBe(12);
      for (const item of run.items) {
        const engine = engineFor(item.line);
        const rules = engine.evaluate(item.line, profile);
        const m = engine.merge(rules, { dishId: "unknown", englishName: item.englishName }, [], "onDevice", profile);
        expect(m.verdict, item.line).toBe(rules.verdict);
        const r = engine.mergeRecipe(rules, item.listedIngredients, profile);
        expect(r.verdict, item.line).toBeGreaterThanOrEqual(rules.verdict);
      }
    }
  });

  it("testSeaweedMistakeStillAvoids", () => {
    const run = recorded("probe-ondevice-ios27.2-sim.json");
    const item = run.items.find((i) => i.line === "海老天ぷら");
    expect(item).toBeDefined();
    if (!item) return;
    expect(item.englishName).toBe("seaweed tempura");
    const rules = ja_.evaluate(item.line, profile);
    const r = ja_.mergeRecipe(rules, item.listedIngredients, profile);
    expect(r.verdict).toBe(Verdict.avoid);
  });
});
