import SwiftUI

/// Every model call, with the exact text that left the phone (cloud) or "stayed on this phone".
struct SentSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Label("Your allergy profile: never sent.", systemImage: "lock.fill").font(.headline)
                    Label("Menu photos: read on this phone, never sent.", systemImage: "photo")
                }
                Section(model.log.events.isEmpty ? "No AI calls yet" : "AI calls, newest first") {
                    ForEach(model.log.events.reversed()) { e in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Label(e.route.badgeTitle, systemImage: e.route.symbol).font(.caption.weight(.heavy))
                                Spacer()
                                Text(e.at, style: .time).font(.caption).foregroundStyle(.secondary)
                            }
                            Text("\(e.task) · \(e.model) · \(e.ms) ms").font(.subheadline)
                            if let p = e.payload {
                                Text("Sent: \(p)").font(.caption.monospaced()).textSelection(.enabled)
                            } else {
                                Text("Stayed on this phone").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("What was sent")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

struct PacksView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(model.packSummaries) { s in
                        Button { model.packID = s.id; dismiss() } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(s.country).font(.headline)
                                    Text("\(s.dishCount) dishes · version \(s.version) · \(s.sizeKB) KB")
                                        .font(.footnote).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Label("Downloaded", systemImage: "arrow.down.circle.fill").font(.caption).foregroundStyle(.secondary)
                                if model.packID == s.id { Image(systemName: "checkmark").foregroundStyle(Theme.brand) }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                } footer: {
                    Text("A pack is a dish list plus staff questions in the local language. Packs work offline.")
                }
            }
            .navigationTitle("Destination")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
