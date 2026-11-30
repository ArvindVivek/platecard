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
    /// Flips once when the rows first appear: rows rise in one after another, the signs pop, and
    /// the counts tick up from zero.
    @State private var arrived = false
    /// A dish sheet grows out of the row that was tapped.
    @Namespace private var zoom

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
                        TallyFilters(rows: model.rows, filter: $filter, counted: arrived)
                        if let offer = listOffer {
                            ListOfferBanner(text: offer.text) { model.packID = offer.id }
                        }
                    }
                    .padding(.horizontal, Theme.margin).padding(.top, 4).padding(.bottom, 12)
                    .id(Self.topID)

                    ForEach(Array(shown.enumerated()), id: \.element.id) { index, row in
                        Hairline().padding(.leading, typeSize.isAccessibilitySize ? Theme.margin : 72)
                        Button { open(row.id) } label: {
                            ResultRow(row: row, refining: model.refining.contains(row.id),
                                      noneCopy: model.settings.verdictCopyNone,
                                      signShown: arrived, signDelay: Theme.stagger(index) + 0.08)
                        }
                        .buttonStyle(RowPressStyle())
                        .matchedTransitionSource(id: row.id, in: zoom)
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
            .task { await runDemo(proxy) }
        }
        .onAppear { arrived = true }
        .onChange(of: selected) { _, now in if now == nil { detent = .medium } }
        // The verdicts land: a warning tap when anything is AVOID, a soft one otherwise.
        .sensoryFeedback(trigger: arrived) { _, now in
            guard now else { return nil }
            return model.rows.contains { $0.verdict == .avoid } ? .warning : .impact(flexibility: .soft)
        }
        .sensoryFeedback(trigger: selected) { _, now in now == nil ? nil : .selection }
        // No background of its own: at half height the sheet is the system's Liquid Glass, and
        // the dish sits on solid cards inside it.
        .sheet(item: Binding(get: { selected.flatMap { id in model.rows.first { $0.id == id } } },
                             set: { selected = $0?.id })) { row in
            DishDetail(rowID: row.id, expanded: detent == .large)
                .presentationDetents([.medium, .large], selection: $detent)
                .presentationDragIndicator(.visible)
                .modifier(ZoomFromRow(id: row.id, namespace: zoom, enabled: !reduceMotion))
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

    /// Opens a dish. With Reduce Motion the sheet is placed with no slide or zoom, its cards
    /// already drawn (a fade-in there showed empty glass for 0.3 s).
    private func open(_ id: LineResult.ID?) {
        guard reduceMotion else { selected = id; return }
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { selected = id }
    }

    /// The dish the Explain demo states open: in no list and naming no allergen, and Wikipedia
    /// says the usual recipe has egg (`scripts/make-demo-menu.swift`).
    private static let demoDish = "抹茶アイス"
    private static let footerID = "footer"
    private static let topID = "top"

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
        case "explain", "sources", "recipe", "nohit":
            // A dish no list knows, once the model pass has had its say on every line.
            await modelPassDone()
            detent = .large
            selected = (model.rows.first { $0.raw.contains(Self.demoDish) }
                        ?? model.rows.first { $0.dish == nil && Normalizer.isCJK($0.raw) && $0.verdict == .ask }
                        ?? model.rows.first { $0.dish == nil && Normalizer.isCJK($0.raw) })?.id
        case "tour":
            // The screen recording: let the rows arrive, glide down the list so rows pass under
            // the glass, then open the demo dish; `DishDetail` runs Explain and the staff card.
            try? await Task.sleep(for: .seconds(2))
            let dish = model.rows.first { $0.raw.contains(Self.demoDish) }
            // Glide there while the model pass runs, and open the sheet once it is done.
            if let dish {
                withAnimation(.easeInOut(duration: 1.6)) { proxy.scrollTo(dish.id, anchor: .center) }
            }
            await modelPassDone()
            try? await Task.sleep(for: .seconds(1))
            detent = .large
            open(dish?.id)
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

/// Rows fade and rise 8 pt on a spring, in menu order, 35 ms apart.
/// With Reduce Motion they fade in together in 120 ms and nothing moves.
private struct Arrival: ViewModifier {
    let index: Int
    let arrived: Bool
    let reduceMotion: Bool

    func body(content: Content) -> some View {
        content
            .opacity(arrived ? 1 : 0)
            .offset(y: arrived || reduceMotion ? 0 : 8)
            .animation(reduceMotion ? Theme.fade : Theme.spring.delay(Theme.stagger(index)), value: arrived)
    }
}

/// The dish sheet grows out of its row. With Reduce Motion the sheet keeps the system's own
/// calmer presentation.
private struct ZoomFromRow: ViewModifier {
    let id: UUID
    let namespace: Namespace.ID
    let enabled: Bool

    func body(content: Content) -> some View {
        if enabled {
            content.navigationTransition(.zoom(sourceID: id, in: namespace))
        } else {
            content
        }
    }
}

/// The whole row is one button; a pressed row tints to `rice`. Clear at rest, so the backdrop
/// shows through the list.
private struct RowPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Theme.rice : .clear)
            .animation(Theme.fade, value: configuration.isPressed)
    }
}

/// Three counts in the fixed order Avoid, Ask, None listed. Tap one to filter; tap again for all.
struct TallyFilters: View {
    let rows: [LineResult]
    @Binding var filter: Verdict?
    /// False until the rows arrive: the counts then tick up from zero.
    var counted = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { chips }
            VStack(alignment: .leading, spacing: 8) { chips }
        }
    }

    @ViewBuilder private var chips: some View {
        ForEach(Verdict.signOrder, id: \.self) { verdict in
            let count = rows.count { $0.verdict == verdict }
            // What the chip shows: the real count, or zero for the instant before it ticks up.
            let shown = counted || reduceMotion ? count : 0
            let on = filter == verdict
            Button { filter = on ? nil : verdict } label: {
                HStack(spacing: 6) {
                    VerdictSign(verdict: verdict, size: 24)
                    Text("\(shown) \(verdict.tallyName)")
                        .font(.footnote.weight(.semibold)).monospacedDigit()
                        .contentTransition(reduceMotion ? .identity : .numericText(value: Double(shown)))
                        .animation(reduceMotion ? nil : .snappy(duration: 0.45), value: shown)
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
    /// The sign pops in on a spring just after its row arrives.
    var signShown = true
    var signDelay = 0.0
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
                .scaleEffect(signShown || reduceMotion ? 1 : 0.5)
                .animation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.6).delay(signDelay),
                           value: signShown)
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
    /// When the model names a line, the name fades in where "Checking the name…" was and its
    /// tag pops in beside it.
    @ViewBuilder private var nameLine: some View {
        if row.gloss != nil || refining {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 6) { nameParts }
                VStack(alignment: .leading, spacing: 4) { nameParts }
            }
            .animation(Theme.motion(reduceMotion), value: row.gloss)
        }
    }

    @ViewBuilder private var nameParts: some View {
        if let gloss = row.gloss {
            Text(gloss).font(.body).foregroundStyle(Theme.ink2).transition(.opacity)
            if row.glossIsSuggested { SuggestedTag().transition(.pop(reduceMotion)) }
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "circle.dotted")
                    .symbolEffect(.variableColor.iterative, isActive: !reduceMotion)
                Text("Checking the name…")
            }
            .font(.body).foregroundStyle(Theme.ink2)
            .transition(.opacity)
        }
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
