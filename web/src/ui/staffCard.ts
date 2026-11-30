// The staff card (design-v2 section 8.6): always light, one question per page, three equal answers.
// The staff side never sees red or green: no answer is good or bad from their side.
import { ChevronLeft, Circle, X } from "lucide";
import type { DestinationPack } from "../engine/models";
import { englishAnswer, intro, type StaffAnswer, type StaffQuestion } from "../engine/staffCard";
import { h, icon, mount } from "./dom";

export const INTRO_EN = "I have a food allergy. Please tap an answer.";

export interface CardResult { question: StaffQuestion; answer: StaffAnswer }

/** The diner's closing line. "Without: yes" is good news, so only contains, shared oil, and
 * "not sure" answers count against the dish. */
export function closingLine(results: CardResult[]): string {
  if (results.some((r) => r.answer === "yes" && r.question.kind !== "without")) return "Avoid this dish.";
  if (results.some((r) => r.answer === "unsure")) return "The staff was not sure. Treat it as Avoid.";
  return "The staff said no to each question. Kitchens can still have traces, so decide with care.";
}

const ANSWERS: StaffAnswer[] = ["yes", "no", "unsure"];

function answerLabel(pack: DestinationPack, a: StaffAnswer): string {
  return a === "yes" ? pack.phrases.yes : a === "no" ? pack.phrases.no : pack.phrases.unsure;
}

function mark(pack: DestinationPack, a: StaffAnswer): Node | null {
  // ○ and ✕ are how yes and no are written on Japanese forms; the Spain card uses words only.
  if (pack.lang !== "ja") return null;
  if (a === "yes") return icon(Circle, 26, "answer-mark");
  if (a === "no") return icon(X, 28, "answer-mark");
  return h("span", { class: "answer-mark answer-q", "aria-hidden": "true" }, "?");
}

function introLines(lang: string): string[] {
  const t = intro(lang);
  if (lang === "ja") return t.split("。").filter(Boolean).map((s) => `${s}。`);
  const i = t.indexOf(". ");
  return i > 0 ? [t.slice(0, i + 1), t.slice(i + 2)] : [t];
}

export interface CardOptions {
  pack: DestinationPack;
  dishName: string;
  questions: StaffQuestion[];
  /** hero mode: one question, the answer shows under the card instead of a summary page */
  hero?: boolean;
  onAnswer?: (q: StaffQuestion, a: StaffAnswer) => void;
  onFinish?: (results: CardResult[]) => void;
}

/** Builds the card. Returns the element; it manages its own pages. */
export function staffCard(o: CardOptions): HTMLElement {
  const answers = new Map<string, StaffAnswer>();
  let page = 0;
  const body = h("div", { class: "card-body" });
  const card = h("section", { class: "staff-card light-scope", "aria-label": "Card for the staff" },
    h("header", { class: "card-band", lang: o.pack.lang }, introLines(o.pack.lang).map((l) => h("p", null, l))),
    h("p", { class: "card-gloss" }, INTRO_EN),
    body,
  );

  const render = () => {
    const q = o.questions[page];
    if (!q) return;
    const chosen = answers.get(q.id);
    mount(body,
      h("div", { class: "card-top" },
        page > 0 && !o.hero
          ? h("button", { class: "card-back", type: "button", "aria-label": "Previous question", onclick: () => { page--; render(); } }, icon(ChevronLeft, 24))
          : h("span", { class: "card-back-spacer" }),
        h("h3", { class: "card-dish", lang: o.pack.lang }, o.dishName),
        o.hero ? h("span", { class: "card-back-spacer" }) : h("span", { class: "card-progress num" }, `${page + 1} / ${o.questions.length}`),
      ),
      h("p", { class: "card-question", lang: o.pack.lang }, q.local),
      h("p", { class: "card-question-en" }, q.english),
      h("div", { class: "card-answers", role: "group", "aria-label": "Answers" },
        ANSWERS.map((a) => h("button", {
          class: `answer${chosen === a ? " chosen" : ""}`, type: "button", lang: o.pack.lang, "aria-pressed": String(chosen === a),
          onclick: () => {
            answers.set(q.id, a);
            o.onAnswer?.(q, a);
            if (o.hero) { render(); return; }
            if (page < o.questions.length - 1) { page++; render(); focusFirst(); return; }
            o.onFinish?.(o.questions.map((question) => ({ question, answer: answers.get(question.id) ?? "unsure" })));
          },
        }, mark(o.pack, a), h("span", null, answerLabel(o.pack, a)))),
      ),
    );
  };
  const focusFirst = () => (body.querySelector(".answer") as HTMLElement | null)?.focus();
  render();
  return card;
}

/** The diner's summary after the last answer, in English. */
export function summary(results: CardResult[]): HTMLElement {
  return h("div", { class: "card-summary" },
    h("h3", null, "The staff answered"),
    h("ul", null, results.map((r) => h("li", null, englishAnswer(r.question, r.answer)))),
    h("p", { class: "card-closing" }, closingLine(results)),
  );
}
