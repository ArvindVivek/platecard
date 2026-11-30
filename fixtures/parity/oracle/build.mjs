// Turns the Swift oracle's output into the committed parity fixtures.
// Run: node build.mjs <oracle out.json> [<extra fold out.json> ...]
// Writes cases.json, merges.json, dish-keys.json, fold.json, parser.json, candidates.json next to
// this folder (fixtures/parity/). See README.md for how to regenerate the oracle output.
import { readFileSync, writeFileSync } from "node:fs";
import { fileURLToPath } from "node:url";

const [mainOut, ...extra] = process.argv.slice(2);
const out = JSON.parse(readFileSync(mainOut, "utf8"));
const dir = fileURLToPath(new URL("..", import.meta.url));
const about =
  "Recorded by running the Swift Core (App/Core/*.swift) on macOS through fixtures/parity/oracle/main.swift. " +
  "Both the iOS tests and the web tests must reproduce every expectation exactly.";
const write = (name, key, rows, extraHeader = {}) =>
  writeFileSync(`${dir}${name}`, JSON.stringify({ about, ...extraHeader, count: rows.length, [key]: rows }, null, 1) + "\n");

const verdicts = { verdicts: "avoid | ask | noneListed (Verdict enum case names)" };
write("cases.json", "cases", out.cases.map((c) => ({
  line: c.line, pack: c.pack, profile: c.profile, note: c.note,
  expectedVerdict: c.expectedVerdict, expectedReasons: c.expectedReasons,
  expectedDishId: c.expectedDishId ?? null, expectedGloss: c.expectedGloss ?? null,
})), verdicts);
write("merges.json", "merges", out.merges, { ...verdicts, route: "model merges use route onDevice; recipe merges call mergeRecipe" });
write("dish-keys.json", "keys", out.dishKeys, { rule: "id = lang + '_' + sha256hex(utf8(fold(name)))" });
const seen = new Set();
const fold = [out.fold, ...extra.map((p) => JSON.parse(readFileSync(p, "utf8")).fold)].flat().filter((f) => !seen.has(f.input) && seen.add(f.input));
write("fold.json", "fold", fold);
write("parser.json", "parser", out.parser, { headings: "'all' = every heading of both packs" });
write("candidates.json", "candidates", out.candidates, { tolerance: "compare distances within 1e-9" });
console.log(`cases ${out.cases.length}, merges ${out.merges.length}, keys ${out.dishKeys.length}, fold ${fold.length}, parser ${out.parser.length}, candidates ${out.candidates.length}`);
