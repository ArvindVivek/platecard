// Port of App/Core/FuzzyMatcher.swift. Matches a menu line to pack dishes by spelling and absorbs
// OCR slips such as "jamon" or "esparola".
import { wordSpaced } from "./allergenTable";
import type { DestinationPack, PackDish } from "./models";
import { characters, fold, isCJK } from "./normalizer";

export interface Candidate {
  dish: PackDish;
  /** 0 is an exact match; a match needs `distance <= THRESHOLD`. */
  distance: number;
}

/** Normalized edit distance accepted as a spelling match (spec section 4: ≤ 0.25).
 * 0.25 lets one slip through in every four characters; tighter missed "esparola", looser
 * started matching different dishes that share a word. */
export const THRESHOLD = 0.25;

interface Name {
  dish: PackDish;
  folded: string;
  chars: string[];
}

export class FuzzyMatcher {
  private readonly names: Name[];

  constructor(pack: DestinationPack) {
    const all: Name[] = [];
    for (const dish of pack.dishes) {
      const spellings = dish.romaji ? [...dish.names, dish.romaji] : dish.names;
      for (const s of spellings) {
        const f = fold(s);
        if (f.length > 0) all.push({ dish, folded: f, chars: characters(f) });
      }
    }
    this.names = all;
  }

  /** Candidates sorted best first, one per dish. */
  candidates(line: string, limit = 5): Candidate[] {
    const folded = fold(line);
    if (folded.length === 0) return [];
    const lineChars = characters(folded);
    const best = new Map<string, Candidate>();
    for (const n of this.names) {
      const d = distanceChars(folded, lineChars, n.folded, n.chars);
      const old = best.get(n.dish.id);
      if (old && old.distance <= d) continue;
      best.set(n.dish.id, { dish: n.dish, distance: d });
    }
    return [...best.values()]
      .sort((a, b) => (a.distance === b.distance ? (a.dish.id < b.dish.id ? -1 : a.dish.id > b.dish.id ? 1 : 0) : a.distance - b.distance))
      .slice(0, limit);
  }

  /** Best spelling match within the threshold, if any. */
  match(line: string): Candidate | null {
    const top = this.candidates(line, 1)[0];
    return top && top.distance <= THRESHOLD ? top : null;
  }
}

/** Normalized distance between a folded menu line and a folded dish name. A name that appears
 * whole inside the line scores by how much of the line it covers, so longer names win. */
export function distance(line: string, name: string): number {
  return distanceChars(line, characters(line), name, characters(name));
}

function distanceChars(line: string, lineChars: string[], name: string, nameChars: string[]): number {
  if (line === name) return 0;
  if (containsName(line, name, nameChars.length)) {
    const coverage = nameChars.length / Math.max(lineChars.length, 1);
    return 0.2 * (1 - coverage);
  }
  return levenshtein(lineChars, nameChars) / Math.max(lineChars.length, nameChars.length);
}

function containsName(line: string, name: string, nameCount: number): boolean {
  if (isCJK(name)) return nameCount >= 2 && line.includes(name);
  const paddedLine = " " + wordSpaced(line) + " ";
  const paddedName = " " + wordSpaced(name) + " ";
  return nameCount >= 4 && paddedLine.includes(paddedName);
}

export function levenshtein(a: string[], b: string[]): number {
  if (a.length === 0) return b.length;
  if (b.length === 0) return a.length;
  let prev = Array.from({ length: b.length + 1 }, (_, i) => i);
  let cur = new Array<number>(b.length + 1).fill(0);
  for (let i = 1; i <= a.length; i++) {
    cur[0] = i;
    for (let j = 1; j <= b.length; j++) {
      cur[j] = Math.min(prev[j]! + 1, cur[j - 1]! + 1, prev[j - 1]! + (a[i - 1] === b[j - 1] ? 0 : 1));
    }
    [prev, cur] = [cur, prev];
  }
  return prev[b.length]!;
}
