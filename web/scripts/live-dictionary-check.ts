// Live check of the shared dish dictionary against the real project (not the emulator).
// Run from web/: npx vite-node --root . scripts/live-dictionary-check.ts [--peek <dish name>]
// Firestore enforces App Check, so this exchanges the git-ignored web debug token
// (PLATECARD_WEB_JUDGE_DEBUG_TOKEN in ../web.env.local) for an App Check token first.
// Signs in anonymously, writes one true note if none exists (notes are permanent), reads it back as a
// second anonymous traveler through the app's own read validation, and confirms the live rules refuse
// a forged uid and an off-list link. `--peek` only reads one dish's note and prints why it is a miss.
import { readFileSync } from "node:fs";
import { initializeApp } from "firebase/app";
import { CustomProvider, initializeAppCheck } from "firebase/app-check";
import { getAuth, signInAnonymously, signOut } from "firebase/auth";
import { doc, getDoc, getFirestore, serverTimestamp, setDoc } from "firebase/firestore";
import { FIREBASE_CONFIG } from "../src/ai/firebase";
import { dishKey, parseEntry } from "../src/ai/dictionary";

const PROJECT_NUMBER = FIREBASE_CONFIG.messagingSenderId;

function debugToken(): string {
  const file = new URL("../../web.env.local", import.meta.url);
  const line = readFileSync(file, "utf8").split(/\r?\n/).find((l) => l.startsWith("PLATECARD_WEB_JUDGE_DEBUG_TOKEN="));
  const t = line?.slice(line.indexOf("=") + 1).trim().replace(/^"|"$/g, "");
  if (!t) throw new Error("PLATECARD_WEB_JUDGE_DEBUG_TOKEN missing from web.env.local");
  return t;
}

/** Trades the registered debug token for a short-lived App Check token (the REST call the browser
 * debug provider makes). */
async function appCheckToken(): Promise<{ token: string; expireTimeMillis: number }> {
  const res = await fetch(
    `https://firebaseappcheck.googleapis.com/v1/projects/${PROJECT_NUMBER}/apps/${FIREBASE_CONFIG.appId}:exchangeDebugToken?key=${FIREBASE_CONFIG.apiKey}`,
    { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ debugToken: debugToken() }) },
  );
  const j = (await res.json()) as { token?: string; ttl?: string };
  if (!j.token) throw new Error(`App Check debug exchange failed: HTTP ${res.status}`);
  return { token: j.token, expireTimeMillis: Date.now() + parseInt(j.ttl ?? "3600", 10) * 1000 };
}

const NAME = "枝豆";
const NOTE = {
  name: NAME,
  lang: "ja",
  ingredients: ["soybeans", "salt"],
  hidden: [],
  sources: [{ title: "Edamame (Wikipedia)", url: "https://en.wikipedia.org/wiki/Edamame" }],
  model: "live-check",
  platform: "web",
};

async function refused(p: Promise<unknown>): Promise<boolean> {
  try {
    await p;
    return false;
  } catch (e) {
    return String(e).includes("permission-denied") || String(e).includes("PERMISSION_DENIED");
  }
}

async function main() {
  const app = initializeApp(FIREBASE_CONFIG);
  initializeAppCheck(app, { provider: new CustomProvider({ getToken: appCheckToken }), isTokenAutoRefreshEnabled: false });
  const auth = getAuth(app);
  const fs = getFirestore(app);

  const peek = process.argv.indexOf("--peek");
  if (peek > 0) {
    const name = process.argv[peek + 1] ?? "";
    await signInAnonymously(auth);
    const snap = await getDoc(doc(fs, "dishes", await dishKey("ja", name)));
    console.log(`${name}: ${snap.exists() ? "stored" : "no note"}`);
    if (snap.exists()) {
      console.log(JSON.stringify(snap.data()).slice(0, 800));
      console.log("parseEntry:", parseEntry(snap.data(), "ja", name) ? "hit" : "REJECTED");
    }
    process.exit(0);
  }
  const id = await dishKey("ja", NAME);
  const ref = doc(fs, "dishes", id);

  const writer = (await signInAnonymously(auth)).user.uid;
  console.log(`writer uid ${writer.slice(0, 6)}…, doc ${id.slice(0, 12)}…`);
  const before = await getDoc(ref);
  if (before.exists()) console.log("note already exists; skipping the write");
  else {
    await setDoc(ref, { ...NOTE, uid: writer, createdAt: serverTimestamp() });
    console.log("write: allowed");
  }
  const otherId = await dishKey("ja", "live-check-refused");
  console.log("forged uid refused:", await refused(setDoc(doc(fs, "dishes", otherId), { ...NOTE, name: "live-check-refused", uid: "someone-else", createdAt: serverTimestamp() })));
  console.log("off-list link refused:", await refused(setDoc(doc(fs, "dishes", otherId), { ...NOTE, name: "live-check-refused", uid: writer, sources: [{ title: "x", url: "https://evil.example/x" }], createdAt: serverTimestamp() })));
  console.log("update refused:", await refused(setDoc(ref, { ...NOTE, ingredients: ["water"], uid: writer, createdAt: serverTimestamp() })));

  await signOut(auth);
  const reader = (await signInAnonymously(auth)).user.uid;
  const snap = await getDoc(ref);
  const entry = snap.exists() ? parseEntry(snap.data(), "ja", NAME) : null;
  console.log(`reader uid ${reader.slice(0, 6)}… (different: ${reader !== writer})`);
  console.log("read hit:", entry ? JSON.stringify({ ingredients: entry.ingredients, hidden: entry.hidden, sources: entry.sources.length, platform: entry.platform }) : "MISS");
  process.exit(entry ? 0 : 1);
}

main().catch((e) => {
  console.error("live check failed:", e);
  process.exit(1);
});
