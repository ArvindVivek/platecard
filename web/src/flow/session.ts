// One menu being checked. Mirrors App/UI/AppModel.swift: the rules pass shows verdicts at once,
// then lines without an exact spelling match go to the model in chunks and are merged upgrade-only.
// Model replies and recipes are kept per line, so changing allergies re-scores instantly without
// asking any model again. The profile is used only here, on this device, after replies come back.
import { allergenTable, PACKS, type PackID } from "../engine/data";
import { align, chunks, type MatchItem } from "../engine/matchPrompt";
import { dishLines, splitLines } from "../engine/menuLineParser";
import type { AllergyProfile, LineResult, ModelLineMatch, Route } from "../engine/models";
import { VerdictEngine } from "../engine/verdictEngine";

/** Every heading from every pack: a menu can mix languages. */
export const ALL_HEADINGS = Object.values(PACKS).flatMap((p) => p.headings);

export interface MatchDeps {
  /** One model call for a chunk, or null when it failed (the rules verdicts stand). */
  matchChunk(items: MatchItem[]): Promise<{ matches: ModelLineMatch[]; route: Route } | null>;
}

interface StoredMatch { match: ModelLineMatch; candidates: string[]; route: Route }
/** `fromWikipedia`: the recipe came with at least one allowed Wikipedia source. */
export interface StoredRecipe { ingredients: string[]; englishName: string; fromWikipedia?: boolean }

export class MenuSession {
  readonly engine: VerdictEngine;
  readonly lines: string[];
  rows: LineResult[] = [];
  /** row ids still waiting on the model */
  refining = new Set<string>();
  private matches = new Map<number, StoredMatch>();
  private recipes = new Map<number, StoredRecipe>();

  constructor(readonly packId: PackID, rawLines: string[], public profile: AllergyProfile) {
    this.engine = new VerdictEngine(allergenTable(), PACKS[packId]);
    this.lines = dishLines(rawLines, ALL_HEADINGS);
    this.recompute();
  }

  /** True when an ingredient word names one of this profile's allergens. Local only, for highlighting. */
  hitsAllergy(word: string): boolean {
    return this.engine.allergensIn(word, this.profile).length > 0;
  }

  static fromText(packId: PackID, text: string, profile: AllergyProfile): MenuSession {
    return new MenuSession(packId, splitLines(text), profile);
  }

  get pack() { return this.engine.pack; }

  /** Rebuilds every row from the rules pass plus the stored model replies. Row ids are stable. */
  recompute(): void {
    this.rows = this.lines.map((line, i) => {
      let row: LineResult = { ...this.engine.evaluate(line, this.profile), id: `row-${i}` };
      const m = this.matches.get(i);
      if (m) row = this.engine.merge(row, m.match, m.candidates, m.route, this.profile);
      const r = this.recipes.get(i);
      if (r) {
        row = this.engine.mergeRecipe(row, r.ingredients, this.profile, r.fromWikipedia ?? false);
        if (row.gloss === null && r.englishName) row = { ...row, gloss: r.englishName, glossIsSuggested: true };
      }
      return row;
    });
  }

  setProfile(p: AllergyProfile): void {
    this.profile = p;
    this.recompute();
  }

  indexOf(rowId: string): number { return Number(rowId.slice(4)); }

  /** Lines in the pack's language without an exact spelling match (iOS `refine` targets). */
  targets(): number[] {
    return this.lines.flatMap((line, i) =>
      !this.matches.has(i) && this.engine.fits(line) && (this.engine.matcher.match(line)?.distance ?? 1) > 0 ? [i] : []);
  }

  /** Model pass. `onChange` fires after each chunk so rows update as answers stream in. */
  async refine(deps: MatchDeps, chunkLines: number, onChange: () => void, signal?: AbortSignal): Promise<void> {
    const targets = this.targets();
    for (const i of targets) this.refining.add(`row-${i}`);
    onChange();
    for (const chunk of chunks(targets, chunkLines)) {
      if (signal?.aborted) break;
      const items: MatchItem[] = chunk.map((i) => ({
        line: this.lines[i]!, candidates: this.engine.matcher.candidates(this.lines[i]!).map((c) => c.dish),
      }));
      const out = await deps.matchChunk(items);
      if (signal?.aborted) break;
      if (out) {
        const aligned = align(out.matches, items);
        chunk.forEach((i, k) => this.matches.set(i, { match: aligned[k]!, candidates: items[k]!.candidates.map((d) => d.id), route: out.route }));
      }
      for (const i of chunk) this.refining.delete(`row-${i}`);
      this.recompute();
      onChange();
    }
    this.refining.clear();
    onChange();
  }

  recipeFor(rowId: string): StoredRecipe | undefined { return this.recipes.get(this.indexOf(rowId)); }

  /** Applies an Explain result (ingredients plus hidden ingredients) to one row. */
  applyRecipe(rowId: string, recipe: StoredRecipe): void {
    this.recipes.set(this.indexOf(rowId), recipe);
    this.recompute();
  }
}
