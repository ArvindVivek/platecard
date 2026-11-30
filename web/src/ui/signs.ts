// Verdict signs (design-v2 section 7): readable without color. Shape, word, fill, and fixed order
// all differ; color is the fourth signal. Paths are Lucide's octagon-x and
// message-circle-question-mark, filled.
import { Verdict } from "../engine/models";
import { svg } from "./dom";

const OCTAGON =
  "M2.586 16.726A2 2 0 0 1 2 15.312V8.688a2 2 0 0 1 .586-1.414l4.688-4.688A2 2 0 0 1 8.688 2h6.624a2 2 0 0 1 1.414.586l4.688 4.688A2 2 0 0 1 22 8.688v6.624a2 2 0 0 1-.586 1.414l-4.688 4.688a2 2 0 0 1-1.414.586H8.688a2 2 0 0 1-1.414-.586z";
const BUBBLE = "M2.992 16.342a2 2 0 0 1 .094 1.167l-1.065 3.29a1 1 0 0 0 1.236 1.168l3.413-.998a2 2 0 0 1 1.099.092 10 10 0 1 0-4.777-4.719";

const MARKUP: Record<Verdict, string> = {
  [Verdict.avoid]:
    `<path d="${OCTAGON}" class="sign-avoid-fill"/>` +
    `<path d="m15 9-6 6M9 9l6 6" fill="none" stroke="#fff" stroke-width="2.4" stroke-linecap="round"/>`,
  [Verdict.ask]:
    `<path d="${BUBBLE}" class="sign-ask-fill" stroke="#141A3C" stroke-width="1.6" stroke-linejoin="round"/>` +
    `<path d="M9.09 9a3 3 0 0 1 5.83 1c0 2-3 3-3 3" fill="none" stroke="#141A3C" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"/>` +
    `<path d="M12 17h.01" fill="none" stroke="#141A3C" stroke-width="2.6" stroke-linecap="round"/>`,
  [Verdict.noneListed]:
    `<circle cx="12" cy="12" r="9.6" fill="none" class="sign-none-stroke" stroke-width="1.8" stroke-dasharray="3.2 2.6"/>`,
};

export function sign(v: Verdict, size: 24 | 40 | 56): SVGSVGElement {
  return svg(MARKUP[v], size, `sign sign-${size}`);
}

export const SPOKEN: Record<Verdict, string> = {
  [Verdict.avoid]: "Avoid.",
  [Verdict.ask]: "Ask the staff.",
  [Verdict.noneListed]: "No listed allergens. Still ask.",
};
