// Contract B: the shared dish dictionary. After a successful cloud Explain, the recipe (never a
// profile, never a verdict) is saved under the dish name so the next traveler gets it instantly.
// Anonymous sign-in gates it; if sign-in fails the feature turns itself off and says so in the console.
import { getAuth, signInAnonymously } from "firebase/auth";
import { doc, getDoc, getFirestore, serverTimestamp, setDoc, type Firestore } from "firebase/firestore";
import { fold } from "../engine/normalizer";
import { firebaseApp } from "./firebase";
import type { Source } from "./hybrid";
import type { Recipe } from "./requests";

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
      .filter((s) => /^https?:\/\//.test(s.url) && s.url.length <= LIMITS.url)
      .slice(0, LIMITS.sources)
      .map((s) => ({ title: s.title.slice(0, LIMITS.title), url: s.url })),
    model: model.slice(0, 100),
    platform: "web",
  };
}

let db: Promise<Firestore | null> | null = null;

/** Signs in anonymously once. Resolves to null (feature off) when sign-in is not possible. */
function store(): Promise<Firestore | null> {
  return (db ??= (async () => {
    const app = firebaseApp();
    if (!app) return null;
    try {
      await signInAnonymously(getAuth(app));
      return getFirestore(app);
    } catch (e) {
      console.info("[platecard] Shared dish dictionary is off: anonymous sign-in failed.", e);
      return null;
    }
  })());
}

/** A saved recipe for this dish name, or null (also null when the dictionary is off). */
export async function lookup(lang: DictLang, name: string): Promise<DictEntry | null> {
  const fs = await store();
  if (!fs) return null;
  try {
    const snap = await getDoc(doc(fs, "dishes", await dishKey(lang, name)));
    if (!snap.exists()) return null;
    const d = snap.data() as Partial<DictEntry>;
    if (!Array.isArray(d.ingredients) || !Array.isArray(d.hidden)) return null;
    return {
      name: String(d.name ?? name), lang, ingredients: d.ingredients, hidden: d.hidden,
      sources: Array.isArray(d.sources) ? d.sources : [], model: String(d.model ?? ""), platform: d.platform === "ios" ? "ios" : "web",
    };
  } catch (e) {
    console.info("[platecard] Dictionary read failed.", e);
    return null;
  }
}

/** Saves after a successful cloud Explain. Never throws; a second save of the same dish is refused
 * by the rules (no updates) and ignored here. */
export async function save(entry: DictEntry): Promise<boolean> {
  const fs = await store();
  if (!fs) return false;
  try {
    await setDoc(doc(fs, "dishes", await dishKey(entry.lang, entry.name)), { ...entry, createdAt: serverTimestamp() });
    return true;
  } catch (e) {
    console.info("[platecard] Dictionary save skipped.", e);
    return false;
  }
}
