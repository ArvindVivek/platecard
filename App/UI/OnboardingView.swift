import SwiftUI

/// One screen: pick allergens, optional severe toggle. Stored on this phone only.
struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    var isEditing = false
    var onDone: () -> Void = {}

    private let columns = [GridItem(.adaptive(minimum: 104), spacing: 10)]

    var body: some View {
        @Bindable var model = model
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if !isEditing {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Platecard").font(.largeTitle.bold())
                        Text("Read a menu in any language and get the right questions to ask the staff.")
                            .font(.title3).foregroundStyle(.secondary)
                    }
                }
                Text("What are you allergic to?").font(.headline)
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(AllergenID.allCases) { a in
                        AllergenTile(allergen: a, selected: model.profile.allergens.contains(a)) {
                            if model.profile.allergens.contains(a) { model.profile.allergens.remove(a) }
                            else { model.profile.allergens.insert(a) }
                        }
                    }
                }
                Toggle(isOn: $model.profile.severe) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Severe (airborne or trace)").font(.body.weight(.semibold))
                        Text("Also asks about shared oil and cross-contact for every dish.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .padding(14)
                .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14))
                Label("Your allergies stay on this phone. They are never sent anywhere.", systemImage: "lock.fill")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .padding(20)
        }
        .safeAreaInset(edge: .bottom) {
            Button {
                model.finishOnboarding()
                onDone()
            } label: {
                Text(isEditing ? "Done" : "Continue").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .disabled(model.profile.allergens.isEmpty)
            .padding(.horizontal, 20).padding(.bottom, 8)
            .background(.bar)
        }
    }
}

private struct AllergenTile: View {
    let allergen: AllergenID
    let selected: Bool
    let toggle: () -> Void
    var body: some View {
        Button(action: toggle) {
            VStack(spacing: 6) {
                if let symbol = allergen.symbol {
                    Image(systemName: symbol).font(.title2).frame(height: 28)
                }
                Text(allergen.englishName)
                    .font(allergen.symbol == nil ? .body.weight(.semibold) : .footnote.weight(.semibold))
                    .multilineTextAlignment(.center)
                    // Four lines so "Mollusks (squid, octopus, clams)" shows its examples in full.
                    .lineLimit(4)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity, minHeight: 84)
            .padding(.horizontal, 6).padding(.vertical, 16)  // vertical room keeps the corner check off the text
            .background(selected ? Theme.brand.opacity(0.18) : Color(.secondarySystemBackground),
                        in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(selected ? Theme.brand : .clear, lineWidth: 2))
            // A check, not color alone, marks a selected tile.
            .overlay(alignment: .topTrailing) {
                if selected { Image(systemName: "checkmark.circle.fill").font(.subheadline).padding(6) }
            }
            .foregroundStyle(selected ? Theme.brand : .primary)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
