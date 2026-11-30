import SwiftUI
import UIKit

/// The card the diner hands to the staff: always light, full brightness, one question per page.
/// Every word on it comes from fixed phrases, never from AI. The staff member taps an answer;
/// the diner then reads the answers back in English.
struct StaffCardView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    let row: LineResult
    let pack: DestinationPack
    let profile: AllergyProfile

    private enum Phase: Equatable { case asking, thanks, answers }

    @State private var answers: [String: StaffAnswer] = [:]
    @State private var page = 0
    @State private var phase: Phase = .asking
    /// True for the 400 ms between a tap and the next page, so a second tap cannot skip a question.
    @State private var advancing = false
    @State private var goingBack = false
    @State private var opened = false
    @State private var savedBrightness: CGFloat?

    /// Allergens the reasons point at come first, then the rest of the profile.
    private var allergens: [AllergenID] {
        let flagged = row.reasons.compactMap(\.allergen).filter { profile.allergens.contains($0) }
        var seen = Set<AllergenID>()
        return (flagged + profile.allergens.sorted()).filter { seen.insert($0).inserted }
    }

    private var questions: [StaffCard.Question] {
        StaffCard.flow(StaffCard.questions(for: allergens, phrases: pack.phrases, severe: profile.severe),
                       answers: answers)
    }

    var body: some View {
        VStack(spacing: 12) {
            ownerBar
            card
        }
        .padding(.horizontal, 16).padding(.bottom, 8)
        // The staff reads the question pages, not the diner, and their type is display-sized
        // already: past the first accessibility size a question would not fit above its answers.
        // The answers page is the diner's again and follows their text size all the way.
        .dynamicTypeSize(...(phase == .answers ? DynamicTypeSize.accessibility5 : .accessibility1))
        .background(Backdrop(base: Theme.rice))
        // The card is always light. In dark mode the system clock stayed white on it, so the
        // status bar is hidden while the card is up: nothing but the card for the staff to read.
        .statusBarHidden()
        .preferredColorScheme(.light)
        .environment(\.colorScheme, .light)
        .onAppear {
            opened = true
            UIApplication.shared.isIdleTimerDisabled = true
            if let screen = Self.screen {
                savedBrightness = screen.brightness
                screen.brightness = 1
            }
            applyDemo()
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            if let savedBrightness { Self.screen?.brightness = savedBrightness }
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: opened)
        .sensoryFeedback(.impact(flexibility: .rigid), trigger: answers)
    }

    private static var screen: UIScreen? {
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.screen }.first
    }

    /// The only English outside the card while the staff holds the phone: for the owner. A glass
    /// bar over the washed backdrop; the card under it stays solid.
    private var ownerBar: some View {
        HStack(spacing: 12) {
            Text(phase == .answers ? "Back with you" : "Hand your phone to the staff")
                .font(.footnote.weight(.semibold)).foregroundStyle(Theme.ink)
            Spacer(minLength: 0)
            Button("Done") { dismiss() }
                .font(.body.weight(.semibold)).foregroundStyle(Theme.indigo)
                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
        .padding(.leading, 16).padding(.trailing, 12)
        .glassEffect(.regular, in: .capsule)
    }

    private var card: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
        return VStack(spacing: 0) {
            band
            Group {
                switch phase {
                case .asking:
                    if questions.indices.contains(page) {
                        QuestionPage(dish: row.raw, question: questions[page], number: page + 1, count: questions.count,
                                     pack: pack, answer: answers[questions[page].id], locked: advancing,
                                     onAnswer: { choose($0) }, onBack: page > 0 ? { back() } : nil)
                            .id(questions[page].id)
                    }
                case .thanks:
                    ThanksPage(lang: pack.lang, onBack: { back() }) { show(.answers) }
                case .answers:
                    AnswersPage(row: row, questions: questions, answers: answers) { dismiss() }
                }
            }
            .transition(pageTransition)
        }
        .background(Theme.paper)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Theme.ink, lineWidth: 2))
        // Two soft shadows lift the card off the backdrop: a close one and a wide one.
        .shadow(color: Theme.ink.opacity(0.08), radius: 2, y: 1)
        .shadow(color: Theme.ink.opacity(0.12), radius: 18, y: 10)
    }

    /// Indigo band: the two fixed opening phrases in the local language, white on indigo.
    private var band: some View {
        let header = StaffCard.header(lang: pack.lang)
        return VStack(alignment: .leading, spacing: 4) {
            if phase == .answers {
                Text("The staff answered").font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
            } else {
                Text(header.title).font(.title2.bold())
                    .accessibilityLabel(Text(spoken(header.title, lang: pack.lang)))
                    .accessibilityAddTraits(.isHeader)
                // "Please tap an answer" only while there is a question to answer, and only
                // while there is room: at accessibility sizes the answers speak for themselves.
                if phase == .asking, !typeSize.isAccessibilitySize {
                    Text(header.instruction).font(.headline)
                        .accessibilityLabel(Text(spoken(header.instruction, lang: pack.lang)))
                }
            }
        }
        .menuLanguage(pack.lang)
        .foregroundStyle(.white)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 20).padding(.vertical, typeSize.isAccessibilitySize ? 10 : 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.indigo)
    }

    /// The next question slides in; with Reduce Motion it crossfades.
    private var pageTransition: AnyTransition {
        if reduceMotion { return .opacity }
        return .asymmetric(insertion: .move(edge: goingBack ? .leading : .trailing).combined(with: .opacity),
                           removal: .move(edge: goingBack ? .trailing : .leading).combined(with: .opacity))
    }

    private func choose(_ answer: StaffAnswer) {
        guard !advancing, questions.indices.contains(page) else { return }
        let id = questions[page].id
        advancing = true
        goingBack = false
        // The tapped button inverts in 120 ms; the next question follows after 400 ms.
        withAnimation(.easeOut(duration: 0.12)) { answers[id] = answer }
        Task {
            try? await Task.sleep(for: .milliseconds(400))
            // Answering "no" to "does it contain X" drops the later "can it be made without X",
            // so find the next page by id in the updated list.
            let next = (questions.firstIndex { $0.id == id } ?? page) + 1
            withAnimation(.easeOut(duration: 0.22)) {
                if next < questions.count { page = next } else { phase = .thanks }
            }
            advancing = false
        }
    }

    private func back() {
        goingBack = true
        withAnimation(.easeOut(duration: 0.22)) {
            if phase == .thanks { phase = .asking; page = max(0, questions.count - 1) } else { page = max(0, page - 1) }
        }
    }

    private func show(_ next: Phase) {
        goingBack = false
        withAnimation(.easeOut(duration: 0.22)) { phase = next }
    }

    /// Screenshot states (DEBUG `-PlatecardDemo thanks|answers`): pre-answered, no taps needed.
    private func applyDemo() {
        guard model.demo == "thanks" || model.demo == "answers" else { return }
        let all = StaffCard.questions(for: allergens, phrases: pack.phrases, severe: profile.severe)
        for (i, q) in all.enumerated() { answers[q.id] = i == 0 ? .yes : .no }
        phase = model.demo == "thanks" ? .thanks : .answers
    }
}

enum StaffAnswer: String, Sendable {
    case yes, no, unsure

    /// Yes and no as Japanese forms write them: a circle and a cross. No check mark, no color:
    /// from the staff side no answer is good or bad.
    var mark: String {
        switch self { case .yes: "circle"; case .no: "xmark"; case .unsure: "questionmark" }
    }
    var english: String {
        switch self { case .yes: "Yes"; case .no: "No"; case .unsure: "Not sure" }
    }
}

/// Card content as pure functions so the wording is unit-tested.
enum StaffCard {
    struct Question: Identifiable, Equatable {
        enum Kind: String { case contains, sharedOil, without }
        let kind: Kind
        let allergen: AllergenID
        let local: String
        var id: String { "\(kind.rawValue)-\(allergen.rawValue)" }
        var english: String {
            switch kind {
            case .contains: "Does it contain \(allergen.shortName)?"
            case .sharedOil: "Is it cooked in shared oil or a shared fryer with \(allergen.shortName)?"
            case .without: "Can it be made without \(allergen.shortName)?"
            }
        }
        /// The line the diner reads back: "Contains shellfish" then "Yes".
        var summary: String {
            switch kind {
            case .contains: "Contains \(allergen.shortName)"
            case .sharedOil: "Shared oil or fryer with \(allergen.shortName)"
            case .without: "Can be made without \(allergen.shortName)"
            }
        }
    }

    /// The two fixed opening phrases on the card band, then their English meaning for the diner.
    static func header(lang: String) -> (title: String, instruction: String) {
        switch lang {
        case "ja": ("食物アレルギーがあります", "答えをタップしてください")
        case "es": ("Tengo una alergia alimentaria", "Por favor, toque una respuesta")
        default: ("I have a food allergy", "Please tap an answer")
        }
    }
    static let headerEnglish = "I have a food allergy. Please tap an answer."

    /// Last page for the staff. Fixed phrases, never generated.
    static func thanks(lang: String) -> (title: String, instruction: String) {
        switch lang {
        case "ja": ("ありがとうございます。", "お客様に画面をお返しください。")
        case "es": ("Gracias.", "Por favor, devuelva el teléfono al cliente.")
        default: ("Thank you.", "Please hand the phone back.")
        }
    }
    static let thanksEnglish = "Thank you. Please hand the phone back."

    static func backLabel(lang: String) -> String {
        switch lang { case "ja": "戻る"; case "es": "Atrás"; default: "Back" }
    }

    /// Contains for every allergen; shared oil and without for the first one (the flagged one),
    /// and shared oil for all of them when the profile is severe.
    static func questions(for allergens: [AllergenID], phrases: StaffPhrases, severe: Bool) -> [Question] {
        var out: [Question] = []
        for a in allergens { out.append(Question(kind: .contains, allergen: a, local: phrases.fill(phrases.contains, a))) }
        for (i, a) in allergens.enumerated() where i == 0 || severe {
            out.append(Question(kind: .sharedOil, allergen: a, local: phrases.fill(phrases.sharedOil, a)))
        }
        if let a = allergens.first { out.append(Question(kind: .without, allergen: a, local: phrases.fill(phrases.without, a))) }
        return out
    }

    /// The pages actually shown. Once the staff says the dish has no X, asking "can it be made
    /// without X?" would waste their time, so that page is dropped.
    static func flow(_ all: [Question], answers: [String: StaffAnswer]) -> [Question] {
        all.filter { q in
            q.kind != .without || answers["\(Question.Kind.contains.rawValue)-\(q.allergen.rawValue)"] != .no
        }
    }

    enum Outcome: Equatable { case avoid, unsure, noToAll }

    /// What the answers add up to. A "yes" to contains or shared oil is Avoid; an unsure or
    /// missing answer is treated as Avoid too; only "no" to every risk question gets the careful
    /// closing line. Nothing here ever says a dish is fine to eat.
    static func outcome(_ questions: [Question], answers: [String: StaffAnswer]) -> Outcome {
        let risk = questions.filter { $0.kind != .without }
        if risk.contains(where: { answers[$0.id] == .yes }) { return .avoid }
        if risk.contains(where: { answers[$0.id] != .no }) { return .unsure }
        return .noToAll
    }

    /// The closing line under the answers. When the staff says the dish can be made without the
    /// allergen, the Avoid line says so, because that is the next thing to ask for.
    static func closing(_ questions: [Question], answers: [String: StaffAnswer]) -> String {
        switch outcome(questions, answers: answers) {
        case .avoid:
            if let q = questions.first(where: { $0.kind == .without && answers[$0.id] == .yes }) {
                return "Avoid this dish as it is. The staff says it can be made without \(q.allergen.shortName)."
            }
            return "Avoid this dish."
        case .unsure: return "The staff was not sure. Treat this dish as Avoid."
        case .noToAll: return "The staff said no to each question. Kitchens can still have traces, so decide with care."
        }
    }

    static func englishAnswer(_ q: Question, _ a: StaffAnswer) -> String {
        let n = q.allergen.shortName
        switch (q.kind, a) {
        case (.contains, .yes): return "Yes, contains \(n)"
        case (.contains, .no): return "No \(n), says the staff. Still be careful."
        case (.sharedOil, .yes): return "Yes, shared oil or fryer with \(n)"
        case (.sharedOil, .no): return "No shared oil with \(n), says the staff"
        case (.without, .yes): return "Yes, can be made without \(n)"
        case (.without, .no): return "Cannot be made without \(n)"
        case (_, .unsure): return "Staff not sure about \(n). Treat it as AVOID."
        }
    }
}

// MARK: Pages

private struct QuestionPage: View {
    let dish: String
    let question: StaffCard.Question
    let number: Int
    let count: Int
    let pack: DestinationPack
    let answer: StaffAnswer?
    let locked: Bool
    let onAnswer: (StaffAnswer) -> Void
    let onBack: (() -> Void)?
    @Environment(\.dynamicTypeSize) private var typeSize

    /// At accessibility sizes the room goes to the question and its three answers.
    private var compact: Bool { typeSize.isAccessibilitySize }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: compact ? 10 : 16) {
                    // The band above says this in the local language.
                    if !compact {
                        Text(StaffCard.headerEnglish).font(.subheadline).foregroundStyle(Theme.ink2)
                    }
                    Text(dish).font(compact ? .title2.bold() : .largeTitle.bold()).foregroundStyle(Theme.ink)
                        .menuLanguage(languageCode(of:dish))
                        .accessibilityLabel(Text(spoken(dish, lang: languageCode(of:dish))))
                    VStack(alignment: .leading, spacing: 6) {
                        Text(question.local).font(.title.bold()).foregroundStyle(Theme.ink)
                            .menuLanguage(pack.lang)
                            .accessibilityLabel(Text(spoken(question.local, lang: pack.lang)))
                            .accessibilityAddTraits(.isHeader)
                        Text(question.english).font(.subheadline).foregroundStyle(Theme.ink2)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20).padding(.top, compact ? 8 : 14).padding(.bottom, compact ? 6 : 12)
            }
            .scrollBounceBehavior(.basedOnSize)
            VStack(spacing: 8) {
                answerButton(pack.phrases.yes, .yes)
                answerButton(pack.phrases.no, .no)
                answerButton(pack.phrases.unsure, .unsure)
            }
            .padding(.horizontal, 20)
            PageFooter(lang: pack.lang, progress: "\(number) / \(count)", onBack: onBack)
        }
    }

    /// Three equal buttons. The Japan card adds the form marks; the Spain card uses words alone.
    private func answerButton(_ title: String, _ a: StaffAnswer) -> some View {
        let chosen = answer == a
        return Button { onAnswer(a) } label: {
            HStack(spacing: 12) {
                if pack.lang == "ja" {
                    Image(systemName: a.mark).font(.title2.weight(.heavy)).accessibilityHidden(true)
                }
                Text(title).font(.title2.bold()).menuLanguage(pack.lang)
            }
            .foregroundStyle(chosen ? Theme.paper : Theme.ink)
            .padding(.horizontal, 16).padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 64)
            .background(chosen ? Theme.ink : Theme.paper, in: Theme.tile())
            .overlay(Theme.tile().strokeBorder(Theme.ink, lineWidth: 2))
            .contentShape(Theme.tile())
        }
        .buttonStyle(PressStyle())
        .disabled(locked)
        .accessibilityLabel(Text(spoken(title, lang: pack.lang)))
        .accessibilityValue(a.english)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

/// Back chevron (so staff can fix a slip) and the progress as words.
private struct PageFooter: View {
    let lang: String
    var progress: String?
    let onBack: (() -> Void)?

    var body: some View {
        ZStack {
            if let progress {
                Text(progress).font(.footnote.weight(.semibold)).monospacedDigit().foregroundStyle(Theme.ink)
                    .accessibilityLabel(progress.replacingOccurrences(of: "/", with: "of"))
            }
            HStack {
                if let onBack {
                    Button(action: onBack) {
                        Image(systemName: "chevron.backward").font(.body.weight(.bold)).foregroundStyle(Theme.ink)
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel(Text(spoken(StaffCard.backLabel(lang: lang), lang: lang)))
                }
                Spacer()
            }
        }
        .frame(minHeight: 44)
        .padding(.horizontal, 8).padding(.vertical, 4)
    }
}

private struct ThanksPage: View {
    let lang: String
    let onBack: () -> Void
    let onContinue: () -> Void

    var body: some View {
        let thanks = StaffCard.thanks(lang: lang)
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(thanks.title).font(.largeTitle.bold())
                        .accessibilityLabel(Text(spoken(thanks.title, lang: lang)))
                    Text(thanks.instruction).font(.title2.bold())
                        .accessibilityLabel(Text(spoken(thanks.instruction, lang: lang)))
                    Text(StaffCard.thanksEnglish).font(.subheadline).foregroundStyle(Theme.ink2)
                }
                .menuLanguage(lang)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20).padding(.top, 24).padding(.bottom, 12)
            }
            .scrollBounceBehavior(.basedOnSize)
            // English again: this button is for the diner, once the phone is back.
            Button("See the answers", action: onContinue)
                .buttonStyle(PrimaryButtonStyle())
                .padding(.horizontal, 20)
            PageFooter(lang: lang, onBack: onBack)
        }
    }
}

/// Back with the diner, in English: one line per question, then what it adds up to.
private struct AnswersPage: View {
    let row: LineResult
    let questions: [StaffCard.Question]
    let answers: [String: StaffAnswer]
    let onDone: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let outcome = StaffCard.outcome(questions, answers: answers)
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.raw).font(.title3.weight(.semibold)).foregroundStyle(Theme.ink)
                            .menuLanguage(languageCode(of:row.raw))
                        if let gloss = row.gloss { Text(gloss).font(.body).foregroundStyle(Theme.ink2) }
                    }
                    VStack(spacing: 0) {
                        ForEach(Array(questions.enumerated()), id: \.element.id) { index, q in
                            if index > 0 { Hairline() }
                            line(q, answers[q.id])
                        }
                    }
                    closing(outcome, text: StaffCard.closing(questions, answers: answers))
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 12)
            }
            .scrollBounceBehavior(.basedOnSize)
            // At accessibility sizes the list scrolls under the button; the rule marks that edge.
            if typeSize.isAccessibilitySize { Hairline() }
            Button("Done", action: onDone)
                .buttonStyle(PrimaryButtonStyle())
                .padding(.horizontal, 20).padding(.top, typeSize.isAccessibilitySize ? 12 : 0).padding(.bottom, 16)
        }
    }

    private func line(_ q: StaffCard.Question, _ a: StaffAnswer?) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 12) { label(q); Spacer(minLength: 0); value(a) }
            VStack(alignment: .leading, spacing: 2) { label(q); value(a) }
        }
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(a.map { StaffCard.englishAnswer(q, $0) } ?? "\(q.summary): not answered")
    }

    private func label(_ q: StaffCard.Question) -> some View {
        Text(q.summary).font(.callout).foregroundStyle(Theme.ink)
    }

    private func value(_ a: StaffAnswer?) -> some View {
        Text(a?.english ?? "Not answered").font(.headline).foregroundStyle(Theme.ink)
    }

    /// The closing line carries the matching verdict sign, so it reads without color too.
    private func closing(_ outcome: StaffCard.Outcome, text: String) -> some View {
        let style: (verdict: Verdict, fill: Color, text: Color) = switch outcome {
        case .avoid: (.avoid, Theme.stopTint, Theme.stopInk)
        case .unsure: (.ask, Theme.askTint, Theme.askInk)
        case .noToAll: (.noneListed, Theme.rice, Theme.ink)
        }
        return HStack(alignment: .top, spacing: 12) {
            VerdictSign(verdict: style.verdict, size: 24)
            Text(text).font(.headline).foregroundStyle(style.text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(style.fill, in: Theme.tile())
        .accessibilityElement(children: .combine)
    }
}
