# Video script (3:00 max)

Screens match `docs/screenshots/`: onboarding, results, model, end, detail, staff card. Use English captions throughout. Record on the iOS 27.2 simulator (or an Apple Intelligence iPhone if borrowed). The simulator has no camera, so load the menu photo with `xcrun simctl addmedia` and the photo picker. Say plainly what runs on the simulator.

| Time | Shot | Voiceover and notes |
|---|---|---|
| 0:00-0:20 | Title card, then the FARE stat on screen | "In one registry study, about 54% of restaurant reactions happened even though staff had been told." Cite Oriel et al., 2021. |
| 0:20-0:40 | Allergy profile screen: pick fish, crustacean, egg | "Your allergy profile stays on this phone." Show the Japan pack is bundled. |
| 0:40-1:05 | Offline moment: turn Wi-Fi off, load the demo menu photo (`App/Resources/sample-menu.png`), scan | Rows appear instantly from the rules engine. Badge shows ON DEVICE. A shrimp tempura row shows AVOID with the reason "menu says 海老 = shrimp". Say "It never says safe. The best result is: No listed allergens, still ask." |
| 1:05-1:30 | Model beat, still offline (`docs/screenshots/model.png`): scroll to だし巻き玉子, かき玉汁, 季節の炊き合わせ | Small spinners on six lines, then they fill in about 6 s. "Real menus don't spell dishes the way a dish list does. The Apple model on this phone reads だし巻き玉子 as a rolled omelet, marked suggested, and the fixed allergen list gives the verdict: AVOID, egg." Then かき玉汁: "Egg-drop soup. The allergen table knows かき玉 means egg, so it is AVOID with no AI needed." Then 季節の炊き合わせ: "This one isn't in the list. The model's guess only adds caution: AI guess, not confirmed, may have egg. Ask. It never gives a dish a name it can't back up." |
| 1:30-1:55 | Tap a dish, show detail, then open the staff card | Show the Japanese question, for example この料理に甲殻類(えび・かに)は入っていますか?. A second person taps yes. The answer reads back in English. |
| 1:55-2:20 | Back online. Open an unclear dish and use Explain. Open "What was sent" | The sheet lists only the dish name and country, with the route. "Your allergy profile: never sent. Menu photos never leave the phone." |
| 2:20-2:40 | Show the RULES ONLY badge (model unavailable or offline) | "No Apple Intelligence? The rules still give verdicts and the staff card." |
| 2:40-3:00 | Architecture card | "On-device Apple model first. Gemini through Firebase AI Logic as the fallback. App Check and Remote Config. The model can only add caution." End on "Platecard never says safe." |

## Notes

- The cloud route has not been tested against a real Firebase project. Record the cloud shots (the CLOUD badge, Explain) only after the owner sets up Firebase. If that is not done, cut the Explain shot and say the cloud route is configured but untested.
- Check every caption: the word "safe" appears only in the line saying the app never says it.
