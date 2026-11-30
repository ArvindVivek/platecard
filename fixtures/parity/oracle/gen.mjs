// Writes in.json for the Swift oracle. Run: node gen.mjs <packs dir> <out in.json>
import { readFileSync, writeFileSync } from "node:fs";

const [packsDir, outPath] = process.argv.slice(2);
const P = { allergens: ["fish", "crustacean", "egg"], severe: false };
const only = (...a) => ({ allergens: a, severe: false });
const severe = (...a) => ({ allergens: a, severe: true });
const EMPTY = { allergens: [], severe: false };
const ja = (line, profile, note) => ({ line, pack: "ja", profile, note });
const es = (line, profile, note) => ({ line, pack: "es", profile, note });

const cases = [
  // The recorded probe menu (Tests/VerdictEngineTests.testProbeMenuVerdicts), fish + shellfish + egg.
  ja("揚げ出し豆腐", P, "probe menu: dashi broth is often fish"),
  ja("鶏の唐揚げ", P, "probe menu: batter often has egg"),
  ja("海老天ぷら", P, "probe menu: 海老 = shrimp, written on the menu"),
  ja("茶碗蒸し", P, "probe menu: egg custard"),
  ja("胡麻和え", P, "probe menu: sesame and soy only"),
  ja("味噌ラーメン", P, "probe menu: egg and fish stock often"),
  es("Gambas al ajillo", P, "probe menu: gambas = shrimp"),
  es("Tortilla espanola", P, "probe menu: egg"),
  es("Croquetas de jamon", P, "probe menu: egg in the coating"),
  es("Pulpo a la gallega", P, "probe menu"),
  es("Ensalada con nueces", P, "probe menu"),
  es("Flan de huevo", P, "probe menu: huevo = egg"),
  // Egg compounds hit; a bare 玉 never does.
  ja("かき玉汁", P, "egg-drop soup, not a pack dish: the table alone says egg"),
  ja("かきたまうどん", only("egg"), "egg compound"),
  ja("玉とじ丼", only("egg"), "egg compound"),
  ja("カツ卵とじ", only("egg"), "egg compound"),
  ja("温玉のせ", only("egg"), "egg compound"),
  ja("味玉ラーメン", only("egg"), "egg compound"),
  ja("目玉焼き", only("egg"), "egg compound"),
  ja("天津飯", only("egg"), "egg compound"),
  ja("親子煮", only("egg"), "egg compound"),
  ja("玉ねぎ", only("egg"), "onion: must NOT trigger egg"),
  ja("玉ねぎのサラダ", only("egg"), "onion salad: must NOT trigger egg"),
  ja("玉こんにゃく", only("egg"), "konjac balls: must NOT trigger egg"),
  // Hidden fish in dashi, every common spelling.
  ja("茶わん蒸し", only("fish"), "dashi: fish"),
  ja("茶わんむし", only("fish"), "dashi: fish"),
  ja("ちゃわんむし", only("fish"), "dashi: fish"),
  ja("だし巻き玉子", only("fish"), "dashi: fish"),
  ja("揚げ出し豆腐", only("fish"), "agedashi tofu: dashi -> fish"),
  ja("みそ汁", only("fish"), "dashi: fish"),
  ja("味噌汁", only("fish"), "dashi: fish"),
  ja("お吸い物", only("fish"), "dashi: fish"),
  ja("きつねうどん", only("fish"), "dashi: fish"),
  ja("ざるそば", only("fish"), "dashi: fish"),
  ja("天ぷら蕎麦", only("fish"), "dashi: fish"),
  // Kana variants and width.
  ja("エビフライ", only("crustacean"), "katakana shrimp"),
  ja("えびフライ", only("crustacean"), "hiragana shrimp"),
  ja("ｴﾋﾞﾌﾗｲ", only("crustacean"), "half-width katakana shrimp"),
  ja("えび天ぷら", only("crustacean"), "respelled pack dish"),
  // Unknown dishes, empty and severe profiles.
  ja("店長の気まぐれ", P, "unknown dish: ASK"),
  es("Hamburguesa americana", P, "unknown dish: ASK"),
  ja("海老天ぷら", EMPTY, "empty profile never avoids"),
  ja("胡麻和え", severe("fish", "crustacean", "egg"), "severe raises none listed to ASK"),
  ja("海老天ぷら", severe("crustacean"), "severe never lowers AVOID"),
  es("Pulpo a la gallega", severe("egg"), "severe: cross-contact"),
  // Gluten and wheat.
  ja("鶏の唐揚げ", only("gluten"), "karaage batter is wheat, which matters to gluten"),
  ja("うどん", only("wheat"), "wheat noodles"),
  es("Pan con tomate", only("gluten"), "bread"),
  es("Cerveza", only("gluten"), "beer: gluten"),
  // One line per remaining allergen.
  es("Calamares a la romana", only("mollusc"), "squid"),
  ja("たこ焼き", only("mollusc"), "octopus"),
  es("Pollo con cacahuetes", only("peanut"), "peanut"),
  ja("ピーナッツ和え", only("peanut"), "peanut"),
  ja("冷奴", only("soy"), "tofu"),
  ja("醤油ラーメン", only("soy", "wheat"), "soy sauce"),
  es("Queso manchego", only("milk"), "cheese"),
  es("Arroz con leche", only("milk"), "milk"),
  es("Ensalada con nueces", only("treeNut"), "walnuts"),
  ja("アーモンド豆腐", only("treeNut"), "almond"),
  es("Crema de apio", only("celery"), "celery"),
  es("Salchichas con mostaza", only("mustard"), "mustard"),
  ja("おでん", only("mustard"), "oden is served with karashi"),
  es("Tostada con sésamo", only("sesame"), "sesame with accent"),
  ja("胡麻和え", only("sesame"), "sesame"),
  es("Mejillones al vino blanco", only("sulfite"), "wine: sulfites"),
  es("Altramuces", only("lupin"), "lupin beans"),
  es("Boquerones en vinagre", only("fish"), "anchovies"),
  es("Paella de marisco", only("crustacean", "mollusc"), "seafood"),
  // Spanish accents and OCR slips.
  es("Tortilla española", only("egg"), "accent folds"),
  es("TORTILLA ESPAÑOLA", only("egg"), "upper case and accent fold"),
  es("Tortilla esparola", only("egg"), "OCR slip still matches"),
  es("Tortilla espariola", only("egg"), "OCR slip from the demo menu"),
  es("Croquetas de jamón", only("egg", "milk", "wheat"), "accented pack spelling"),
  es("Pescaíto frito", only("fish", "gluten"), "accented i"),
  es("Huevos rotos", only("egg"), "plural huevos"),
  es("Huevones", only("egg"), "word boundary: huevo must not fire inside a longer word"),
  es("Gambas al ajillo con pan", only("crustacean", "gluten"), "contained name plus bread"),
  // Language gate: a Latin line on the Japan pack names no dish, but the table still reads it.
  ja("Gambas al ajillo", P, "Latin line against the Japan pack"),
  // Demo menu respellings.
  ja("濃厚とんこつらぁめん", P, "demo menu: needs the model to be named"),
  ja("季節の天ぷら盛り", P, "demo menu"),
  ja("季節の炊き合わせ", P, "demo menu: not in the pack"),
];

const pd = (line, dishId, englishName, profile = P, candidates) => ({ line, pack: "ja", profile, dishId, englishName, ...(candidates ? { candidates } : {}) });
const merges = [
  { ...pd("海老天ぷら", "goma-ae", "seaweed tempura", P, ["goma-ae"]), note: "model never downgrades AVOID" },
  { ...pd("店長の気まぐれ", "unknown", "chef's special", P, ["karaage"]), note: "unknown pick adds nothing" },
  { ...pd("店長の気まぐれ", "chawanmushi", "egg custard", P, ["chawanmushi"]), note: "unrelated pick: ASK, no name" },
  { ...pd("店長の気まぐれ", "chawanmushi", "egg custard", P, ["karaage"]), note: "id not offered is ignored" },
  { ...pd("店長の気まぐれ", "safe-salad", "salad", P, ["karaage"]), note: "invented id is ignored" },
  { ...pd("茶わんむし風", "chawanmushi", "whatever", P, ["chawanmushi"]), note: "corroborated pick gets the pack name and AVOID" },
  { ...pd("Pulpo a la gallega", "karaage", "Japanese fried chicken", P, ["karaage"]), note: "cross-language pick adds nothing" },
  // Recorded on-device and cloud picks on the demo menu (candidates from the matcher).
  ...[
    ["茶わんむし", "chawanmushi"], ["濃厚とんこつらぁめん", "tonkotsu-ramen"], ["季節の天ぷら盛り", "ebi-tempura"],
    ["だし巻き玉子", "tamagoyaki"], ["かき玉汁", "curry-rice"], ["季節の炊き合わせ", "tempura-moriawase"],
  ].map(([l, id]) => ({ ...pd(l, id, "recorded"), note: "recorded on-device pick, demo menu" })),
  ...[["季節の天ぷら盛り", "tempura-moriawase"], ["かき玉汁", "unknown"], ["季節の炊き合わせ", "unknown"]]
    .map(([l, id]) => ({ ...pd(l, id, "recorded"), note: "recorded cloud pick, demo menu" })),
  { line: "胡麻和え", pack: "ja", profile: P, recipe: ["sesame", "egg yolk", "shrimp"], note: "recipe raises to ASK at most" },
  { line: "胡麻和え", pack: "ja", profile: P, recipe: ["sesame", "egg yolk", "shrimp"], fromWikipedia: true, note: "recipe credits Wikipedia when it has an allowed source" },
  { line: "海老天ぷら", pack: "ja", profile: P, recipe: ["rice"], note: "recipe never lowers AVOID" },
  { line: "揚げ出し豆腐", pack: "ja", profile: P, recipe: [], note: "empty recipe keeps the verdict" },
  { line: "店長の気まぐれ", pack: "ja", profile: P, recipe: ["dashi", "bonito flakes", "soy sauce"], note: "recipe hidden ingredients" },
];

const fold = [
  "Jamón IBÉRICO", "Tortilla española", "エビ", "えび", "ｴﾋﾞ", "ごま", "こま", "ヴァイオリン", "ヵヶ", "ヷヸヹヺ", "ラーメン", "ﾗｰﾒﾝ",
  "Ａｂｃ　１２３", "a‐b‑c‒d–e—f―g−h", "  multiple   spaces\tand\ttabs\n", "Ñandú", "Crème brûlée", "㍻", "ﬁlete", "ÇA", "ß", "ΣΑΣ",
  "茶わんむし風", "Pescaíto frito", "ﾊﾟﾝ", "ゝゞヽヾ", "ㇰ", "Ü", "Ǆ", "①", "½", "™", "Ｍｅｎú　ＤＥＬ　Ｄía",
];

const dishKeys = [];
for (const id of ["ja", "es"]) {
  const pack = JSON.parse(readFileSync(`${packsDir}/${id}.json`, "utf8"));
  for (const d of pack.dishes) for (const n of d.names) dishKeys.push({ name: n, lang: id });
}
dishKeys.push({ name: "店長の気まぐれ", lang: "ja" }, { name: "かき玉汁", lang: "ja" }, { name: "TORTILLA ESPAÑOLA", lang: "es" }, { name: "  Pulpo   a la gallega ", lang: "es" });

// Swift's split(separator:) drops empty pieces, so the trailing newline gives no extra line.
const probeRaw = readFileSync(`${packsDir}/../../../fixtures/ocr-ios27.2-sim.txt`, "utf8").split("\n").filter((l) => l.length > 0);
const parser = [
  { raw: probeRaw, headings: "all", note: "probe OCR gives twelve dishes" },
  { raw: ["味噌ラーメン 950円", "Flan 4,50€", "Pulpo 14,00 €", "Burger $12", "Tea ¥800"], headings: "none", note: "strips prices" },
  { raw: ["580円", "9,50 €", "a", " ", "-"], headings: "none", note: "drops price-only and short lines" },
  { raw: ["MENU DEL DiA", "Menú del día", "お品書き", "Gazpacho"], headings: "all", note: "headings, case and accent insensitive" },
  { raw: ["味噌ラーメン ９５０円", "Café 2,50 EUR", "• Patatas bravas", "Paella (2 pers.) 24,00€", "¥1,200"], headings: "none", note: "full-width digits, EUR, bullets" },
];

const candidates = [
  { line: "えび天ぷら", pack: "ja" }, { line: "Tortilla esparola", pack: "es" }, { line: "Croquetas de jamón", pack: "es" },
  { line: "Hamburguesa americana", pack: "es" }, { line: "gambas al ajillo con pan", pack: "es" },
  { line: "濃厚とんこつらぁめん", pack: "ja" }, { line: "季節の天ぷら盛り", pack: "ja" }, { line: "茶わんむし", pack: "ja" },
];

writeFileSync(outPath, JSON.stringify({ cases, merges, fold, dishKeys, parser, candidates }, null, 1));
console.log(cases.length, "cases", merges.length, "merges", dishKeys.length, "keys");
