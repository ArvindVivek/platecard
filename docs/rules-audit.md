# Firestore rules audit

Audit of `firestore.rules` (commit bfb4c3e), run with the `firebase-security-rules-auditor` skill's
red-team checklist after writing the rules with `firestore-rules-creation`. Run on 2026-11-29.

What this is: a review of the rules text plus the emulator tests in
`web/tests/rules/dishes.test.ts` (10/10 passing). What it is not: proof that no bypass exists.
Rules only see one request at a time; anything that depends on how many requests one person sends,
or on whether a recipe is true, is outside what rules can enforce. Those limits are listed below.

## Assessment

```json
{
  "score": 4,
  "summary": "One collection, create-and-get only. Every field is type-checked and size-capped, every list item is checked one by one up to its cap, the writer's uid must equal the caller, source links must be Wikipedia https pages, and every other path is closed. Nothing about a person (allergy profile, verdict) has a field to live in. The real remaining risk is not a rules bypass but what any signed-in client is allowed to do: anonymous accounts are free, so anyone can write the first, permanent note for a dish, and can write many notes. The clients treat every note as advisory (it can only add caution, a fresh lookup always runs), which limits the harm; the production fix is a server-side writer.",
  "findings": [
    {
      "check": "The Update Bypass",
      "severity": "minor",
      "issue": "None found. `allow update, delete: if false`, so a valid doc cannot be turned into an invalid one. The side effect is that a wrong note can never be corrected or removed by a client.",
      "recommendation": "Keep updates closed to clients. Corrections belong to a trusted writer (Cloud Function or console)."
    },
    {
      "check": "Authority Source",
      "severity": "moderate",
      "issue": "`uid` comes from the request but is checked against `request.auth.uid`, so it cannot be forged. Anonymous accounts cost nothing, though, so a uid gives traceability, not trust. The first writer of a dish id decides its note forever (first-writer-wins), so a hostile client can plant a recipe that leaves out an allergen.",
      "recommendation": "Production: write notes only from a Cloud Function with admin credentials that runs the Explain itself. Today (Spark, no Functions): clients never let a note remove caution; they merge it upgrade-only with a fresh Explain, label it as a note from another traveler, and offer Check again. A poisoned-hit test pins this (web/tests/flow/session.test.ts)."
    },
    {
      "check": "Business Logic vs. Rules",
      "severity": "minor",
      "issue": "Matches the app: clients only `get` one doc by a known id and `create` once. `list` is refused, so the collection cannot be dumped. The `name` field is not tied to the id hash (rules cannot compute sha256), so a doc's name can differ from the dish its id stands for.",
      "recommendation": "Clients look up by recomputed key and show the menu's own spelling, so a mismatched name is harmless. A server writer would make it moot."
    },
    {
      "check": "Storage Abuse",
      "severity": "minor",
      "issue": "Each doc is bounded: name 200, 20 ingredients and 10 hidden words of 60 each, 5 sources (title 200, url 500), model 100, so a few KB at most. The number of docs is not bounded: one anonymous account can create a doc for every name it likes, which uses storage and the Spark daily write quota.",
      "recommendation": "Enforce App Check on Firestore so only the real apps can write, and move writes to a rate-limited Cloud Function in production. Done for App Check: Firestore enforces it in both projects since 2026-11-29, so a client without a valid token is refused."
    },
    {
      "check": "Type Safety",
      "severity": "minor",
      "issue": "Every field is typed: strings with sizes, lists with per-item checks (`matches('.{1,60}')` errors on a non-string, and an error denies), sources as maps with exactly `title` and `url`, `lang` and `platform` from fixed sets, `createdAt == request.time`. Words are not checked to be English food words, so up to 60 characters of any text can be stored.",
      "recommendation": "Clients render all note text as plain text (never HTML) and links only for https Wikipedia pages, rechecked on read. Accept the free-text risk for the demo; a server writer removes it."
    },
    {
      "check": "Field-Level vs. Identity-Level Security",
      "severity": "minor",
      "issue": "`hasOnly` and `hasAll` fix the field set on create, and `isOwner` ties the doc to its writer. There is no update path, so no other user can change fields on someone else's doc. Any signed-in user can read any note, including the writer's anonymous uid.",
      "recommendation": "Acceptable: notes are public recipe guesses with no personal data, and an anonymous uid identifies no one."
    }
  ]
}
```

## Devil's-advocate attempts (emulator)

Each attack below was tried against the rules in the Firestore emulator and was refused. The tests
in `web/tests/rules/dishes.test.ts` pin them, so a later rules change that reopens one fails the run.

| Attack | Result |
| --- | --- |
| Read or write while not signed in | Denied |
| Change or delete an existing note, or overwrite it with `setDoc` | Denied |
| An id that is not `lang_` plus 64 hex characters, or a `ja` doc under an `es_` id | Denied |
| Add a field outside the contract (`allergens`, `verdict`) | Denied |
| Write a `uid` that is not the caller, or leave `uid` out | Denied |
| A list item that is a number, a map or an empty string, or a 61-character word | Denied |
| A non-map source mixed in with a valid one | Denied |
| 21 ingredients, 11 hidden words, 6 sources, or no ingredients at all | Denied |
| Source links: `javascript:`, `http://`, another host, `en.wikipedia.org.evil.example` | Denied |
| A client-chosen `createdAt` | Denied |
| `lang: "fr"`, `platform: "android"` | Denied |
| List the whole collection | Denied |
| Read or write any path outside `dishes/` | Denied |
| The largest valid doc (20 + 10 words of 60, 5 full sources) | Allowed, under the 1000-expression limit |

## Live check (deployed rules, 2026-11-29)

`web/scripts/live-dictionary-check.ts` (run with `npx vite-node`) ran against the real project:

- Anonymous writer created `dishes/ja_ff372a637…` (枝豆: soybeans, salt, one Wikipedia source): allowed.
- Forged `uid`, an off-list source link, and overwriting the note: each `PERMISSION_DENIED`.
- A second anonymous traveler (different uid) read it back through the app's own read check
  (`parseEntry`): a hit with the same ingredients.
- Re-run after Firestore App Check was enforced (2026-11-29): the script now trades the web debug token for an App Check token; all four checks pass again. The real web app on localhost (debug provider) also saved a new note (抹茶アイス) and read it back as a hit on the next visit.

## Not covered

- Abuse that depends on request volume (many docs from one account). Rules cannot count requests.
- Whether a stored recipe is true. That is why clients treat notes as advisory.
