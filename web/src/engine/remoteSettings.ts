// Port of App/Firebase/RemoteSettings.swift plus the web-only `web_inference_mode` kill switch.
// The app behaves identically with these defaults when Remote Config cannot be reached.
import { DEFAULT_CHUNK } from "./matchPrompt";

export type WebInferenceMode = "prefer_on_device" | "only_in_cloud" | "only_on_device";

/** Tool for the cloud Explain. `url_context` reads Wikipedia and works on the free tier; Grounding
 * with Google Search has no free-tier quota (429 on every call, 2026-11-29). Mirrors iOS `ExplainTool`. */
export type ExplainTool = "url_context" | "google_search";

export interface RemoteSettings {
  /** Billing-free Spark text model (docs/research.md, "Spark text models"). flash-lite: a urlContext
   * Explain took 3.3 s on it against 70 s on flash, with a better answer (2026-11-29). */
  cloudModelName: string;
  /** Tried once when the main model answers 429 (daily free quota spent) or 5xx. Each model has
   * its own free daily quota: gemini-4-hydrogen ran out on 2026-11-29 while both flash models
   * still answered. Mirrors iOS `cloudModelFallback`. */
  cloudModelFallback: string;
  onDeviceEnabled: boolean;
  cloudExplainEnabled: boolean;
  chunkLines: number;
  verdictCopyNone: string;
  warningBanner: string;
  /** Web kill switch: `only_in_cloud` turns off Chrome's built-in model without a deploy. */
  webInferenceMode: WebInferenceMode;
  explainTool: ExplainTool;
}

export const DEFAULT_SETTINGS: RemoteSettings = {
  cloudModelName: "gemini-3.5-flash-lite",
  cloudModelFallback: "gemini-3.5-flash",
  onDeviceEnabled: true,
  cloudExplainEnabled: true,
  chunkLines: DEFAULT_CHUNK,
  verdictCopyNone: "No listed allergens — still ask",
  warningBanner: "",
  webInferenceMode: "prefer_on_device",
  explainTool: "url_context",
};

export const KEYS = {
  cloudModelName: "cloud_model_name",
  cloudModelFallback: "cloud_model_fallback",
  onDeviceEnabled: "on_device_enabled",
  cloudExplainEnabled: "cloud_explain_enabled",
  chunkLines: "chunk_lines",
  verdictCopyNone: "verdict_copy_none",
  warningBanner: "warning_banner",
  webInferenceMode: "web_inference_mode",
  explainTool: "explain_tool",
} as const satisfies Record<keyof RemoteSettings, string>;

/** Defaults handed to Remote Config `defaultConfig`. */
export const REMOTE_DEFAULTS: Record<string, string | number | boolean> = Object.fromEntries(
  (Object.keys(KEYS) as Array<keyof RemoteSettings>).map((k) => [KEYS[k], DEFAULT_SETTINGS[k]]),
);

/** Guards against a bad remote value: the "still ask" copy must never be replaced by something
 * that drops the "ask" or says "safe". */
export function sanitizedVerdictCopy(s: string): string {
  const lower = s.toLowerCase();
  if (s.length === 0 || !lower.includes("ask") || /\bsafe\b/.test(lower)) return DEFAULT_SETTINGS.verdictCopyNone;
  return s;
}

/** Up to 8 lines per prompt: more overflows the on-device window with five candidates each. */
export const clampChunk = (n: number): number => Math.max(1, Math.min(8, Number.isFinite(n) ? Math.trunc(n) : DEFAULT_CHUNK));

export function sanitizedMode(s: string): WebInferenceMode {
  return s === "only_in_cloud" || s === "only_on_device" || s === "prefer_on_device" ? s : DEFAULT_SETTINGS.webInferenceMode;
}

/** Builds settings from raw Remote Config values (strings, as the web SDK returns them). */
export function fromRaw(get: (key: string) => { asString(): string; asBoolean(): boolean; asNumber(): number }): RemoteSettings {
  const model = get(KEYS.cloudModelName).asString().trim();
  return {
    cloudModelName: model.length > 0 ? model : DEFAULT_SETTINGS.cloudModelName,
    cloudModelFallback: get(KEYS.cloudModelFallback).asString().trim() || DEFAULT_SETTINGS.cloudModelFallback,
    onDeviceEnabled: get(KEYS.onDeviceEnabled).asBoolean(),
    cloudExplainEnabled: get(KEYS.cloudExplainEnabled).asBoolean(),
    chunkLines: clampChunk(get(KEYS.chunkLines).asNumber()),
    verdictCopyNone: sanitizedVerdictCopy(get(KEYS.verdictCopyNone).asString()),
    warningBanner: get(KEYS.warningBanner).asString(),
    webInferenceMode: sanitizedMode(get(KEYS.webInferenceMode).asString()),
    explainTool: get(KEYS.explainTool).asString() === "google_search" ? "google_search" : "url_context",
  };
}
