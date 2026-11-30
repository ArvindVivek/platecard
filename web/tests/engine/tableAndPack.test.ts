import { describe, expect, it } from "vitest";
import { ALLERGEN_FILE, PACKS } from "../../src/engine/data";
import { ALLERGEN_IDS } from "../../src/engine/models";
import { allHeadings, es, ja, packFileBytes, table } from "./support";

describe("AllergenTable", () => {
  it("testTableLoadsWithAllThreeLanguages", () => {
    const langs = new Set(ALLERGEN_FILE.terms.map((t) => t.lang));
    expect(langs).toEqual(new Set(["ja", "es", "en"]));
    expect(ALLERGEN_FILE.terms.length).toBeGreaterThan(500);
  });

  it("testEveryTermMapsToAnAllergenAndHasEnglish", () => {
    for (const t of ALLERGEN_FILE.terms) {
      expect(t.allergens.length > 0, `${t.term} maps to no allergen`).toBe(true);
      expect(t.en.length > 0, `${t.term} has no English meaning`).toBe(true);
      expect(t.term.trim().length > 0).toBe(true);
    }
  });

  it("testJapaneseTermsAreSubstringMatched", () => {
    for (const t of ALLERGEN_FILE.terms.filter((x) => x.lang === "ja")) {
      expect(t.wordBoundary, `${t.term}: Japanese has no spaces, so word boundaries never match`).toBe(false);
    }
  });

  it("testScanFindsShrimpInJapanese", () => {
    const hits = table.scan("海老天ぷら");
    expect(hits.some((h) => h.entry.allergens.includes("crustacean") && h.entry.strength === "direct")).toBe(true);
  });

  it("testScanFindsEggInSpanish", () => {
    const hits = table.scan("Flan de huevo");
    expect(hits.some((h) => h.entry.allergens.includes("egg"))).toBe(true);
  });

  it("testWordBoundaryStopsPartialSpanishHits", () => {
    // "huevo" must not fire inside an unrelated longer word.
    const hits = table.scan("huevones");
    expect(hits.some((h) => h.entry.term === "huevo")).toBe(false);
  });
});

describe("Pack", () => {
  it("testBothPacksLoadWithForty", () => {
    expect(ja.dishes.length).toBe(40);
    expect(es.dishes.length).toBe(40);
    expect(ja.country).toBe("Japan");
    expect(es.country).toBe("Spain");
  });

  it("testDishIdsAreUnique", () => {
    for (const pack of [ja, es]) {
      const ids = pack.dishes.map((d) => d.id);
      expect(ids.length, `duplicate dish id in ${pack.id}`).toBe(new Set(ids).size);
    }
  });

  it("testEveryPhraseTemplateHasThePlaceholder", () => {
    for (const pack of [ja, es]) {
      for (const t of [pack.phrases.contains, pack.phrases.sharedOil, pack.phrases.without]) {
        expect(t.includes("{allergen}"), `${pack.id}: ${t}`).toBe(true);
      }
    }
  });

  it("testEveryAllergenHasALocalName", () => {
    for (const pack of [ja, es]) {
      for (const a of ALLERGEN_IDS) {
        expect(pack.phrases.allergenNames[a], `${pack.id} lacks ${a}`).not.toBeUndefined();
        expect(pack.phrases.allergenNames[a], `${pack.id} lacks ${a}`).not.toBeNull();
      }
    }
  });

  it("testOftenAllergensAreExplained", () => {
    for (const pack of [ja, es]) {
      for (const d of pack.dishes.filter((x) => x.often.length > 0)) {
        expect(d.noteEn.length > 0, `${d.id} has often-allergens but no note`).toBe(true);
      }
    }
  });

  it("testSummariesListBothPacks", () => {
    // PackStore.summaries: bundled ids in order, with dish count and size in KB.
    const s = Object.keys(PACKS).map((id) => ({
      id,
      dishCount: PACKS[id as keyof typeof PACKS].dishes.length,
      sizeKB: Math.max(1, Math.floor(packFileBytes(id) / 1024)),
    }));
    expect(s.map((x) => x.id)).toEqual(["ja", "es"]);
    expect(s.every((x) => x.sizeKB >= 1 && x.dishCount === 40)).toBe(true);
  });

  it("testAllHeadingsMixLanguages", () => {
    const h = allHeadings();
    expect(h.includes("お品書き")).toBe(true);
    expect(h.includes("menu del dia") || h.includes("menú del día")).toBe(true);
  });
});
