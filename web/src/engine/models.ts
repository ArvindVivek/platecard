// Frozen data contracts for Platecard, ported from App/Core/Models.swift.
// Pure TypeScript, no Firebase, so every rule here is unit-tested offline.

/** FDA top 9 plus EU 14. `wheat` is a subset of `gluten`: a wheat hit also matters to a gluten profile. */
export const ALLERGEN_IDS = [
  "gluten", "wheat", "crustacean", "mollusc", "egg", "fish", "peanut",
  "soy", "milk", "treeNut", "celery", "mustard", "sesame", "sulfite", "lupin",
] as const;
export type AllergenID = (typeof ALLERGEN_IDS)[number];

export const isAllergenID = (s: unknown): s is AllergenID => (ALLERGEN_IDS as readonly unknown[]).includes(s);

/** Sort order of the Swift enum's `allCases`. */
export const compareAllergens = (a: AllergenID, b: AllergenID): number => ALLERGEN_IDS.indexOf(a) - ALLERGEN_IDS.indexOf(b);

/** True when a hit on `hit` matters to someone avoiding `profileAllergen`. */
export const matters = (hit: AllergenID, profileAllergen: AllergenID): boolean =>
  hit === profileAllergen || (hit === "wheat" && profileAllergen === "gluten");

export interface AllergyProfile {
  allergens: AllergenID[];
  /** "Severe (airborne or trace)": lines with no listed allergens are raised to ASK about cross-contact. */
  severe: boolean;
}

export const EMPTY_PROFILE: AllergyProfile = { allergens: [], severe: false };

/** Does a hit on `allergen` matter to this profile? */
export const cares = (p: AllergyProfile, allergen: AllergenID): boolean => p.allergens.some((a) => matters(allergen, a));

/** `direct` means the word names the allergen (AVOID); `implies` means the dish usually contains it (ASK). */
export type Strength = "direct" | "implies";

export interface SynonymEntry {
  term: string;
  lang: string;
  allergens: AllergenID[];
  strength: Strength;
  /** false for Japanese (substring match), true for Latin-script languages */
  wordBoundary: boolean;
  /** English meaning shown in the reason, e.g. "shrimp" */
  en: string;
}

export interface AllergenTableFile {
  version: number;
  terms: SynonymEntry[];
}

export interface PackDish {
  id: string;
  names: string[];
  romaji?: string | null;
  en: string;
  contains: AllergenID[];
  often: AllergenID[];
  noteEn: string;
}

export interface StaffPhrases {
  contains: string;
  sharedOil: string;
  without: string;
  yes: string;
  no: string;
  unsure: string;
  allergenNames: Record<string, string>;
}

export interface DestinationPack {
  id: string;
  lang: string;
  version: number;
  updated: string;
  country: string;
  headings: string[];
  dishes: PackDish[];
  phrases: StaffPhrases;
}

/** Never a "safe" verdict. The best a dish can get is `noneListed`. Numeric order is severity order. */
export const Verdict = { noneListed: 0, ask: 1, avoid: 2 } as const;
export type Verdict = (typeof Verdict)[keyof typeof Verdict];
export const VERDICTS: Verdict[] = [Verdict.noneListed, Verdict.ask, Verdict.avoid];
export const verdictName = (v: Verdict): "noneListed" | "ask" | "avoid" =>
  v === Verdict.avoid ? "avoid" : v === Verdict.ask ? "ask" : "noneListed";
export const maxVerdict = (a: Verdict, b: Verdict): Verdict => (a >= b ? a : b) as Verdict;
/** Chip title (Swift `Verdict.title(noneCopy:)`); `noneCopy` is the sanitized Remote Config copy. */
export const verdictTitle = (v: Verdict, noneCopy: string): string =>
  v === Verdict.avoid ? "AVOID" : v === Verdict.ask ? "ASK" : noneCopy;

/** modelContains / modelMatch: a dish the model picked from the candidates (contains / often). */
export type ReasonSource =
  | "menuText" | "packContains" | "packOften" | "impliedTerm" | "unknownDish"
  | "modelContains" | "modelMatch" | "cloudRecipe" | "crossContact";

export interface Reason {
  allergen: AllergenID | null;
  source: ReasonSource;
  evidence: string;
}

export type Route = "rules" | "onDevice" | "cloud";

export interface LineResult {
  id: string;
  raw: string;
  gloss: string | null;
  glossIsSuggested: boolean;
  dish: PackDish | null;
  verdict: Verdict;
  reasons: Reason[];
  route: Route;
}

/** The reasons with one entry per sentence, in order (Swift `LineResult.distinctReasons`). Several
 * allergens of one kind share one sentence ("Usually made with egg and wheat."), so a list of reasons
 * shows this, not `reasons`. */
export function distinctReasons(r: LineResult): Reason[] {
  const seen = new Set<string>();
  return r.reasons.filter((x) => (seen.has(x.evidence) ? false : (seen.add(x.evidence), true)));
}

/** What the model returns for one menu line. */
export interface ModelLineMatch {
  /** a candidate id, or "unknown" */
  dishId: string;
  englishName: string;
}

export const ENGLISH_NAME: Record<AllergenID, string> = {
  gluten: "Gluten",
  wheat: "Wheat",
  crustacean: "Shellfish (shrimp, crab)",
  mollusc: "Mollusks (squid, octopus, clams)",
  egg: "Egg",
  fish: "Fish",
  peanut: "Peanut",
  soy: "Soy",
  milk: "Milk",
  treeNut: "Tree nuts",
  celery: "Celery",
  mustard: "Mustard",
  sesame: "Sesame",
  sulfite: "Sulfites",
  lupin: "Lupin",
};

/** Short name for chips and reasons (Swift `shortName`). */
export const shortName = (a: AllergenID): string => {
  switch (a) {
    case "crustacean": return "shellfish";
    case "mollusc": return "mollusks";
    case "treeNut": return "tree nuts";
    case "sulfite": return "sulfites";
    default: return a.toLowerCase();
  }
};
