import { describe, expect, it } from "vitest";
import { Verdict, type AllergyProfile } from "../../src/engine/models";
import { MenuSession } from "../../src/flow/session";
import { SAMPLES } from "../../src/flow/samples";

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
});
