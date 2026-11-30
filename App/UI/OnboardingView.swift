import SwiftUI

/// First run and the "My allergies" sheet: the same tiles. Stored on this phone only.
struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    var isEditing = false
    var onDone: () -> Void = {}

    /// Two tiles to a row; one at accessibility text sizes so no name wraps or clips.
    private var perRow: Int { typeSize.isAccessibilitySize ? 1 : 2 }
    private var tileRows: [[AllergenID]] {
        let all = AllergenID.allCases
        return stride(from: 0, to: all.count, by: perRow).map { Array(all[$0..<min($0 + perRow, all.count)]) }
    }

    var body: some View {
        @Bindable var model = model
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if !isEditing {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Platecard").font(Theme.wordmark).foregroundStyle(Theme.ink)
                            .accessibilityAddTraits(.isHeader)
                        Text("Read any menu. Get the right questions for the staff.")
                            .font(.body).foregroundStyle(Theme.ink2)
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    if !isEditing {
                        Text("What are you allergic to?").font(.title2.bold()).foregroundStyle(Theme.ink)
                            .accessibilityAddTraits(.isHeader)
                    }
                    Label("Stays on this phone. Never sent anywhere.", systemImage: "lock.fill")
                        .font(.footnote).foregroundStyle(Theme.ink2)
                }
                VStack(spacing: 8) {
                    ForEach(tileRows, id: \.self) { row in
                        // Tiles in a row share the taller one's height.
                        HStack(spacing: 8) {
                            ForEach(row) { a in
                                AllergenTile(allergen: a, selected: model.profile.allergens.contains(a)) {
                                    if model.profile.allergens.contains(a) { model.profile.allergens.remove(a) }
                                    else { model.profile.allergens.insert(a) }
                                }
                            }
                            if row.count < perRow { Color.clear.frame(maxWidth: .infinity).frame(height: 1) }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Toggle(isOn: $model.profile.severe) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("I react to traces").font(.headline).foregroundStyle(Theme.ink)
                        Text("Adds a shared-fryer question to the card.")
                            .font(.footnote).foregroundStyle(Theme.ink2)
                    }
                }
                .tint(Theme.indigo)
                .padding(.horizontal, 16).padding(.vertical, 12)
                .background(Theme.rice, in: Theme.tile())
            }
            .padding(.horizontal, Theme.margin).padding(.top, isEditing ? 8 : 24).padding(.bottom, 24)
        }
        .background(Backdrop())
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 8) {
                if model.profile.allergens.isEmpty {
                    // On its own solid pill: the dock around it is glass.
                    Text("Pick at least one.").font(.footnote.weight(.semibold)).foregroundStyle(Theme.ink)
                        .padding(.horizontal, 12).padding(.vertical, 4)
                        .background(Theme.paper, in: Capsule())
                }
                Button(isEditing ? "Done" : "Continue") {
                    model.finishOnboarding()
                    onDone()
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(model.profile.allergens.isEmpty)
            }
            .bottomBar()
        }
    }
}

/// Type-led tile with no pictogram (SF Symbols has no shrimp, egg, or peanut). A chosen tile
/// inverts and shows the "no" sign, so the choice never depends on color.
private struct AllergenTile: View {
    let allergen: AllergenID
    let selected: Bool
    let toggle: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: toggle) {
            VStack(alignment: .leading, spacing: 2) {
                // The name keeps clear of the sign's corner, chosen or not, so nothing reflows on a tap.
                Text(allergen.tileName).font(.headline).padding(.trailing, 28)
                Text(allergen.tileExamples).font(.footnote)
                    .foregroundStyle(selected ? Theme.paper.opacity(0.85) : Theme.ink2)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(selected ? Theme.paper : Theme.ink)
            .padding(.horizontal, 14).padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 64, maxHeight: .infinity, alignment: .topLeading)
            .overlay(alignment: .topTrailing) {
                Image(systemName: "nosign").font(.headline.weight(.bold))
                    .foregroundStyle(Theme.paper)
                    .padding(.trailing, 12).padding(.top, 12)
                    .opacity(selected ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .background(selected ? Theme.ink : Theme.rice, in: Theme.tile())
            .contentShape(Theme.tile())
        }
        .buttonStyle(.plain)
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: selected)
        .sensoryFeedback(.selection, trigger: selected)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(allergen.tileName), \(allergen.tileExamples)")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

extension AllergenID {
    /// Tile name: one or two words. The examples go on their own line.
    var tileName: String {
        switch self {
        case .crustacean: "Shellfish"
        case .mollusc: "Mollusks"
        default: englishName
        }
    }

    /// Everyday foods that carry the allergen, so nobody has to know the category name.
    var tileExamples: String {
        switch self {
        case .gluten: "wheat, barley, rye"
        case .wheat: "bread, noodles, batter"
        case .crustacean: "shrimp, crab"
        case .mollusc: "squid, octopus, clams"
        case .egg: "mayonnaise, batter"
        case .fish: "broth, fish sauce"
        case .peanut: "peanut oil, satay"
        case .soy: "tofu, soy sauce, miso"
        case .milk: "cheese, butter, cream"
        case .treeNut: "almond, walnut, cashew"
        case .celery: "stock, soup bases"
        case .mustard: "sauces, dressings"
        case .sesame: "seeds, oil, paste"
        case .sulfite: "wine, vinegar"
        case .lupin: "lupin flour, beans"
        }
    }
}
