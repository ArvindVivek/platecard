// Port of App/Core/AllergenTable.swift. The fixed allergen table is the only authority on which
// words name or imply an allergen. The model never edits it and never overrides it.
import type { AllergenTableFile, SynonymEntry } from "./models";
import { fold } from "./normalizer";

export interface Hit {
  entry: SynonymEntry;
}

/** Swift `CharacterSet.alphanumerics`: Unicode letters, marks, and numbers. */
const NOT_ALNUM = /[^\p{L}\p{M}\p{N}]/gu;

/** Replaces every character that is not a letter or digit with a space, then collapses spaces. */
export function wordSpaced(s: string): string {
  return s.replace(NOT_ALNUM, " ").split(" ").filter((p) => p.length > 0).join(" ");
}

export class AllergenTable {
  readonly version: number;
  readonly entries: SynonymEntry[];
  private readonly compiled: Array<{ entry: SynonymEntry; folded: string; spaced: string }>;

  constructor(file: AllergenTableFile) {
    this.version = file.version;
    this.entries = file.terms;
    this.compiled = file.terms.map((entry) => {
      const folded = fold(entry.term);
      return { entry, folded, spaced: " " + wordSpaced(folded) + " " };
    });
  }

  /** Every table term found in `text`. Japanese terms match as substrings; Latin-script terms
   * match whole words on folded text, so "pan" hits "pan con tomate" but not "panna". */
  scan(text: string): Hit[] {
    const folded = fold(text);
    const padded = " " + wordSpaced(folded) + " ";
    const hits: Hit[] = [];
    for (const c of this.compiled) {
      if (c.folded.length === 0) continue;
      const found = c.entry.wordBoundary ? padded.includes(c.spaced) : folded.includes(c.folded);
      if (found) hits.push({ entry: c.entry });
    }
    return hits;
  }
}
