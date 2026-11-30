import SwiftUI

/// One dish: the verdict sign, why it got that verdict, and the way to the staff card.
/// The sheet is the system's Liquid Glass; each section is a solid `paper` card inside it, so
/// no text sits on glass.
struct DishDetail: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let rowID: UUID
    /// At full height the system sheet turns solid; the washed `rice` backdrop fades in behind
    /// the cards then, so they keep their edges in both appearances.
    var expanded = false
    @State private var showCard = false
    @State private var explainFailed = false
    @ScaledMetric(relativeTo: .title) private var signSize: CGFloat = 56
    /// The reason icons grow with the text, so their column does too.
    @ScaledMetric(relativeTo: .body) private var iconColumn: CGFloat = 28

    private var row: LineResult? { model.rows.first { $0.id == rowID } }
    private var explaining: Bool { model.refining.contains(rowID) }

    var body: some View {
        if let row {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        header(row).panel()
                        why(row).panel()
                        if let recipe = model.explanations[rowID] {
                            // A saved note alone (no fresh answer yet) can be checked again.
                            let canRetry = recipe.englishName == nil && model.explainDisabledReason == nil
                            UsualRecipe(recipe: recipe, row: row, allergies: model.profile.allergens.sorted(),
                                        checking: explaining, checkAgain: canRetry ? { runExplain() } : nil)
                                .panel()
                                .id(Anchor.recipe)
                        } else if row.dish == nil {
                            explain.panel().id(Anchor.explain)
                        }
                    }
                    .padding(.horizontal, 12).padding(.top, 20).padding(.bottom, 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                // What the tap on "Explain this dish" brought back is never left below the fold.
                .onChange(of: explainFailed) { _, failed in
                    if failed { reveal(Anchor.explain, at: .bottom, with: proxy) }
                }
                .onChange(of: model.explanations[rowID] != nil) { _, shown in
                    if shown { reveal(Anchor.recipe, at: .top, with: proxy) }
                }
            }
            .scrollEdgeEffectStyle(.soft, for: .bottom)
            .background {
                if expanded { Backdrop(base: Theme.rice).transition(.opacity) }
            }
            .animation(Theme.fade, value: expanded)
            // The sheet is glass already, so the button floats on it with no dock of its own
            // (glass is never stacked on glass); the cards soften as they scroll under it.
            .safeAreaBar(edge: .bottom, spacing: 0) {
                Button { showCard = true } label: { Label("Ask the staff", systemImage: "hand.tap.fill") }
                    .buttonStyle(PrimaryButtonStyle())
                    .padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 8)
            }
            .task { await runDemo() }
            .fullScreenCover(isPresented: $showCard) {
                if let pack = model.pack {
                    StaffCardView(row: row, pack: pack, profile: model.profile)
                }
            }
        }
    }

    private enum Anchor { case explain, recipe }

    private func reveal(_ anchor: Anchor, at point: UnitPoint, with proxy: ScrollViewProxy) {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) { proxy.scrollTo(anchor, anchor: point) }
    }

    private func header(_ row: LineResult) -> some View {
        let lang = languageCode(of:row.raw)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                VerdictSign(verdict: row.verdict, size: min(signSize, 88))
                Group {
                    if row.verdict == .noneListed {
                        Text(model.settings.verdictCopyNone).font(.headline)
                    } else {
                        Text(row.verdict.title(noneCopy: "")).font(Theme.signWord)
                    }
                }
                .foregroundStyle(Theme.ink)
                .accessibilityLabel(row.verdict.spoken)
                Spacer(minLength: 0)
                Button { dismiss() } label: {
                    // A fixed 32 pt disc, so the glyph inside it stops growing at the largest
                    // standard text size.
                    Image(systemName: "xmark").font(.footnote.weight(.bold)).foregroundStyle(Theme.ink)
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        .frame(width: 32, height: 32).background(Theme.rice, in: Circle())
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel("Close")
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(row.raw).font(.title.bold()).foregroundStyle(Theme.ink).menuLanguage(lang)
                    .accessibilityLabel(Text(spoken(row.raw, lang: lang)))
                    .accessibilityAddTraits(.isHeader)
                if let gloss = row.gloss {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) { glossText(gloss); if row.glossIsSuggested { SuggestedTag() } }
                        VStack(alignment: .leading, spacing: 4) { glossText(gloss); if row.glossIsSuggested { SuggestedTag() } }
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func glossText(_ gloss: String) -> some View {
        Text(gloss).font(.body).foregroundStyle(Theme.ink2)
    }

    /// One row per reason sentence with the icon of where it came from. Several allergens can
    /// share one sentence ("Usually made with shellfish and egg."), so this lists each sentence once.
    private func why(_ row: LineResult) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Why this verdict").font(.headline).foregroundStyle(Theme.ink)
                .padding(.bottom, 8)
                .accessibilityAddTraits(.isHeader)
            if row.reasons.isEmpty {
                reasonRow(symbol: "circle.dashed", source: nil,
                          text: AttributedString("Nothing in the menu text or the \(model.pack?.country ?? "") dish list matches your allergies. Recipes change, so still ask."))
            }
            let country = model.pack?.country ?? ""
            let fromWikipedia = !(model.explanations[rowID]?.sources.isEmpty ?? true)
            ForEach(Array(row.shownReasons.enumerated()), id: \.element) { index, reason in
                if index > 0 { Hairline().padding(.leading, iconColumn + 12) }
                reasonRow(symbol: reason.sourceSymbol,
                          source: reason.sourceCaption(country: country, fromWikipedia: fromWikipedia),
                          text: row.emphasized(reason.evidence))
            }
        }
    }

    /// The sentence, and under it who says so.
    private func reasonRow(symbol: String, source: String?, text: AttributedString) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: symbol).font(.body).foregroundStyle(Theme.ink2)
                .frame(width: iconColumn, alignment: .leading)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(text).font(.callout).foregroundStyle(Theme.ink)
                if let source { Text(source).font(.caption).foregroundStyle(Theme.ink2) }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// Unknown dishes only. The caption always says what leaves the phone, or why it cannot.
    private var explain: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { runExplain() } label: {
                if explaining {
                    HStack(spacing: 10) { ProgressView().tint(Theme.ink2); Text("Asking Google…") }
                } else {
                    Label("Explain this dish", systemImage: "magnifyingglass")
                }
            }
            .buttonStyle(SecondaryButtonStyle())
            .disabled(model.explainDisabledReason != nil || explaining)
            Text(model.explainDisabledReason.map { "\($0)." } ?? "Sends only the dish name to Google.")
                .font(.footnote).foregroundStyle(Theme.ink2)
            if explainFailed {
                NoteRow(symbol: "exclamationmark.circle", text: "Couldn't reach Google. The verdict above still stands.")
            }
        }
    }

    private func runExplain() {
        Task {
            explainFailed = false
            explainFailed = await model.explain(rowID: rowID) != nil
        }
    }

    /// Screenshot states (DEBUG `-PlatecardDemo`).
    private func runDemo() async {
        switch model.demo {
        case "card", "thanks", "answers": showCard = true
        case "sources":
            // A real Explain call (needs network and cloud quota).
            if model.explanations[rowID] == nil { explainFailed = await model.explain(rowID: rowID) != nil }
        case "tour":
            // The screen recording: a real Explain, a beat to read it, then the staff card.
            try? await Task.sleep(for: .seconds(1.2))
            explainFailed = await model.explain(rowID: rowID) != nil
            try? await Task.sleep(for: .seconds(3.5))
            showCard = true
        #if DEBUG
        case "recipe":
            // A canned recipe, so the layout can be checked with no network.
            model.showSampleRecipe(rowID: rowID)
        case "nohit":
            model.showSampleRecipe(rowID: rowID, noHit: true)
        #endif
        default: break
        }
    }
}

/// What "Explain this dish" brought back: the usual ingredients, the ones a name hides, where
/// they came from, and a note when another traveler's lookup supplied them.
private struct UsualRecipe: View {
    let recipe: HybridRouter.Explanation
    let row: LineResult
    /// The profile's allergens, named in the no-hit note. Shown here only; never sent.
    let allergies: [AllergenID]
    /// A fresh answer is still on its way (a saved note is on screen meanwhile).
    let checking: Bool
    /// Set when only a saved note is shown and a fresh answer can be asked for.
    let checkAgain: (() -> Void)?

    /// The dish's own name ("edamame" in the edamame recipe) and water tell the reader nothing.
    private func keep(_ word: String) -> Bool {
        let names = [row.raw, row.gloss, row.dish?.en].compactMap { $0 } + (row.dish?.names ?? [])
        let folded = Normalizer.fold(word)
        return folded.range(of: "\\bwater\\b", options: .regularExpression) == nil
            && !names.contains { Normalizer.fold($0) == folded }
    }

    private var hidden: [String] { recipe.hidden.filter(keep) }
    /// `ingredients` holds the usual and the hidden ones together; show each once.
    private var usual: [String] { recipe.ingredients.filter { keep($0) && !recipe.hidden.contains($0) } }
    /// The recipe named one of your allergies: that is a reason line above, from `mergeRecipe`.
    private var anyHit: Bool { row.reasons.contains { $0.source == .cloudRecipe } }

    /// "No listed allergens" next to "soybeans" would read as soy-free; the check only covers
    /// the allergies in the profile, so the note names them.
    private var noHitNote: String {
        allergies.isEmpty ? "Still ask what is in it."
            : "None of your allergies (\(VerdictEngine.list(allergies))) are in the usual recipe. Still ask."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Usually made with").font(.headline).foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                if !usual.isEmpty {
                    Text(row.emphasized(usual.joined(separator: ", ").capitalizedFirst + "."))
                        .font(.callout).foregroundStyle(Theme.ink)
                }
                if !hidden.isEmpty {
                    Text("\(Text("Often in the broth or sauce:").fontWeight(.semibold)) \(Text(row.emphasized(hidden.joined(separator: ", ") + ".")))")
                        .font(.callout).foregroundStyle(Theme.ink)
                }
                if anyHit {
                    Text("A usual recipe, not this kitchen's. Still ask.")
                        .font(.footnote).foregroundStyle(Theme.ink2)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            if !anyHit { NoteRow(symbol: "book.closed", text: noHitNote) }
            if recipe.isCommunityNote {
                NoteRow(symbol: "person.2", text: "Saved by another traveler.")
            }
            if checking {
                HStack(spacing: 10) {
                    ProgressView().tint(Theme.ink2)
                    Text("Checking for a newer answer…").font(.footnote.weight(.semibold)).foregroundStyle(Theme.ink)
                }
                .frame(minHeight: 44)
                .accessibilityElement(children: .combine)
            } else if let checkAgain {
                Button("Check again", action: checkAgain).buttonStyle(SecondaryButtonStyle())
            }
            if !recipe.sources.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Sources").font(.footnote.weight(.semibold)).foregroundStyle(Theme.ink)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(recipe.sources, id: \.self) { SourceChip(source: $0) }
                }
            }
        }
    }
}

/// One web source: its title, the site it is on, and a tap to open it. Only a Wikipedia page on
/// the allowlist becomes a link; anything else (a saved note can come from anyone) shows its
/// title as plain text.
private struct SourceChip: View {
    let source: GroundingSource

    /// The site name, without "www" (sources are Wikipedia pages, so "ja.wikipedia.org").
    private var domain: String? {
        guard let host = URL(string: source.url)?.host()?.replacing(/^www\./, with: ""),
              host.caseInsensitiveCompare(source.title) != .orderedSame
        else { return nil }
        return host
    }

    var body: some View {
        if DishDictionary.isAllowedSource(source.url), let url = URL(string: source.url) {
            Link(destination: url) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(source.title).font(.footnote.weight(.semibold)).foregroundStyle(Theme.ink)
                        if let domain { Text(domain).font(.caption).foregroundStyle(Theme.ink2) }
                    }
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.up.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.indigo)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 14).padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .overlay(Theme.tile().strokeBorder(Theme.edge, lineWidth: 1))
                .contentShape(Theme.tile())
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel("Source: \(source.title)\(domain.map { ", \($0)" } ?? "")")
            .accessibilityHint("Opens in your browser")
        } else {
            Text(source.title).font(.footnote.weight(.semibold)).foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .overlay(Theme.tile().strokeBorder(Theme.line, lineWidth: 1))
                .accessibilityLabel("Source: \(source.title)")
        }
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

extension LineResult {
    /// `distinctReasons` with the unconfirmed AI guesses folded into one sentence: the engine
    /// keeps one guess per allergen (chips and the staff card need each), but the sheet reads
    /// "AI guess, not confirmed: may have shellfish, egg and fish. Ask." once, where the first
    /// guess stood. Display only, so the engine output and web parity are unchanged.
    var shownReasons: [Reason] {
        let reasons = distinctReasons
        let guesses = reasons.filter(\.isAIGuess)
        guard guesses.count > 1, let first = guesses.first else { return reasons }
        let merged = Reason(allergen: first.allergen, source: .modelMatch,
                            evidence: Reason.aiGuess(VerdictEngine.list(guesses.compactMap(\.allergen))))
        return reasons.compactMap { r in r == first ? merged : (r.isAIGuess ? nil : r) }
    }
}

extension Reason {
    /// The engine's sentence for a pick that shares nothing with the menu line (`VerdictEngine.merge`).
    static func aiGuess(_ allergens: String) -> String { "AI guess, not confirmed: may have \(allergens). Ask." }

    var isAIGuess: Bool {
        source == .modelMatch && allergen.map { evidence == Reason.aiGuess($0.shortName) } == true
    }
}
