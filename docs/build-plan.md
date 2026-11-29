# Build plan and status

## Done

- xcodegen project (`project.yml`); BUILD SUCCEEDED on the iOS 27.2 simulator.
- 65/65 XCTest tests passed.
- Rules engine with the allergen table (956 terms) and upgrade-only merge, pinned by an exhaustive test.
- Japan and Spain packs, 40 dishes each, with staff phrases.
- Vision OCR, results list, dish detail, staff card with tap answers, "What was sent" sheet, route badge.
- `RoutingPolicy` plus `HybridRouter` (on-device Apple model, Gemini through Firebase AI Logic, rules only).
- App Check, Remote Config, and guarded Firebase startup (runs without a plist).
- On-device check on the simulator: 5 of 6 unclear lines matched in about 6.0 s (console log).
- Screenshots in `docs/screenshots/`; fixtures in `fixtures/`.
- README, LICENSE (Apache 2.0), and these docs.

## Blocked on the owner

| Item | Why |
|---|---|
| Real Firebase project and `GoogleService-Info.plist` | Needs an account and a cloud action. Until then the cloud route is untested. |
| App Check debug token registration | Needs the Firebase console. |
| Remote Config template publish | Needs the Firebase console. |
| Device testing on Apple Intelligence hardware | Needs a physical iPhone. |
| Demo video recording | See `docs/video-script.md`. |
| Devpost submission | See `docs/submission-form.md`. |

## Cut or changed from the original spec

- **Firestore pack sync and Anonymous Auth:** cut. Packs are bundled in the app.
- **PackBuilder tool** (cloud-built city add-ons): cut.
- **`HybridModel`:** not used. Firebase iOS SDK 13.x removed it, so routing is our own unit-tested `RoutingPolicy`.
- **Pack size:** 40 dishes per pack, below the spec's 60 target.

## Before submitting

1. Create the Firebase project and add the plist, then run one cloud call and confirm a CLOUD badge.
2. Register the debug token and publish Remote Config.
3. Run on an Apple Intelligence iPhone if available; otherwise state that the demo uses the simulator.
4. Record the video, then fill in the Devpost form.
5. Re-run the full gate: build and all 65 tests.
