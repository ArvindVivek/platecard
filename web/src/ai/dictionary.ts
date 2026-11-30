// Contract B: the shared dish dictionary. After a successful cloud Explain, the recipe (never a
// profile, never a verdict) is saved under the dish name so the next traveler gets it instantly.
// Anonymous sign-in gates it; if sign-in fails the feature turns itself off and says so in the console.
import { getAuth, signInAnonymously } from "firebase/auth";
import { doc, getDoc, getFirestore, serverTimestamp, setDoc, type Firestore } from "firebase/firestore";
import { fold } from "../engine/normalizer";
import { firebaseApp } from "./firebase";
import type { Source } from "./hybrid";
import { isAllowedSource, type Recipe } from "./requests";

export type DictLang = "ja" | "es";

export interface DictEntry {
  name: string;
  lang: DictLang;
  ingredients: string[];
  hidden: string[];
  sources: Source[];
  model: string;
  platform: "web" | "ios";
}

export async function sha256hex(s: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(s));
  return [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

/** `${lang}_${sha256hex(utf8(fold(name)))}`, pinned by fixtures/parity/dish-keys.json. */
export const dishKey = async (lang: DictLang, name: string): Promise<string> => `${lang}_${await sha256hex(fold(name))}`;

/** Contract B caps, mirrored in firestore.rules. */
export const LIMITS = { ingredients: 20, hidden: 10, sources: 5, text: 60, name: 200, title: 200, url: 500 } as const;

/** Trims a fresh Explain result to what the rules accept. */
export function toEntry(name: string, lang: DictLang, recipe: Recipe, sources: Source[], model: string): DictEntry {
  const cut = (xs: string[], n: number) => xs.slice(0, n).map((x) => x.slice(0, LIMITS.text));
  return {
    name: name.slice(0, LIMITS.name),
    lang,
    ingredients: cut(recipe.ingredients, LIMITS.ingredients),
    hidden: cut(recipe.hidden, LIMITS.hidden),
    sources: sources
      .filter((s) => isAllowedSource(s.url))
      .slice(0, LIMITS.sources)
      .map((s) => ({ title: s.title.slice(0, LIMITS.title), url: s.url })),
    model: model.slice(0, 100),
    platform: "web",
  };
}

/** Union of a saved and a fresh word list, first-seen order, case-insensitive: the fresh Explain
 * can only add words, so a saved recipe never makes a verdict looser. */
export function mergeWords(a: readonly string[], b: readonly string[]): string[] {
  const seen = new Set<string>();
  return [...a, ...b].filter((w) => {
    const k = w.trim().toLowerCase();
    if (!k || seen.has(k)) return false;
    seen.add(k);
    return true;
  });
}

/** Fresh sources first, then saved ones, without duplicate links, at most five. */
export function mergeSources(a: readonly Source[], b: readonly Source[]): Source[] {
  const seen = new Set<string>();
  return [...a, ...b].filter((x) => {
    if (seen.has(x.url)) return false;
    seen.add(x.url);
    return true;
  }).slice(0, LIMITS.sources);
}

let db: Promise<{ fs: Firestore; uid: string } | null> | null = null;

/** Signs in anonymously once. The rules require a signed-in caller and a `uid` field equal to it on
 * create, so a bad doc can be traced to one anonymous account. Resolves to null (feature off) when
 * sign-in is not possible. */
function store(): Promise<{ fs: Firestore; uid: string } | null> {
  return (db ??= (async () => {
    const app = firebaseApp();
    if (!app) return null;
    try {
      const cred = await signInAnonymously(getAuth(app));
      return { fs: getFirestore(app), uid: cred.user.uid };
    } catch (e) {
      console.info("[platecard] Shared dish dictionary is off: anonymous sign-in failed.", e);
      return null;
    }
  })());
}

/** Reads a stored document, which anyone signed in anonymously could have written, so it is checked
 * element by element: a wrong type anywhere, a different `lang`, an unknown platform or no
 * ingredients make the whole doc a miss. Caps and the source allowlist are then reapplied, so an
 * off-list link is dropped, never shown. Mirrors iOS `DishDictionary.Entry(document:)`. */
export function parseEntry(raw: unknown, lang: DictLang, fallbackName: string): DictEntry | null {
  if (typeof raw !== "object" || raw === null) return null;
  const d = raw as Record<string, unknown>;
  const strings = (v: unknown): string[] | null =>
    v === undefined ? [] : Array.isArray(v) && v.every((x) => typeof x === "string") ? (v as string[]) : null;
  const ingredients = strings(d.ingredients);
  const hidden = strings(d.hidden);
  const rawSources = d.sources === undefined ? [] : Array.isArray(d.sources) ? (d.sources as unknown[]) : null;
  const name = d.name === undefined ? fallbackName : typeof d.name === "string" ? d.name : null;
  const model = d.model === undefined ? "" : typeof d.model === "string" ? d.model : null;
  if (!ingredients?.length || !hidden || !rawSources || name === null || model === null) return null;
  if (d.lang !== lang || (d.platform !== "web" && d.platform !== "ios")) return null;
  const sources: Source[] = [];
  for (const s of rawSources) {
    const o = s as Record<string, unknown> | null;
    if (typeof o !== "object" || o === null || typeof o.title !== "string" || typeof o.url !== "string") return null;
    sources.push({ title: o.title, url: o.url });
  }
  const e = toEntry(name, lang, { englishName: "", ingredients, hidden }, sources, model);
  return e.ingredients.length ? { ...e, platform: d.platform } : null;
}

/** A saved recipe for this dish name, or null (also null when the dictionary is off). */
export async function lookup(lang: DictLang, name: string): Promise<DictEntry | null> {
  const st = await store();
  if (!st) return null;
  try {
    const snap = await getDoc(doc(st.fs, "dishes", await dishKey(lang, name)));
    return snap.exists() ? parseEntry(snap.data(), lang, name) : null;
  } catch (e) {
    console.info("[platecard] Dictionary read failed.", e);
    return null;
  }
}

/** Saves after a successful cloud Explain. Never throws; a second save of the same dish is refused
 * by the rules (no updates) and ignored here. */
export async function save(entry: DictEntry): Promise<boolean> {
  const st = await store();
  if (!st || entry.ingredients.length === 0) return false;
  try {
    await setDoc(doc(st.fs, "dishes", await dishKey(entry.lang, entry.name)), { ...entry, uid: st.uid, createdAt: serverTimestamp() });
    return true;
  } catch (e) {
    console.info("[platecard] Dictionary save skipped.", e);
    return false;
  }
}
