// Port of App/Core/VerdictEngine.swift. The rules pass (always runs, instant, offline) and the
// upgrade-only merge for model output. There is no "safe" verdict: the best a line can get is
// `noneListed` ("No listed allergens — still ask").
import type { AllergenTable } from "./allergenTable";
import { FuzzyMatcher } from "./fuzzyMatcher";
import {
  cares, maxVerdict, shortName, Verdict,
  type AllergenID, type AllergyProfile, type DestinationPack, type LineResult, type ModelLineMatch, type PackDish,
  type Reason, type ReasonSource, type Route,
} from "./models";
import { characters, fold, isCJK, isWhitespaceChar } from "./normalizer";

/** Minimum character-bigram overlap (Dice) between a line and one of the dish's local names for a
 * model pick to count as that dish. 0.4 accepts 茶わんむし風 for ちゃわんむし (0.6) and rejects
 * unrelated picks such as "pulpo a la gallega" for karaage (about 0.1). */
export const CORROBORATION_THRESHOLD = 0.4;

let nextId = 0;
const newId = (): string => (globalThis.crypto?.randomUUID ? globalThis.crypto.randomUUID() : `line-${++nextId}`);

export class VerdictEngine {
  readonly matcher: FuzzyMatcher;

  constructor(readonly table: AllergenTable, readonly pack: DestinationPack) {
    this.matcher = new FuzzyMatcher(pack);
  }

  // Rules pass

  evaluate(raw: string, profile: AllergyProfile): LineResult {
    const dish = this.fits(raw) ? this.matcher.match(raw)?.dish ?? null : null;
    const reasons = this.textReasons(raw, profile, "menuText");
    if (dish) {
      reasons.push(...this.dishReasons(dish, profile, null));
    } else {
      reasons.push({ allergen: null, source: "unknownDish", evidence: `Not in the ${this.pack.country} dish list. Ask what is in it.` });
    }
    return this.finish(
      { id: newId(), raw, gloss: dish?.en ?? null, glossIsSuggested: false, dish, verdict: Verdict.noneListed, reasons: dedupe(reasons), route: "rules" },
      profile,
    );
  }

  evaluateLines(lines: string[], profile: AllergyProfile): LineResult[] {
    return lines.map((l) => this.evaluate(l, profile));
  }

  // Model merge (upgrade-only)

  /** Applies a model's dish pick. The model may only add caution: the verdict after merging is
   * never lower than before, and no rules reason is ever removed. An id that was not offered as a
   * candidate, or "unknown", adds nothing. */
  merge(result: LineResult, model: ModelLineMatch, candidates: string[], route: Route, profile: AllergyProfile): LineResult {
    const out: LineResult = { ...result, reasons: [...result.reasons] };
    const dish = this.pack.dishes.find((d) => d.id === model.dishId);
    if (!this.fits(result.raw) || model.dishId === "unknown" || !candidates.includes(model.dishId) || !dish) return out;
    out.route = route;
    if (!VerdictEngine.corroborates(result.raw, dish)) {
      // The pick shares nothing with the line, so it is not this dish: no name, no identity.
      // Its allergens may still add caution, capped at ASK.
      const added: Reason[] = [...dish.contains, ...dish.often]
        .filter((a) => cares(profile, a))
        .map((a) => ({ allergen: a, source: "modelMatch", evidence: `AI guess, not confirmed: may have ${shortName(a)}. Ask.` }));
      // The specific guess goes ahead of the generic "Not in the dish list", but never ahead of a
      // rule the menu text itself triggered.
      const generic = out.reasons.filter((r) => r.source === "unknownDish");
      out.reasons = dedupe([...out.reasons.filter((r) => r.source !== "unknownDish"), ...added, ...generic]);
      out.verdict = maxVerdict(result.verdict, added.length === 0 ? Verdict.noneListed : Verdict.ask);
      return out;
    }
    if (out.gloss === null) {
      out.gloss = dish.en;
      out.glossIsSuggested = true;
    }
    if (out.dish === null) out.dish = dish;
    const added = this.dishReasons(dish, profile, "modelMatch");
    // A confirmed name replaces "Not in the dish list" when it brings allergen reasons. With none,
    // the old reason stays so an ASK chip never shows without a why.
    if (added.length > 0) out.reasons = out.reasons.filter((r) => r.source !== "unknownDish");
    out.reasons = dedupe([...out.reasons, ...added]);
    const merged = this.finish(out, profile);
    // Belt and braces: never go below the rules verdict.
    merged.verdict = maxVerdict(merged.verdict, result.verdict);
    return merged;
  }

  /** The profile's allergens one ingredient word names ("egg yolk" gives egg), in table order. */
  allergensIn(word: string, profile: AllergyProfile): AllergenID[] {
    const found: AllergenID[] = [];
    for (const hit of this.table.scan(word)) {
      for (const a of hit.entry.allergens) if (cares(profile, a) && !found.includes(a)) found.push(a);
    }
    return found;
  }

  /** Applies a cloud recipe (ingredient words). Recipe hits can raise a line to ASK, never to AVOID,
   * because a typical recipe is not this kitchen's recipe. `fromWikipedia` is true only when the
   * recipe came with at least one allowed Wikipedia source; otherwise the reason credits the AI. */
  mergeRecipe(result: LineResult, ingredients: string[], profile: AllergyProfile, fromWikipedia = false): LineResult {
    const found: AllergenID[] = [];
    for (const word of ingredients) {
      for (const a of this.allergensIn(word, profile)) if (!found.includes(a)) found.push(a);
    }
    const evidence = `Usually made with ${allergenList(found)}, per ${fromWikipedia ? "Wikipedia" : "the AI"}.`;
    const added: Reason[] = found.map((a) => ({ allergen: a, source: "cloudRecipe", evidence }));
    return {
      ...result,
      reasons: dedupe([...result.reasons, ...added]),
      route: "cloud",
      verdict: maxVerdict(result.verdict, added.length === 0 ? Verdict.noneListed : Verdict.ask),
    };
  }

  // Language and identity checks

  /** A line can only name a dish from this pack if it is written in the pack's script. */
  fits(line: string): boolean {
    return isCJK(line) === (this.pack.lang === "ja");
  }

  /** Cheap lexical check that the model's pick really is the dish on this line. */
  static corroborates(line: string, dish: PackDish): boolean {
    const l = bigrams(fold(line));
    if (l.size === 0) return false;
    const names = dish.romaji ? [...dish.names, dish.romaji] : dish.names;
    return names.some((name) => {
      const n = bigrams(fold(name));
      if (n.size === 0) return false;
      let shared = 0;
      for (const b of l) if (n.has(b)) shared++;
      return (2 * shared) / (l.size + n.size) >= CORROBORATION_THRESHOLD;
    });
  }

  // Helpers

  private textReasons(text: string, profile: AllergyProfile, source: ReasonSource): Reason[] {
    const out: Reason[] = [];
    for (const hit of this.table.scan(text)) {
      for (const a of hit.entry.allergens) {
        if (!cares(profile, a)) continue;
        if (hit.entry.strength === "direct") {
          out.push({ allergen: a, source, evidence: `Menu says ${hit.entry.term} = ${hit.entry.en}` });
        } else {
          out.push({ allergen: a, source: "impliedTerm", evidence: `${hit.entry.term} (${hit.entry.en}) usually has ${shortName(a)}` });
        }
      }
    }
    return out;
  }

  /** Dish reasons never name the dish: the row title above them already does. Several allergens of
   * one kind share one sentence ("Usually made with egg and wheat."), and each allergen still gets
   * its own Reason so chips and the staff card see all of them. Lists show `distinctReasons`. */
  private dishReasons(dish: PackDish, profile: AllergyProfile, source: ReasonSource | null): Reason[] {
    const fromModel = source === "modelMatch";
    const prefix = fromModel ? "AI-suggested match. " : "";
    const contains = dish.contains.filter((a) => cares(profile, a));
    const often = dish.often.filter((a) => cares(profile, a) && !dish.contains.includes(a));
    const usually = `${prefix}Usually made with ${allergenList(contains)}.`;
    const oftenText = [`${prefix}Often made with ${allergenList(often)}.`, dish.noteEn].filter((x) => x.length > 0).join(" ");
    return [
      ...contains.map((a): Reason => ({ allergen: a, source: fromModel ? "modelContains" : "packContains", evidence: usually })),
      ...often.map((a): Reason => ({ allergen: a, source: fromModel ? "modelMatch" : "packOften", evidence: oftenText })),
    ];
  }

  /** Computes the verdict from the reasons. Most severe wins. */
  private finish(r: LineResult, profile: AllergyProfile): LineResult {
    const out: LineResult = { ...r, reasons: [...r.reasons] };
    let v: Verdict = Verdict.noneListed;
    for (const reason of out.reasons) v = maxVerdict(v, severity(reason));
    if (v === Verdict.noneListed && profile.severe) {
      out.reasons.push({ allergen: null, source: "crossContact", evidence: "Severe allergy: ask about shared oil and cross-contact." });
      v = Verdict.ask;
    }
    out.verdict = v;
    return out;
  }
}

/** "egg", "egg and wheat", "egg, wheat and soy" (Swift `VerdictEngine.list`). */
export function allergenList(allergens: readonly AllergenID[]): string {
  const names = allergens.map(shortName);
  if (names.length <= 1) return names[0] ?? "";
  return `${names.slice(0, -1).join(", ")} and ${names[names.length - 1]}`;
}

/** A dish the model picked that always contains the allergen raises to AVOID; "often" raises to ASK. */
export function severity(reason: Reason): Verdict {
  switch (reason.source) {
    case "menuText":
    case "packContains":
    case "modelContains":
      return Verdict.avoid;
    default:
      return Verdict.ask;
  }
}

function bigrams(s: string): Set<string> {
  const c = characters(s).filter((ch) => !isWhitespaceChar(ch));
  if (c.length < 2) return c.length === 0 ? new Set() : new Set([c.join("")]);
  const out = new Set<string>();
  for (let i = 0; i < c.length - 1; i++) out.add(c[i]! + c[i + 1]!);
  return out;
}

function dedupe(reasons: Reason[]): Reason[] {
  const seen = new Set<string>();
  return reasons.filter((r) => {
    const k = `${r.allergen ?? ""}\u0000${r.source}\u0000${r.evidence}`;
    if (seen.has(k)) return false;
    seen.add(k);
    return true;
  });
}
