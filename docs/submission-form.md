# Devpost submission draft

## Title
Platecard

## Tagline
Allergy questions for any menu, in any language. It never says "safe".

## Inspiration
In one registry study (FARE, Oriel et al., 2021), about 54% of restaurant allergic reactions happened even though the diner had told the staff. Abroad, with a language gap, that conversation is harder. We wanted an app that turns each risky dish into a question the server can answer with one tap.

## What it does
- Reads a menu photo on the phone (Japan and Spain packs, 40 dishes each).
- Gives an instant AVOID or ASK verdict per dish from a fixed allergen table (956 terms). It never says "safe"; the best result is "No listed allergens — still ask".
- Uses a model to match unclear lines to pack dishes. The model can only add caution.
- Opens a staff card in the local language with yes, no, and not-sure buttons. The answer is read back in English.
- Logs every model call in a "What was sent" sheet. The allergy profile is never sent, and menu photos never leave the phone.

## How we built it
SwiftUI app generated with xcodegen. Vision OCR runs on the phone. A pure Swift rules engine decides verdicts. A pure, unit-tested `RoutingPolicy` picks the route for menu-line matching: the on-device Apple model (Foundation Models) first, then Gemini through Firebase AI Logic when online, then spelling rules only. "Explain this dish" is cloud-only, because the on-device model invented recipes in our probe (it called 海老, shrimp, "seaweed"). Firebase iOS SDK 13.x removed the `HybridModel` API, so we wrote the router ourselves. App Check (debug provider and App Attest) and Remote Config are wired in, and the app starts fine without a Firebase plist.

## How we use Firebase AI Logic
`App/AI/HybridRouter.swift` imports `FirebaseAILogic` (line 1) and builds the cloud model with `FirebaseAI.firebaseAI(backend: .googleAI())` and `geminiLanguageModel(name:)`, wrapped in Apple's `LanguageModelSession` (lines 71-75). The on-device session is at lines 66-68, and the model call is at line 92. The cloud model name comes from Remote Config (`cloud_model_name`, currently `gemini-4-hydrogen`). Every call records its route, and the UI badge shows it.

## Challenges
- The on-device model mistranslated allergens, so it cannot be the authority. We made the merge upgrade-only and pinned it with an exhaustive test.
- The on-device model did not answer in older simulator runtimes; the runtime must match Xcode's iOS SDK.
- Firebase iOS SDK 13.x removed `HybridModel`, so routing is custom.

## Accomplishments
- 65/65 tests pass; build succeeds on the iOS 27.2 simulator.
- On the simulator, the on-device model matched 5 of 6 unclear lines in about 6.0 s.
- A rules-only mode that still gives verdicts and a staff card on phones without Apple Intelligence.

## What we learned
Small on-device models are useful as matchers but unsafe as allergen authorities. The safest design lets them add caution and nothing else.

## What's next
More destination packs, review by native speakers and allergy specialists, real-photo OCR testing, and device testing on Apple Intelligence hardware.

## Built with
Swift, SwiftUI, Vision, Foundation Models, Firebase AI Logic, Firebase App Check, Firebase Remote Config, Gemini, xcodegen, XCTest.

## Platform
iOS.

## Testing instructions
`brew install xcodegen`, `xcodegen generate`, open `Platecard.xcodeproj`, and run on an iOS 27 simulator. The app works without Firebase. For the cloud route, see the README setup section.

## Open source and license
Apache License 2.0. Copyright 2026 Arvind Vivekanandan.

## Built during the period
All app code, packs, and UI were built during the hackathon period. The only prior work was a short Foundation Models probe from the planning session (disclosed).

## Limits to disclose
- The cloud route has not been exercised against a real Firebase project.
- Not medical advice; always confirm with the restaurant.

## Links to fill in
Repo URL, demo video URL.
