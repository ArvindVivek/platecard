// Port of the StaffCard enum in App/UI/StaffCardView.swift: card content as pure functions so the
// wording is unit-tested.
import { ENGLISH_NAME, shortName, type AllergenID, type StaffPhrases } from "./models";

export type QuestionKind = "contains" | "sharedOil" | "without";
export type StaffAnswer = "yes" | "no" | "unsure";

export interface StaffQuestion {
  id: string;
  kind: QuestionKind;
  allergen: AllergenID;
  /** the question in the destination language */
  local: string;
  english: string;
}

export const allergenName = (p: StaffPhrases, a: AllergenID): string => p.allergenNames[a] ?? ENGLISH_NAME[a];
export const fill = (p: StaffPhrases, template: string, a: AllergenID): string => template.split("{allergen}").join(allergenName(p, a));

function english(kind: QuestionKind, a: AllergenID): string {
  const n = shortName(a);
  switch (kind) {
    case "contains": return `Does it contain ${n}?`;
    case "sharedOil": return `Is it cooked in shared oil or a shared fryer with ${n}?`;
    case "without": return `Can it be made without ${n}?`;
  }
}

const question = (kind: QuestionKind, a: AllergenID, template: string, p: StaffPhrases): StaffQuestion =>
  ({ id: `${kind}-${a}`, kind, allergen: a, local: fill(p, template, a), english: english(kind, a) });

export function intro(lang: string): string {
  switch (lang) {
    case "ja": return "食物アレルギーがあります。答えをタップしてください。";
    case "es": return "Tengo una alergia alimentaria. Por favor, toque una respuesta.";
    default: return "I have a food allergy. Please tap an answer.";
  }
}

/** Contains for every allergen; shared oil and without for the first one (the flagged one),
 * and shared oil for all of them when the profile is severe. */
export function questions(allergens: AllergenID[], phrases: StaffPhrases, severe: boolean): StaffQuestion[] {
  const out: StaffQuestion[] = allergens.map((a) => question("contains", a, phrases.contains, phrases));
  allergens.forEach((a, i) => {
    if (i === 0 || severe) out.push(question("sharedOil", a, phrases.sharedOil, phrases));
  });
  const first = allergens[0];
  if (first) out.push(question("without", first, phrases.without, phrases));
  return out;
}

export function englishAnswer(q: Pick<StaffQuestion, "kind" | "allergen">, a: StaffAnswer): string {
  const n = shortName(q.allergen);
  if (a === "unsure") return `Staff not sure about ${n}. Treat it as AVOID.`;
  switch (q.kind) {
    case "contains": return a === "yes" ? `Yes, contains ${n}` : `No ${n}, says the staff. Still be careful.`;
    case "sharedOil": return a === "yes" ? `Yes, shared oil or fryer with ${n}` : `No shared oil with ${n}, says the staff`;
    case "without": return a === "yes" ? `Yes, can be made without ${n}` : `Cannot be made without ${n}`;
  }
}
