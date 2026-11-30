// Port of App/Core/MatchPrompt.swift. Builds the line-matching prompt (up to 6 lines, top 5
// candidates each). The prompt holds menu text and pack dish names only: never the allergy profile.
import type { ModelLineMatch, PackDish } from "./models";

export const INSTRUCTIONS =
  "You match restaurant menu lines to dish ids. For each line, choose the id whose names best match " +
  "the line, or 'unknown'. Only use ids listed under that line. Never invent ids. Give a short English " +
  "name for the dish. Do not mention allergens. Return exactly one item per line, in the same order.";

/** Default chunk size; Remote Config `chunk_lines` can lower it. Six lines with five candidates
 * each keeps a prompt near 900 tokens, well inside the on-device model's window. */
export const DEFAULT_CHUNK = 6;

export interface MatchItem {
  line: string;
  candidates: PackDish[];
}

export function prompt(items: MatchItem[]): string {
  let out = "Menu lines and their candidate dishes:\n";
  items.forEach((item, i) => {
    out += `\n${i + 1}. "${item.line}"\n`;
    if (item.candidates.length === 0) out += "   (no candidates: answer unknown)\n";
    for (const d of item.candidates) out += `   - ${d.id}: ${d.names.slice(0, 2).join(" / ")} | ${d.en}\n`;
  });
  return out;
}

/** Aligns model output to the input lines. Missing items become "unknown"; extras are dropped;
 * ids that were not offered for that line become "unknown" (the model may not invent dishes). */
export function align(matches: ModelLineMatch[], items: MatchItem[]): ModelLineMatch[] {
  return items.map((item, i) => {
    const m = matches[i];
    if (!m) return { dishId: "unknown", englishName: "" };
    const offered = item.candidates.some((c) => c.id === m.dishId);
    return offered ? m : { dishId: "unknown", englishName: m.englishName };
  });
}

export function chunks<T>(xs: T[], size: number): T[][] {
  const n = Math.max(1, Math.trunc(size));
  const out: T[][] = [];
  for (let i = 0; i < xs.length; i += n) out.push(xs.slice(i, i + n));
  return out;
}
