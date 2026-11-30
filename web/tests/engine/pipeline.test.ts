import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";
import { align, chunks, DEFAULT_CHUNK, INSTRUCTIONS, prompt, type MatchItem } from "../../src/engine/matchPrompt";
import { dishLines } from "../../src/engine/menuLineParser";
import { VERDICTS, verdictTitle } from "../../src/engine/models";
import { DEFAULT_SETTINGS, KEYS, REMOTE_DEFAULTS, sanitizedVerdictCopy } from "../../src/engine/remoteSettings";
import {
  explainRoute, explainUnavailableReason, matchRoute, type RoutingInputs,
} from "../../src/engine/routingPolicy";
import { allergenName, englishAnswer, questions } from "../../src/engine/staffCard";
import { allHeadings, es, fixtureLines, ja } from "./support";

describe("MenuLineParser", () => {
  const headings = allHeadings();

  it("testProbeOCRGivesTwelveDishes", () => {
    const raw = fixtureLines("ocr-ios27.2-sim.txt");
    expect(raw.length).toBe(19);
    const lines = dishLines(raw, headings);
    expect(lines).toEqual([
      "揚げ出し豆腐", "鶏の唐揚げ", "海老天ぷら", "茶碗蒸し", "胡麻和え", "味噌ラーメン",
      "Gambas al ajillo", "Tortilla espanola", "Croquetas de jamon", "Pulpo a la gallega",
      "Ensalada con nueces", "Flan de huevo",
    ]);
  });

  it("testStripsPrices", () => {
    const got = dishLines(["味噌ラーメン 950円", "Flan 4,50€", "Pulpo 14,00 €", "Burger $12", "Tea ¥800"], []);
    expect(got).toEqual(["味噌ラーメン", "Flan", "Pulpo", "Burger", "Tea"]);
  });

  it("testDropsPriceOnlyAndShortLines", () => {
    expect(dishLines(["580円", "9,50 €", "a", " ", "-"], [])).toEqual([]);
  });

  it("testDropsHeadingsCaseAndAccentInsensitive", () => {
    expect(dishLines(["MENU DEL DiA", "Menú del día", "お品書き", "Gazpacho"], headings)).toEqual(["Gazpacho"]);
  });
});

describe("RoutingPolicy", () => {
  const inputs = (o: Partial<{ device: boolean; deviceOn: boolean; cloud: boolean; explainOn: boolean; online: boolean }> = {}): RoutingInputs => {
    const { device = true, deviceOn = true, cloud = true, explainOn = true, online = true } = o;
    return {
      onDeviceAvailable: device, onDeviceEnabled: deviceOn, cloudConfigured: cloud,
      cloudExplainEnabled: explainOn, online,
    };
  };

  it("testOnDeviceFirst", () => {
    expect(matchRoute(inputs())).toBe("onDevice");
    expect(matchRoute(inputs({ online: false })), "on-device works offline").toBe("onDevice");
  });

  it("testCloudWhenNoOnDeviceModel", () => {
    expect(matchRoute(inputs({ device: false }))).toBe("cloud");
    expect(matchRoute(inputs({ deviceOn: false })), "Remote Config kill switch").toBe("cloud");
  });

  it("testRulesWhenNothingElse", () => {
    expect(matchRoute(inputs({ device: false, online: false }))).toBe("rules");
    expect(matchRoute(inputs({ device: false, cloud: false }))).toBe("rules");
  });

  it("testExplainIsCloudOnly", () => {
    expect(explainRoute(inputs())).toBe("cloud");
    expect(explainRoute(inputs({ online: false }))).toBeNull();
    expect(explainRoute(inputs({ cloud: false }))).toBeNull();
    expect(explainRoute(inputs({ explainOn: false }))).toBeNull();
  });

  it("testExplainDisabledReasonsArePlainEnglish", () => {
    expect(explainUnavailableReason(inputs())).toBeNull();
    expect(explainUnavailableReason(inputs({ online: false }))).toBe("Needs internet");
    expect(explainUnavailableReason(inputs({ cloud: false }))).toBe("Cloud is not set up in this build");
    expect(explainUnavailableReason(inputs({ explainOn: false }))).toBe("Turned off for now");
  });
});

describe("MatchPrompt", () => {
  const item = (line: string, ids: string[]): MatchItem => ({
    line,
    candidates: ids.flatMap((id) => ja.dishes.filter((d) => d.id === id).slice(0, 1)),
  });

  it("testPromptListsLinesAndCandidates", () => {
    const p = prompt([item("えび天", ["ebi-tempura", "karaage"]), item("謎", [])]);
    expect(p.includes('1. "えび天"')).toBe(true);
    expect(p.includes("ebi-tempura:")).toBe(true);
    expect(p.includes("(no candidates: answer unknown)")).toBe(true);
  });

  it("testPromptNeverCarriesTheProfile", () => {
    // The prompt builder takes no profile at all; check nothing profile-like leaks in either.
    const p = prompt([item("えび天", ["ebi-tempura"])]) + INSTRUCTIONS;
    for (const word of ["severe", "my allerg", "profile", "I am allergic"]) {
      expect(p.toLowerCase().includes(word.toLowerCase()), word).toBe(false);
    }
  });

  it("testAlignFillsMissingAndRejectsUnofferedIds", () => {
    const items = [item("a", ["karaage"]), item("b", ["ebi-tempura"]), item("c", ["goma-ae"])];
    const got = align([
      { dishId: "karaage", englishName: "fried chicken" },
      { dishId: "chawanmushi", englishName: "custard" }, // not offered for b
    ], items);
    expect(got.map((g) => g.dishId)).toEqual(["karaage", "unknown", "unknown"]);
    expect(got[1]?.englishName).toBe("custard");
  });

  it("testAlignDropsExtras", () => {
    const got = align([{ dishId: "karaage", englishName: "x" }, { dishId: "karaage", englishName: "y" }],
      [item("a", ["karaage"])]);
    expect(got.length).toBe(1);
  });

  it("testChunks", () => {
    expect(chunks(Array.from({ length: 13 }, (_, i) => i + 1), 6).map((c) => c.length)).toEqual([6, 6, 1]);
    expect(chunks([1, 2], 0).map((c) => c.length), "size is clamped to 1").toEqual([1, 1]);
    expect(chunks([] as number[], 6).length).toBe(0);
  });
});

describe("Copy", () => {
  it("testVerdictCopySanitizerRejectsSafe", () => {
    const fallback = DEFAULT_SETTINGS.verdictCopyNone;
    expect(sanitizedVerdictCopy("Safe to eat")).toBe(fallback);
    expect(sanitizedVerdictCopy("Looks fine"), "must tell the user to ask").toBe(fallback);
    expect(sanitizedVerdictCopy("Nothing listed, still ask")).toBe("Nothing listed, still ask");
  });

  it("testDefaultsNeverSaySafe", () => {
    const d = DEFAULT_SETTINGS;
    expect(d.verdictCopyNone.toLowerCase().includes("safe")).toBe(false);
    expect(d.verdictCopyNone.toLowerCase().includes("ask")).toBe(true);
    expect(d.cloudModelName).toBe("gemini-3.5-flash");
    expect(d.cloudModelFallback).toBe("gemini-3.5-flash-lite");
    expect(d.chunkLines).toBe(DEFAULT_CHUNK);
  });

  /** The published Remote Config template (repo root) must match the in-app defaults exactly,
   * so the app behaves the same whether or not the fetch succeeds. */
  it("testRemoteConfigTemplateMatchesInAppDefaults", () => {
    const path = fileURLToPath(new URL("../../../remoteconfig.template.json", import.meta.url));
    const json = JSON.parse(readFileSync(path, "utf8")) as { parameters: Record<string, { defaultValue?: { value?: string } }> };
    const params = json.parameters;
    const published: Record<string, string> = {};
    for (const [k, v] of Object.entries(params)) {
      if (typeof v.defaultValue?.value === "string") published[k] = v.defaultValue.value;
    }
    const expected = Object.fromEntries(Object.entries(REMOTE_DEFAULTS).map(([k, v]) => [k, String(v)]));
    // `web_inference_mode` is web-only: the shared template may not publish it yet (the iOS test
    // pins the template to the iOS keys), but when it does, its default must match the web's.
    const webOnly: string[] = [KEYS.webInferenceMode];
    if (!(KEYS.webInferenceMode in params)) for (const k of webOnly) delete expected[k];
    expect(published).toEqual(expected);
    expect(new Set(Object.keys(params))).toEqual(new Set(Object.keys(expected)));
  });

  it("testVerdictTitlesNeverSaySafe", () => {
    for (const v of VERDICTS) {
      const t = verdictTitle(v, DEFAULT_SETTINGS.verdictCopyNone).toLowerCase();
      expect(t.includes("safe"), t).toBe(false);
    }
  });

  it("testPackPhrasesNeverSaySafe", () => {
    // "safe" in English, "安全" in Japanese, "seguro" in Spanish.
    for (const pack of [ja, es]) {
      const p = pack.phrases;
      for (const s of [p.contains, p.sharedOil, p.without, p.yes, p.no, p.unsure]) {
        for (const bad of ["safe", "安全", "seguro"]) expect(s.toLowerCase().includes(bad), s).toBe(false);
      }
    }
  });
});

describe("StaffCard", () => {
  it("testQuestionsAreInTheLocalLanguage", () => {
    const qs = questions(["crustacean", "egg"], ja.phrases, false);
    expect(qs.map((q) => q.id)).toEqual(["contains-crustacean", "contains-egg", "sharedOil-crustacean", "without-crustacean"]);
    const shrimpWord = allergenName(ja.phrases, "crustacean");
    expect(qs[0]?.local.includes(shrimpWord)).toBe(true);
    expect(qs.some((q) => q.local.includes("{allergen}"))).toBe(false);
  });

  it("testSevereAsksSharedOilForEveryAllergen", () => {
    const qs = questions(["crustacean", "egg", "fish"], es.phrases, true);
    expect(qs.filter((q) => q.kind === "sharedOil").length).toBe(3);
  });

  it("testAnswersReadBackInEnglish", () => {
    const q = questions(["fish"], ja.phrases, false)[0]!;
    expect(englishAnswer(q, "yes")).toBe("Yes, contains fish");
    expect(englishAnswer(q, "unsure").includes("AVOID"), "unsure must not reassure").toBe(true);
    expect(englishAnswer(q, "no").includes("careful")).toBe(true);
  });

  it("testEmptyProfileGivesNoQuestions", () => {
    expect(questions([], ja.phrases, true).length).toBe(0);
  });
});
