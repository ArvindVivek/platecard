// Probes ICU's katakana-to-hiragana transform through the Swift oracle.
import { writeFileSync } from "node:fs";
const fold = [];
const chr = (c) => String.fromCodePoint(c);
for (let c = 0x3040; c <= 0x30ff; c++) fold.push(chr(c));
for (let c = 0x31f0; c <= 0x31ff; c++) fold.push(chr(c));
const bases = [];
for (let c = 0x3041; c <= 0x3096; c++) bases.push(chr(c));
for (let c = 0x30a1; c <= 0x30fa; c++) bases.push(chr(c));
bases.push("", "漢", "a", "ー", "ーー", "ン", "ん", "ッ", "っ", "1", " ", "ヽ", "ゝ", "キャ", "きゃ", "ヴ", "ゔ", "ー漢");
for (const b of bases) fold.push(b + "ー", b + "ーー", b + "ーa");
fold.push("コーヒー", "ラーメン", "らーめん", "ケーキ", "ソース", "チーズ", "スープ", "ボーロ", "ゲーム", "カレー", "マヨネーズ", "メニュー", "ドリンク", "ハンバーグ");
writeFileSync(process.argv[2], JSON.stringify({ cases: [], fold, dishKeys: [], parser: [], candidates: [] }));
console.log(fold.length);
