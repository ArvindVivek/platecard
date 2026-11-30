import { readFileSync } from "node:fs";
import { InferenceMode } from "firebase/ai";
import { describe, expect, it } from "vitest";
import { DEFAULT_SETTINGS, fromRaw } from "../../src/engine/remoteSettings";
import { inferenceMode, isRetryableModelError } from "../../src/ai/hybrid";
import { fitLongEdge } from "../../src/ai/image";
import { dishKey, mergeSources, mergeWords, parseEntry, sha256hex, toEntry } from "../../src/ai/dictionary";
import { explainPayload, isAllowedSource, pageTitle, parseMatch, parseRead, parseRecipe, wikipediaUrls } from "../../src/ai/requests";
import { allEntries, record, subscribe } from "../../src/ai/sentLog";

const keys = JSON.parse(readFileSync(new URL("../../../fixtures/parity/dish-keys.json", import.meta.url), "utf8")) as {
  keys: Array<{ id: string; lang: "ja" | "es"; name: string }>;
};

describe("inference mode kill switch", () => {
  it("maps web_inference_mode", () => {
    expect(inferenceMode(DEFAULT_SETTINGS)).toBe(InferenceMode.PREFER_ON_DEVICE);
    expect(inferenceMode({ ...DEFAULT_SETTINGS, webInferenceMode: "only_in_cloud" })).toBe(InferenceMode.ONLY_IN_CLOUD);
    expect(inferenceMode({ ...DEFAULT_SETTINGS, webInferenceMode: "only_on_device" })).toBe(InferenceMode.ONLY_ON_DEVICE);
  });
  it("on_device_enabled false forces the cloud whatever the mode", () => {
    expect(inferenceMode({ ...DEFAULT_SETTINGS, onDeviceEnabled: false, webInferenceMode: "only_on_device" })).toBe(InferenceMode.ONLY_IN_CLOUD);
  });
});

describe("photo sizing (contract C)", () => {
  it("fits the long edge to 1600 px and never upscales", () => {
    expect(fitLongEdge(4032, 3024)).toEqual({ width: 1600, height: 1200 });
    expect(fitLongEdge(3024, 4032)).toEqual({ width: 1200, height: 1600 });
    expect(fitLongEdge(800, 600)).toEqual({ width: 800, height: 600 });
  });
});

describe("model replies", () => {
  it("reads lines, keeps prices, drops blanks, tolerates code fences", () => {
    const text = '```json\n{"lines":[{"text":" 唐揚げ ","price":"680円"},{"text":""},{"text":"枝豆"},"Flan"]}\n```';
    expect(parseRead(text)).toEqual([{ text: "唐揚げ", price: "680円" }, { text: "枝豆" }, { text: "Flan" }]);
  });
  it("match replies default to unknown", () => {
    expect(parseMatch('{"items":[{"dishId":"karaage","englishName":"Fried chicken"},{}]}').items)
      .toEqual([{ dishId: "karaage", englishName: "Fried chicken" }, { dishId: "unknown", englishName: "" }]);
  });
  it("recipes are lowercased and capped at 20 ingredients and 10 hidden", () => {
    const many = Array.from({ length: 30 }, (_, i) => `Item ${i}`);
    const r = parseRecipe(`Here you go: {"englishName":"Karaage","ingredients":${JSON.stringify(many)},"hidden":${JSON.stringify(many)}}`);
    expect(r.ingredients).toHaveLength(20);
    expect(r.hidden).toHaveLength(10);
    expect(r.ingredients[0]).toBe("item 0");
  });
  it("throws on a reply with no JSON", () => {
    expect(() => parseRecipe("Sorry, I cannot help.")).toThrow();
  });
});

describe("dish dictionary keys (contract B)", () => {
  it("web crypto keys match the Swift-recorded ids", async () => {
    for (const k of keys.keys) expect(await dishKey(k.lang, k.name)).toBe(k.id);
  });
  it("sha256hex", async () => {
    expect(await sha256hex("abc")).toBe("ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad");
  });
  it("entries keep only contract fields within the caps", () => {
    const e = toEntry("唐揚げ", "ja", { englishName: "x", ingredients: Array(25).fill("a"), hidden: Array(12).fill("b") },
      [...Array(7)].map((_, i) => ({ title: `t${i}`, url: i === 0 ? "javascript:x" : `https://en.wikipedia.org/wiki/${i}` })), "m");
    expect(Object.keys(e).sort()).toEqual(["hidden", "ingredients", "lang", "model", "name", "platform", "sources"]);
    expect(e.ingredients).toHaveLength(20);
    expect(e.hidden).toHaveLength(10);
    expect(e.sources).toHaveLength(5);
    expect(e.sources.every((s) => s.url.startsWith("https://"))).toBe(true);
    expect(e.platform).toBe("web");
  });
  it("keeps only Wikipedia source links", () => {
    const urls = ["https://example.com/a", "http://en.wikipedia.org/wiki/A", "https://en.wikipedia.org.evil.example/a", "https://ja.wikipedia.org/wiki/A", `https://en.wikipedia.org/${"x".repeat(500)}`];
    expect(urls.filter(isAllowedSource)).toEqual(["https://ja.wikipedia.org/wiki/A"]);
    const e = toEntry("唐揚げ", "ja", { englishName: "", ingredients: ["chicken"], hidden: [] }, urls.map((url) => ({ title: "t", url })), "m");
    expect(e.sources.map((s) => s.url)).toEqual(["https://ja.wikipedia.org/wiki/A"]);
  });
});

describe("saved recipes are checked on read (contract B)", () => {
  const good = { name: "唐揚げ", lang: "ja", ingredients: ["chicken"], hidden: ["frying oil"], sources: [{ title: "t", url: "https://en.wikipedia.org/wiki/Karaage" }], model: "m", platform: "ios", uid: "u" };
  it("accepts a well-formed doc and keeps its platform", () => {
    expect(parseEntry(good, "ja", "唐揚げ")).toMatchObject({ ingredients: ["chicken"], hidden: ["frying oil"], platform: "ios" });
  });
  it("misses on a wrong type, language, platform or empty ingredients", () => {
    for (const bad of [{ ingredients: ["a", 1] }, { hidden: "oil" }, { lang: "es" }, { platform: "android" }, { ingredients: [] }, { sources: [{ title: 1, url: "x" }] }, { name: 7 }]) {
      expect(parseEntry({ ...good, ...bad }, "ja", "唐揚げ")).toBeNull();
    }
    expect(parseEntry(null, "ja", "x")).toBeNull();
  });
  it("drops an off-list link instead of showing it", () => {
    const e = parseEntry({ ...good, sources: [{ title: "x", url: "https://evil.example/" }, ...good.sources] }, "ja", "唐揚げ");
    expect(e?.sources.map((s) => s.url)).toEqual(["https://en.wikipedia.org/wiki/Karaage"]);
  });
  it("a fresh Explain only adds words to a saved one", () => {
    expect(mergeWords(["Chicken", "soy sauce"], ["chicken", "wheat flour", ""])).toEqual(["Chicken", "soy sauce", "wheat flour"]);
    const s = (url: string) => ({ title: "t", url });
    expect(mergeSources([s("a"), s("b")], [s("b"), s("c")]).map((x) => x.url)).toEqual(["a", "b", "c"]);
  });
});

describe("explain tool (Remote Config explain_tool)", () => {
  it("builds English and pack-language Wikipedia search pages", () => {
    expect(wikipediaUrls(" 唐揚げ ", "ja")).toEqual([
      "https://en.wikipedia.org/wiki/Special:Search?search=%E5%94%90%E6%8F%9A%E3%81%92",
      "https://ja.wikipedia.org/wiki/Special:Search?search=%E5%94%90%E6%8F%9A%E3%81%92",
    ]);
    expect(wikipediaUrls("pan & tomate", "es")[1]).toBe("https://es.wikipedia.org/wiki/Special:Search?search=pan%20%26%20tomate");
    expect(wikipediaUrls("x", "fr")).toHaveLength(1);
    expect(wikipediaUrls("  ", "ja")).toEqual([]);
    expect(wikipediaUrls("唐揚げ", "ja").every(isAllowedSource)).toBe(true);
  });
  it("titles a source from the article or the search term", () => {
    expect(pageTitle("https://ja.wikipedia.org/wiki/%E8%8C%B6%E7%A2%97%E8%92%B8%E3%81%97")).toBe("茶碗蒸し (Wikipedia)");
    expect(pageTitle("https://en.wikipedia.org/wiki/Pan_con_tomate")).toBe("Pan con tomate (Wikipedia)");
    expect(pageTitle("https://en.wikipedia.org/wiki/Special:Search?search=%E5%94%90")).toBe("唐 (Wikipedia)");
  });
  it("sends the pages only when there are some", () => {
    expect(explainPayload("唐揚げ", "Japan", ["u1", "u2"])).toBe('Typical recipe for the dish named "唐揚げ" in Japan. Pages: u1 u2');
    expect(explainPayload("唐揚げ", "Japan", [])).toBe('Typical recipe for the dish named "唐揚げ" in Japan.');
  });
  it("Remote Config picks the tool, anything unknown falls back to url_context", () => {
    const get = (v: string) => (k: string) => ({ asString: () => (k === "explain_tool" ? v : ""), asBoolean: () => true, asNumber: () => 8 });
    expect(DEFAULT_SETTINGS.explainTool).toBe("url_context");
    expect(fromRaw(get("google_search")).explainTool).toBe("google_search");
    expect(fromRaw(get("bing")).explainTool).toBe("url_context");
    expect(fromRaw(get("")).explainTool).toBe("url_context");
  });
});

describe("cloud model fallback (Remote Config cloud_model_fallback)", () => {
  it("retries only on quota and server errors, the same list as iOS", () => {
    for (const m of ["[429 Too Many Requests] RESOURCE_EXHAUSTED", "[503 ] UNAVAILABLE", "500 INTERNAL", "502", "504 DEADLINE_EXCEEDED"]) {
      expect(isRetryableModelError(new Error(m))).toBe(true);
    }
    for (const m of ["[400 Bad Request] INVALID_ARGUMENT", "[403 ] PERMISSION_DENIED", "timed out after 180000 ms", "Firebase is not configured"]) {
      expect(isRetryableModelError(new Error(m))).toBe(false);
    }
  });
  it("a blank remote value keeps the default fallback", () => {
    const get = (v: string) => (k: string) => ({ asString: () => (k === "cloud_model_fallback" ? v : ""), asBoolean: () => true, asNumber: () => 8 });
    expect(fromRaw(get("  ")).cloudModelFallback).toBe("gemini-3.5-flash-lite");
    expect(fromRaw(get(" gemini-x ")).cloudModelFallback).toBe("gemini-x");
  });
});

describe("what was sent log", () => {
  it("records newest first and notifies listeners", () => {
    let seen = 0;
    const off = subscribe((es) => { seen = es.length; });
    record({ task: "a", where: "cloud", ms: 1, text: "one" });
    record({ task: "b", where: "onDevice", ms: 2, text: "two" });
    off();
    expect(allEntries()[0]!.text).toBe("two");
    expect(seen).toBe(allEntries().length);
  });
});
