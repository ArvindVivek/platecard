import Foundation

/// The rules pass (always runs, instant, offline) and the upgrade-only merge for model output.
/// There is no "safe" verdict: the best a line can get is `.noneListed` ("No listed allergens — still ask").
struct VerdictEngine: Sendable {
    let table: AllergenTable
    let pack: DestinationPack
    let matcher: FuzzyMatcher

    init(table: AllergenTable, pack: DestinationPack) {
        self.table = table
        self.pack = pack
        self.matcher = FuzzyMatcher(pack: pack)
    }

    // MARK: Rules pass

    func evaluate(line raw: String, profile: AllergyProfile) -> LineResult {
        let dish = fits(raw) ? matcher.match(raw)?.dish : nil
        var reasons = textReasons(for: raw, profile: profile, source: .menuText)
        if let dish {
            reasons += dishReasons(dish, profile: profile, source: nil)
        } else {
            reasons.append(Reason(allergen: nil, source: .unknownDish,
                                  evidence: "Not in the \(pack.country) dish list. Ask what is in it."))
        }
        return finish(LineResult(id: UUID(), raw: raw, gloss: dish?.en, glossIsSuggested: false, dish: dish,
                                 verdict: .noneListed, reasons: dedupe(reasons), route: .rules),
                      profile: profile)
    }

    func evaluate(lines: [String], profile: AllergyProfile) -> [LineResult] {
        lines.map { evaluate(line: $0, profile: profile) }
    }

    // MARK: Model merge (upgrade-only)

    /// Applies a model's dish pick. The model may only add caution: the verdict after merging is
    /// never lower than before, and no rules reason is ever removed. An id that was not offered as a
    /// candidate, or "unknown", adds nothing but the gloss.
    func merge(_ result: LineResult, model: ModelLineMatch, candidates: [String], route: Route,
               profile: AllergyProfile) -> LineResult {
        var out = result
        guard fits(result.raw), model.dishId != "unknown", candidates.contains(model.dishId),
              let dish = pack.dishes.first(where: { $0.id == model.dishId }) else {
            return out
        }
        out.route = route
        guard Self.corroborates(line: result.raw, dish: dish) else {
            // The pick shares nothing with the line, so it is not this dish: no name, no identity.
            // Its allergens may still add caution, capped at ASK.
            let added = (dish.contains + dish.often).filter { profile.cares(about: $0) }
                .map { Reason(allergen: $0, source: .modelMatch,
                              evidence: "AI guess, not confirmed: may have \($0.shortName). Ask.") }
            // The list shows the first reason, so the specific guess goes ahead of the generic
            // "Not in the dish list", but never ahead of a rule the menu text itself triggered.
            let generic = out.reasons.filter { $0.source == .unknownDish }
            out.reasons = dedupe(out.reasons.filter { $0.source != .unknownDish } + added + generic)
            out.verdict = max(result.verdict, added.isEmpty ? .noneListed : .ask)
            return out
        }
        if out.gloss == nil {
            out.gloss = dish.en
            out.glossIsSuggested = true
        }
        if out.dish == nil { out.dish = dish }
        let added = dishReasons(dish, profile: profile, source: .modelMatch)
        // A confirmed name replaces "Not in the dish list" when it brings allergen reasons, so the
        // row does not lead with a line that the name above it contradicts. With none, the old
        // reason stays so an ASK chip never shows without a why. The verdict cannot drop either way.
        if !added.isEmpty { out.reasons.removeAll { $0.source == .unknownDish } }
        out.reasons = dedupe(out.reasons + added)
        let merged = finish(out, profile: profile)
        // Belt and braces: even if a future rule change computed lower, never go below the rules verdict.
        out = merged
        out.verdict = max(merged.verdict, result.verdict)
        return out
    }

    /// Applies a cloud recipe (ingredient words). Recipe hits can raise a line to ASK, never to AVOID,
    /// because a typical recipe is not this kitchen's recipe. `fromWikipedia` is true only when the
    /// recipe came with at least one allowed Wikipedia source; otherwise the reason credits the AI.
    func mergeRecipe(_ result: LineResult, ingredients: [String], profile: AllergyProfile,
                     fromWikipedia: Bool = false) -> LineResult {
        var out = result
        var found: [AllergenID] = []
        for word in ingredients {
            for hit in table.scan(word) {
                for a in hit.entry.allergens where profile.cares(about: a) && !found.contains(a) {
                    found.append(a)
                }
            }
        }
        let evidence = "Usually made with \(Self.list(found)), per \(fromWikipedia ? "Wikipedia" : "the AI")."
        let added = found.map { Reason(allergen: $0, source: .cloudRecipe, evidence: evidence) }
        out.reasons = dedupe(out.reasons + added)
        out.route = .cloud
        let rulesVerdict = result.verdict
        let recipeVerdict: Verdict = added.isEmpty ? .noneListed : .ask
        out.verdict = max(rulesVerdict, recipeVerdict)
        return out
    }

    // MARK: Language and identity checks

    /// A line can only name a dish from this pack if it is written in the pack's script:
    /// Japanese (kana/kanji) for the Japan pack, Latin letters for the others.
    func fits(_ line: String) -> Bool {
        Normalizer.isCJK(line) == (pack.lang == "ja")
    }

    /// Minimum character-bigram overlap (Dice) between a line and one of the dish's local names
    /// for a model pick to count as that dish. 0.4 accepts 茶わんむし風 for ちゃわんむし (0.6) and
    /// rejects unrelated picks such as "pulpo a la gallega" for karaage (about 0.1).
    static let corroborationThreshold = 0.4

    /// Cheap lexical check that the model's pick really is the dish on this line.
    static func corroborates(line: String, dish: PackDish) -> Bool {
        let l = bigrams(Normalizer.fold(line))
        guard !l.isEmpty else { return false }
        return (dish.names + [dish.romaji].compactMap { $0 }).contains { name in
            let n = bigrams(Normalizer.fold(name))
            guard !n.isEmpty else { return false }
            return 2 * Double(l.intersection(n).count) / Double(l.count + n.count) >= corroborationThreshold
        }
    }

    private static func bigrams(_ s: String) -> Set<String> {
        let c = Array(s.filter { !$0.isWhitespace })
        guard c.count >= 2 else { return c.isEmpty ? [] : [String(c)] }
        return Set((0..<(c.count - 1)).map { String(c[$0...$0 + 1]) })
    }

    // MARK: Helpers

    private func textReasons(for text: String, profile: AllergyProfile, source: Reason.Source) -> [Reason] {
        var out: [Reason] = []
        for hit in table.scan(text) {
            for a in hit.entry.allergens where profile.cares(about: a) {
                switch hit.entry.strength {
                case .direct:
                    out.append(Reason(allergen: a, source: source,
                                      evidence: "Menu says \(hit.entry.term) = \(hit.entry.en)"))
                case .implies:
                    out.append(Reason(allergen: a, source: .impliedTerm,
                                      evidence: "\(hit.entry.term) (\(hit.entry.en)) usually has \(a.shortName)"))
                }
            }
        }
        return out
    }

    /// Dish reasons never name the dish: the row title above them already does. Several allergens of
    /// one kind share one sentence ("Usually made with egg and wheat."), and each allergen still gets
    /// its own `Reason` so chips and the staff card see all of them. Lists show `distinctReasons`.
    private func dishReasons(_ dish: PackDish, profile: AllergyProfile, source: Reason.Source?) -> [Reason] {
        let fromModel = source == .modelMatch
        let prefix = fromModel ? "AI-suggested match. " : ""
        let contains = dish.contains.filter { profile.cares(about: $0) }
        let often = dish.often.filter { profile.cares(about: $0) && !dish.contains.contains($0) }
        let usually = "\(prefix)Usually made with \(Self.list(contains))."
        let oftenText = ["\(prefix)Often made with \(Self.list(often)).", dish.noteEn]
            .filter { !$0.isEmpty }.joined(separator: " ")
        return contains.map { Reason(allergen: $0, source: fromModel ? .modelContains : .packContains, evidence: usually) }
            + often.map { Reason(allergen: $0, source: fromModel ? .modelMatch : .packOften, evidence: oftenText) }
    }

    /// "egg", "egg and wheat", "egg, wheat and soy".
    static func list(_ allergens: [AllergenID]) -> String {
        let names = allergens.map(\.shortName)
        guard names.count > 1 else { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1]
    }

    /// Computes the verdict from the reasons. Most severe wins.
    private func finish(_ r: LineResult, profile: AllergyProfile) -> LineResult {
        var out = r
        var v: Verdict = .noneListed
        for reason in out.reasons { v = max(v, Self.severity(of: reason)) }
        if v == .noneListed && profile.severe {
            out.reasons.append(Reason(allergen: nil, source: .crossContact,
                                      evidence: "Severe allergy: ask about shared oil and cross-contact."))
            v = .ask
        }
        out.verdict = v
        return out
    }

    static func severity(of reason: Reason) -> Verdict {
        switch reason.source {
        // A model-picked dish that always contains the allergen raises to AVOID; "often" raises to ASK.
        case .menuText, .packContains, .modelContains: return .avoid
        case .packOften, .impliedTerm, .unknownDish, .cloudRecipe, .crossContact, .modelMatch: return .ask
        }
    }

    private func dedupe(_ reasons: [Reason]) -> [Reason] {
        var seen = Set<Reason>()
        return reasons.filter { seen.insert($0).inserted }
    }
}
