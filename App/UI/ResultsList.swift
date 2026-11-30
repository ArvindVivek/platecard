import NaturalLanguage
import SwiftUI

/// The results screen: route and list chips, the tally filters, then one plain row per dish in
/// menu order with a hairline between rows.
struct ResultsList: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    let showPacks: () -> Void
    let showSent: () -> Void

    @State private var selected: LineResult.ID?
    @State private var filter: Verdict?
    /// A dish opens at half height, with the list still in view behind it.
    @State private var detent: PresentationDetent = .medium
    /// Flips once when the rows first appear: the one authored motion on this screen.
    @State private var arrived = false

    private var shown: [LineResult] {
        guard let filter else { return model.rows }
        return model.rows.filter { $0.verdict == filter }
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 12) {
                        StatusHeader(showPacks: showPacks, showSent: showSent)
                        TallyFilters(rows: model.rows, filter: $filter)
                        if let offer = listOffer {
                            ListOfferBanner(text: offer.text) { model.packID = offer.id }
                        }
                    }
                    .padding(.horizontal, Theme.margin).padding(.top, 4).padding(.bottom, 12)

                    ForEach(Array(shown.enumerated()), id: \.element.id) { index, row in
                        Hairline().padding(.leading, typeSize.isAccessibilitySize ? Theme.margin : 72)
                        Button { selected = row.id } label: {
                            ResultRow(row: row, refining: model.refining.contains(row.id),
                                      noneCopy: model.settings.verdictCopyNone)
                        }
                        .buttonStyle(RowPressStyle())
                        .id(row.id)
                        .modifier(Arrival(index: index, arrived: arrived, reduceMotion: reduceMotion))
                    }
                    Hairline()
                    Text("A fixed allergen list decides every verdict. AI only matches menu lines to dish names: it can raise a verdict, never lower one.")
                        .font(.footnote).foregroundStyle(Theme.ink2)
                        .padding(.horizontal, Theme.margin).padding(.vertical, 16)
                        .id(Self.footerID)
                }
            }
            .background(Theme.paper)
            .task { await runDemo(proxy) }
        }
        .onAppear { arrived = true }
        .onChange(of: selected) { _, now in if now == nil { detent = .medium } }
        .sensoryFeedback(trigger: arrived) { _, now in
            guard now else { return nil }
            return model.rows.contains { $0.verdict == .avoid } ? .warning : .impact(flexibility: .soft)
        }
        .sheet(item: Binding(get: { selected.flatMap { id in model.rows.first { $0.id == id } } },
                             set: { selected = $0?.id })) { row in
            DishDetail(rowID: row.id)
                .presentationDetents([.medium, .large], selection: $detent)
                .presentationDragIndicator(.visible)
                .presentationBackground(Theme.paper)
        }
    }

    /// When most lines are in another list's language, offer that list once, above the rows.
    private var listOffer: (id: String, text: String)? {
        guard let engine = model.engine, let pack = model.pack else { return nil }
        let strangers = model.rows.map(\.raw).filter { !engine.fits($0) }
        guard strangers.count * 2 > model.rows.count else { return nil }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(strangers.joined(separator: "\n"))
        guard let lang = recognizer.dominantLanguage?.rawValue, lang != pack.lang,
              let other = model.packSummaries.first(where: { $0.id == lang }) else { return nil }
        let language = Locale(identifier: "en").localizedString(forLanguageCode: lang) ?? other.country
        return (other.id, "This menu looks \(language). Use the \(other.country) list?")
    }

    private static let footerID = "footer"

    /// Waits for the model pass to finish (about 5 s warm, 30 s at most).
    private func modelPassDone() async {
        var waits = 0
        // The pass starts a moment after the rows appear, so give it one beat first.
        try? await Task.sleep(for: .milliseconds(500))
        while waits < 60, model.scanState != .done || !model.refining.isEmpty {
            try? await Task.sleep(for: .milliseconds(500))
            waits += 1
        }
    }

    /// Screenshot states (DEBUG `-PlatecardDemo`): open a dish or scroll, with no taps needed.
    private func runDemo(_ proxy: ScrollViewProxy) async {
        guard let demo = model.demo else { return }
        switch demo {
        case "detail", "card", "thanks", "answers":
            detent = .large
            selected = model.rows.first { $0.verdict == .avoid }?.id
        case "ask", "askhalf":
            // The hidden-allergen dish: no allergen word in its name, ASK from the dish list.
            detent = demo == "ask" ? .large : .medium
            selected = model.rows.first { $0.verdict == .ask && $0.reasons.contains { $0.source == .packOften } }?.id
        case "explain", "sources", "recipe":
            // A dish no list knows, once the model pass has had its say on every line.
            await modelPassDone()
            detent = .large
            selected = (model.rows.first { $0.dish == nil && Normalizer.isCJK($0.raw) && $0.verdict == .ask }
                        ?? model.rows.first { $0.dish == nil && Normalizer.isCJK($0.raw) })?.id
        case "filter":
            filter = .avoid
        case "end":
            // Row heights settle once the model pass is done; then show the last rows and the footer.
            await modelPassDone()
            proxy.scrollTo(Self.footerID, anchor: .bottom)
        case "model":
            // Center the line after the last one the model named; on the demo menu that frames a
            // named respelling, the egg-drop soup the table settles, and the unconfirmed guess below it.
            await modelPassDone()
            if let i = model.rows.lastIndex(where: \.glossIsSuggested) {
                proxy.scrollTo(model.rows[min(i + 1, model.rows.count - 1)].id, anchor: .center)
            }
        default: break
        }
    }
}

/// Rows fade and rise 8 pt in menu order, 30 ms apart, done within 300 ms.
/// With Reduce Motion they crossfade together in 150 ms.
private struct Arrival: ViewModifier {
    let index: Int
    let arrived: Bool
    let reduceMotion: Bool

    func body(content: Content) -> some View {
        content
            .opacity(arrived ? 1 : 0)
            .offset(y: arrived || reduceMotion ? 0 : 8)
            .animation(reduceMotion ? .easeOut(duration: 0.15)
                       : .easeOut(duration: 0.18).delay(min(Double(index) * 0.03, 0.12)), value: arrived)
    }
}

/// The whole row is one button; a pressed row tints to `rice`.
private struct RowPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Theme.rice : Theme.paper)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Three counts in the fixed order Avoid, Ask, None listed. Tap one to filter; tap again for all.
struct TallyFilters: View {
    let rows: [LineResult]
    @Binding var filter: Verdict?

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { chips }
            VStack(alignment: .leading, spacing: 8) { chips }
        }
    }

    @ViewBuilder private var chips: some View {
        ForEach(Verdict.signOrder, id: \.self) { verdict in
            let count = rows.count { $0.verdict == verdict }
            let on = filter == verdict
            Button { filter = on ? nil : verdict } label: {
                HStack(spacing: 6) {
                    VerdictSign(verdict: verdict, size: 24)
                    Text("\(count) \(verdict.tallyName)")
                        .font(.footnote.weight(.semibold)).monospacedDigit()
                        .foregroundStyle(Theme.ink)
                        .fixedSize()
                }
                .padding(.horizontal, 10)
                .frame(minHeight: 44)
                .background(Theme.rice, in: Theme.tile())
                .overlay(Theme.tile().strokeBorder(on ? Theme.ink : .clear, lineWidth: 2))
                .contentShape(Theme.tile())
            }
            .buttonStyle(PressStyle())
            .disabled(count == 0)
            .accessibilityLabel("\(count) \(verdict.tallyName)")
            .accessibilityHint(on ? "Shows all dishes again" : "Shows only these dishes")
            .accessibilityAddTraits(on ? .isSelected : [])
        }
    }
}

private struct ListOfferBanner: View {
    let text: String
    let action: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { label; Spacer(minLength: 0); button }
            VStack(alignment: .leading, spacing: 8) { label; button }
        }
        .padding(.leading, 14).padding(.trailing, 8).padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.rice, in: Theme.tile())
    }

    private var label: some View {
        Label(text, systemImage: "globe")
            .font(.footnote.weight(.semibold)).foregroundStyle(Theme.ink)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var button: some View {
        Button("Switch", action: action)
            .font(.footnote.weight(.bold)).foregroundStyle(Theme.indigo)
            .padding(.horizontal, 12).frame(minHeight: 44)
            .contentShape(Rectangle())
    }
}

/// One dish: the sign, the name as printed, the English name, then the verdict word and the
/// reason in full. A cut-off allergy reason can hide the one word that matters, so nothing truncates.
struct ResultRow: View {
    let row: LineResult
    let refining: Bool
    let noneCopy: String
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .title3) private var signSize: CGFloat = 40

    private var lang: String { languageCode(of:row.raw) }

    var body: some View {
        // At accessibility text sizes the sign sits above the text, not beside it.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        layout {
            VerdictSign(verdict: row.verdict, size: min(signSize, 64))
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(row.raw).font(.title3.weight(.semibold)).foregroundStyle(Theme.ink)
                        .menuLanguage(lang)
                    nameLine
                    verdictLine
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold)).foregroundStyle(Theme.ink2)
                    .padding(.top, 6)
            }
        }
        .multilineTextAlignment(.leading)
        .padding(.horizontal, Theme.margin).padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenLabel)
        .accessibilityHint("Opens the reasons and the staff card")
        .accessibilityAddTraits(.isButton)
    }

    /// The English name, or the checking state in the same line so the row does not jump when a
    /// name arrives. With no English name there is nothing here: an empty line is not an error.
    @ViewBuilder private var nameLine: some View {
        if let gloss = row.gloss {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 6) { glossText(gloss); if row.glossIsSuggested { SuggestedTag() } }
                VStack(alignment: .leading, spacing: 4) { glossText(gloss); if row.glossIsSuggested { SuggestedTag() } }
            }
        } else if refining {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "circle.dotted")
                    .symbolEffect(.variableColor.iterative, isActive: !reduceMotion)
                Text("Checking the name…")
            }
            .font(.body).foregroundStyle(Theme.ink2)
        }
    }

    private func glossText(_ gloss: String) -> some View {
        Text(gloss).font(.body).foregroundStyle(Theme.ink2)
    }

    private var verdictLine: some View {
        Group {
            if row.verdict == .noneListed {
                Text(noneCopy)
            } else if let reason = row.leadReason {
                Text("\(Text(row.verdict.title(noneCopy: noneCopy)).font(Theme.signWord))  \(Text(row.emphasized(row.rowText(reason))))")
            } else {
                Text(row.verdict.title(noneCopy: noneCopy)).font(Theme.signWord)
            }
        }
        .font(.callout).foregroundStyle(Theme.ink)
    }

    /// VoiceOver reads dish, verdict, reason, with the dish name in its own language.
    private var spokenLabel: Text {
        var parts = [row.verdict.spoken]
        if row.verdict != .noneListed, let reason = row.leadReason { parts.append(row.rowText(reason)) }
        if refining { parts.append("Still checking the name.") }
        let english = row.gloss.map { ", \($0)\(row.glossIsSuggested ? ", AI-suggested name" : "")" } ?? ""
        return Text("\(Text(spoken(row.raw, lang: lang)))\(english). \(parts.joined(separator: " "))")
    }
}

// MARK: Reason wording

extension LineResult {
    /// The one reason a row shows. An ASK from the dish list leads with the dish note ("The broth
    /// is usually made with…"): it is the plain sentence, and it is the hidden-allergen moment.
    /// Otherwise the first reason that carries the verdict, in the order the engine wrote them.
    var leadReason: Reason? {
        if verdict == .ask, let note = reasons.first(where: { $0.source == .packOften }) { return note }
        return reasons.first { VerdictEngine.severity(of: $0) == verdict } ?? reasons.first
    }

    /// The same text with every allergen this row flags in semibold, so the hidden word stands
    /// out without color: "The broth is usually made with bonito (**fish**) flakes".
    func emphasized(_ text: String) -> AttributedString {
        var out = AttributedString(text)
        for name in Set(reasons.compactMap(\.allergen).map(\.shortName)) {
            var from = text.startIndex
            while let r = text.range(of: "\\b\(NSRegularExpression.escapedPattern(for: name))\\b",
                                     options: [.regularExpression, .caseInsensitive], range: from..<text.endIndex) {
                if let ar = Range(r, in: out) { out[ar].inlinePresentationIntent = .stronglyEmphasized }
                from = r.upperBound
            }
        }
        return out
    }

    /// Row wording. The engine writes a dish-list reason as "Often made with fish." plus the dish
    /// note. When the note itself names every allergen of that sentence, the row shows the note
    /// alone ("The broth is usually made with bonito (fish) flakes…"): it says the same thing and
    /// says where the allergen hides. Otherwise the row keeps the full sentence.
    func rowText(_ reason: Reason) -> String {
        guard reason.source == .packOften || reason.source == .modelMatch, let dish,
              !dish.noteEn.isEmpty, reason.evidence.hasSuffix(dish.noteEn) else { return reason.evidence }
        // Allergens of one kind share one sentence, each with its own `Reason`.
        let named = reasons.filter { $0.evidence == reason.evidence }.compactMap(\.allergen)
        let noteNamesAll = !named.isEmpty && named.allSatisfy {
            dish.noteEn.range(of: "\\b\(NSRegularExpression.escapedPattern(for: $0.shortName))\\b",
                              options: [.regularExpression, .caseInsensitive]) != nil
        }
        return noteNamesAll ? dish.noteEn : reason.evidence
    }
}

extension Reason {

    /// Where the reason came from: the menu text, the dish list, or an AI guess.
    var sourceSymbol: String {
        switch source {
        case .menuText, .impliedTerm: "text.magnifyingglass"
        case .packContains, .packOften, .unknownDish: "book.closed"
        case .modelContains, .modelMatch: "circle.dotted"
        case .cloudRecipe: "cloud"
        case .crossContact: "flame"
        }
    }

    /// The caption under a reason in the dish sheet: who says so. `country` names the dish list;
    /// `fromWikipedia` is true when the usual recipe came with a Wikipedia source.
    func sourceCaption(country: String, fromWikipedia: Bool) -> String {
        switch source {
        case .menuText, .impliedTerm: "Source: the menu text"
        case .packContains, .packOften, .unknownDish: "Source: Platecard's \(country) dish list"
        case .modelContains, .modelMatch: "Source: an AI match, not confirmed"
        case .cloudRecipe: fromWikipedia ? "Source: the dish's Wikipedia page" : "Source: the usual recipe, from AI"
        case .crossContact: "Because you react to traces"
        }
    }
}
