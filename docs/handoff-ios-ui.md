# Handoff: Platecard iOS UI (owner of `App/UI/**` and `App/Resources/Assets.xcassets/**`)
## Done (all committed on `master`, not pushed; tree clean at handoff)
- `ce901de` wording: source captions, "Usually made with", "AI-suggested name" chip, source links only via `DishDictionary.isAllowedSource` (no HTML, no WebView).
- `f728c9e`, `e320160` design v3; `81b4c0f` screenshots and two clips in `docs/screenshots/v3-*`.
- Gate on the final tree (KL-iPhone): 106 tests run, 0 failed, 2 skipped (`LiveCloudTests`).
- The lead's v3 list already exists, nothing to add. Glass: route badge `App/UI/Theme.swift:195`, bottom action bar `Theme.swift:318`, staff card bar `StaffCardView.swift:88`; the send and profile buttons are system toolbar glass.
- Haptics on verdict reveal `ResultsList.swift:66`, on opening a dish `:70`. Route icon `.symbolEffect` `Theme.swift:188-189`. Staggered rows `Theme.swift:52` (35 ms). Row-to-sheet zoom `ResultsList.swift:50` and `:188`.

## Left
1. Explain 429: NOT started (see below).
2. Recapture on the new KL-iPhone (normal iPhone Pro, once the lead says the runtime landed): results, detail-ask, detail-recipe, card, sent, light and dark, plus a 20 s clip of scan, results, Explain, staff card. The `tour` demo stops at the dish sheet: extend it at `ResultsList.swift:135` (and `RootView.swift:112`) to tap Explain and open the card.
3. No screenshot of the no-hit note (`DishDetail.swift:239`); the canned `recipe` demo has a hit.
4. Offline saved-note path: `explainDisabledReason` (`AppModel.swift:242`, used at `DishDetail.swift:178`) blocks it; the logic agent asked to call `communityNote` offline.
5. Under Reduce Motion the sheet shows about 0.3 s of empty glass before its cards fade in (`DishDetail.swift:15`, `ResultsList.swift:97`).

## Explain 429: findings so far
- None. I made no real Explain call for this; no model name, error text or Remote Config source was captured.
- Where to look: UI entry `AppModel.swift:244`, call `App/AI/HybridRouter.swift:185`, Remote Config source log `App/Firebase/FirebaseBoot.swift:48` (remote) and `:51` (cached or defaults).
- Unconfirmed: my capture runs used canned demo states and the badge read "On this phone", so a burst from my runs is unlikely but not proven.

## Gotchas
- Current `v3-*.png` were shot on the "iPhone Duo" foldable KL-iPhone (1206x2622); replace them after the sim is recreated (the first run there must reinstall the app). Only `kl-sim.sh run`, `name=KL-iPhone`; never create a simulator.
- My helper scripts (build, test, shots, record) live in a session scratchpad and may be gone; they only wrap `xcodebuild` (derived data `build/UI`) and `simctl launch/io` with `-PlatecardDemo <state>` (states in `AppModel.swift`).
- `simctl io recordVideo` is variable frame rate: re-encode with `-vf fps=30` before cutting or seeking.
- A sheet with no `presentationBackground` is glass at half height and opaque at full; keep text on the solid `panel()` cards.
