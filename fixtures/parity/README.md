# Parity fixtures

Shared expectations that the iOS engine (`App/Core`) and the web engine (`web/src/engine`) must both
reproduce exactly. Every expectation was recorded by compiling the real Swift Core on macOS and
running it, not written by hand, so none are guesses.

| File | What it pins |
| --- | --- |
| `cases.json` | Rules pass: `evaluate(line, profile)` verdict, reasons in order, matched dish id, gloss |
| `merges.json` | Upgrade-only model merge (route `onDevice`) and `mergeRecipe` |
| `fold.json` | `Normalizer.fold` and `isCJK`, byte for byte (accents, kana, long-vowel mark, NFKC) |
| `dish-keys.json` | Contract B doc ids: `lang + "_" + sha256hex(utf8(fold(name)))` |
| `parser.json` | `MenuLineParser.dishLines` on the recorded OCR text |
| `candidates.json` | `FuzzyMatcher.candidates` order and distances (compare within 1e-9) |

Verdicts use the Swift enum case names: `avoid`, `ask`, `noneListed`. Each case names its `pack`
(`ja` or `es`); Japanese lines go to the Japan pack and Latin lines to the Spain pack.

## Regenerate

```sh
swiftc -O -o /tmp/parity-oracle oracle/main.swift ../../App/Core/*.swift
node oracle/gen.mjs ../../App/Resources/Packs /tmp/parity-in.json
/tmp/parity-oracle ../../App/Resources /tmp/parity-in.json /tmp/parity-out.json
node oracle/probe.mjs /tmp/kana-in.json        # every kana with the long-vowel mark
/tmp/parity-oracle ../../App/Resources /tmp/kana-in.json /tmp/kana-out.json
node oracle/build.mjs /tmp/parity-out.json /tmp/kana-out.json
```

The web suite runs them in `web/tests/engine/parity.test.ts`.
