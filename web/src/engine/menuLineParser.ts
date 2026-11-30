// Port of App/Core/MenuLineParser.swift (the line-cleaning half; the web has no OCR boxes, so
// `groupRows` is not ported). Turns raw menu text into dish lines: strips prices, drops headings
// and price-only lines.
import { characters, fold } from "./normalizer";

/** A price at the end of a line: "950円", "9,50 €", "€4.50", "$12", "¥800".
 * `\p{Nd}` because ICU's `\d` (which the Swift regex uses) matches every Unicode digit. */
const TRAILING_PRICE = /\s*(?:[€$¥£]\s*)?\p{Nd}{1,5}(?:[.,]\p{Nd}{1,2})?\s*(?:円|€|eur|\$|¥)?\s*$/iu;
const PRICE_ONLY = /^[\s\p{Nd}.,円€$¥£-]*$/u;
const EDGE_WS = /^\s+|\s+$/gu;
const EDGE_WS_PUNCT = /^[\s\p{P}]+|[\s\p{P}]+$/gu;

/** Cleans menu lines into dish lines. `headings` come from the destination pack. */
export function dishLines(rawLines: string[], headings: string[]): string[] {
  const headingSet = new Set(headings.map(fold));
  const out: string[] = [];
  for (const raw of rawLines) {
    const trimmed = raw.replace(EDGE_WS, "");
    if (PRICE_ONLY.test(trimmed)) continue;
    const line = trimmed.replace(TRAILING_PRICE, "").replace(EDGE_WS_PUNCT, "");
    if (characters(line).length < 2) continue;
    if (headingSet.has(fold(line))) continue;
    out.push(line);
  }
  return out;
}

/** Splits pasted or model-read text into raw lines, dropping empty ones (Swift `split` does). */
export function splitLines(text: string): string[] {
  return text.split(/\r\n|\r|\n/).filter((l) => l.length > 0);
}
