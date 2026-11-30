// Contract C: the allergy profile never reaches any model. Every prompt is built from menu text and
// dish-list names only, so it must be byte-identical whatever the diner is allergic to.
import { describe, expect, it } from "vitest";
import { PACKS } from "../../src/engine/data";
import type { MatchItem } from "../../src/engine/matchPrompt";
import { ALLERGEN_IDS, ENGLISH_NAME, EMPTY_PROFILE, type AllergyProfile } from "../../src/engine/models";
import { questions } from "../../src/engine/staffCard";
import {
  EXPLAIN_INSTRUCTIONS, explainPayload, MATCH_INSTRUCTIONS, matchPayload, READ_INSTRUCTIONS, READ_PROMPT,
} from "../../src/ai/requests";
import { MenuSession } from "../../src/flow/session";
import { SAMPLES } from "../../src/flow/samples";

const EVERYTHING: AllergyProfile = { allergens: [...ALLERGEN_IDS], severe: true };
const PEANUT: AllergyProfile = { allergens: ["peanut", "treeNut", "crustacean"], severe: false };

/** Runs a sample through the session and returns every text that would be sent to a model. */
async function promptsFor(sampleId: string, profile: AllergyProfile): Promise<string[]> {
  const sample = SAMPLES.find((s) => s.id === sampleId)!;
  const session = MenuSession.fromText(sample.pack, sample.text, profile);
  const sent: string[] = [READ_INSTRUCTIONS, READ_PROMPT, MATCH_INSTRUCTIONS, EXPLAIN_INSTRUCTIONS];
  await session.refine({
    matchChunk: async (items: MatchItem[]) => {
      sent.push(matchPayload(items));
      return { matches: items.map((i) => ({ dishId: i.candidates[0]?.id ?? "unknown", englishName: "x" })), route: "cloud" };
    },
  }, 6, () => {});
  for (const line of session.lines) sent.push(explainPayload(line, session.pack.country));
  return sent;
}

describe("no prompt carries the allergy profile", () => {
  for (const sample of SAMPLES) {
    it(`${sample.title}: prompts are identical for any profile`, async () => {
      const none = await promptsFor(sample.id, EMPTY_PROFILE);
      expect(none.length).toBeGreaterThan(5);
      expect(await promptsFor(sample.id, EVERYTHING)).toEqual(none);
      expect(await promptsFor(sample.id, PEANUT)).toEqual(none);
    });

    it(`${sample.title}: no prompt names a profile allergen or a staff question`, async () => {
      const text = (await promptsFor(sample.id, EVERYTHING)).join("\n");
      // Profile ids that are not ordinary words could only come from the profile.
      for (const id of ["treeNut", "crustacean", "mollusc"]) expect(text).not.toContain(id);
      for (const id of ALLERGEN_IDS) {
        // Picker labels such as "Tree nuts" or "Shellfish (shrimp, crab)"; plain words like "Egg"
        // also name dishes ("Egg custard"), so only labels that no dish list uses are checked.
        const label = ENGLISH_NAME[id];
        const inPacks = Object.values(PACKS).some((p) => p.dishes.some((d) => d.en.includes(label)));
        if (!inPacks) expect(text).not.toContain(label);
      }
      for (const pack of Object.values(PACKS)) {
        for (const q of questions([...ALLERGEN_IDS], pack.phrases, true)) expect(text).not.toContain(q.local);
      }
      // The match instructions say "Do not mention allergens"; no payload may mention them.
      expect(text.replace(MATCH_INSTRUCTIONS, "").toLowerCase()).not.toContain("allerg");
    });
  }

  it("Explain sends only the dish name and the country", () => {
    expect(explainPayload("唐揚げ", "Japan")).toBe('Typical recipe for the dish named "唐揚げ" in Japan.');
  });
});
