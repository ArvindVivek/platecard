// The one page: hero with a live staff card, then four numbered try-it steps (design-v2 section 9).
// Rendering is coarse: each state change rebuilds the steps, keeping focus by data-key.
import { Ban, Camera, ClipboardPaste, Globe, ImageUp, Lock, TriangleAlert, Utensils, X } from "lucide";
import { explain, matchChunk, onDeviceStatus, readPhoto } from "../ai/hybrid";
import { firebaseApp, remoteSettings } from "../ai/firebase";
import { lookup, mergeSources, mergeWords, save, toEntry } from "../ai/dictionary";
import { toMenuPhoto } from "../ai/image";
import { allEntries, subscribe } from "../ai/sentLog";
import { PACKS, type PackID } from "../engine/data";
import { ALLERGEN_IDS, compareAllergens, ENGLISH_NAME, matters, type AllergenID, type LineResult, type Route, type Verdict } from "../engine/models";
import { explainUnavailableReason, matchRoute, type RoutingInputs } from "../engine/routingPolicy";
import { questions } from "../engine/staffCard";
import { MenuSession } from "../flow/session";
import { SAMPLES } from "../flow/samples";
import { h, icon, mount, type Child } from "./dom";
import { badge, counts, detail, linkable, offlineRow, ORDER, row, sentPanel, skeletonRows, tally, type ExplainView } from "./results";
import { closingLine, staffCard, summary, type CardResult } from "./staffCard";
import { initialState, saveProfile, type State } from "./state";
import samplePhotoUrl from "../../../App/Resources/sample-menu.png?url";
import iosResultsUrl from "../../../docs/screenshots/results.png?url";
import iosCardUrl from "../../../docs/screenshots/card.png?url";

const REPO = "https://github.com/ArvindVivek/platecard";
const COUNTRY: Record<PackID, string> = { ja: "Japan", es: "Spain" };
const desktop = window.matchMedia("(min-width: 1024px)");
const reducedMotion = window.matchMedia("(prefers-reduced-motion: reduce)");

const s: State = initialState();
const explains = new Map<string, ExplainView>();
let animateRows = false;
// Entrance motion plays only when the thing really changed, never on every re-render.
let lastSide = "";
let lastSheet = "";
let lastRoute: Route | null = null;
let lastCounts: Record<Verdict, number> | null = null;
let refineAbort: AbortController | null = null;

// ---------- routing facts ----------

function inputs(model: "text" | "image"): RoutingInputs {
  const avail = model === "text" ? s.textModel : s.imageModel;
  return {
    onDeviceAvailable: avail === "available",
    onDeviceEnabled: s.settings.onDeviceEnabled && s.settings.webInferenceMode !== "only_in_cloud",
    cloudConfigured: s.firebaseReady,
    cloudExplainEnabled: s.settings.cloudExplainEnabled,
    online: s.online,
  };
}
const checking = () => s.textModel === "checking";
const plannedRoute = (): Route => matchRoute(inputs("text"));
const photoRoute = (): Route => matchRoute(inputs("image"));
const shownRoute = (): Route => s.lastRoute ?? plannedRoute();

function routeLine(): Child {
  if (checking()) return h("p", { class: "route-line", "aria-live": "polite" }, h("span", { class: "badge badge-quiet" }, "Checking this browser…"));
  const r = plannedRoute();
  const text = r === "onDevice"
    ? "This browser can match dish names on this device."
    : r === "cloud" ? "This browser will send dish names to Google. Never your allergies."
      : "This browser will match dish names by spelling only. No AI is used.";
  return h("p", { class: "route-line", "aria-live": "polite" }, badge(r, openSent), h("span", null, text));
}

// ---------- rendering ----------

let root: HTMLElement;
let heroRoute: HTMLElement;
let stepsEl: HTMLElement;
let bannerEl: HTMLElement;
let sheet: HTMLDialogElement;
let sheetBody: HTMLElement;
let sheetKind: "detail" | "sent" | null = null;
let cardDialog: HTMLDialogElement;

function render(): void {
  const key = (document.activeElement as HTMLElement | null)?.dataset?.key;
  mount(heroRoute, routeLine());
  mount(bannerEl, s.settings.warningBanner ? h("p", { class: "banner", role: "status" }, icon(TriangleAlert, 20), s.settings.warningBanner) : null);
  mount(stepsEl, step1(), step2(), step3(), step4());
  if (sheet.open) renderSheet();
  if (key) (root.querySelector(`[data-key="${CSS.escape(key)}"]`) as HTMLElement | null)?.focus({ preventScroll: true });
  animateRows = false;
}

function stepShell(n: 1 | 2 | 3 | 4, title: string, summaryText: string | null, body: () => Child): HTMLElement {
  const open = s.step === n;
  const reachable = n <= maxStep();
  return h("li", { class: `step${open ? " open" : ""}${reachable ? "" : " locked"}`, id: `step-${n}` },
    h("div", { class: "step-head" },
      h("span", { class: "step-num num", "aria-hidden": "true" }, String(n)),
      h("h3", { class: "step-title" }, title),
      !open && summaryText ? h("p", { class: "step-summary" }, summaryText) : null,
      !open && reachable && n !== 4
        ? h("button", { class: "link", type: "button", "data-key": `change-${n}`, onclick: () => go(n) }, "Change", h("span", { class: "sr" }, ` ${title}`))
        : null,
    ),
    open ? h("div", { class: "step-body" }, body()) : null,
  );
}

function maxStep(): number {
  if (s.profile.allergens.length === 0) return 1;
  if (!s.session && s.phase !== "reading" && s.phase !== "error") return 2;
  return 4;
}

function go(n: 1 | 2 | 3 | 4): void {
  s.step = n;
  render();
  document.getElementById(`step-${n}`)?.scrollIntoView({ behavior: reducedMotion.matches ? "auto" : "smooth", block: "start" });
}

// Step 1: allergies

function tileName(a: AllergenID): [string, string | null] {
  const full = ENGLISH_NAME[a];
  const m = /^(.*?) \((.*)\)$/.exec(full);
  return m ? [m[1]!, m[2]!] : [full, null];
}

function toggle(a: AllergenID): void {
  const has = s.profile.allergens.includes(a);
  const allergens = has ? s.profile.allergens.filter((x) => x !== a) : [...s.profile.allergens, a].sort(compareAllergens);
  setProfile({ ...s.profile, allergens });
}

function setProfile(p: State["profile"]): void {
  s.profile = p;
  saveProfile(p);
  s.session?.setProfile(p);
  render();
}

function profileSummary(): string {
  const names = s.profile.allergens.map((a) => tileName(a)[0]);
  return names.length ? `${names.join(", ")}${s.profile.severe ? ", traces too" : ""}` : "None picked yet";
}

function step1(): HTMLElement {
  return stepShell(1, "Pick your allergies", profileSummary(), () => [
    h("p", { class: "caption lock" }, icon(Lock, 16), "Stays in this browser. Never sent anywhere."),
    h("div", { class: "tiles", role: "group", "aria-label": "Allergies" },
      ALLERGEN_IDS.map((a) => {
        const on = s.profile.allergens.includes(a);
        const [name, examples] = tileName(a);
        return h("button", { class: `tile${on ? " on" : ""}`, type: "button", "aria-pressed": String(on), "data-key": `tile-${a}`, onclick: () => toggle(a) },
          h("span", { class: "tile-text" }, h("span", { class: "tile-name" }, name), examples ? h("span", { class: "tile-ex" }, examples) : null),
          on ? icon(Ban, 20, "tile-ban") : null);
      })),
    h("label", { class: "switch" },
      h("input", { type: "checkbox", role: "switch", checked: s.profile.severe, "data-key": "severe", onchange: (e: Event) => setProfile({ ...s.profile, severe: (e.target as HTMLInputElement).checked }) }),
      h("span", { class: "switch-text" }, h("span", null, "I react to traces"), h("span", { class: "caption" }, "Adds a shared-fryer question to the card."))),
    h("div", { class: "actions" },
      h("button", { class: "btn btn-primary", type: "button", disabled: s.profile.allergens.length === 0, "data-key": "continue-1", onclick: () => go(s.session ? 3 : 2) }, "Continue"),
      s.profile.allergens.length === 0 ? h("p", { class: "caption" }, "Pick at least one.") : null),
  ]);
}

// Step 2: menu

let pasteText = "";

function startSession(packId: PackID, lines: string[] | string, source: State["source"]): void {
  refineAbort?.abort();
  explains.clear();
  s.packId = packId;
  s.source = source;
  s.session = typeof lines === "string" ? MenuSession.fromText(packId, lines, s.profile) : new MenuSession(packId, lines, s.profile);
  s.phase = "ready";
  s.error = null;
  s.filter = null;
  s.selected = null;
  s.lastRoute = null;
  animateRows = true;
  go(3);
  void refine();
}

async function refine(): Promise<void> {
  const session = s.session;
  if (!session || plannedRoute() === "rules") return;
  const ctrl = new AbortController();
  refineAbort = ctrl;
  await session.refine({
    matchChunk: async (items) => {
      try {
        const a = await matchChunk(items, s.settings);
        s.lastRoute = a.where;
        return { matches: a.value.items, route: a.where };
      } catch (e) {
        console.warn("[platecard] match failed; spelling verdicts stand", e);
        return null;
      }
    },
  }, s.settings.chunkLines, () => { if (s.session === session) render(); }, ctrl.signal);
}

async function usePhoto(file: Blob, label: string): Promise<void> {
  refineAbort?.abort();
  s.session = null;
  s.phase = "reading";
  s.error = null;
  s.source = { label, kind: "photo" };
  go(3);
  try {
    const photo = await toMenuPhoto(file);
    const read = await readPhoto(photo, s.settings);
    const lines = read.value.map((l) => l.text).filter((t) => t.trim());
    if (lines.length === 0) { s.phase = "error"; s.error = "none"; render(); return; }
    s.lastRoute = null;
    startSession(s.packId, lines, s.source);
  } catch (e) {
    console.warn("[platecard] photo read failed", e);
    s.phase = "error";
    s.error = "read";
    render();
  }
}

function countryChoice(): HTMLElement {
  return h("fieldset", { class: "seg" },
    h("legend", null, icon(Globe, 18), "Which country's dish list?"),
    (Object.keys(PACKS) as PackID[]).map((p) => h("label", { class: `seg-item${s.packId === p ? " on" : ""}` },
      h("input", { type: "radio", name: "pack", value: p, checked: s.packId === p, "data-key": `pack-${p}`, onchange: () => { s.packId = p; render(); } }),
      `${COUNTRY[p]}, ${PACKS[p].dishes.length} dishes`)));
}

function step2(): HTMLElement {
  const pr = photoRoute();
  const photoOk = pr !== "rules";
  const photoTruth = checking() ? "Checking this browser…"
    : pr === "onDevice" ? "Read on this device." : pr === "cloud" ? "The photo is sent to Google to read the text. Never your allergies."
      : s.online ? "Reading photos is not set up in this build." : "Reading a photo needs internet in this browser.";
  const fileInput = h("input", { type: "file", accept: "image/*", capture: "environment", class: "sr", tabindex: "-1", "aria-hidden": "true",
    onchange: (e: Event) => { const f = (e.target as HTMLInputElement).files?.[0]; if (f) void usePhoto(f, "Your photo"); } });
  const libInput = h("input", { type: "file", accept: "image/*", class: "sr", tabindex: "-1", "aria-hidden": "true",
    onchange: (e: Event) => { const f = (e.target as HTMLInputElement).files?.[0]; if (f) void usePhoto(f, "Your photo"); } });
  return stepShell(2, "Add a menu", s.source?.label ?? null, () => [
    h("div", { class: "choices" },
      h("section", { class: "choice" },
        h("h4", null, icon(Utensils, 20), "Use a sample menu"),
        h("div", { class: "choice-row" }, SAMPLES.map((m) => h("button", {
          class: "btn btn-secondary", type: "button", "data-key": `sample-${m.id}`, onclick: () => startSession(m.pack, m.text, { label: `${m.title} sample`, kind: "sample" }),
        }, h("span", { class: "btn-stack" }, h("span", null, m.title), h("span", { class: "caption" }, m.subtitle)))))),
      h("section", { class: "choice" },
        h("h4", null, icon(ClipboardPaste, 20), "Paste menu text"),
        h("label", { class: "sr", for: "paste" }, "Menu text, one dish per line"),
        h("textarea", { id: "paste", rows: 5, placeholder: "One dish per line", lang: s.packId, value: pasteText, "data-key": "paste", oninput: (e: Event) => { pasteText = (e.target as HTMLTextAreaElement).value; } }),
        countryChoice(),
        h("button", { class: "btn btn-secondary", type: "button", "data-key": "paste-go",
          onclick: () => { if (pasteText.trim()) startSession(s.packId, pasteText, { label: "Pasted text", kind: "paste" }); } }, "Check this text")),
      h("section", { class: "choice" },
        h("h4", null, icon(Camera, 20), "Take or choose a photo"),
        h("p", { class: "caption" }, photoTruth),
        h("div", { class: "choice-row" },
          h("button", { class: "btn btn-secondary", type: "button", disabled: !photoOk, "data-key": "camera", onclick: () => fileInput.click() }, icon(Camera, 20), "Take a photo"),
          h("button", { class: "btn btn-secondary", type: "button", disabled: !photoOk, "data-key": "library", onclick: () => libInput.click() }, icon(ImageUp, 20), "Choose a photo"),
          h("button", { class: "btn btn-secondary", type: "button", disabled: !photoOk, "data-key": "sample-photo", onclick: () => void useSamplePhoto() }, "Try the sample photo")),
        h("p", { class: "caption" }, `Photos use the ${COUNTRY[s.packId]} dish list. Change it under "Paste menu text".`),
        fileInput, libInput),
    ),
  ]);
}

async function useSamplePhoto(): Promise<void> {
  s.packId = "ja";
  const blob = await (await fetch(samplePhotoUrl)).blob();
  await usePhoto(blob, "Sample photo");
}

// Step 3: results

function visibleRows(): LineResult[] {
  const rows = s.session?.rows ?? [];
  return s.filter === null ? rows : rows.filter((r) => r.verdict === s.filter);
}

function selectRow(id: string): void {
  s.selected = id;
  s.panel = "detail";
  if (desktop.matches) render();
  else openSheet("detail");
}

function openSent(): void {
  s.panel = "sent";
  if (desktop.matches && s.step === 3) render();
  else openSheet("sent");
}

function explainView(id: string): ExplainView {
  return explains.get(id) ?? { status: "idle", sources: [], searchHtml: null, fromDictionary: false };
}

async function runExplain(r: LineResult): Promise<void> {
  const session = s.session;
  if (!session) return;
  const lang = session.pack.lang as "ja" | "es";
  explains.set(r.id, { ...explainView(r.id), status: "loading" });
  render();
  // A saved recipe is advisory: anyone signed in anonymously could have written it. It shows at
  // once, and a fresh Explain still runs; the fresh words are merged in, never swapped out, so a
  // verdict can only get stricter. Same order as iOS ExplainService.
  const hit = await lookup(lang, r.raw);
  const hitWords = hit ? [...hit.ingredients, ...hit.hidden] : [];
  if (hit) {
    session.applyRecipe(r.id, { ingredients: hitWords, englishName: "", fromWikipedia: hit.sources.some((x) => linkable(x.url)) });
    explains.set(r.id, { status: "done", sources: hit.sources, searchHtml: null, fromDictionary: true, updating: true, ingredients: hit.ingredients, hidden: hit.hidden });
    render();
  }
  try {
    const out = await explain(r.raw, session.pack.country, lang, s.settings);
    const sources = mergeSources(out.sources, hit?.sources ?? []);
    session.applyRecipe(r.id, {
      ingredients: mergeWords(hitWords, [...out.recipe.ingredients, ...out.recipe.hidden]), englishName: out.recipe.englishName,
      fromWikipedia: sources.some((x) => linkable(x.url)),
    });
    explains.set(r.id, {
      status: "done", sources, searchHtml: out.searchHtml, fromDictionary: false,
      ingredients: mergeWords(hit?.ingredients ?? [], out.recipe.ingredients), hidden: mergeWords(hit?.hidden ?? [], out.recipe.hidden),
    });
    // Notes are create-only, so writing over an existing one is always refused: save only on a miss.
    if (!hit && out.recipe.ingredients.length) void save(toEntry(r.raw, lang, out.recipe, out.sources, out.model));
  } catch (e) {
    console.warn("[platecard] explain failed", e);
    explains.set(r.id, hit ? { ...explainView(r.id), updating: false } : { ...explainView(r.id), status: "error" });
  }
  render();
}

function detailFor(id: string): HTMLElement | null {
  const session = s.session;
  const r = session?.rows.find((x) => x.id === id);
  if (!session || !r) return null;
  return detail({
    row: r, lang: session.pack.lang, country: session.pack.country, noneCopy: s.settings.verdictCopyNone, allergies: session.profile.allergens, hitsAllergy: (w) => session.hitsAllergy(w), refining: session.refining.has(r.id),
    explain: explainView(r.id),
    explainDisabled: explainUnavailableReason(inputs("text")),
    onExplain: () => void runExplain(r),
    onStaff: () => openCard(r),
  });
}

function sentFor(): HTMLElement {
  return sentPanel(allEntries(), shownRoute(), COUNTRY[s.packId]);
}

function step3(): HTMLElement {
  const session = s.session;
  const n = session?.rows.length ?? 0;
  return stepShell(3, "Results", session ? `${n} dishes` : null, () => {
    if (s.phase === "reading") {
      return [h("p", { class: "status", role: "status" }, photoRoute() === "onDevice" ? "Reading the menu on this device…" : "Reading the menu…"), skeletonRows()];
    }
    if (s.phase === "error") {
      return [
        h("p", { class: "note" }, s.error === "none" ? "No menu text found in this photo. Try again closer, with less glare." : "Couldn't read this photo. Try again, or paste the menu text."),
        h("button", { class: "btn btn-secondary", type: "button", "data-key": "again", onclick: () => go(2) }, icon(Camera, 20), "Take another photo"),
      ];
    }
    if (!session) return null;
    const list = h("ul", { class: `rows${animateRows && !reducedMotion.matches ? " arrive" : ""}` },
      visibleRows().map((r, i) => {
        const li = row(r, session.pack.lang, s.settings.verdictCopyNone, session.refining.has(r.id), s.selected === r.id && desktop.matches, () => selectRow(r.id));
        li.style.setProperty("--i", String(Math.min(i, 10)));
        (li.firstElementChild as HTMLElement).dataset.key = r.id;
        return li;
      }));
    const sideKey = `${s.panel}:${s.selected ?? ""}`;
    const side = desktop.matches
      ? h("aside", { class: `side${sideKey !== lastSide ? " enter" : ""}` }, (s.panel === "detail" && s.selected && detailFor(s.selected)) || sentFor())
      : null;
    lastSide = desktop.matches ? sideKey : "";
    const route = shownRoute();
    const routeBadge = badge(route, openSent);
    if (lastRoute !== null && lastRoute !== route) routeBadge.classList.add("swap");
    lastRoute = route;
    const counted = tally(session.rows, s.filter, (v) => { s.filter = v; render(); });
    tickCounts(counted, counts(session.rows));
    return [
      h("div", { class: "results-head" },
        h("h4", { class: "results-title" }, `${n} dishes`, h("span", { class: "caption" }, ` from ${s.source?.label ?? "your menu"}, ${COUNTRY[s.packId]} list`)),
        routeBadge),
      !s.online ? offlineRow() : null,
      counted,
      h("div", { class: "results-grid" }, list, side),
    ];
  });
}

// Step 4: staff card

function cardAllergens(r: LineResult): AllergenID[] {
  const flagged = r.reasons.flatMap((x) => (x.allergen && s.profile.allergens.some((p) => matters(x.allergen!, p)) ? [x.allergen] : []));
  const mine = s.profile.allergens.filter((p) => flagged.some((f) => matters(f, p)));
  return [...new Set([...mine, ...[...s.profile.allergens].sort(compareAllergens)])];
}

function openCard(r: LineResult): void {
  const session = s.session;
  if (!session) return;
  if (sheet.open) sheet.close();
  const pack = session.pack;
  const holder = h("div", { class: "card-holder" });
  const finish = (results: CardResult[]) => {
    s.lastCard = { dish: r.raw, closing: closingLine(results) };
    mount(holder, h("div", { class: "card-done" }, summary(results),
      h("button", { class: "btn btn-primary btn-wide", type: "button", onclick: () => cardDialog.close() }, "Done")));
    (holder.querySelector("button") as HTMLElement | null)?.focus();
  };
  mount(holder, staffCard({ pack, dishName: r.raw, questions: questions(cardAllergens(r), pack.phrases, s.profile.severe), onFinish: finish }));
  mount(cardDialog,
    h("div", { class: "card-bar" },
      h("p", null, "Show this card to the staff"),
      h("button", { class: "icon-btn", type: "button", "aria-label": "Close the card", onclick: () => cardDialog.close() }, icon(X, 24))),
    holder);
  cardDialog.showModal();
  (cardDialog.querySelector(".answer") as HTMLElement | null)?.focus();
}

function step4(): HTMLElement {
  return stepShell(4, "Staff card", s.lastCard ? `${s.lastCard.dish}: ${s.lastCard.closing}` : null, () => [
    s.lastCard
      ? h("p", null, h("strong", { lang: s.session?.pack.lang }, s.lastCard.dish), ` ${s.lastCard.closing}`)
      : h("p", null, "Pick a dish in the results, then tap \"Ask the staff\". The card asks in the local language, one question at a time."),
    h("button", { class: "btn btn-secondary", type: "button", "data-key": "back-3", onclick: () => go(3) }, "Back to results"),
  ]);
}

// ---------- phone sheet ----------

function openSheet(kind: "detail" | "sent"): void {
  sheetKind = kind;
  renderSheet();
  if (!sheet.open) sheet.showModal();
}

function renderSheet(): void {
  const content = sheetKind === "detail" && s.selected ? detailFor(s.selected) : sentFor();
  const key = `${sheetKind ?? ""}:${s.selected ?? ""}`;
  sheet.classList.toggle("enter", key !== lastSheet);
  lastSheet = key;
  mount(sheetBody, content);
}

/** Counts tick up from their last value with a spring pop (v3 "counts tick up"). */
function tickCounts(el: HTMLElement, now: Record<Verdict, number>): void {
  const before = lastCounts;
  lastCounts = now;
  if (!before) return;
  el.querySelectorAll<HTMLElement>(".num").forEach((num, i) => {
    const v = ORDER[i]!;
    const from = before[v], to = now[v];
    if (from === to) return;
    num.classList.add("tick");
    if (reducedMotion.matches) return;
    const start = performance.now(), ms = 360;
    const step = (t: number) => {
      const k = Math.min(1, (t - start) / ms);
      num.textContent = String(Math.round(from + (to - from) * (1 - (1 - k) ** 3)));
      if (k < 1) requestAnimationFrame(step);
    };
    num.textContent = String(from);
    requestAnimationFrame(step);
  });
}

// ---------- hero and static sections ----------

function heroCard(): HTMLElement {
  const pack = PACKS.ja;
  const q = questions(["crustacean"], pack.phrases, false)[0]!;
  const answer = h("p", { class: "hero-answer", "aria-live": "polite" });
  const card = staffCard({
    pack, dishName: "海老天ぷら", questions: [q], hero: true,
    onAnswer: (_q, a) => { answer.textContent = `The staff answered: ${a === "yes" ? "Yes" : a === "no" ? "No" : "Not sure"}`; },
  });
  return h("div", { class: "hero-card" }, card, answer);
}

function whereTable(): HTMLElement {
  return h("table", { class: "where" },
    h("thead", null, h("tr", null, h("th", { scope: "col" }, "Where"), h("th", { scope: "col" }, "What is sent"))),
    h("tbody", null,
      h("tr", null, h("th", { scope: "row" }, "On this device (Gemini Nano in Chrome)"), h("td", null, "Nothing leaves the device. Dish names and the photo stay here.")),
      h("tr", null, h("th", { scope: "row" }, "Google cloud (Gemini through Firebase AI Logic)"), h("td", null, "Only the dish names, or the menu photo to read its text. Never your allergies."))));
}

function facts(): HTMLElement {
  const rowOf = (label: string, body: Child) => h("div", { class: "fact" }, h("h3", null, label), h("div", null, body));
  return h("section", { class: "facts", "aria-label": "How Platecard decides" },
    rowOf("Who decides", h("p", null, "A fixed allergen list decides every verdict. AI only matches menu lines to dish names.")),
    rowOf("One direction", h("p", null, "AI can raise a verdict. It can never lower one.")),
    rowOf("Your allergies", h("p", null, "They stay on this device.")),
    rowOf("Where AI runs", whereTable()),
  );
}

function iphone(): HTMLElement {
  return h("section", { class: "iphone", "aria-labelledby": "iphone-h" },
    h("h2", { id: "iphone-h" }, "Also on iPhone"),
    h("p", null, "The same lists, verdicts, and card, with Apple's built-in model on the phone. ",
      h("a", { href: REPO, target: "_blank", rel: "noopener noreferrer" }, "Source code on GitHub"), "."),
    h("div", { class: "shots" },
      h("figure", null, h("img", { src: iosResultsUrl, alt: "Platecard on iPhone: a menu checked, with Avoid and Ask verdicts", width: 699, height: 1017, loading: "lazy" }), h("figcaption", null, "Results")),
      h("figure", null, h("img", { src: iosCardUrl, alt: "Platecard on iPhone: the staff card asking in Japanese", width: 699, height: 1017, loading: "lazy" }), h("figcaption", null, "Staff card"))));
}

export function start(el: HTMLElement): void {
  root = el;
  heroRoute = h("div", { class: "hero-route" });
  bannerEl = h("div");
  stepsEl = h("ol", { class: "steps" });
  sheetBody = h("div", { class: "sheet-body" });
  sheet = h("dialog", { class: "sheet", "aria-label": "Details" },
    h("div", { class: "sheet-bar" }, h("span", { class: "grabber", "aria-hidden": "true" }),
      h("button", { class: "icon-btn", type: "button", "aria-label": "Close", onclick: () => sheet.close() }, icon(X, 24))),
    sheetBody);
  sheet.addEventListener("click", (e) => { if (e.target === sheet) sheet.close(); });
  cardDialog = h("dialog", { class: "card-dialog", "aria-label": "Staff card" });
  // Closing the card returns to the results, with the step-4 summary updated.
  cardDialog.addEventListener("close", () => render());

  mount(root,
    h("header", { class: "top" }, h("p", { class: "wordmark" }, "Platecard")),
    bannerEl,
    h("main", null,
      h("section", { class: "hero" },
        h("div", { class: "hero-copy" },
          h("h1", null, "Allergy questions for any menu, in any language."),
          h("p", { class: "lede" }, "Platecard reads a menu, marks each dish Avoid, Ask, or No listed allergens, and gives you a card the staff answers by tapping. It never tells you a dish is fine to eat."),
          h("div", { class: "actions" },
            h("button", { class: "btn btn-primary", type: "button", onclick: () => { if (s.profile.allergens.length === 0) go(1); else startSession("ja", SAMPLES[0]!.text, { label: `${SAMPLES[0]!.title} sample`, kind: "sample" }); } }, "Try a sample menu"),
            h("button", { class: "btn btn-secondary", type: "button", onclick: () => go(s.profile.allergens.length ? 2 : 1) }, "Use my own menu")),
          heroRoute),
        heroCard()),
      h("section", { class: "try", "aria-labelledby": "try-h" }, h("h2", { id: "try-h" }, "Try it"), stepsEl),
      facts(),
      iphone()),
    h("footer", null, h("p", null, "A hackathon project, not medical advice. Always tell the staff about your allergy.")),
    sheet, cardDialog);

  render();
  subscribe(() => { if (root) render(); });
  desktop.addEventListener("change", () => { if (sheet.open) sheet.close(); render(); });
  window.addEventListener("online", () => { s.online = true; render(); });
  window.addEventListener("offline", () => { s.online = false; render(); });
  void boot();
}

async function boot(): Promise<void> {
  s.firebaseReady = firebaseApp() !== null;
  const [settings, text, image] = await Promise.all([
    remoteSettings(),
    onDeviceStatus("match").catch(() => "unsupported" as const),
    onDeviceStatus("read").catch(() => "unsupported" as const),
  ]);
  s.settings = settings;
  s.textModel = text;
  s.imageModel = image;
  render();
}
