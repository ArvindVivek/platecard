import SwiftUI

struct ResultsList: View {
    @Environment(AppModel.self) private var model
    @State private var selected: LineResult.ID?

    var body: some View {
        ScrollViewReader { proxy in list(proxy) }
    }

    private func list(_ proxy: ScrollViewProxy) -> some View {
        List {
            Section {
                ForEach(model.rows) { row in
                    Button { selected = row.id } label: {
                        ResultRow(row: row, refining: model.refining.contains(row.id), noneCopy: model.settings.verdictCopyNone)
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text("\(model.rows.count) dishes · tap one to ask the staff")
            } footer: {
                Text("Verdicts come from a fixed allergen list and the \(model.pack?.country ?? "") dish list, never from AI alone. AI can only add caution. Always ask.")
            }
        }
        .listStyle(.insetGrouped)
        .task {
            if model.demo == "detail" || model.demo == "card" {
                selected = model.rows.first { $0.verdict == .avoid }?.id
            }
            if model.demo == "end", let last = model.rows.last?.id {
                try? await Task.sleep(for: .seconds(1))
                proxy.scrollTo(last, anchor: .bottom)
            }
            if model.demo == "model" {
                // Wait for the model pass (about 5 s warm), then center the line after the last one it
                // named; on the demo menu that frames a named respelling, the egg-drop soup the table
                // settles, and the unconfirmed guess below it.
                var waits = 0
                while waits < 60, model.scanState != .done || !model.refining.isEmpty {
                    try? await Task.sleep(for: .milliseconds(500))
                    waits += 1
                }
                if let i = model.rows.lastIndex(where: \.glossIsSuggested) {
                    proxy.scrollTo(model.rows[min(i + 1, model.rows.count - 1)].id, anchor: .center)
                }
            }
        }
        .sheet(item: Binding(get: { selected.flatMap { id in model.rows.first { $0.id == id } } },
                             set: { selected = $0?.id })) { row in
            DishDetail(rowID: row.id)
                .presentationDetents([.medium, .large])
        }
    }
}

struct ResultRow: View {
    let row: LineResult
    let refining: Bool
    let noneCopy: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(row.raw).font(.title3.weight(.semibold)).lineLimit(2)
                Spacer(minLength: 8)
                // Fixed-size slot so the spinner never shifts the layout.
                ProgressView().controlSize(.small).opacity(refining ? 1 : 0)
                    .accessibilityHidden(!refining)
            }
            HStack(spacing: 6) {
                if let gloss = row.gloss {
                    Text(gloss).font(.subheadline).foregroundStyle(.secondary)
                    if row.glossIsSuggested {
                        Text("suggested").font(.caption2.weight(.semibold))
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .overlay(Capsule().stroke(.secondary))
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text("No translation").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            VerdictChip(verdict: row.verdict, noneCopy: noneCopy)
            if let first = row.reasons.first {
                // Full text: a cut-off allergy reason can hide the one word that matters.
                Text(first.evidence).font(.footnote).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

struct DishDetail: View {
    @Environment(AppModel.self) private var model
    let rowID: UUID
    @State private var showCard = false
    @State private var explainError: String?

    private var row: LineResult? { model.rows.first { $0.id == rowID } }

    var body: some View {
        if let row {
            NavigationStack {
                List {
                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(row.raw).font(.title2.bold())
                            if let gloss = row.gloss {
                                Text(gloss + (row.glossIsSuggested ? " (suggested)" : "")).foregroundStyle(.secondary)
                            }
                            VerdictChip(verdict: row.verdict, noneCopy: model.settings.verdictCopyNone)
                        }
                    }
                    Section("Why") {
                        ForEach(row.reasons, id: \.self) { r in
                            Label(r.evidence, systemImage: icon(r.source))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if row.reasons.isEmpty {
                            Text("No listed allergens for your profile. Still ask: kitchens change recipes.")
                        }
                    }
                    Section {
                        Button { showCard = true } label: {
                            Label("Show staff card", systemImage: "person.wave.2.fill").font(.headline)
                        }
                        if row.dish == nil {
                            Button {
                                Task { explainError = await model.explain(rowID: rowID) }
                            } label: {
                                Label("Explain this dish", systemImage: "sparkles")
                            }
                            .disabled(model.explainDisabledReason != nil || model.refining.contains(rowID))
                            if let why = model.explainDisabledReason {
                                Text("\(why). Only the dish name would be sent, never your allergies.")
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                            if let explainError { Text(explainError).font(.footnote).foregroundStyle(Theme.avoid) }
                        }
                    }
                }
                .navigationTitle("Dish")
                .navigationBarTitleDisplayMode(.inline)
                .task { if model.demo == "card" { showCard = true } }
                .fullScreenCover(isPresented: $showCard) {
                    if let pack = model.pack {
                        StaffCardView(row: row, pack: pack, profile: model.profile)
                    }
                }
            }
        }
    }

    private func icon(_ s: Reason.Source) -> String {
        switch s {
        case .menuText: "text.magnifyingglass"
        case .packContains, .packOften: "book.closed"
        case .impliedTerm: "lightbulb"
        case .unknownDish: "questionmark.circle"
        case .modelContains, .modelMatch: "sparkles"
        case .cloudRecipe: "cloud"
        case .crossContact: "flame"
        }
    }
}
