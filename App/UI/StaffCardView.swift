import SwiftUI

/// Full-screen card the user hands to the staff. Every word on it comes from the pack's fixed
/// phrases, never from AI. The staff member taps an answer; the user reads it back in English.
struct StaffCardView: View {
    @Environment(\.dismiss) private var dismiss
    let row: LineResult
    let pack: DestinationPack
    let profile: AllergyProfile

    @State private var answers: [String: StaffAnswer] = [:]

    /// Allergens the reasons point at come first, then the rest of the profile.
    private var allergens: [AllergenID] {
        let flagged = row.reasons.compactMap(\.allergen).filter { profile.allergens.contains($0) }
        var seen = Set<AllergenID>()
        return (flagged + profile.allergens.sorted()).filter { seen.insert($0).inserted }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(StaffCard.intro(lang: pack.lang)).font(.title2.bold())
                        Text("I have a food allergy. Please tap an answer.").font(.footnote).foregroundStyle(.secondary)
                    }
                    Text(row.raw).font(.system(size: 34, weight: .heavy)).minimumScaleFactor(0.5).lineLimit(2)
                    ForEach(StaffCard.questions(for: allergens, phrases: pack.phrases, severe: profile.severe)) { q in
                        QuestionCard(question: q, phrases: pack.phrases, answer: answers[q.id]) { answers[q.id] = $0 }
                    }
                    if !answers.isEmpty { summary }
                }
                .padding(20)
            }
            .navigationTitle("Show this to the staff")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Staff answers").font(.headline)
            ForEach(StaffCard.questions(for: allergens, phrases: pack.phrases, severe: profile.severe)) { q in
                if let a = answers[q.id] {
                    Label(StaffCard.englishAnswer(q, a), systemImage: a.symbol)
                        .foregroundStyle(a == .yes && q.kind != .without ? Theme.avoid : .primary)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
    }
}

enum StaffAnswer: String, Sendable {
    case yes, no, unsure
    var symbol: String {
        switch self { case .yes: "checkmark.circle.fill"; case .no: "xmark.circle.fill"; case .unsure: "questionmark.circle.fill" }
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
    }

    static func intro(lang: String) -> String {
        switch lang {
        case "ja": "食物アレルギーがあります。答えをタップしてください。"
        case "es": "Tengo una alergia alimentaria. Por favor, toque una respuesta."
        default: "I have a food allergy. Please tap an answer."
        }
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

private struct QuestionCard: View {
    let question: StaffCard.Question
    let phrases: StaffPhrases
    let answer: StaffAnswer?
    let onAnswer: (StaffAnswer) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(question.local).font(.title2.weight(.bold)).fixedSize(horizontal: false, vertical: true)
            Text(question.english).font(.footnote).foregroundStyle(.secondary)
            HStack(spacing: 10) {
                answerButton(phrases.yes, .yes)
                answerButton(phrases.no, .no)
                answerButton(phrases.unsure, .unsure)
            }
        }
        .padding(16)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 18))
    }

    private func answerButton(_ title: String, _ a: StaffAnswer) -> some View {
        Button { onAnswer(a) } label: {
            Text(title).font(.title3.weight(.bold)).minimumScaleFactor(0.6).lineLimit(1)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, minHeight: 60)
                .background(answer == a ? Theme.brand : Color(.tertiarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
                .foregroundStyle(answer == a ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title), \(a.rawValue)")
    }
}
