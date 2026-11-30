// Results pieces: rows, tally, route badge, dish detail, and "What was sent".
import { BookOpen, ChevronDown, ChevronRight, CircleDashed, Globe, Cloud, Cpu, IdCard, Lock, ScanText, Send, SpellCheck, WifiOff, Sparkles } from "lucide";
import { distinctReasons, verdictTitle, type AllergenID, Verdict, VERDICTS, type LineResult, type Reason, type ReasonSource, type Route } from "../engine/models";
import { allergenList, severity } from "../engine/verdictEngine";
import { fold } from "../engine/normalizer";
import type { Source } from "../ai/hybrid";
import { isAllowedSource } from "../ai/requests";
import type { SentEntry } from "../ai/sentLog";
import { h, icon, type Child } from "./dom";
import { sign, SPOKEN } from "./signs";

export const ROUTE_LABEL: Record<Route, string> = { onDevice: "On this device", cloud: "Google cloud", rules: "Spelling match only" };
const ROUTE_ICON = { onDevice: Cpu, cloud: Cloud, rules: SpellCheck } as const;

// Keyed by the task labels hybrid.ts records, so the summary names the work that really ran.
const DID: Record<string, string> = { "Read the menu photo": "read the menu photo", "Match dish names": "matched the dish names" };
const SENT: Record<string, string> = { "Read the menu photo": "the menu photo", "Match dish names": "the dish names", "Explain a dish": "the dish name" };

/** "a", "a and b", "a, b and c", in first-seen order without repeats. */
const joinAnd = (xs: readonly string[]): string => {
  const u = [...new Set(xs)];
  return u.length < 2 ? (u[0] ?? "") : `${u.slice(0, -1).join(", ")} and ${u[u.length - 1]}`;
};

/** One line saying where the AI ran and what it did, built from the tasks actually logged. */
export function routeExplainer(r: Route, country: string, tasks: readonly string[] = []): string {
  switch (r) {
    case "onDevice": {
      const did = joinAnd(tasks.map((t) => DID[t]).filter((x): x is string => !!x)) || "matched the dish names";
      return `On this device: Gemini Nano, built into Chrome, ${did}. Nothing left this device.`;
    }
    case "cloud": {
      const sent = joinAnd(tasks.map((t) => SENT[t]).filter((x): x is string => !!x)) || "the dish names";
      return `Google cloud: only ${sent} ${sent.includes(" and ") || sent.endsWith("names") ? "were" : "was"} sent to Gemini. Never your allergies.`;
    }
    case "rules": return `Spelling match only: no AI was used. Dishes were matched by spelling against the allergen list and the ${country} dish list.`;
  }
}

export function badge(r: Route, onClick: () => void): HTMLButtonElement {
  return h("button", { class: "badge", type: "button", onclick: onClick, "aria-label": `${ROUTE_LABEL[r]}. Show what was sent.` },
    icon(ROUTE_ICON[r], 16), h("span", null, ROUTE_LABEL[r]));
}

export const VERDICT_PLURAL: Record<Verdict, string> = { [Verdict.avoid]: "Avoid", [Verdict.ask]: "Ask", [Verdict.noneListed]: "None listed" };

/** Order shown everywhere: Avoid, Ask, None listed. */
export const ORDER: Verdict[] = [...VERDICTS].reverse();

export function counts(rows: LineResult[]): Record<Verdict, number> {
  const c = { [Verdict.avoid]: 0, [Verdict.ask]: 0, [Verdict.noneListed]: 0 } as Record<Verdict, number>;
  for (const r of rows) c[r.verdict]++;
  return c;
}

export function tally(rows: LineResult[], filter: Verdict | null, onFilter: (v: Verdict | null) => void): HTMLElement {
  const c = counts(rows);
  return h("div", { class: "tally", role: "group", "aria-label": "Filter by verdict", "aria-live": "polite" },
    ORDER.map((v) => h("button", {
      class: `tally-item${filter === v ? " on" : ""}`, type: "button", "aria-pressed": String(filter === v),
      onclick: () => onFilter(filter === v ? null : v),
    }, sign(v, 24), h("span", { class: "num" }, String(c[v])), h("span", null, VERDICT_PLURAL[v]))),
  );
}

/** The reason behind the verdict: the first one as severe as the verdict itself. */
export function topReason(r: LineResult): Reason | null {
  return r.reasons.find((x) => severity(x) === r.verdict) ?? r.reasons[0] ?? null;
}

const SOURCE_ICON: Record<ReasonSource, typeof BookOpen> = {
  menuText: ScanText, impliedTerm: ScanText,
  packContains: BookOpen, packOften: BookOpen, crossContact: BookOpen, unknownDish: BookOpen,
  modelContains: CircleDashed, modelMatch: CircleDashed, cloudRecipe: BookOpen,
};

/** The caption under a reason, naming where it came from in words a newcomer understands. */
export function sourceLabel(source: ReasonSource, country: string): string {
  switch (source) {
    case "menuText":
    case "impliedTerm": return "Source: the menu text";
    case "packContains":
    case "packOften":
    case "unknownDish": return `Source: Platecard's ${country} dish list`;
    case "crossContact": return "Source: your severe-allergy setting";
    case "modelContains":
    case "modelMatch": return "AI guess, not confirmed";
    // The sentence already says "per Wikipedia" or "per the AI"; the detail links the page instead when it can.
    case "cloudRecipe": return "Source: the usual recipe for this dish";
  }
}

export function row(r: LineResult, lang: string, noneCopy: string, refining: boolean, selected: boolean, onOpen: () => void): HTMLLIElement {
  const reason = topReason(r);
  const word = verdictTitle(r.verdict, noneCopy);
  const reasonLine: Child = refining
    ? h("p", { class: "row-reason checking" }, icon(CircleDashed, 16), "Checking the name…")
    : h("p", { class: "row-reason" },
        r.verdict === Verdict.noneListed ? h("span", null, word) : [h("strong", { class: `word word-${r.verdict}` }, word), " ", reason?.evidence ?? ""]);
  return h("li", null,
    h("button", {
      class: `row${selected ? " selected" : ""}`, type: "button", onclick: onOpen,
      "aria-label": `${SPOKEN[r.verdict]} ${r.raw}${r.gloss ? `, ${r.gloss}` : ""}. ${refining ? "Checking the name." : reason?.evidence ?? ""}`,
    },
      sign(r.verdict, 40),
      h("span", { class: "row-text" },
        h("span", { class: "row-name", lang }, r.raw),
        r.gloss ? h("span", { class: "row-gloss" }, r.gloss) : null,
        reasonLine),
      icon(ChevronRight, 20, "row-chevron"),
    ));
}

export function skeletonRows(n = 6): HTMLElement {
  return h("ul", { class: "rows skeleton", "aria-hidden": "true" },
    Array.from({ length: n }, () => h("li", null, h("div", { class: "row" },
      h("span", { class: "sk sk-sign" }), h("span", { class: "row-text" }, h("span", { class: "sk sk-a" }), h("span", { class: "sk sk-b" }))))));
}

export function offlineRow(): HTMLElement {
  return h("p", { class: "note" }, icon(WifiOff, 18), "Offline. Still working: the dish lists are already in this page.");
}

export interface ExplainView {
  status: "idle" | "loading" | "done" | "error";
  sources: Source[];
  searchHtml: string | null;
  fromDictionary: boolean;
  /** A saved recipe is on screen and a fresh one is still on its way. */
  updating?: boolean;
  /** The usual ingredients Explain found, in English. */
  ingredients?: readonly string[];
  /** Ingredients a diner cannot see, such as broths and sauces. */
  hidden?: readonly string[];
}

export interface DetailOptions {
  row: LineResult;
  lang: string;
  /** The pack's country, for "Platecard's Japan dish list". */
  country: string;
  noneCopy: string;
  /** The profile's allergens, named in the recipe note; shown locally only. */
  allergies: readonly AllergenID[];
  /** Local-only check that an ingredient word names one of your allergies (highlighted, never sent). */
  hitsAllergy?: (word: string) => boolean;
  refining: boolean;
  explain: ExplainView;
  explainDisabled: string | null;
  onExplain: () => void;
  onStaff: () => void;
}

/** A source becomes a link only when it is an https Wikipedia page; anything else (javascript:,
 * http:, another host) is shown as plain text. Sources can come from the shared store. */
export function linkable(url: string): boolean {
  try {
    return new URL(url).protocol === "https:" && isAllowedSource(url);
  } catch {
    return false;
  }
}

/** What Explain found: the usual ingredients, hidden ones marked, and whether any hit your allergies
 * (those hits are already reason lines above, from `mergeRecipe`). `allergies` names the profile;
 * it is rendered here only and never goes into a prompt. */
/** Where a recipe reason came from: the first linkable source page, captioned "<page> on Wikipedia". */
function recipeSource(sources: readonly Source[]): Source | null {
  return sources.find((s) => linkable(s.url)) ?? null;
}
export function pageCaption(s: Source): string {
  return /\(Wikipedia\)\s*$/.test(s.title) ? s.title.replace(/\s*\(Wikipedia\)\s*$/, " on Wikipedia") : s.title;
}

/** The engine's sentence for an AI pick that shares nothing with the menu line (VerdictEngine.merge). */
const aiGuess = (allergens: string) => `AI guess, not confirmed: may have ${allergens}. Ask.`;
const isAIGuess = (x: Reason) => x.source === "modelMatch" && !!x.allergen && x.evidence === aiGuess(allergenList([x.allergen]));

/** `distinctReasons` with several AI guesses folded into one row ("may have shellfish, egg and fish"),
 * display only (Swift `LineResult.shownReasons`): the engine's reasons stay one per allergen. */
export function shownReasons(r: LineResult): Reason[] {
  const reasons = distinctReasons(r);
  const guesses = reasons.filter(isAIGuess);
  const first = guesses[0];
  if (guesses.length < 2 || !first) return reasons;
  const merged: Reason = { ...first, evidence: aiGuess(allergenList(guesses.map((g) => g.allergen!))) };
  return reasons.flatMap((x) => (x === first ? [merged] : isAIGuess(x) ? [] : [x]));
}

/** One reason line in the dish sheet. A recipe reason backed by a page gets a globe and links that page. */
function reasonItem(x: Reason, country: string, sources: readonly Source[]): HTMLLIElement {
  const page = x.source === "cloudRecipe" ? recipeSource(sources) : null;
  const ic = page ? Globe : SOURCE_ICON[x.source];
  const caption: Child = page
    ? h("a", { href: page.url, target: "_blank", rel: "noopener noreferrer" }, pageCaption(page))
    : sourceLabel(x.source, country);
  return h("li", null, icon(ic, 20), h("div", null, h("p", null, x.evidence), h("p", { class: "reason-src" }, caption)));
}

export function recipe(r: LineResult, x: ExplainView, allergies: readonly AllergenID[], hits: (word: string) => boolean = () => false): Child {
  // The dish's own name ("edamame" in the edamame recipe) and water tell the reader nothing.
  const names = new Set([r.raw, r.gloss, r.dish?.en, ...(r.dish?.names ?? [])].filter((n): n is string => !!n).map(fold));
  const keep = (w: string) => { const f = fold(w); return !/\bwater\b/.test(f) && !names.has(f); };
  const ingredients = (x.ingredients ?? []).filter(keep);
  const hidden = (x.hidden ?? []).filter((w) => keep(w) && !ingredients.includes(w));
  if (ingredients.length === 0 && hidden.length === 0) return null;
  const anyHit = r.reasons.some((y) => y.source === "cloudRecipe");
  // Words that name one of your allergies get a soft accent pill; the rest stay plain text.
  const words = (ws: string[]): Child[] => ws.flatMap((w, i) => [i ? ", " : null, hits(w) ? h("mark", { class: "hit" }, w) : w]);
  // "No listed allergens" next to "soybeans" read as soy-free; the check only covers your allergies.
  const none = allergies.length
    ? `None of your allergies (${allergenList(allergies)}) are in the usual recipe. Still ask.`
    : "Still ask what is in it.";
  return h("section", { class: "recipe" },
    h("h4", null, "Usually made with"),
    ingredients.length ? h("p", null, words(ingredients)) : null,
    hidden.length ? h("p", null, h("span", { class: "recipe-hidden" }, "Often in the broth or sauce: "), words(hidden)) : null,
    anyHit ? null : h("p", { class: "note" }, icon(BookOpen, 18), none),
  );
}

export function detail(o: DetailOptions): HTMLElement {
  const r = o.row;
  const canExplain = r.dish === null;
  const search = h("div", { class: "search-suggestions" });
  if (o.explain.searchHtml) {
    // Google requires its Search Suggestions chip with grounded answers; it ships its own styles,
    // so it lives in a shadow root.
    search.attachShadow({ mode: "open" }).innerHTML = o.explain.searchHtml;
  }
  return h("article", { class: "detail", "aria-label": `Dish detail: ${r.raw}` },
    h("header", { class: "detail-head" },
      sign(r.verdict, 56),
      h("div", null,
        h("p", { class: `detail-word word-${r.verdict}` }, verdictTitle(r.verdict, o.noneCopy)),
        h("h3", { class: "detail-name", lang: o.lang }, r.raw),
        r.gloss ? h("p", { class: "detail-gloss" }, r.gloss, r.glossIsSuggested ? h("span", { class: "suggested" }, "AI-suggested name") : null) : null,
      )),
    o.refining ? h("p", { class: "note" }, icon(CircleDashed, 18), "Checking the name…") : null,
    h("h4", null, "Why this verdict"),
    h("ul", { class: "reasons" }, r.reasons.length
      ? shownReasons(r).map((x) => reasonItem(x, o.country, o.explain.status === "done" ? o.explain.sources : []))
      : h("li", null, icon(BookOpen, 20), h("div", null,
          h("p", null, "Neither the menu text nor the dish list names any of your allergies for this dish. Recipes vary by kitchen, so still ask."),
          h("p", { class: "reason-src" }, "Menu text and dish list")))),
    canExplain ? h("div", { class: "explain" },
      o.explain.status === "done"
        ? [
            o.explain.fromDictionary
              ? h("p", { class: "note" }, icon(BookOpen, 18), "A note from another traveler. It can only add caution, never remove it.")
              : null,
            o.explain.updating ? h("p", { class: "note" }, icon(CircleDashed, 18), "Checking for a fresh recipe…") : null,
            recipe(r, o.explain, o.allergies, o.hitsAllergy),
            o.explain.sources.length
              ? [h("h4", null, "Sources"), h("ul", { class: "sources" }, o.explain.sources.map((s) =>
                  h("li", null, linkable(s.url) ? h("a", { href: s.url, target: "_blank", rel: "noopener noreferrer" }, s.title) : s.title)))]
              : null,
            search,
            o.explain.fromDictionary && !o.explain.updating
              ? h("button", {
                  class: "btn btn-secondary", type: "button", "data-key": "check-again", disabled: o.explainDisabled !== null, onclick: o.onExplain,
                }, icon(Sparkles, 20), "Check again")
              : null,
          ]
        : [
            h("button", {
              class: "btn btn-secondary", type: "button", "data-key": "explain", disabled: o.explainDisabled !== null || o.explain.status === "loading", onclick: o.onExplain,
            }, icon(Sparkles, 20), o.explain.status === "loading" ? "Getting a typical recipe…" : "Explain this dish"),
            h("p", { class: "caption" }, o.explainDisabled ?? "Sends only the dish name to Google."),
            o.explain.status === "error" ? h("p", { class: "note" }, "Couldn't reach Google. The verdict above still stands.") : null,
          ],
    ) : null,
    h("button", { class: "btn btn-primary btn-wide", type: "button", "data-key": "ask-staff", onclick: o.onStaff }, icon(IdCard, 20), "Ask the staff"),
  );
}

const time = (d: Date) => d.toLocaleTimeString("en-US", { hour: "numeric", minute: "2-digit", second: "2-digit" });
const secs = (ms: number) => (ms < 1000 ? `${ms} ms` : `${(ms / 1000).toFixed(1)} s`);

export function sentPanel(entries: readonly SentEntry[], route: Route, country: string): HTMLElement {
  // "What was sent" above "Nothing left this device" contradicts itself, so on-device work gets its own title.
  const stayed = route === "onDevice" || (entries.length > 0 && entries.every((e) => e.where === "onDevice"));
  const title = stayed ? "What the AI saw" : "What was sent";
  return h("section", { class: "sent", "aria-label": title },
    h("h3", null, icon(Send, 20), title),
    h("p", { class: "sent-route" }, routeExplainer(route, country, entries.filter((e) => e.where === (route === "cloud" ? "cloud" : "onDevice")).map((e) => e.task))),
    h("p", { class: "sent-lock" }, icon(Lock, 18), "Your allergies: never sent."),
    entries.length === 0
      ? h("p", { class: "caption" }, "Nothing has been sent.")
      : h("ul", { class: "sent-list" }, entries.map((e) => h("li", null,
          h("p", { class: "sent-where" }, icon(e.where === "onDevice" ? Cpu : Cloud, 18),
            h("strong", null, e.where === "onDevice" ? "Stayed on this device" : "Sent to Google"),
            h("span", { class: "caption" }, `${e.task}, ${time(e.at)}, took ${secs(e.ms)}`)),
          e.thumb ? h("figure", { class: "sent-photo" }, h("img", { src: e.thumb, alt: "", width: 96 }), h("figcaption", null, "Menu photo, no allergy data")) : null,
          h("details", { class: "sent-text" }, h("summary", null, h("span", null, "Show the exact text"), icon(ChevronDown, 18)), h("pre", null, e.text)),
        ))),
  );
}
