# Design

## Principles

- The word "safe" never appears. The best verdict is "No listed allergens — still ask".
- Every AVOID and ASK result names its reason (for example "Menu says 海老 = shrimp").
- Model-derived text is labeled "suggested".
- Allergen decisions come from a fixed table and the dish packs, never from a model.
- Plain English, readable at arm's length.

## Pipeline per scan

1. **OCR.** Vision reads the menu photo on the phone (ja-JP, es-ES, en-US). The photo never leaves the phone.
2. **Normalize.** NFKC, fold diacritics, lowercase, and fold katakana to hiragana for matching.
3. **Rules pass (always, instant).**
   - The allergen table (956 terms across the Japan and Spain packs) marks direct hits.
   - A fuzzy matcher compares the line to pack dish names, which absorbs OCR slips such as dropped accents.
   - The verdict is the most severe of: direct hit (AVOID), pack "contains" (AVOID), pack "often" or implying term (ASK), unknown dish (ASK).
4. **Model pass (only for unclear lines).** The router picks a route (see below). The model picks a pack dish from a short candidate list, or "unknown", and gives an English name.
5. **Merge (upgrade-only).** A model result can raise a verdict, never lower it. A model "unknown" keeps ASK. An exhaustive test pins this.

## Routing

`RoutingPolicy` (`App/Core/RoutingPolicy.swift:17-21`, explained at `:25-27`) is a pure function, so it is unit-tested without Firebase.

| Task | Route |
|---|---|
| Match menu lines | On-device Apple model when available and `on_device_enabled` is on. Else Gemini through Firebase AI Logic when online and configured (only the dish lines are sent). Else spelling rules only. |
| Explain this dish | Cloud only. Sends the dish name and country. The on-device model invented recipes in the probe (海老 became "seaweed"). |
| Staff card text | Fixed phrases from the pack. No model. |

Firebase iOS SDK 13.x removed the `HybridModel` API, so the router is our own. Both routes sit behind Apple's `LanguageModelSession`: the on-device session at `App/AI/HybridRouter.swift:66-68`, and the cloud session built from `FirebaseAI.firebaseAI(backend: .googleAI())` and `geminiLanguageModel(name:)` at `:71-75`. The cloud model name (`gemini-4-hydrogen`) comes from Remote Config `cloud_model_name`.

Every call records its route (`:94`, `:127-131`). The UI badge (ON DEVICE, CLOUD, RULES ONLY) reads the last recorded route (`App/UI/RootView.swift:75`), and the "What was sent" sheet lists every call.

## Firebase pieces

- **Firebase AI Logic:** the cloud model for line matching and "Explain this dish".
- **App Check:** debug provider in DEBUG (`App/Firebase/FirebaseBoot.swift:20`), App Attest otherwise (`:22`).
- **Remote Config:** `FirebaseBoot.swift:36`; keys in `App/Firebase/RemoteSettings.swift:16-23`.
- **Guarded startup:** without a plist the app still runs, rules and on-device only (`FirebaseBoot.swift:13`).

## Screens

1. **Allergy profile.** Pick allergens. Stored on the phone only.
2. **Results.** One row per dish line with the original text, an English name, and a verdict chip (AVOID red, ASK amber, "No listed allergens — still ask" gray, never green). Rules verdicts appear first; model refinements update rows without layout jumps. A badge shows the route.
3. **Dish detail.** The reasons behind the verdict.
4. **Staff card.** Full screen, local language, with yes, no, and not-sure buttons. The answers are read back in English. No free-text translation.
5. **What was sent.** Every model call: route and exact text. "Your allergy profile: never sent." On-device calls show as staying on the phone.

## Data

- Packs: Japan and Spain, 40 dishes each, bundled in the app. Each dish lists what it contains, what it often contains, and a note explaining why.
- Staff phrases come from the pack, not from a model.
- Fixtures in `fixtures/` hold OCR text and recorded on-device model outputs for tests.

## Known limits

- The cloud route has not been exercised against a real Firebase project.
- On-device latency on a real iPhone is unknown. On the simulator, 5 of 6 unclear lines matched in about 6.0 s.
- OCR was tested on a synthetic menu; real photos with glare, vertical Japanese text, or handwriting are not verified.
- Pack accuracy depends on review. A wrong "contains" would be a missed allergen, so unknown dishes default to ASK.
