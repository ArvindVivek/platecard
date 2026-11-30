# Platecard

Allergy questions for any menu, in any language. It never says "safe".

Entry for #BuildHybridAI 2026 (Firebase AI Logic hybrid inference). iOS, SwiftUI.

## Screenshots

| Allergy profile | Results (ON DEVICE badge) | Cloud route (CLOUD badge) | Dish detail | Staff card |
|---|---|---|---|---|
| ![Onboarding](docs/screenshots/onboarding.png) | ![Results](docs/screenshots/results.png) | ![Cloud](docs/screenshots/cloud.png) | ![Detail](docs/screenshots/detail.png) | ![Staff card](docs/screenshots/card.png) |

## What it does

1. You snap a photo of a menu abroad. Japan and Spain packs are bundled (40 dishes each, 981 allergen terms in all).
2. Vision OCR reads the menu on the phone. The photo never leaves the phone.
3. A fixed rules engine gives an instant verdict per dish: **AVOID** or **ASK**. It never says "safe". When nothing is listed, the copy is "No listed allergens — still ask".
4. A model pass then matches the unclear lines to pack dishes. The model can only add caution (see "How it stays safe").
5. Tap a dish to open a staff card in the local language, for example この料理に甲殻類(えび・かに)は入っていますか?. The server taps yes, no, or not sure, and the answer is read back to you in English.
6. A "What was sent" sheet logs every model call and its route. Your allergy profile is never sent.

## For judges

| Claim | Where |
|---|---|
| Imports Firebase AI Logic | `App/AI/HybridRouter.swift:1` (`import FirebaseAILogic`) |
| Cloud model through Firebase AI Logic, wrapped in Apple's `LanguageModelSession` | `App/AI/HybridRouter.swift:71-75` (`FirebaseAI.firebaseAI(backend: .googleAI())` and `geminiLanguageModel(name:)`) |
| On-device session | `App/AI/HybridRouter.swift:66-68` |
| Menu-line model call | `App/AI/HybridRouter.swift:92` (`session.respond(... generating: LineMatches.self ...)`) |
| "Explain this dish" call (cloud only) | `App/AI/HybridRouter.swift:122` |
| Route recorded for every call | `App/AI/HybridRouter.swift:94` and `:127-131` |
| Route shown in the UI badge | `App/UI/RootView.swift:75` (`RouteBadge(route: model.log.lastRoute ?? model.badgeRoute ...)`) |
| Routing policy (pure, unit-tested) | `App/Core/RoutingPolicy.swift:17-21`, explained at `:25-27` |
| App Check | `App/Firebase/FirebaseBoot.swift:20` (debug provider in DEBUG) and `:22` (App Attest) |
| Runs fully without a Firebase plist | `App/Firebase/FirebaseBoot.swift:13` (guarded startup) |
| Remote Config | `App/Firebase/FirebaseBoot.swift:34`; keys in `App/Firebase/RemoteSettings.swift:16-23`; published template `remoteconfig.template.json` (a test pins it to the in-app defaults) |
| Cloud route ran for real | `docs/screenshots/cloud.png` (CLOUD badge) and `fixtures/model-outputs/app-match-demo-menu-cloud-gemini-4-hydrogen.json` |

**Cloud route: verified on 2026-11-28, 7108 ms** for 6 menu lines (6327 ms on an earlier run). This was the real Firebase project with App Check enforced, `gemini-4-hydrogen` read from the published Remote Config (console: `Remote Config fetched: cloud_model_name=gemini-4-hydrogen (remote)`), on the iOS 27.2 simulator with the on-device model switched off for that launch (`-PlatecardForceCloud YES`, debug builds only). Gemini named all four respelled dishes and answered "unknown" for the two dishes not in the list, which leaves their rules verdicts unchanged.

SDK note: in Firebase iOS SDK 13.x the `HybridModel` API was removed. Routing is therefore our own `RoutingPolicy`, a pure function with unit tests. The cloud model is set by the Remote Config key `cloud_model_name`: `gemini-4-hydrogen` for the run above, now `gemini-3.5-flash-lite` (its free tier allows far more requests a day), with `gemini-3.5-flash` as the fallback.

## Routing

| Task | 1st choice | 2nd choice | Last resort |
|---|---|---|---|
| Match menu lines to pack dishes | On-device Apple model (Foundation Models), when it is available and Remote Config `on_device_enabled` is on | Gemini through Firebase AI Logic, when online and configured. Only the dish lines are sent | Spelling rules only |
| "Explain this dish" (a typical recipe) | Cloud only. Sends only the dish name and the country | None | Button is disabled ("Needs internet") |
| Staff card text | Fixed phrases from the pack, never a model | None | Works offline |

"Explain this dish" is cloud-only on purpose. In our probe the on-device model invented recipes: it called 海老 (shrimp) "seaweed".

## How it stays safe

- **Never "safe".** The best result is "No listed allergens — still ask".
- **Fixed table decides.** Verdicts come from an allergen table and the dish packs, not from a model.
- **Upgrade-only merge.** A model result can raise a verdict (to ASK or AVOID) but never lower it. An exhaustive test pins this.
- **Reasons shown.** Each AVOID or ASK names why. Text that came from a model is labeled "suggested".
- **Privacy.** The menu photo stays on the phone. The allergy profile is never sent. The "What was sent" sheet shows the exact text of every cloud call.
- **Works without AI.** On phones without Apple Intelligence and when offline, the rules still give verdicts and the staff card.
- **Shared notes only add caution.** A dish another traveler looked up is shown at once, labeled "Saved by another traveler", but a fresh lookup still runs and the two are merged so every caution is kept. Saved notes are checked on read (types, size, Wikipedia-only links) and anything malformed is ignored. Production design: a Cloud Function writer with admin credentials. Spark has no Functions, so App Check enforcement plus strict rules stand in.
- **Not medical advice.** Platecard helps you ask better questions. Always confirm with the restaurant.

## Setup

Offline (no Firebase needed; the app runs without a plist):

```
brew install xcodegen
xcodegen generate
open Platecard.xcodeproj
```

Run on an iOS 27 simulator or device. The simulator runtime should match Xcode's iOS SDK, or the on-device model may report as unavailable.

For the cloud route:

1. Create a Firebase project.
2. Add an iOS app with bundle id `dev.platecard.app`.
3. Enable Firebase AI Logic (Gemini Developer API).
4. Download `GoogleService-Info.plist` into `App/Firebase/`. It is gitignored; an example file is committed.
5. Register an App Check debug token for the app, and pass it to the simulator app as the environment variable `FIRAAppCheckDebugToken` (with `simctl launch`, set `SIMCTL_CHILD_FIRAAppCheckDebugToken`). Never commit it.
6. Publish the Remote Config template from the repo root: `npx -y firebase-tools@latest deploy --only remoteconfig --project <your-project>` (uses `firebase.json` and `remoteconfig.template.json`).
7. To see the cloud route on a machine where the on-device model works, launch a debug build with `-PlatecardForceCloud YES`.

## Tests

110 XCTest tests run on the iOS 27.2 simulator with 0 failures (2 are skipped), and the build succeeds. The web app's 248 tests run with `npm --prefix web run gate`, along with its typecheck, lint and build. Run them from Xcode (Product > Test) or with `xcodebuild test` against an iOS simulator destination.

Recorded OCR text and on-device model outputs used by the tests are in `fixtures/`. The bundled demo menu (`scripts/make-demo-menu.swift`) has four Japanese dishes written in spellings the dish list does not have, plus two lines that are not in the list. On the simulator the on-device model answered all 6 lines in about 6 s (5784 ms and 6205 ms over two runs, console log). It named three of the respellings; the other picks shared too little with their lines, so they add caution but no name (`fixtures/model-outputs/app-match-demo-menu-ios27.2-sim.json`). かき玉汁 (egg-drop soup) is AVOID from the allergen table alone (かき玉 = egg), whatever the model says, and 季節の炊き合わせ gets only an unconfirmed guess with ASK. The same menu on the cloud route is recorded in `fixtures/model-outputs/app-match-demo-menu-cloud-gemini-4-hydrogen.json`.

## More docs

- [Research](docs/research.md)
- [Design](docs/design.md)
- [Build plan and status](docs/build-plan.md)
- [Video script](docs/video-script.md)
- [Submission form draft](docs/submission-form.md)

## License

Copyright 2026 Arvind Vivekanandan. Licensed under the Apache License 2.0; see [LICENSE](LICENSE).
