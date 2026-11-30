// Hybrid inference through Firebase AI Logic. Photo reading and line matching prefer Chrome's
// built-in Gemini Nano and fall back to the cloud; Explain is cloud only, grounded in Google Search.
// No function here takes the allergy profile, so it cannot be part of any request.
import {
  getAI, getGenerativeModel, GoogleAIBackend, InferenceMode, InferenceSource,
  type GenerativeModel, type HybridParams, type LanguageModelExpected, type Part,
} from "firebase/ai";
import type { MatchItem } from "../engine/matchPrompt";
import type { RemoteSettings } from "../engine/remoteSettings";
import { firebaseApp } from "./firebase";
import type { MenuPhoto } from "./image";
import {
  EXPLAIN_INSTRUCTIONS, explainPayload, MATCH_INSTRUCTIONS, MATCH_SCHEMA, matchPayload, parseMatch, parseRead,
  parseRecipe, READ_INSTRUCTIONS, READ_PROMPT, READ_SCHEMA, type MatchReply, type ReadLine, type Recipe,
} from "./requests";
import { record, type Where } from "./sentLog";

export type Task = "read" | "match";

/** Chrome's on-device model accepts English, Spanish, and Japanese text. */
const LANGS = ["en", "ja", "es"];
const TEXT_IN: LanguageModelExpected = { type: "text", languages: LANGS };
const IMAGE_IN: LanguageModelExpected = { type: "image" };
const expectedInputs = (task: Task): LanguageModelExpected[] => (task === "read" ? [TEXT_IN, IMAGE_IN] : [TEXT_IN]);
const expectedOutputs: LanguageModelExpected[] = [{ type: "text", languages: LANGS }];

/** Nano reads a 1600 px photo in tens of seconds on a laptop; the cloud usually answers in under
 * ten. Past these limits the call is treated as failed (on-device then falls back to the cloud). */
const TIMEOUT_MS = { onDevice: 90_000, cloud: 45_000 } as const;

function withTimeout<T>(p: Promise<T>, ms: number): Promise<T> {
  return new Promise((resolve, reject) => {
    const t = setTimeout(() => reject(new Error(`timed out after ${ms} ms`)), ms);
    p.then((v) => { clearTimeout(t); resolve(v); }, (e: unknown) => { clearTimeout(t); reject(e as Error); });
  });
}

/** Remote Config kill switch: `web_inference_mode`, and `on_device_enabled` false forces the cloud. */
export function inferenceMode(s: RemoteSettings): InferenceMode {
  if (!s.onDeviceEnabled) return InferenceMode.ONLY_IN_CLOUD;
  switch (s.webInferenceMode) {
    case "only_in_cloud": return InferenceMode.ONLY_IN_CLOUD;
    case "only_on_device": return InferenceMode.ONLY_ON_DEVICE;
    default: return InferenceMode.PREFER_ON_DEVICE;
  }
}

/** What Chrome reports for the on-device model for this task ("unsupported" when the API is absent). */
export async function onDeviceStatus(task: Task): Promise<LanguageModelAvailability | "unsupported"> {
  if (typeof LanguageModel === "undefined" || !LanguageModel) return "unsupported";
  try {
    return await LanguageModel.availability({ expectedInputs: expectedInputs(task), expectedOutputs: [{ type: "text", languages: LANGS }] });
  } catch (e) {
    console.info("[platecard] LanguageModel.availability failed", e);
    return "unavailable";
  }
}

function ai() {
  const app = firebaseApp();
  if (!app) throw new Error("Firebase is not configured");
  return getAI(app, { backend: new GoogleAIBackend(), useLimitedUseAppCheckTokens: true });
}

function model(task: Task, mode: InferenceMode, s: RemoteSettings): GenerativeModel {
  const instructions = task === "read" ? READ_INSTRUCTIONS : MATCH_INSTRUCTIONS;
  const schema = task === "read" ? READ_SCHEMA : MATCH_SCHEMA;
  const params: HybridParams = {
    mode,
    onDeviceParams: {
      createOptions: {
        expectedInputs: expectedInputs(task),
        expectedOutputs,
        initialPrompts: [{ role: "system", content: [{ type: "text", value: instructions }] }],
      },
      promptOptions: { responseConstraint: schema },
    },
    inCloudParams: {
      model: s.cloudModelName,
      systemInstruction: instructions,
      generationConfig: { responseMimeType: "application/json", responseJsonSchema: schema as unknown as Record<string, unknown>, temperature: 0 },
    },
  };
  return getGenerativeModel(ai(), params);
}

export interface Answer<T> { value: T; where: Where; ms: number }

const whereOf = (src: InferenceSource | undefined): Where => (src === InferenceSource.ON_DEVICE ? "onDevice" : "cloud");

/** Runs one hybrid call. The SDK does not retry in the cloud when the on-device call throws, so a
 * failed or timed-out on-device attempt is retried here with a cloud-only model. */
async function run<T>(
  task: Task, s: RemoteSettings, parts: Part[], logText: string, parse: (text: string) => T, thumb?: string,
): Promise<Answer<T>> {
  const mode = inferenceMode(s);
  const label = task === "read" ? "Read the menu photo" : "Match dish names";
  const attempt = async (m: InferenceMode): Promise<Answer<T>> => {
    const started = performance.now();
    const guessOnDevice = m !== InferenceMode.ONLY_IN_CLOUD;
    const res = await withTimeout(model(task, m, s).generateContent(parts), guessOnDevice ? TIMEOUT_MS.onDevice : TIMEOUT_MS.cloud);
    const ms = Math.round(performance.now() - started);
    const where = whereOf(res.response.inferenceSource);
    record({ task: label, where, ms, text: logText, thumb });
    console.info(`[platecard] ${task} ${where} ${ms} ms`);
    return { value: parse(res.response.text()), where, ms };
  };
  try {
    return await attempt(mode);
  } catch (e) {
    if (mode !== InferenceMode.PREFER_ON_DEVICE) throw e;
    console.info(`[platecard] ${task} on-device attempt failed; retrying in the cloud`, e);
    return attempt(InferenceMode.ONLY_IN_CLOUD);
  }
}

/** Contract C: the photo plus "copy exactly, do not translate". No allergy data is in the request. */
export function readPhoto(photo: MenuPhoto, s: RemoteSettings): Promise<Answer<ReadLine[]>> {
  const parts: Part[] = [{ type: "inlineData", inlineData: { mimeType: "image/jpeg", data: photo.base64 } }, { type: "text", text: READ_PROMPT }];
  const log = `Instructions: ${READ_INSTRUCTIONS}\n\nPrompt: ${READ_PROMPT}\n\nImage: menu photo, JPEG ${photo.width} x ${photo.height}`;
  return run("read", s, parts, log, parseRead, photo.thumbUrl);
}

/** One chunk of menu lines with their candidate dish names. */
export function matchChunk(items: MatchItem[], s: RemoteSettings): Promise<Answer<MatchReply>> {
  const text = matchPayload(items);
  return run("match", s, [{ type: "text", text }], `Instructions: ${MATCH_INSTRUCTIONS}\n\n${text}`, parseMatch);
}

export interface Source { title: string; url: string }
export interface Explained { recipe: Recipe; sources: Source[]; searchHtml: string | null; ms: number; model: string }

/** Cloud only (the small on-device model invents recipes), grounded with Google Search. Grounded
 * calls cannot also force a JSON schema, so the reply is JSON in text and parsed leniently. */
export async function explain(dishName: string, country: string, s: RemoteSettings): Promise<Explained> {
  const text = explainPayload(dishName, country);
  const m = getGenerativeModel(ai(), {
    mode: InferenceMode.ONLY_IN_CLOUD,
    inCloudParams: {
      model: s.cloudModelName,
      systemInstruction: EXPLAIN_INSTRUCTIONS,
      tools: [{ googleSearch: {} }],
      generationConfig: { temperature: 0 },
    },
  });
  const started = performance.now();
  const res = await withTimeout(m.generateContent(text), TIMEOUT_MS.cloud);
  const ms = Math.round(performance.now() - started);
  record({ task: "Explain a dish", where: "cloud", ms, text: `Instructions: ${EXPLAIN_INSTRUCTIONS}\n\nPrompt: ${text}\n\nTool: Google Search` });
  const meta = res.response.candidates?.[0]?.groundingMetadata;
  const seen = new Set<string>();
  const sources: Source[] = [];
  for (const c of meta?.groundingChunks ?? []) {
    const url = c.web?.uri;
    if (!url || seen.has(url)) continue;
    seen.add(url);
    sources.push({ title: (c.web?.title ?? url).slice(0, 200), url });
    if (sources.length === 5) break;
  }
  return {
    recipe: parseRecipe(res.response.text()),
    sources,
    searchHtml: meta?.searchEntryPoint?.renderedContent ?? null,
    ms,
    model: s.cloudModelName,
  };
}
