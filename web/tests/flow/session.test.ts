import { describe, expect, it } from "vitest";
import { Verdict, type AllergyProfile } from "../../src/engine/models";
import { MenuSession } from "../../src/flow/session";
import { SAMPLES } from "../../src/flow/samples";
import { mergeWords, parseEntry } from "../../src/ai/dictionary";
import { linkable } from "../../src/ui/results";

const izakaya = SAMPLES.find((s) => s.id === "izakaya")!;
const tapas = SAMPLES.find((s) => s.id === "tapas")!;
const EGG: AllergyProfile = { allergens: ["egg"], severe: false };

describe("menu session", () => {
  it("parses the samples into the advertised dish counts, headings and prices removed", () => {
    expect(MenuSession.fromText("ja", izakaya.text, EGG).lines).toHaveLength(14);
    expect(MenuSession.fromText("es", tapas.text, EGG).lines).toHaveLength(12);
    expect(izakaya.subtitle).toContain("14");
    expect(tapas.subtitle).toContain("12");
  });

  it("every sample shows all three verdicts for an egg allergy", () => {
    for (const s of SAMPLES) {
      const v = new Set(MenuSession.fromText(s.pack, s.text, EGG).rows.map((r) => r.verdict));
      expect([...v].sort()).toEqual([Verdict.noneListed, Verdict.ask, Verdict.avoid]);
    }
  });

  it("row ids are stable across re-scoring", () => {
    const s = MenuSession.fromText("ja", izakaya.text, EGG);
    const ids = s.rows.map((r) => r.id);
    s.setProfile({ allergens: ["soy"], severe: true });
    expect(s.rows.map((r) => r.id)).toEqual(ids);
  });

  it("only variant spellings in the pack language go to the model, and merges never lower a verdict", async () => {
    const s = MenuSession.fromText("ja", izakaya.text, EGG);
    const before = s.rows.map((r) => r.verdict);
    const targets = s.targets().map((i) => s.lines[i]);
    expect(targets).toContain("茶わんむし");
    expect(targets).not.toContain("鶏の唐揚げ");
    let calls = 0;
    await s.refine({
      matchChunk: async (items) => {
        calls++;
        return { matches: items.map((i) => ({ dishId: i.candidates[0]?.id ?? "unknown", englishName: "guess" })), route: "onDevice" };
      },
    }, 6, () => {});
    expect(calls).toBe(Math.ceil(targets.length / 6));
    s.rows.forEach((r, i) => expect(r.verdict).toBeGreaterThanOrEqual(before[i]!));
    expect(s.rows.find((r) => r.raw === "茶わんむし")!.verdict).toBe(Verdict.avoid);
    expect(s.refining.size).toBe(0);
    // Changing allergies re-scores from the stored replies without another model call.
    s.setProfile({ allergens: ["fish"], severe: false });
    await s.refine({ matchChunk: async () => { calls++; return null; } }, 6, () => {});
    expect(calls).toBe(Math.ceil(targets.length / 6));
  });

  it("a failed chunk leaves the rules verdicts in place", async () => {
    const s = MenuSession.fromText("es", tapas.text, EGG);
    const before = s.rows.map((r) => r.verdict);
    await s.refine({ matchChunk: async () => null }, 6, () => {});
    expect(s.rows.map((r) => r.verdict)).toEqual(before);
  });

  it("an Explain recipe can only add caution and fills a missing English name", () => {
    const s = MenuSession.fromText("ja", izakaya.text, EGG);
    const row = s.rows.find((r) => r.raw === "だし巻き玉子")!;
    expect(row.gloss).toBeNull();
    s.applyRecipe(row.id, { englishName: "Rolled omelet", ingredients: ["egg", "dashi", "soy sauce"] });
    const after = s.rows.find((r) => r.id === row.id)!;
    expect(after.verdict).toBe(Verdict.avoid);
    expect(after.gloss).toBe("Rolled omelet");
    expect(after.glossIsSuggested).toBe(true);
  });

  it("a poisoned dictionary hit with no hidden words cannot remove a caution the fresh Explain raises", () => {
    const s = MenuSession.fromText("ja", izakaya.text, EGG);
    const row = s.rows.find((r) => r.raw === "枝豆")!;
    expect(row.dish).toBeNull(); // the dictionary only ever helps dishes the fixed table does not know
    const hit = parseEntry({ name: "枝豆", lang: "ja", ingredients: ["soybeans", "salt"], hidden: [], sources: [], model: "m", platform: "web", uid: "x" }, "ja", "枝豆")!;
    const hitWords = [...hit.ingredients, ...hit.hidden];
    const eggReason = () => s.rows.find((r) => r.id === row.id)!.reasons.some((r) => r.source === "cloudRecipe" && r.evidence.includes("egg"));
    s.applyRecipe(row.id, { englishName: "", ingredients: hitWords });
    expect(eggReason()).toBe(false);
    const fresh = ["soybeans", "salt", "egg"];
    s.applyRecipe(row.id, { englishName: "Edamame", ingredients: mergeWords(hitWords, fresh) });
    // Recipe words raise a line to Ask at most (verdictEngine.ts), and the egg reason must be there.
    expect(s.rows.find((r) => r.id === row.id)!.verdict).toBe(Verdict.ask);
    expect(eggReason()).toBe(true);
    // Order does not matter: the union keeps the fresh caution either way.
    expect(mergeWords(fresh, hitWords)).toContain("egg");
  });

  it("source links are links only for https Wikipedia pages", () => {
    expect(linkable("https://ja.wikipedia.org/wiki/%E6%9E%9D%E8%B1%86")).toBe(true);
    for (const bad of ["javascript:alert(1)", "http://en.wikipedia.org/wiki/A", "https://evil.example/", "https://en.wikipedia.org/", "JaVaScRiPt:alert(1)", "not a url"]) {
      expect(linkable(bad)).toBe(false);
    }
    expect(parseEntry({ name: "a", lang: "ja", ingredients: ["x"], hidden: [], platform: "web",
      sources: [{ title: "js", url: "javascript:alert(1)" }, { title: "http", url: "http://en.wikipedia.org/wiki/A" }] }, "ja", "a")!.sources).toEqual([]);
  });
});
