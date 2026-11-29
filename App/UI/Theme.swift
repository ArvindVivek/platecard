import SwiftUI

enum Theme {
    static let avoid = Color(red: 0.80, green: 0.15, blue: 0.15)
    static let ask = Color(red: 0.93, green: 0.62, blue: 0.10)
    static let none = Color(.systemGray)
    static let brand = Color.accentColor

    static func color(_ v: Verdict) -> Color {
        switch v { case .avoid: avoid; case .ask: ask; case .noneListed: none }
    }
    /// Text on the verdict fill. Amber needs dark text to stay readable.
    static func onColor(_ v: Verdict) -> Color { v == .ask ? Color(red: 0.16, green: 0.11, blue: 0.02) : .white }
}

extension Verdict {
    /// Never "safe". The none-listed copy comes from Remote Config through the caller.
    func title(noneCopy: String) -> String {
        switch self { case .avoid: "AVOID"; case .ask: "ASK"; case .noneListed: noneCopy }
    }
    var symbol: String {
        switch self { case .avoid: "xmark.octagon.fill"; case .ask: "questionmark.bubble.fill"; case .noneListed: "text.bubble" }
    }
}

struct VerdictChip: View {
    let verdict: Verdict
    let noneCopy: String
    var body: some View {
        Label(verdict.title(noneCopy: noneCopy), systemImage: verdict.symbol)
            .font(.caption.weight(.bold))
            .lineLimit(2)
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(Theme.color(verdict), in: Capsule())
            .foregroundStyle(Theme.onColor(verdict))
            .accessibilityLabel("Verdict: \(verdict.title(noneCopy: noneCopy))")
    }
}

extension Route {
    var badgeTitle: String {
        switch self { case .onDevice: "ON DEVICE"; case .cloud: "CLOUD"; case .rules: "RULES ONLY" }
    }
    var symbol: String {
        switch self { case .onDevice: "iphone"; case .cloud: "cloud"; case .rules: "list.bullet.rectangle" }
    }
    var explanation: String {
        switch self {
        case .onDevice: "Menu lines are matched by the AI model on this phone. Nothing leaves it."
        case .cloud: "This phone has no on-device AI, so dish names (never your allergies) go to the cloud model."
        case .rules: "No AI available. Dishes are matched by spelling only. Verdicts still work."
        }
    }
}

struct RouteBadge: View {
    let route: Route
    let online: Bool
    var body: some View {
        HStack(spacing: 8) {
            Label(route.badgeTitle, systemImage: route.symbol)
                .font(.caption.weight(.heavy))
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(Theme.brand.opacity(0.15), in: Capsule())
                .foregroundStyle(Theme.brand)
            Label(online ? "Online" : "Offline", systemImage: online ? "wifi" : "wifi.slash")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
