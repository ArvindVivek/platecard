// Firebase startup: app, App Check, and Remote Config. Every failure here is quiet: the page keeps
// working with the spelling rules and the defaults, and the reason goes to the console only.
import { initializeApp, type FirebaseApp } from "firebase/app";
import { initializeAppCheck, ReCaptchaEnterpriseProvider, type AppCheck } from "firebase/app-check";
import { fetchAndActivate, getRemoteConfig, getValue } from "firebase/remote-config";
import { DEFAULT_SETTINGS, fromRaw, REMOTE_DEFAULTS, type RemoteSettings } from "../engine/remoteSettings";

/** Public web config (web API keys are not secrets; App Check and rules protect the project). */
export const FIREBASE_CONFIG = {
  apiKey: "AIzaSyDq2AYLWrIdHR1f4HRZsworfVrhQSsB0iE",
  authDomain: "platecard-hybrid.firebaseapp.com",
  projectId: "platecard-hybrid",
  storageBucket: "platecard-hybrid.firebasestorage.app",
  messagingSenderId: "179901682059",
  appId: "1:179901682059:web:85f9c8651f530d8b221f8e",
};

/** reCAPTCHA Enterprise site key for the hosted site (contract C). */
export const RECAPTCHA_SITE_KEY = "6LdwKTkuAAAAAPUMQaNp0_ooGtXt8EygkEjwD_0w";

declare global {
  var FIREBASE_APPCHECK_DEBUG_TOKEN: string | boolean | undefined;
}

let app: FirebaseApp | null = null;
let appCheck: AppCheck | null = null;

export const isLocalHost = (host = location.hostname): boolean =>
  host === "localhost" || host === "127.0.0.1" || host === "[::1]";

/** Starts Firebase once. Returns null when it cannot start (the page then runs on rules only). */
export function firebaseApp(): FirebaseApp | null {
  if (app) return app;
  try {
    app = initializeApp(FIREBASE_CONFIG);
    if (isLocalHost()) {
      // On localhost reCAPTCHA cannot attest, so App Check uses a registered debug token. It is
      // only baked into local builds (vite `--mode local`), never the hosted build.
      globalThis.FIREBASE_APPCHECK_DEBUG_TOKEN = __APPCHECK_DEBUG_TOKEN__ || true;
    }
    appCheck = initializeAppCheck(app, {
      provider: new ReCaptchaEnterpriseProvider(RECAPTCHA_SITE_KEY),
      isTokenAutoRefreshEnabled: true,
    });
  } catch (e) {
    console.warn("[platecard] Firebase did not start; using spelling rules only.", e);
    app = null;
  }
  return app;
}

export const appCheckInstance = (): AppCheck | null => appCheck;

/** One hour between fetches in production; flags change rarely and the defaults are safe. */
const FETCH_INTERVAL_MS = 60 * 60 * 1000;

let settings: Promise<RemoteSettings> | null = null;

/** Remote Config values, sanitized by the engine. Resolves to the defaults on any failure. */
export function remoteSettings(): Promise<RemoteSettings> {
  return (settings ??= (async () => {
    const a = firebaseApp();
    if (!a) return DEFAULT_SETTINGS;
    try {
      const rc = getRemoteConfig(a);
      rc.settings.minimumFetchIntervalMillis = isLocalHost() ? 0 : FETCH_INTERVAL_MS;
      rc.settings.fetchTimeoutMillis = 5000;
      rc.defaultConfig = REMOTE_DEFAULTS;
      await fetchAndActivate(rc).catch((e: unknown) => console.warn("[platecard] Remote Config fetch failed; using defaults.", e));
      return fromRaw((key) => getValue(rc, key));
    } catch (e) {
      console.warn("[platecard] Remote Config unavailable; using defaults.", e);
      return DEFAULT_SETTINGS;
    }
  })());
}
