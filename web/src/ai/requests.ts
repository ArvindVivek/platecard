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

/** Same instructions as the iOS app (App/AI/HybridRouter.swift `explain`). */
export const EXPLAIN_INSTRUCTIONS =
  "You describe typical restaurant recipes. List the usual ingredients and the hidden ones " +
  "(broths, batters, sauces, oils, garnishes) as lowercase English words. " +
  'Answer with JSON only, shaped {"englishName": string, "ingredients": string[], "hidden": string[]}.';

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

/** The exact text sent to Explain: the dish name and the country, nothing else. */
export const explainPayload = (dishName: string, country: string): string =>
  `Typical recipe for the dish named "${dishName}" in ${country}.`;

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
