import SwiftUI

/// The proof screen: what the current route does, then every model call with the exact text
/// that left the phone, or "Stayed on this phone".
struct SentSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    private var route: Route { model.log.lastRoute ?? model.badgeRoute }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    routeLine
                    VStack(alignment: .leading, spacing: 8) {
                        NoteRow(symbol: "lock.fill", text: "Your allergies: never sent.")
                        NoteRow(symbol: "lock.fill", text: "Menu photos: never sent. They are read on this phone.")
                    }
                    if model.log.events.isEmpty {
                        Text("Nothing has been sent.").font(.callout).foregroundStyle(Theme.ink2)
                    } else {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(model.log.events.reversed().enumerated()), id: \.element.id) { index, event in
                                if index > 0 { Hairline() }
                                CallRow(event: event)
                            }
                        }
                    }
                }
                .padding(.horizontal, Theme.margin).padding(.top, 8).padding(.bottom, 24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Theme.paper)
            .navigationTitle("What was sent")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.paper, for: .navigationBar)
            .toolbarBackgroundVisibility(.visible, for: .navigationBar)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationBackground(Theme.paper)
    }

    /// First line of the sheet: the current route in one sentence.
    private var routeLine: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: route.symbol).font(.body.weight(.semibold)).foregroundStyle(Theme.ink)
                .frame(width: 24).accessibilityHidden(true)
            Text("\(Text(route.badgeTitle + ":").fontWeight(.semibold)) \(route.explanation(country: model.pack?.country))")
                .font(.callout).foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// One model call: where it ran, when, and the exact text if anything was sent.
private struct CallRow: View {
    let event: InferenceEvent

    private var seconds: String { (Double(event.ms) / 1000).formatted(.number.precision(.fractionLength(1))) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Label(event.payload == nil ? "Stayed on this phone" : "Sent to Google", systemImage: event.route.symbol)
                    .font(.headline).foregroundStyle(Theme.ink)
                Spacer(minLength: 0)
                Text(event.at, style: .time).font(.footnote.weight(.semibold)).monospacedDigit().foregroundStyle(Theme.ink2)
            }
            Text("\(event.task), \(event.model), \(seconds) seconds")
                .font(.footnote).foregroundStyle(Theme.ink2)
            if let payload = event.payload {
                Text(payload).font(.callout.monospaced()).foregroundStyle(Theme.ink)
                    .textSelection(.enabled)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.rice, in: Theme.tile())
                    .accessibilityLabel("Exact text sent: \(payload)")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 14)
    }
}

extension Route {
    /// The sheet sentence, naming the country list on the spelling route.
    func explanation(country: String?) -> String {
        guard self == .rules, let country else { return explanation }
        return "No AI was used. Dishes were matched by spelling against the allergen list and the \(country) dish list."
    }
}

/// The dish lists on this phone. A chosen list inverts, like a chosen allergen tile.
struct PacksView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("A dish list knows what common dishes in one country usually contain, and has the staff questions in the local language.")
                        .font(.callout).foregroundStyle(Theme.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                    VStack(spacing: 8) {
                        ForEach(model.packSummaries) { list in
                            let on = model.packID == list.id
                            Button { model.packID = list.id; dismiss() } label: {
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("\(list.country) list").font(.headline)
                                        Text("\(list.dishCount) dishes. On this phone, works offline.")
                                            .font(.footnote)
                                            .foregroundStyle(on ? Theme.paper.opacity(0.85) : Theme.ink2)
                                    }
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                                    Spacer(minLength: 0)
                                    if on { Text("In use").font(.footnote.weight(.semibold)) }
                                }
                                .foregroundStyle(on ? Theme.paper : Theme.ink)
                                .padding(.horizontal, 14).padding(.vertical, 10)
                                .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
                                .background(on ? Theme.ink : Theme.rice, in: Theme.tile())
                                .contentShape(Theme.tile())
                            }
                            .buttonStyle(PressStyle())
                            .accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                }
                .padding(.horizontal, Theme.margin).padding(.top, 8).padding(.bottom, 24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Theme.paper)
            .navigationTitle("Dish lists")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.paper, for: .navigationBar)
            .toolbarBackgroundVisibility(.visible, for: .navigationBar)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationBackground(Theme.paper)
    }
}
