// Contract B rules against the Firestore emulator.
import { readFileSync } from "node:fs";
import { createHash } from "node:crypto";
import { assertFails, assertSucceeds, initializeTestEnvironment, type RulesTestEnvironment } from "@firebase/rules-unit-testing";
import { collection, doc, getDoc, getDocs, serverTimestamp, setDoc, deleteDoc, updateDoc, Timestamp } from "firebase/firestore";
import { afterAll, beforeAll, beforeEach, describe, it } from "vitest";
import { fold } from "../../src/engine/normalizer";

let env: RulesTestEnvironment;
const key = (lang: string, name: string) => `${lang}_${createHash("sha256").update(fold(name), "utf8").digest("hex")}`;

const dish = (over: Record<string, unknown> = {}) => ({
  name: "唐揚げ",
  lang: "ja",
  ingredients: ["chicken", "soy sauce", "ginger"],
  hidden: ["wheat flour batter", "frying oil"],
  sources: [{ title: "Karaage (Wikipedia)", url: "https://en.wikipedia.org/wiki/Karaage" }],
  model: "gemini-4-hydrogen",
  platform: "web",
  uid: "traveler",
  createdAt: serverTimestamp(),
  ...over,
});

beforeAll(async () => {
  env = await initializeTestEnvironment({
    projectId: "demo-platecard",
    firestore: { rules: readFileSync(new URL("../../../firestore.rules", import.meta.url), "utf8") },
  });
});
afterAll(async () => env?.cleanup());
beforeEach(async () => env.clearFirestore());

describe("dishes", () => {
  const id = key("ja", "唐揚げ");

  it("lets a signed-in traveler add a valid recipe and read it back", async () => {
    const db = env.authenticatedContext("traveler").firestore();
    await assertSucceeds(setDoc(doc(db, "dishes", id), dish()));
    await assertSucceeds(getDoc(doc(db, "dishes", id)));
  });

  it("refuses readers and writers who are not signed in", async () => {
    await env.withSecurityRulesDisabled(async (c) => { await setDoc(doc(c.firestore(), "dishes", id), dish()); });
    const db = env.unauthenticatedContext().firestore();
    await assertFails(getDoc(doc(db, "dishes", id)));
    await assertFails(setDoc(doc(db, "dishes", key("ja", "天ぷら")), dish({ name: "天ぷら" })));
  });

  it("never allows a change or a delete", async () => {
    const db = env.authenticatedContext("traveler").firestore();
    await assertSucceeds(setDoc(doc(db, "dishes", id), dish()));
    await assertFails(updateDoc(doc(db, "dishes", id), { ingredients: ["water"] }));
    await assertFails(setDoc(doc(db, "dishes", id), dish({ ingredients: ["water"] })));
    await assertFails(deleteDoc(doc(db, "dishes", id)));
  });

  it("rejects ids that do not match the language and a sha256 hex", async () => {
    const db = env.authenticatedContext("traveler").firestore();
    await assertFails(setDoc(doc(db, "dishes", "ja_karaage"), dish()));
    await assertFails(setDoc(doc(db, "dishes", key("es", "唐揚げ")), dish()));
  });

  it("rejects a profile, a verdict, or any field outside the contract", async () => {
    const db = env.authenticatedContext("traveler").firestore();
    await assertFails(setDoc(doc(db, "dishes", id), dish({ allergens: ["peanut"] })));
    await assertFails(setDoc(doc(db, "dishes", id), dish({ verdict: "avoid" })));
  });

  it("checks every list item, not just the count", async () => {
    const db = env.authenticatedContext("traveler").firestore();
    await assertFails(setDoc(doc(db, "dishes", id), dish({ ingredients: ["chicken", 42] })));
    await assertFails(setDoc(doc(db, "dishes", id), dish({ ingredients: ["chicken", ""] })));
    await assertFails(setDoc(doc(db, "dishes", id), dish({ hidden: ["x".repeat(61)] })));
    await assertFails(setDoc(doc(db, "dishes", id), dish({ hidden: [{ a: 1 }] })));
    await assertFails(setDoc(doc(db, "dishes", id), dish({ sources: [{ title: "a", url: "https://en.wikipedia.org/wiki/A" }, "x"] })));
    await assertSucceeds(setDoc(doc(db, "dishes", id), dish({ hidden: ["x".repeat(60)] })));
  });

  it("refuses listing the collection and anything outside it", async () => {
    const db = env.authenticatedContext("traveler").firestore();
    await assertSucceeds(setDoc(doc(db, "dishes", id), dish()));
    await assertFails(getDocs(collection(db, "dishes")));
    await assertFails(setDoc(doc(db, "profiles", "traveler"), { allergens: ["peanut"] }));
    await assertFails(getDoc(doc(db, "profiles", "traveler")));
  });

  it("allows only Wikipedia source links", async () => {
    const db = env.authenticatedContext("traveler").firestore();
    await assertFails(setDoc(doc(db, "dishes", id), dish({ sources: [{ title: "a", url: "https://example.com/karaage" }] })));
    await assertFails(setDoc(doc(db, "dishes", id), dish({ sources: [{ title: "a", url: "http://en.wikipedia.org/wiki/Karaage" }] })));
    await assertFails(setDoc(doc(db, "dishes", id), dish({ sources: [{ title: "a", url: "https://en.wikipedia.org.evil.example/x" }] })));
    await assertSucceeds(setDoc(doc(db, "dishes", id), dish({ sources: [{ title: "a", url: "https://ja.wikipedia.org/wiki/%E5%94%90" }] })));
  });

  it("requires a uid equal to the signed-in caller", async () => {
    const db = env.authenticatedContext("traveler").firestore();
    await assertFails(setDoc(doc(db, "dishes", id), dish({ uid: "someone-else" })));
    const noUid: Record<string, unknown> = dish();
    delete noUid.uid;
    await assertFails(setDoc(doc(db, "dishes", id), noUid));
  });

  it("enforces the caps and field types", async () => {
    const db = env.authenticatedContext("traveler").firestore();
    const many = (n: number) => Array.from({ length: n }, (_, i) => `item ${i}`);
    await assertFails(setDoc(doc(db, "dishes", id), dish({ ingredients: many(21) })));
    await assertFails(setDoc(doc(db, "dishes", id), dish({ hidden: many(11) })));
    await assertFails(setDoc(doc(db, "dishes", id), dish({ sources: Array(6).fill({ title: "a", url: "https://ja.wikipedia.org/wiki/a" }) })));
    await assertFails(setDoc(doc(db, "dishes", id), dish({ sources: [{ title: "a", url: "javascript:alert(1)" }] })));
    await assertFails(setDoc(doc(db, "dishes", id), dish({ lang: "fr" })));
    await assertFails(setDoc(doc(db, "dishes", id), dish({ platform: "android" })));
    await assertFails(setDoc(doc(db, "dishes", id), dish({ createdAt: Timestamp.fromMillis(0) })));
    await assertFails(setDoc(doc(db, "dishes", id), dish({ ingredients: [] })));
    await assertSucceeds(setDoc(doc(db, "dishes", id), dish({ ingredients: many(20).map((w) => w.padEnd(60, "x")), hidden: many(10).map((w) => w.padEnd(60, "x")), sources: Array.from({ length: 5 }, (_, i) => ({ title: "t".repeat(200), url: `https://ja.wikipedia.org/wiki/${i}` })), platform: "ios" })));
  });
});
