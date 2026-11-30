// @vitest-environment jsdom
import { describe, expect, it } from "vitest";
import { Verdict, type LineResult, type Reason } from "../../src/engine/models";
import { recipe, sourceLabel, type ExplainView } from "../../src/ui/results";

const WIKI = [{ title: "Takoyaki (Wikipedia)", url: "https://en.wikipedia.org/wiki/Takoyaki" }];
const line = (reasons: Reason[]): LineResult => ({
  id: "1", raw: "たこ焼き", gloss: null, glossIsSuggested: false, dish: null, verdict: Verdict.ask, reasons, route: "cloud",
});
const view = (x: Partial<ExplainView>): ExplainView => ({ status: "done", sources: WIKI, searchHtml: null, fromDictionary: false, ...x });
const text = (c: ReturnType<typeof recipe>) => (c instanceof HTMLElement ? c.textContent ?? "" : "");

describe("reason source captions", () => {
  it("names Platecard's dish list for the country", () => {
    expect(sourceLabel("packContains", "Japan", [])).toBe("Source: Platecard's Japan dish list");
    expect(sourceLabel("unknownDish", "Spain", [])).toBe("Source: Platecard's Spain dish list");
  });

  it("credits Wikipedia only when every source is a Wikipedia page", () => {
    expect(sourceLabel("cloudRecipe", "Japan", WIKI)).toBe("From the dish's Wikipedia page");
    expect(sourceLabel("cloudRecipe", "Japan", [...WIKI, { title: "x", url: "https://example.com/x" }])).toBe("From the usual recipe, an AI summary");
    expect(sourceLabel("cloudRecipe", "Japan", [])).toBe("From the usual recipe, an AI summary");
  });
});

describe("Usually made with", () => {
  it("lists the ingredients and marks the hidden ones", () => {
    const t = text(recipe(line([]), view({ ingredients: ["flour", "octopus"], hidden: ["dashi"] })));
    expect(t).toContain("Usually made with");
    expect(t).toContain("flour, octopus");
    expect(t).toContain("Often in the broth or sauce: dashi");
  });

  it("says so plainly when no listed allergen is in the recipe", () => {
    expect(text(recipe(line([]), view({ ingredients: ["rice"] })))).toContain("No listed allergens found in the usual recipe. Still ask.");
  });

  it("drops that line when a recipe word hit an allergen (the hit is its own reason above)", () => {
    const hit: Reason = { allergen: "egg", source: "cloudRecipe", evidence: "Usually made with egg" };
    expect(text(recipe(line([hit]), view({ ingredients: ["egg", "flour"] })))).not.toContain("No listed allergens");
  });

  it("shows nothing before Explain found any words", () => {
    expect(recipe(line([]), view({}))).toBeNull();
  });
});
