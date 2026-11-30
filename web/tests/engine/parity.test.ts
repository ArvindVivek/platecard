// Runs the cross-platform parity fixtures (fixtures/parity/*.json), recorded from the Swift Core.
// Every expectation must match exactly; a failure here means the web engine disagrees with iOS.
import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";
import { allergenTable, PACKS, type PackID } from "../../src/engine/data";
import { dishLines } from "../../src/engine/menuLineParser";
import { verdictName, type AllergyProfile, type Reason } from "../../src/engine/models";
import { fold, isCJK } from "../../src/engine/normalizer";
import { VerdictEngine } from "../../src/engine/verdictEngine";

const load = <T>(name: string): T =>
  JSON.parse(readFileSync(fileURLToPath(new URL(`../../../fixtures/parity/${name}`, import.meta.url)), "utf8")) as T;

interface Case {
  line: string; pack: PackID; profile: AllergyProfile; note: string;
  expectedVerdict: string; expectedReasons: Reason[]; expectedDishId: string | null; expectedGloss: string | null;
}
interface Merge extends Case {
  dishId?: string; englishName?: string; candidates?: string[]; recipe?: string[]; fromWikipedia?: boolean; expectedGlossIsSuggested: boolean;
}

const engines = { ja: new VerdictEngine(allergenTable(), PACKS.ja), es: new VerdictEngine(allergenTable(), PACKS.es) };
const cases = load<{ cases: Case[] }>("cases.json").cases;
const merges = load<{ merges: Merge[] }>("merges.json").merges;
const reasons = (rs: Reason[]) => rs.map((r) => ({ allergen: r.allergen ?? null, source: r.source, evidence: r.evidence }));

describe("parity: rules pass", () => {
  it("has at least 40 cases", () => expect(cases.length).toBeGreaterThanOrEqual(40));
  it.each(cases.map((c) => [`${c.pack} ${c.line} (${c.note})`, c] as const))("%s", (_, c) => {
    const r = engines[c.pack].evaluate(c.line, c.profile);
    expect(verdictName(r.verdict)).toBe(c.expectedVerdict);
    expect(reasons(r.reasons)).toEqual(reasons(c.expectedReasons));
    expect(r.dish?.id ?? null).toBe(c.expectedDishId);
    expect(r.gloss).toBe(c.expectedGloss);
  });
});

describe("parity: model and recipe merges", () => {
  it.each(merges.map((m) => [`${m.pack} ${m.line} (${m.note})`, m] as const))("%s", (_, m) => {
    const e = engines[m.pack];
    const base = e.evaluate(m.line, m.profile);
    const r = m.recipe
      ? e.mergeRecipe(base, m.recipe, m.profile, m.fromWikipedia ?? false)
      : e.merge(base, { dishId: m.dishId!, englishName: m.englishName ?? "" }, m.candidates ?? [], "onDevice", m.profile);
    expect(verdictName(r.verdict)).toBe(m.expectedVerdict);
    expect(reasons(r.reasons)).toEqual(reasons(m.expectedReasons));
    expect(r.dish?.id ?? null).toBe(m.expectedDishId ?? null);
    expect(r.gloss).toBe(m.expectedGloss ?? null);
    expect(r.glossIsSuggested).toBe(m.expectedGlossIsSuggested);
  });
});

describe("parity: fold", () => {
  const rows = load<{ fold: Array<{ input: string; folded: string; isCJK: boolean }> }>("fold.json").fold;
  it("matches Swift Normalizer.fold and isCJK byte for byte", () => {
    const bad = rows.filter((r) => fold(r.input) !== r.folded || isCJK(r.input) !== r.isCJK)
      .map((r) => ({ input: r.input, want: r.folded, got: fold(r.input) }));
    expect(bad).toEqual([]);
    expect(rows.length).toBeGreaterThan(30);
  });
});

describe("parity: dish keys (contract B)", () => {
  const keys = load<{ keys: Array<{ name: string; lang: string; id: string }> }>("dish-keys.json").keys;
  it("id = lang_sha256(fold(name))", () => {
    for (const k of keys) {
      expect(`${k.lang}_${createHash("sha256").update(fold(k.name), "utf8").digest("hex")}`, k.name).toBe(k.id);
    }
  });
});

describe("parity: menu line parser", () => {
  const rows = load<{ parser: Array<{ raw: string[]; headings: string; expected: string[]; note: string }> }>("parser.json").parser;
  const all = [...PACKS.ja.headings, ...PACKS.es.headings];
  it.each(rows.map((r) => [r.note, r] as const))("%s", (_, r) => {
    expect(dishLines(r.raw, r.headings === "all" ? all : [])).toEqual(r.expected);
  });
});

describe("parity: fuzzy candidates", () => {
  const rows = load<{ candidates: Array<{ line: string; pack: PackID; match: string | null; expected: Array<{ id: string; distance: number }> }> }>("candidates.json").candidates;
  it.each(rows.map((r) => [`${r.pack} ${r.line}`, r] as const))("%s", (_, r) => {
    const m = engines[r.pack].matcher;
    const got = m.candidates(r.line);
    expect(got.map((c) => c.dish.id)).toEqual(r.expected.map((c) => c.id));
    got.forEach((c, i) => expect(c.distance).toBeCloseTo(r.expected[i]!.distance, 9));
    expect(m.match(r.line)?.dish.id ?? null).toBe(r.match ?? null);
  });
});
