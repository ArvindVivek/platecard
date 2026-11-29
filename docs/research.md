# Research

## The problem

- **Telling staff is not enough.** In the FARE registry study (Oriel et al., JACI: In Practice, 2021), about 54% of restaurant reactions happened even though staff had been told. The rate was 27% when the menu declared allergens, and 14% with both. The staff conversation is where people get hurt.
- **Abroad is harder.** An Irish pediatric cohort of 498 children (Crealey and Byrne, Annals of Allergy, Asthma & Immunology) found reactions on vacation clustered abroad, with 66% happening where English was not the main language. Source: a news summary (Healio, 2023-02-09); we did not read the paper. Not verified at the paper level.
- **Travelers avoid non-English countries.** A qualitative study of peanut and tree-nut allergy found people limited trips to English-speaking places and carried host-language allergy cards (PMC3480958; seen as a search snippet, not read in full). FARE advises carrying chef cards in the local language.
- **Scale.** About 32 million Americans have food allergies.
- **Device reach.** Analyst estimates (Counterpoint, Morgan Stanley; not verified here) put roughly a third to two-fifths of active iPhones as Apple Intelligence capable. This is why Platecard also works with no AI at all.

## Kill-gate findings (probe, 2026-11-28)

- The on-device model answers in the iOS Simulator only when the simulator runtime matches Xcode's SDK. Runtimes 27.0 and 27.1 reported `modelNotReady`; 27.2 worked (availability: available).
- Vision OCR read 19 of 19 lines of a synthetic Japanese and Spanish menu. Japanese dish names were exact. Spanish accents were dropped (for example `Tortilla espanola`). Only a synthetic image was tested; real photos are not verified.
- The on-device model made allergen-critical errors: 海老天ぷら became "seaweed tempura" (海老 is shrimp), 茶碗蒸し lost its egg, and an OCR typo became "sea asparagus". Output varied between runs.
- Conclusion: the model may match and gloss, but it can never be the allergen authority.

## Competitors

The spec's research covers the apps below only at the category level (cloud-AI menu scanners that flag allergens, and static chef cards). It has no per-app details for the five apps named here. Anything not backed by a source is marked "not verified". We state no ratings, prices, or download counts.

| App | What we can say | Not verified |
|---|---|---|
| DishCheck: Allergy Scanner | An iOS menu scanner in the "scan a menu, flag allergens" category | Where the AI runs, wording of verdicts, offline use, staff-facing output, languages |
| Allerio | An allergy app in the same space | Features, platform, AI use, offline use, wording of verdicts |
| Allergo | An allergy app in the same space | Features, platform, AI use, offline use, wording of verdicts |
| AllergyCard | A card-style product in the chef-card category | Languages, whether it reads menus, whether staff can reply |
| Food Allergy App | An allergy app in the same space | Features, platform, AI use, offline use, wording of verdicts |

Category-level findings from the spec (marked inferred there):

- Menu scanners (TrustBite, Allergy Translate, ScanYum, ChattyMenu Pro, Menu Explain, Menufy, MenuGuide) use cloud AI verdicts, often worded as "safe". They give no structured staff reply.
- Chef cards (Equal Eats, FARE and A&AA cards) are static cards in 50+ languages. They do not read the menu, and the staff member must write or speak the answer.
- Other entries in this hackathon (AllerCard Hybrid, nomad.eat, TripLens) are web or Android, or do translation and ordering rather than allergy questions.

## How Platecard differs

- **On-device first.** The menu photo is read on the phone, and the on-device model is the first choice for matching. Cloud is a fallback, and the app still works with rules only.
- **Never says "safe".** The best result is "No listed allergens — still ask".
- **The model can only add caution.** The merge is upgrade-only and pinned by an exhaustive test. Verdicts come from a fixed table and dish packs.
- **Staff card with tap answers.** The server answers yes, no, or not sure in their own language, and the answer comes back in English.
- **Transparent sent log.** Every model call is listed with its route and exact text. The allergy profile is never sent.
