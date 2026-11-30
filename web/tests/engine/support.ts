// Shared loaders, ported from Tests/TestSupport.swift. Fixtures live at platecard/fixtures.
import { readFileSync, statSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { allergenTable, PACKS } from "../../src/engine/data";
import { splitLines } from "../../src/engine/menuLineParser";
import type { AllergyProfile, Reason } from "../../src/engine/models";
import { isCJK } from "../../src/engine/normalizer";
import { VerdictEngine } from "../../src/engine/verdictEngine";

export const table = allergenTable();
export const ja = PACKS.ja;
export const es = PACKS.es;
export const jaEngine = new VerdictEngine(table, ja);
export const esEngine = new VerdictEngine(table, es);

/** The probe test profile from the spec: fish, shellfish, egg. */
export const probeProfile: AllergyProfile = { allergens: ["fish", "crustacean", "egg"], severe: false };

/** Headings from every bundled pack, in bundled order (PackStore.allHeadings). */
export const allHeadings = (): string[] => [...ja.headings, ...es.headings];

export const fixturePath = (path: string): string => fileURLToPath(new URL(`../../../fixtures/${path}`, import.meta.url));
export const fixtureText = (path: string): string => readFileSync(fixturePath(path), "utf8");
export const fixtureLines = (path: string): string[] => splitLines(fixtureText(path));

/** Size in bytes of a bundled pack file, for PackStore.summaries' sizeKB. */
export const packFileBytes = (id: string): number =>
  statSync(fileURLToPath(new URL(`../../../App/Resources/Packs/${id}.json`, import.meta.url))).size;

export interface RecordedItem { line: string; englishName: string; listedIngredients: string[] }
export interface RecordedRun { source: string; items: RecordedItem[] }
export const recorded = (name: string): RecordedRun => JSON.parse(fixtureText(`model-outputs/${name}`)) as RecordedRun;

export interface RecordedMatch { line: string; dishId: string; englishName: string }
export interface RecordedMatchRun { source: string; items: RecordedMatch[] }
export const recordedMatches = (name: string): RecordedMatchRun => JSON.parse(fixtureText(`model-outputs/${name}`)) as RecordedMatchRun;

/** Japanese lines go to the Japan pack and Latin lines to the Spain pack, as a traveler would switch. */
export const engineFor = (line: string): VerdictEngine => (isCJK(line) ? jaEngine : esEngine);

/** Swift `Set(reasons)` identity: allergen, source, and evidence (not the line id). */
export const reasonKey = (r: Reason): string => `${r.allergen ?? ""}\u0000${r.source}\u0000${r.evidence}`;
export const isSubset = (a: Reason[], b: Reason[]): boolean => {
  const bs = new Set(b.map(reasonKey));
  return a.every((r) => bs.has(reasonKey(r)));
};
