// Every prompt Platecard sends to a model, built here as pure data so tests can check exactly what
// leaves the browser. Nothing in this file takes the allergy profile: it cannot reach any model.
import { INSTRUCTIONS as MATCH_INSTRUCTIONS, prompt as matchPrompt, type MatchItem } from "../engine/matchPrompt";

/** Contract C: the model copies menu text, it never translates or judges it. */
export const READ_INSTRUCTIONS =
  "You read restaurant menus. Copy every dish line exactly as printed, in the original language and script. " +
  "Do not translate. Do not add, fix, or explain anything. Put a price in `price` when one is printed on the line. " +
  "Skip section headings, opening hours, and notes. Return one item per dish, top to bottom.";

export const READ_PROMPT = "Copy exactly, do not translate. List every dish line on this menu.";

export const READ_SCHEMA = {
  type: "object",
  properties: {
    lines: {
      type: "array",
      items: {
        type: "object",
        properties: { text: { type: "string" }, price: { type: "string" } },
        required: ["text"],
      },
    },
  },
  required: ["lines"],
} as const;

export const MATCH_SCHEMA = {
  type: "object",
  properties: {
    items: {
      type: "array",
      description: "Exactly one item per menu line, in the same order as the lines",
      items: {
        type: "object",
        properties: {
          dishId: { type: "string", description: "A candidate id listed under the line, or 'unknown'" },
          englishName: { type: "string", description: "Short English name of the dish" },
        },
        required: ["dishId", "englishName"],
      },
    },
  },
  required: ["items"],
} as const;

/** Same instructions as the iOS app (App/AI/GroundedExplain.swift). */
export const EXPLAIN_INSTRUCTIONS =
  "You describe typical restaurant recipes. Read the pages you are given when they help, then answer " +
  'with JSON only: {"englishName": short English name, "ingredients": usual ingredients, "hidden": ' +
  "hidden ingredients such as broths, batters, sauces, oils and garnishes}. Use lowercase English words.";

export const EXPLAIN_SCHEMA = {
  type: "object",
  properties: {
    englishName: { type: "string", description: "Short English name of the dish" },
    ingredients: { type: "array", items: { type: "string" }, description: "Typical ingredients, lowercase English words" },
    hidden: {
      type: "array", items: { type: "string" },
      description: "Hidden ingredients such as broths, batters, sauces, oils, and garnishes, lowercase English words",
    },
  },
  required: ["englishName", "ingredients", "hidden"],
} as const;

/** The exact text sent for line matching. */
export const matchPayload = (items: MatchItem[]): string => matchPrompt(items);
export { MATCH_INSTRUCTIONS };

/** The exact text sent to Explain: the dish name, the country and, for `url_context`, the Wikipedia
 * pages built from the dish name. Nothing else. */
export const explainPayload = (dishName: string, country: string, urls: readonly string[] = []): string => {
  const base = `Typical recipe for the dish named "${dishName}" in ${country}.`;
  return urls.length ? `${base} Pages: ${urls.join(" ")}` : base;
};

/** Wikipedia search pages for the dish, English first, then the pack language. Wikipedia redirects
 * a search to the article when one matches, so the page read is usually the dish itself. */
export function wikipediaUrls(dishName: string, lang: string): string[] {
  const q = dishName.trim();
  if (!q) return [];
  return ["en", ...(lang === "ja" || lang === "es" ? [lang] : [])]
    .map((l) => `https://${l}.wikipedia.org/wiki/Special:Search?search=${encodeURIComponent(q)}`);
}

/** The only source links accepted on write, on read and for display: Wikipedia pages. Same regex as
 * iOS `DishDictionary.sourcePattern` and `firestore.rules` (which needs a path after the host). */
export const SOURCE_PATTERN = /^https:\/\/[a-z]{2,3}\.wikipedia\.org\/./;
export const isAllowedSource = (url: string): boolean => url.length <= 500 && SOURCE_PATTERN.test(url);

/** "茶碗蒸し (Wikipedia)" from an article link, or the search term while still on the search page. */
export function pageTitle(url: string): string {
  let name: string;
  try {
    const u = new URL(url);
    name = u.searchParams.get("search") ?? decodeURIComponent(u.pathname.split("/").pop() ?? "");
  } catch {
    name = url;
  }
  return `${name.replace(/_/g, " ")} (Wikipedia)`;
}

export interface ReadLine { text: string; price?: string }
export interface MatchReply { items: Array<{ dishId: string; englishName: string }> }
export interface Recipe { englishName: string; ingredients: string[]; hidden: string[] }

/** Models sometimes wrap JSON in a code fence; take the outermost object. */
export function parseJsonObject(text: string): unknown {
  const start = text.indexOf("{");
  const end = text.lastIndexOf("}");
  if (start < 0 || end <= start) throw new Error("model reply has no JSON object");
  return JSON.parse(text.slice(start, end + 1)) as unknown;
}

const strings = (x: unknown, max: number): string[] =>
  Array.isArray(x) ? x.filter((s): s is string => typeof s === "string" && s.trim().length > 0).map((s) => s.trim()).slice(0, max) : [];

export function parseRead(text: string): ReadLine[] {
  const o = parseJsonObject(text) as { lines?: unknown };
  if (!Array.isArray(o.lines)) return [];
  return o.lines.flatMap((l): ReadLine[] => {
    const t = typeof l === "string" ? l : (l as { text?: unknown })?.text;
    if (typeof t !== "string" || t.trim().length === 0) return [];
    const price = (l as { price?: unknown })?.price;
    return [typeof price === "string" && price.trim() ? { text: t.trim(), price: price.trim() } : { text: t.trim() }];
  });
}

export function parseMatch(text: string): MatchReply {
  const o = parseJsonObject(text) as { items?: unknown };
  const items = Array.isArray(o.items) ? o.items : [];
  return {
    items: items.map((i) => {
      const r = i as { dishId?: unknown; englishName?: unknown };
      return { dishId: typeof r.dishId === "string" ? r.dishId : "unknown", englishName: typeof r.englishName === "string" ? r.englishName : "" };
    }),
  };
}

/** Caps match contract B (≤ 20 ingredients, ≤ 10 hidden). */
export function parseRecipe(text: string): Recipe {
  const o = parseJsonObject(text) as Record<string, unknown>;
  return {
    englishName: typeof o.englishName === "string" ? o.englishName.trim().slice(0, 120) : "",
    ingredients: strings(o.ingredients, 20).map((s) => s.toLowerCase().slice(0, 60)),
    hidden: strings(o.hidden, 10).map((s) => s.toLowerCase().slice(0, 60)),
  };
}

/** A read photo becomes raw menu lines: the price is dropped, the parser cleans the rest. */
export const readLinesToText = (lines: ReadLine[]): string[] => lines.map((l) => l.text);
