// @vitest-environment jsdom
import { describe, expect, it } from "vitest";
import { Verdict, type LineResult, type Reason } from "../../src/engine/models";
import { recipe, sentPanel, sourceLabel, type ExplainView } from "../../src/ui/results";
import type { SentEntry } from "../../src/ai/sentLog";

const MINE = ["egg"] as const;
const WIKI = [{ title: "Takoyaki (Wikipedia)", url: "https://en.wikipedia.org/wiki/Takoyaki" }];
const line = (reasons: Reason[]): LineResult => ({
  id: "1", raw: "たこ焼き", gloss: null, glossIsSuggested: false, dish: null, verdict: Verdict.ask, reasons, route: "cloud",
});
const view = (x: Partial<ExplainView>): ExplainView => ({ status: "done", sources: WIKI, searchHtml: null, fromDictionary: false, ...x });
const text = (c: ReturnType<typeof recipe>) => (c instanceof HTMLElement ? c.textContent ?? "" : "");

describe("reason source captions", () => {
  it("names Platecard's dish list for the country", () => {
    expect(sourceLabel("packContains", "Japan")).toBe("Source: Platecard's Japan dish list");
    expect(sourceLabel("unknownDish", "Spain")).toBe("Source: Platecard's Spain dish list");
  });

  it("leaves the Wikipedia or AI credit to the reason sentence itself", () => {
    expect(sourceLabel("cloudRecipe", "Japan")).toBe("Source: the usual recipe for this dish");
  });
});

describe("What the AI saw", () => {
  const entry = (where: SentEntry["where"]): SentEntry => ({ id: 1, task: "Match", where, at: new Date(0), ms: 1200, text: "PROMPT TEXT" });
  it("titles on-device work 'What the AI saw' and keeps the lock and where lines visible", () => {
    const p = sentPanel([entry("onDevice")], "onDevice", "Japan");
    expect(p.querySelector("h3")?.textContent).toBe("What the AI saw");
    expect(p.textContent).toContain("Your allergies: never sent.");
    expect(p.textContent).toContain("Stayed on this device");
  });

  it("keeps 'What was sent' when a call went to Google", () => {
    expect(sentPanel([entry("onDevice"), entry("cloud")], "cloud", "Japan").querySelector("h3")?.textContent).toBe("What was sent");
  });

  it("collapses the exact text behind 'Show the exact text', closed by default", () => {
    const d = sentPanel([entry("cloud")], "cloud", "Japan").querySelector("details");
    expect(d?.open).toBe(false);
    expect(d?.querySelector("summary")?.textContent).toBe("Show the exact text");
    expect(d?.querySelector("pre")?.textContent).toBe("PROMPT TEXT");
  });
});

describe("Usually made with", () => {
  it("lists the ingredients and marks the hidden ones", () => {
    const t = text(recipe(line([]), view({ ingredients: ["flour", "octopus"], hidden: ["dashi"] }), MINE));
    expect(t).toContain("Usually made with");
    expect(t).toContain("flour, octopus");
    expect(t).toContain("Often in the broth or sauce: dashi");
  });

  it("names only your allergies when none is in the recipe, so soybeans never read as soy-free", () => {
    const t = text(recipe(line([]), view({ ingredients: ["soybeans", "salt"] }), ["egg", "crustacean"]));
    expect(t).toContain("None of your allergies (egg and shellfish) are in the usual recipe. Still ask.");
    expect(t).not.toContain("No listed allergens");
  });

  it("drops the dish's own name and water from the ingredients", () => {
    const edamame: LineResult = { ...line([]), raw: "枝豆", gloss: "Edamame" };
    const t = text(recipe(edamame, view({ ingredients: ["soybeans", "salt", "edamame", "Water", "hot water", "枝豆"] }), MINE));
    expect(t).toContain("soybeans, salt");
    expect(t).not.toMatch(/edamame|water|枝豆/i);
  });

  it("drops that line when a recipe word hit an allergen (the hit is its own reason above)", () => {
    const hit: Reason = { allergen: "egg", source: "cloudRecipe", evidence: "Usually made with egg, per Wikipedia." };
    expect(text(recipe(line([hit]), view({ ingredients: ["egg", "flour"] }), MINE))).not.toContain("None of your allergies");
  });

  it("shows nothing before Explain found any words", () => {
    expect(recipe(line([]), view({}), MINE)).toBeNull();
  });
});
