// Hybrid inference through Firebase AI Logic. Photo reading and line matching prefer Chrome's
// built-in Gemini Nano and fall back to the cloud; Explain is cloud only and reads Wikipedia.
// No function here takes the allergy profile, so it cannot be part of any request.
import {
  getAI, getGenerativeModel, GoogleAIBackend, InferenceMode, InferenceSource, URLRetrievalStatus,
  type GenerativeModel, type HybridParams, type LanguageModelExpected, type Part,
} from "firebase/ai";
import type { MatchItem } from "../engine/matchPrompt";
import type { ExplainTool, RemoteSettings } from "../engine/remoteSettings";
import { firebaseApp } from "./firebase";
import type { MenuPhoto } from "./image";
import {
  EXPLAIN_INSTRUCTIONS, explainPayload, isAllowedSource, MATCH_INSTRUCTIONS, pageTitle, wikipediaUrls, MATCH_SCHEMA, matchPayload, parseMatch, parseRead,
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

/** Nano reads a 1600 px photo in tens of seconds on a laptop and matches a chunk of names in a few;
 * the cloud usually answers in under ten. Past these limits the call is treated as failed (on-device
 * then falls back to the cloud), so a stuck on-device session costs at most this long. */
const TIMEOUT_MS = { onDevice: { read: 90_000, match: 30_000 }, cloud: 45_000 } as const;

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
  let mode = inferenceMode(s);
  // The SDK can still try the on-device model when Chrome is mid-download and then hang; only
  // prefer the device when Chrome says the model is ready right now.
  if (mode === InferenceMode.PREFER_ON_DEVICE && (await onDeviceStatus(task)) !== "available") mode = InferenceMode.ONLY_IN_CLOUD;
  const label = task === "read" ? "Read the menu photo" : "Match dish names";
  const attempt = async (m: InferenceMode): Promise<Answer<T>> => {
    const started = performance.now();
    const guessOnDevice = m !== InferenceMode.ONLY_IN_CLOUD;
    const res = await withTimeout(model(task, m, s).generateContent(parts), guessOnDevice ? TIMEOUT_MS.onDevice[task] : TIMEOUT_MS.cloud);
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

/** The same model answered one Explain in 6 s and timed out at 90 s on the next (iOS, 2026-11-29),
 * so Explain gets the longer limit iOS uses. */
const EXPLAIN_TIMEOUT_MS = 180_000;

/** Allowlisted Wikipedia links, in order, without duplicates, at most five. */
function allowlisted(pairs: Array<{ title: string; url: string }>): Source[] {
  const seen = new Set<string>();
  const out: Source[] = [];
  for (const p of pairs) {
    if (!isAllowedSource(p.url) || seen.has(p.url)) continue;
    seen.add(p.url);
    out.push({ title: p.title.slice(0, 200), url: p.url });
    if (out.length === 5) break;
  }
  return out;
}

const TOOL_LABEL: Record<ExplainTool, string> = { url_context: "Read web pages (Wikipedia)", google_search: "Google Search" };

async function explainCall(dishName: string, country: string, lang: string, s: RemoteSettings, tool: ExplainTool | null): Promise<Explained> {
  const urls = tool === "url_context" ? wikipediaUrls(dishName, lang) : [];
  const text = explainPayload(dishName, country, urls);
  const m = getGenerativeModel(ai(), {
    mode: InferenceMode.ONLY_IN_CLOUD,
    inCloudParams: {
      model: s.cloudModelName,
      systemInstruction: EXPLAIN_INSTRUCTIONS,
      ...(tool ? { tools: [tool === "url_context" ? { urlContext: {} } : { googleSearch: {} }] } : {}),
      generationConfig: { temperature: 0 },
    },
  });
  const started = performance.now();
  const res = await withTimeout(m.generateContent(text), EXPLAIN_TIMEOUT_MS);
  const ms = Math.round(performance.now() - started);
  record({ task: "Explain a dish", where: "cloud", ms, text: `Instructions: ${EXPLAIN_INSTRUCTIONS}\n\nPrompt: ${text}\n\nTool: ${tool ? TOOL_LABEL[tool] : "none"}` });
  const cand = res.response.candidates?.[0];
  const meta = cand?.groundingMetadata;
  const sources = tool === "url_context"
    ? allowlisted((cand?.urlContextMetadata?.urlMetadata ?? [])
        .filter((u) => u.urlRetrievalStatus === URLRetrievalStatus.URL_RETRIEVAL_STATUS_SUCCESS && u.retrievedUrl)
        .map((u) => ({ title: pageTitle(u.retrievedUrl!), url: u.retrievedUrl! })))
    : allowlisted((meta?.groundingChunks ?? []).flatMap((c) => (c.web?.uri ? [{ title: c.web.title ?? c.web.uri, url: c.web.uri }] : [])));
  return {
    recipe: parseRecipe(res.response.text()),
    sources,
    searchHtml: tool === "google_search" ? meta?.searchEntryPoint?.renderedContent ?? null : null,
    ms,
    model: s.cloudModelName,
  };
}

/** Cloud only (the small on-device model invents recipes), with the tool Remote Config
 * `explain_tool` picks. Tool calls cannot also force a JSON schema, so the reply is JSON in text and
 * parsed leniently. If the tool call is refused (say its free-tier quota is spent), it retries once
 * without a tool so the traveler still gets a typical recipe, with no sources. `lang` is the pack id. */
export async function explain(dishName: string, country: string, lang: string, s: RemoteSettings): Promise<Explained> {
  try {
    return await explainCall(dishName, country, lang, s, s.explainTool);
  } catch (e) {
    if (e instanceof Error && e.message.startsWith("timed out")) throw e;
    console.info(`[platecard] explain with ${s.explainTool} refused; retrying without a tool`, e);
    return explainCall(dishName, country, lang, s, null);
  }
}
