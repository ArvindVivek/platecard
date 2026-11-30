import { readFileSync } from "node:fs";
import { InferenceMode } from "firebase/ai";
import { describe, expect, it } from "vitest";
import { DEFAULT_SETTINGS } from "../../src/engine/remoteSettings";
import { inferenceMode } from "../../src/ai/hybrid";
import { fitLongEdge } from "../../src/ai/image";
import { dishKey, sha256hex, toEntry } from "../../src/ai/dictionary";
import { parseMatch, parseRead, parseRecipe } from "../../src/ai/requests";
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
      [...Array(7)].map((_, i) => ({ title: `t${i}`, url: i === 0 ? "javascript:x" : `https://a.b/${i}` })), "m");
    expect(Object.keys(e).sort()).toEqual(["hidden", "ingredients", "lang", "model", "name", "platform", "sources"]);
    expect(e.ingredients).toHaveLength(20);
    expect(e.hidden).toHaveLength(10);
    expect(e.sources).toHaveLength(5);
    expect(e.sources.every((s) => s.url.startsWith("https://"))).toBe(true);
    expect(e.platform).toBe("web");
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
