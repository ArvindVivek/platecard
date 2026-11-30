// Port of App/Core/Normalizer.swift. `fold` must give byte-identical output to Swift
// `Normalizer.fold` (checked by fixtures/parity/fold.json, recorded from the Swift code).
// Character ranges are built from code points so no invisible character sits in the source.

const cp = (...codes: number[]): string => String.fromCodePoint(...codes);
const range = (from: number, to: number): string => `${cp(from)}-${cp(to)}`;

/** Vowel of each hiragana, for ICU's rule that turns the long-vowel mark into a vowel. */
const VOWEL_ROWS: Array<[string, string]> = [
  ["あ", "ぁあかがさざただなはばぱまゃやらゎわ"],
  ["い", "ぃいきぎしじちぢにひびぴみりゐ"],
  ["う", "ぅうくぐすずっつづぬふぶぷむゅゆるゔ"],
  ["え", "ぇえけげせぜてでねへべぺめれゑ"],
  ["お", "ぉおこごそぞとどのほぼぽもょよろを"],
];
const VOWEL = new Map<string, string>();
for (const [v, row] of VOWEL_ROWS) for (const c of row) VOWEL.set(c, v);

/** ヷヸヹヺ have no precomposed hiragana: ICU writes the base kana plus a combining dakuten (U+3099). */
const DAKUTEN = cp(0x3099);
const VOICED_WA: Record<number, string> = { 0x30f7: "わ" + DAKUTEN, 0x30f8: "ゐ" + DAKUTEN, 0x30f9: "ゑ" + DAKUTEN, 0x30fa: "を" + DAKUTEN };
const LONG_VOWEL_MARK = 0x30fc;

/**
 * Katakana to hiragana exactly as Apple's `applyingTransform(.hiraganaToKatakana, reverse: true)`
 * (ICU Katakana-Hiragana) does it. Besides the plain −0x60 shift, ICU spells out the long-vowel
 * mark: ラーメン -> らあめん. ー stays when the character before it has no vowel (ん, kanji, Latin).
 */
export function katakanaToHiragana(s: string): string {
  let out = "";
  let last = "";
  for (const ch of s) {
    const c = ch.codePointAt(0)!;
    let rep: string;
    if (c === 0x30f5) rep = "か";
    else if (c === 0x30f6) rep = "け";
    else if (c >= 0x30a1 && c <= 0x30f4) rep = cp(c - 0x60);
    else if (VOICED_WA[c]) rep = VOICED_WA[c];
    else if (c === 0x30fd) rep = "ゝ";
    else if (c === 0x30fe) rep = "ゞ";
    else if (c === LONG_VOWEL_MARK) rep = VOWEL.get(last) ?? ch;
    else rep = ch;
    out += rep;
    last = rep.length === 1 ? rep : "";
  }
  return out;
}

/** Unicode White_Space. */
const WHITESPACE_START = new RegExp(
  `^[${range(0x09, 0x0d)} ${cp(0x85, 0xa0, 0x1680)}${range(0x2000, 0x200a)}${cp(0x2028, 0x2029, 0x202f, 0x205f, 0x3000)}]`,
  "u",
);

/** Swift `Character.isWhitespace`: the character's first scalar is White_Space, so a space
 * carrying a combining mark (NFKC turns ゛ into space + U+3099) still counts as whitespace. */
export const isWhitespaceChar = (ch: string): boolean => WHITESPACE_START.test(ch);

/** Swift `lowercased()` maps each scalar on its own: no Greek final-sigma rule (ΣΑΣ -> σασ). */
const lowercaseScalars = (s: string): string => Array.from(s, (c) => c.toLowerCase()).join("");
/** Latin combining accents (U+0300–U+036F) only; Japanese voicing marks must survive (えび != えひ). */
const LATIN_ACCENTS = new RegExp(`[${range(0x300, 0x36f)}]`, "gu");
/** Dashes vary in OCR (U+2010–U+2015 and minus U+2212). The long vowel mark ー is not a dash. */
const DASHES = new RegExp(`[${range(0x2010, 0x2015)}${cp(0x2212)}]`, "gu");

/**
 * Folds text so that menu spellings, OCR output, and table terms compare equal:
 * NFKC (full-width to half-width), katakana folded to hiragana (エビ -> えび), Latin accents removed
 * (jamón -> jamon), lowercase, dashes unified, and runs of whitespace collapsed.
 */
export function fold(s: string): string {
  const kana = katakanaToHiragana(s.normalize("NFKC"));
  const stripped = lowercaseScalars(kana.normalize("NFD").replace(LATIN_ACCENTS, "").normalize("NFC"));
  // Swift `split(whereSeparator: \.isWhitespace)` + `joined(" ")`, by user-perceived characters.
  const words: string[] = [];
  let word = "";
  for (const ch of characters(stripped.replace(DASHES, "-"))) {
    if (isWhitespaceChar(ch)) {
      if (word) words.push(word);
      word = "";
    } else word += ch;
  }
  if (word) words.push(word);
  return words.join(" ");
}

/** True when the string has any CJK or kana characters, which use substring matching. */
export function isCJK(s: string): boolean {
  for (const ch of s) {
    const c = ch.codePointAt(0)!;
    if ((c >= 0x3040 && c <= 0x30ff) || (c >= 0x3400 && c <= 0x4dbf) || (c >= 0x4e00 && c <= 0x9fff) || (c >= 0xf900 && c <= 0xfaff)) {
      return true;
    }
  }
  return false;
}

const segmenter = new Intl.Segmenter(undefined, { granularity: "grapheme" });

/** Swift `Array(string)`: user-perceived characters (grapheme clusters), not UTF-16 units. */
export function characters(s: string): string[] {
  return Array.from(segmenter.segment(s), (x) => x.segment);
}
