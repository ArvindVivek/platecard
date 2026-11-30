// Live check of the shared dish dictionary against the real project (not the emulator).
// Run: npx vite-node scripts/live-dictionary-check.ts (from web/).
// Signs in anonymously, writes one true note if none exists (notes are permanent), reads it back as a
// second anonymous traveler through the app's own read validation, and confirms the live rules refuse
// a forged uid and an off-list link.
import { initializeApp } from "firebase/app";
import { getAuth, signInAnonymously, signOut } from "firebase/auth";
import { doc, getDoc, getFirestore, serverTimestamp, setDoc } from "firebase/firestore";
import { FIREBASE_CONFIG } from "../src/ai/firebase";
import { dishKey, parseEntry } from "../src/ai/dictionary";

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
  const auth = getAuth(app);
  const fs = getFirestore(app);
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
