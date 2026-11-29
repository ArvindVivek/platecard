import Foundation

/// Folds text so that menu spellings, OCR output, and table terms compare equal:
/// NFKC (full-width to half-width), diacritics removed (jamón -> jamon), lowercase,
/// katakana folded to hiragana (エビ -> えび), and runs of whitespace collapsed.
enum Normalizer {
    static func fold(_ s: String) -> String {
        let nfkc = s.precomposedStringWithCompatibilityMapping
        // `.transform(.hiraganaToKatakana, reverse: true)` folds katakana to hiragana and leaves kanji alone.
        let kana = nfkc.applyingTransform(.hiraganaToKatakana, reverse: true) ?? nfkc
        // Strip only Latin combining accents (U+0300–U+036F). Foundation's `.diacriticInsensitive`
        // would also strip Japanese voicing marks (えび -> えひ), which merges unrelated words.
        let decomposed = kana.decomposedStringWithCanonicalMapping.unicodeScalars
            .filter { !(0x0300...0x036F).contains($0.value) }
        let folded = String(String.UnicodeScalarView(decomposed))
            .precomposedStringWithCanonicalMapping
            .lowercased()
        // Dashes vary in OCR; unify them. The Japanese long vowel mark (ー) is kept.
        let unified = folded.replacingOccurrences(of: "[‐-―−]", with: "-", options: .regularExpression)
        return unified
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
    }

    /// True when the string has any CJK or kana characters, which use substring matching.
    static func isCJK(_ s: String) -> Bool {
        s.unicodeScalars.contains { scalar in
            switch scalar.value {
            case 0x3040...0x30FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF: true
            default: false
            }
        }
    }
}
