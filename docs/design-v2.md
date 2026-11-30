# Design v2: look, feel, and copy (iOS and web)

Written 2026-11-29. This replaces the visual parts of `design.md`; the pipeline, routing, and copy rules there still hold. Research behind it: `../../buildhybridai-2026/docs/research/design-skills/`. Tags: **V** = measured or checked this session, **I** = inferred.

## 1. Brand idea

**Platecard is a travel sign for your allergy: one indigo ink, road-sign shapes for the verdicts, the local language large with English small beneath it, and a card you hand across the table.**

- **Why signage.** The user is abroad and the reader of the card is a stranger. Signs are built for both: big words, a shape per meaning, two languages stacked.
- **Why indigo.** The two launch lists are Japan and Spain: noren door curtains and azulejo tiles are both indigo on white. Indigo also clashes with neither verdict color.
- **Why no green, anywhere.** On food, green reads as "fine to eat", and Platecard never says that. Today the app tint is green and a green check sits on "Shellfish". Both go.
- **Where the boldness goes.** The staff card and the three verdict signs. Every other screen is flat, quiet, and system-standard.

## 2. Color tokens

Asset-catalog color sets on iOS (Any, Dark); CSS custom properties with the same names on web. With Increase Contrast on, `ink2` resolves to `ink` and `edge` resolves to `ink2`.

| Token | Light | Dark | Used for |
|---|---|---|---|
| `paper` | `#FFFFFF` | `#0C0F22` | screen background, sheets, the staff card (always the light value) |
| `rice` | `#F2F3F8` | `#181C38` | tiles, badge fill, grouped areas |
| `ink` | `#141A3C` | `#EEF0FB` | all primary text, selected tiles, sign keylines |
| `ink2` | `#4A5072` | `#AEB4D2` | secondary text, the "none listed" dashed sign |
| `indigo` | `#2A3BA0` | `#AAB6FF` | the one tint: primary buttons, links, card header band |
| `edge` | `#767C9E` | `#7E86B0` | control borders (needs 3:1) |
| `line` | `#C7CBDC` | `#343A5E` | hairline separators only (decorative) |
| `stop` | `#C4122F` | `#D4233F` | AVOID sign fill |
| `stop-tint` / `stop-ink` | `#FDECEF` / `#8E0C21` | `#3A0E18` / `#FFB3BD` | AVOID summary strip background / its text |
| `ask` | `#FFB000` | `#FFB920` | ASK sign fill; glyph on it is always `#141A3C` |
| `ask-tint` / `ask-ink` | `#FFF2CC` / `#6A4800` | `#3A2A00` / `#FFD98A` | ASK summary strip background / its text |

Measured WCAG contrast (V, AA text needs 4.5, large text and UI shapes need 3):

| Pair | Light | Dark |
|---|---|---|
| `ink` on `paper` / on `rice` | 16.90 / 15.25 | 16.70 / 14.65 |
| `ink2` on `paper` / on `rice` | 7.83 / 7.07 | 9.27 / 8.13 |
| `indigo` text on `paper` / on `rice` | 9.41 / 8.49 | 9.80 / 8.59 |
| Button label on `indigo` (white in light, `paper` in dark) | 9.41 | 9.80 |
| Selected tile: `paper` text on `ink` | 16.90 | 16.70 |
| White X on `stop` | 6.04 | 5.11 |
| `stop` sign against `paper` / `rice` | 6.04 / 5.45 | 3.71 / 3.26 |
| `#141A3C` glyph on `ask` | 9.22 | 9.83 |
| `ask` sign against `paper` / `rice` | **1.83 / 1.65 (fails 3:1)** | 11.03 / 9.68 |
| `stop-ink` on `stop-tint`; `ink` on `stop-tint` | 8.28; 14.82 | 9.90; 14.72 |
| `ask-ink` on `ask-tint`; `ink` on `ask-tint` | 7.41; 15.15 | 10.29; 12.24 |
| `edge` against `paper` / `rice` | 4.08 / 3.68 | 5.35 / 4.69 |

**Fix for the one failure:** in light mode the ASK sign always carries a 2 pt `ink` keyline (9.22 against the amber, 16.90 against the page), as a yellow road sign has a black border. Amber is never used as text.

## 3. Type

**iOS: SF Pro through Dynamic Type styles only. No fixed point sizes.** The brand voice is one move: `.fontWidth(.expanded)` with heavy weight, used only for the wordmark and the words AVOID and ASK, so they read like sign lettering. Those two words are the only all-caps text in the app.

| Role | Text style | Weight | Color |
|---|---|---|---|
| Wordmark "Platecard" | Large Title | heavy, expanded | `ink` |
| Screen title | Large Title (navigation), Title 2 in sheets | bold | `ink` |
| Dish name, original language | Title 3 | semibold | `ink` |
| English name | Body | regular | `ink2` |
| AVOID / ASK | Subheadline | heavy, expanded | `ink` |
| Verdict sentence and reason | Callout | regular | `ink` (not gray: it is the most useful line) |
| Staff card header, local language | Title 2 | bold | white on `indigo` |
| Staff card question, local language | Title 1 | bold | `ink` |
| Staff card answers | Title 2 | bold | `ink`, inverted when chosen |
| English gloss on the card | Subheadline | regular | `ink2` |
| Badge, tally, meta | Footnote | semibold | `ink` |
| "suggested" tag | Caption 1 | semibold | `ink2` |
| Exact text that was sent | Callout, `.monospaced()` | regular | `ink` |

- **Large text.** When `dynamicTypeSize.isAccessibilitySize`: the allergen grid becomes one column, the sign sits above the row text instead of beside it, and nothing truncates (`lineLimit(nil)`).
- **Japanese and Spanish text.** Mark it with its language so Japanese shapes render (not Chinese variants) and VoiceOver reads it in the right voice: `.typesettingLanguage(Locale.Language(identifier: "ja"))` on iOS (I: confirm the spelling in Xcode), `lang="ja"` / `lang="es"` on web.

**Web: Archivo (variable, `wdth` 62–125, `wght` 100–900, OFL) plus Noto Sans JP 500/700 (OFL).** Both checked on Google Fonts (V). Archivo's width axis mirrors SF's expanded width, so the two platforms share one voice from one family. Load with `font-display: swap`; set `text-wrap: balance` on headings and `font-variant-numeric: tabular-nums` on counts.

| Role | Size / line height | Settings |
|---|---|---|
| Wordmark, h1, AVOID / ASK | `clamp(2.25rem, 5vw + 1rem, 4rem)` / 1.05 for h1 | `font-stretch: 125%; font-weight: 800; letter-spacing: -0.02em` |
| h2 | 1.75rem / 1.2 | `font-stretch: 110%; font-weight: 700` |
| Body | 1.0625rem / 1.55 (17px, same as iOS Body) | `font-weight: 400`, line length at most 66ch |
| Small | 0.9375rem / 1.45; never below 0.875rem | `font-weight: 500` |

## 4. Spacing, radius, elevation, materials

- **Spacing:** 4, 8, 12, 16, 24, 32, 48. Screen margin 20 pt on iOS; 20px on phones and 32px on desktop web, content max width 1120px.
- **Radius:** 14 for tiles and buttons, 22 (continuous) for the staff card, capsule only for the route badge. One radius per role.
- **Elevation:** flat. Lists use hairlines, not cards. One shadow exists in the whole product: the staff card on the web landing page, `0 2px 4px rgba(20,26,60,.08), 0 16px 40px rgba(20,26,60,.12)`.
- **Materials:** system glass stays on the navigation bar and bottom bar only. Sheets and the card are opaque `paper` (`.presentationBackground(Theme.paper)`). No blur or glow behind content.
- **Targets:** 44 pt minimum everywhere; staff-card answers are at least 64 pt tall.

## 5. Icons

iOS uses SF Symbols only (all names below exist on this Mac, V). Web uses Lucide (ISC license, stroke 2, 20 or 24px; names checked in the Lucide repo, V). SF Symbols has no shrimp, egg, or peanut (V), so **allergen tiles carry no pictograms**; today only Fish has one, which looks unfinished.

| Meaning | SF Symbol | Lucide |
|---|---|---|
| AVOID | `xmark.octagon.fill` | `octagon-x` (filled via CSS) |
| ASK | `questionmark.bubble.fill` | `message-circle-question-mark` |
| No listed allergens | `circle.dashed` | `circle-dashed` |
| Chosen allergen | `nosign` | `ban` |
| Runs on this device | `iphone` | `cpu` |
| Google cloud | `cloud` | `cloud` |
| Spelling match only | `textformat.abc` | `spell-check` |
| Offline | `wifi.slash` | `wifi-off` |
| Camera / photo / sample menu | `camera.viewfinder` / `photo.on.rectangle` / `menucard` | `camera` / `image-up` / `utensils` |
| Paste text (web) | n/a | `clipboard-paste` |
| My allergies | `allergens` | `ban` |
| What was sent | `paperplane` | `send` |
| Ask the staff | `hand.tap.fill` | `id-card` |
| Reason: menu text / dish list / AI guess | `text.magnifyingglass` / `book.closed` / `circle.dotted` | `scan-text` / `book-open` / `circle-dashed` |
| Country list | `globe` | `globe` |

## 6. Motion and haptics

| Moment | Motion | Haptic | With Reduce Motion |
|---|---|---|---|
| Tap an allergen tile | fill inverts, `.snappy(duration: 0.2)` | `.selection` | instant |
| Results arrive (the one authored moment) | rows fade and rise 8 pt in menu order, 30 ms apart, capped at 300 ms total | `.warning` if any AVOID, else `.impact(.soft)` | all rows crossfade in 150 ms |
| A row's name is still being checked | `circle.dotted` with `.symbolEffect(.variableColor.iterative)` in the line the reason will occupy | none | static symbol plus "Checking the name…" |
| Route changes | badge icon `.contentTransition(.symbolEffect(.replace))`, 220 ms | none | plain swap |
| Open the staff card | system full-screen cover; screen brightness to full; idle timer off | `.impact(.medium)` | system crossfade |
| Staff taps an answer | button inverts in 120 ms; next question slides in after 400 ms | `.impact(.rigid)` | crossfade |

Web: 120 ms for presses, 220 ms for state changes, easing `cubic-bezier(0.16, 1, 0.3, 1)`, exits 30% faster. Under `prefers-reduced-motion: reduce`, opacity only. No scroll-triggered entrances, no hover lift on rows.

## 7. Verdict signs: readable without color

| Verdict | Sign shape | Fill | Words shown | VoiceOver label |
|---|---|---|---|---|
| Avoid | octagon with an X (a stop sign) | solid `stop`, white X | **AVOID** | "Avoid." then the reason |
| Ask | speech bubble with a question mark | solid `ask`, `ink` keyline and mark | **ASK** | "Ask the staff." then the reason |
| None listed | dashed open circle | no fill, `ink2` dashes | No listed allergens — still ask | "No listed allergens. Still ask." |

- **Four signals, one of them color:** silhouette, word, fill (solid / solid with keyline / hollow), and fixed order (Avoid, Ask, None listed, left to right and top to bottom). In grayscale the three still differ.
- **Sizes:** 40 pt in a row, 56 pt in dish detail, 24 pt in the tally.
- **Never:** a check mark, a thumbs-up, the color green, or the words OK, fine, or clear next to a dish.
- **Dashed means "not confirmed".** The dashed circle and the dashed outline on the "suggested" tag share that meaning.

Row layout (plain list, hairline between rows, whole row is one button):

```
[sign 40]  揚げ出し豆腐                                   ›
           Fried tofu in broth
           ASK  The broth is usually made with fish flakes.
```

## 8. iOS screens

**8.1 First run** (`OnboardingView.swift`). One screen, no carousel.
- Top: wordmark, then "Read any menu. Get the right questions for the staff."
- Title: "What are you allergic to?" Caption with `lock.fill`: "Stays on this phone. Never sent anywhere."
- Tiles: two columns, 64 pt tall, name in Headline, examples in Footnote on a second line ("Shellfish" / "shrimp, crab"). Unchosen: `rice` fill, `ink` text. Chosen: `ink` fill, `paper` text, `nosign` at the trailing edge. `.accessibilityAddTraits(.isSelected)`.
- Toggle row: "I react to traces" with caption "Adds a shared-fryer question to the card."
- Button: "Continue". With nothing chosen it is disabled and the caption reads "Pick at least one."
- **8.2 Allergy picker** (sheet from the `allergens` toolbar button): the same tiles, title "My allergies", button "Done".

**8.3 Scan** (home). Title "Scan a menu".
- Camera preview fills the top two thirds with four corner brackets in white; 72 pt shutter. Under it: "The photo is read on this phone. It is never uploaded."
- Secondary buttons: "Choose a photo" and "Try a sample menu".
- On the simulator (no camera) the preview area is replaced by those two buttons at full width; never a black box.
- Top row: country chip ("Japan list") and the route badge.

**8.4 Results** (`ResultsList.swift`, `RootView.swift`). Title: "17 dishes". Remove "tap one to ask the staff" and the middle dot.
- Tally under the title, three tappable filters with signs: "3 Avoid", "9 Ask", "5 None listed". Tapping one filters; tapping again shows all.
- Rows as in section 7. If there is no English name, show nothing on that line (today it says "No translation", which reads as a failure).
- Unknown dish reason: "Not in the Japan dish list. Ask what is in it." AI reason: "AI guess, not confirmed: may have egg."
- If most lines match no dish in the list and OCR reports another language (I: only if that signal exists), show one banner: "This menu looks Spanish. Use the Spain list?" with the button "Switch".
- Bottom bar: one primary button, "Scan another menu". Bars get an opaque `paper` background so the red and amber signs do not smear color into them.

**8.5 Dish detail** (sheet, medium and large, opaque).
- Header: 56 pt sign, AVOID / ASK, dish name in Title 1, English name with a dashed "suggested" tag when a model wrote it.
- Section "Why this verdict": one row per reason with its source icon, for example "Menu says 海老 = shrimp" and "Tempura batter usually has egg."
- Pinned button: "Ask the staff" (`indigo`, full width).
- Unknown dish, online: "Explain this dish" with caption "Sends only the dish name to Google." Offline: disabled, caption "Needs internet."

**8.6 Staff card** (`StaffCardView.swift`). The hero. Always light, full brightness, one question per page.
- Small English bar for the owner: "Hand your phone to the staff" and "Done".
- The card: `paper`, radius 22, 2 pt `ink` border. `indigo` header band with 食物アレルギーがあります in white, then 答えをタップしてください (both already in `StaffCardView.swift:86`; the Spanish pair is at line 87). English gloss under the band: "I have a food allergy. Please tap an answer."
- Dish name in Large Title. Progress as words: "1 / 3".
- The question in Title 1, English gloss beneath it.
- Three answers stacked, full width, 64 pt tall, 2 pt `ink` border, equal weight: `circle` はい, `xmark` いいえ, `questionmark` わからない. The ○ and ✕ marks are how yes and no are written on Japanese forms (I: confirm with a Japanese speaker); the Spain card uses the words Sí / No / No lo sé with no marks. No red or green: from the staff side no answer is good or bad.
- Chosen answer inverts to `ink`; a back chevron lets staff fix a slip.
- Last page, local language: ありがとうございます。お客様に画面をお返しください。 ("Thank you. Please hand the phone back." New phrase: add it to the list's fixed phrases after review; never generate it.)
- Then the diner sees English: "The staff answered" with one line per question ("Contains shellfish: Yes"). Closing line when any answer is yes: "Avoid this dish." When all are no: "The staff said no to each question. Kitchens can still have traces, so decide with care."
- If time runs out: keep today's scrolling list, but stack the three answers and apply the card frame and header band.

**8.7 Route badge.** Capsule, `rice` fill, 1 pt `edge` border, icon plus sentence-case words: "On this phone", "Google cloud", "Spelling match only". Tapping it opens "What was sent". First line of that sheet explains the current route:
- "On this phone: Apple's built-in model matched the dish names. Nothing left your phone."
- "Google cloud: only the dish names were sent to Gemini. Never your allergies."
- "Spelling match only: no AI was used. Dishes were matched by spelling against the allergen list and the Japan dish list."

**8.8 What was sent** (`SentSheet.swift`). First row, always, with `lock.fill`: "Your allergies: never sent." Then one row per call: route icon, "Stayed on this phone" or "Sent to Google", the time, and the exact text in a monospaced block. Empty state: "Nothing has been sent."

**8.9 Offline, loading, and errors.** Always in the final layout.
- Offline: a calm row under the title with `wifi.slash`, `ink` on `rice`: "Offline. Still working: your dish lists are on this phone." Not red; offline is a supported state.
- Reading the photo: six skeleton rows (`rice` bars) under "Reading the menu on this phone…".
- Rules verdicts appear first; rows still being matched show the dotted symbol and "Checking the name…" in the reason line, so nothing jumps.
- Getting a list: "Getting the Japan list…" with a determinate bar, then "Japan list ready. Works offline."
- Explain fails: "Couldn't reach Google. The verdict above still stands."
- No text found: "No menu text found in this photo. Try again closer, with less glare." and the button "Take another photo".

## 9. Web (Firebase Hosting): landing and try-it on one page

Same tokens, signs, and copy. Judges land here first, so the page opens on the product itself. Desktop: two columns, copy and buttons on the left, the live staff card on the right, the try-it steps directly below. Phone: wordmark, headline, buttons, then the card, all above the fold at 390 by 844.

- **Hero.** h1: "Allergy questions for any menu, in any language." Body: "Platecard reads a menu, marks each dish Avoid, Ask, or No listed allergens, and gives you a card the staff answers by tapping. It never tells you a dish is fine to eat." (The word "safe" stays out of web copy too.)
- **Hero object:** the real staff-card component with a Japanese question. Tapping はい shows "The staff answered: Yes" beneath it. Upright, no tilt, the one shadow.
- **Buttons:** "Try a sample menu" (primary) and "Use my own menu".
- **Route line** under the buttons, with the badge: "This browser can match dish names on this device." or "This browser will send dish names to Google. Never your allergies."
- **Try-it** is four numbered steps (a real sequence), one open at a time, earlier steps collapse to a one-line summary with "Change":
  1. "Pick your allergies": the same two-column tiles (three columns from 1024px).
  2. "Add a menu": three choices as large rows: "Use a sample menu" (Izakaya, Tapas bar), "Paste menu text", "Take or choose a photo". Under the photo choice state the truth for the active route: "Read on this device" or "The photo is sent to Google to read the text."
  3. "Results": tally, rows, route badge, "What was sent" as a side panel on desktop and a bottom sheet on phones.
  4. "Staff card": full viewport on phones; a centered 420px card over a `rgba(12,15,34,.6)` backdrop on desktop, focus trapped, Escape closes.
- **Below the flow,** plain two-column rows (label left, sentence right), no icon cards:
  - "Who decides": "A fixed allergen list decides every verdict. AI only matches menu lines to dish names."
  - "One direction": "AI can raise a verdict. It can never lower one."
  - "Your allergies": "They stay on this device."
  - "Where AI runs": a two-row table, "On this device (Gemini Nano in Chrome)" and "Google cloud (Gemini through Firebase AI Logic)", each with what is sent.
- **"Also on iPhone":** two real iOS screenshots (results, staff card) at device-pixel resolution and a link to the repo.
- **Footer:** "A hackathon project, not medical advice. Always tell the staff about your allergy."
- **Web accessibility floor:** focus ring `outline: 3px solid var(--indigo); outline-offset: 2px`; every sign has a text label; rows are `<button>`s in a list; `aria-live="polite"` on the tally; works at 320px wide and at 200% zoom; `color-scheme: light dark`.
- **Loading:** skeleton rows in the results layout; route line shows "Checking this browser…" until availability is known; no content swap after paint.

## 10. What changes from the current screenshots

| Now (screenshot) | Change | Why |
|---|---|---|
| Green tint; green check on chosen allergens (`onboarding.png`) | Indigo tint; chosen tile inverts and shows `nosign` | Green on food reads as "fine to eat" |
| Three-column tiles; labels wrap to four lines; only Fish has an icon | Two columns, name plus examples, no pictograms | Legible at large text; consistent |
| Small colored capsules for verdicts (`results.png`) | Sign shapes at 40 pt plus the word | Today the two differ mostly by color |
| Reason text small and gray | Callout in `ink` | It is the line people act on |
| "No translation" on many rows (`end.png`, `cloud.png`) | Show nothing | It reads as an error and repeats |
| "ON DEVICE" in caps (`Theme.swift:43`) | "On this phone", tappable | Plain words; one tap to the proof |
| Red and amber smears in the top and bottom bars (I: system glass picking up the pills) | Opaque bars | Flat, readable chrome |
| Translucent gray detail sheet, low contrast (`detail.png`) | Opaque `paper` sheet | No glass in the content layer |
| "New photo" and "Done" at equal weight | One primary: "Scan another menu" | One clear next step |
| Staff card: three white buttons in a row, all questions in one scroll (`card.png`) | One question per page, stacked 64 pt answers with ○ ✕ ?, header band | A stranger must get it in two seconds |
| Spanish dishes all "Not in the Japan dish list" (`end.png`) | Offer the Spain list | Avoids a wall of identical ASK rows |
| `person.crop.circle` for allergies | `allergens` | It is not an account |

## 11. How a reviewer sees it

Three moments in the video should make a judge stop. **First, the offline scan:** airplane mode goes on, a menu photo is chosen, and seventeen rows land in menu order with a red octagon, amber bubbles, and dashed circles, while the badge says "On this phone"; the signs read at a glance even at video size, which the old capsules did not. **Second, the hand-over:** "Ask the staff" turns the whole screen into a white card with an indigo band of Japanese, a hand taps ○ はい, the button inverts, and the next question slides in; nothing else in the field looks like this, and it is the idea of the product in one shot. **Third, the proof:** a tap on the badge opens "What was sent", whose first line is "Your allergies: never sent." above one monospaced dish name. A fourth moment belongs to the judge alone: the same card sits live on the web page, and they can tap it.

## 12. Build order and checks

1. `Theme.swift`: tokens, `AccentColor` to indigo, the three sign views, the badge. 2. Results rows and tally. 3. Staff card. 4. Onboarding tiles. 5. Web tokens and the shared card component, then landing and try-it. Before calling it done: screenshots from `KL-iPhone` in light, dark, and one accessibility text size for every screen in section 8; web screenshots at 390 and 1440 wide in light and dark; `grep -ri '\bsafe\b'` over UI strings (iOS and web) returns nothing; VoiceOver reads each row as dish, verdict, reason; every sign passes a grayscale screenshot check; judge the screenshots honestly and list what still looks off.
