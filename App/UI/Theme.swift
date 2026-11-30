import SwiftUI

/// Design tokens from docs/design-v2.md: one indigo ink, road-sign shapes for the verdicts.
/// Colors live in the asset catalog (light, dark, and Increase Contrast values).
/// There is no green anywhere: on food, green reads as "fine to eat".
enum Theme {
    static let paper = Color("Paper")
    static let rice = Color("Rice")
    static let ink = Color("Ink")
    static let ink2 = Color("Ink2")
    static let indigo = Color("Indigo")
    static let edge = Color("Edge")
    static let line = Color("Line")
    static let stop = Color("Stop")
    static let stopTint = Color("StopTint")
    static let stopInk = Color("StopInk")
    static let ask = Color("Ask")
    static let askTint = Color("AskTint")
    static let askInk = Color("AskInk")

    /// The mark and keyline on the amber ASK sign: the light `ink` value in both appearances,
    /// as a yellow road sign keeps its black border at night (9.2:1 on the amber).
    static let signInk = Color(red: 0x14 / 255, green: 0x1A / 255, blue: 0x3C / 255)

    /// Spacing scale: 4, 8, 12, 16, 24, 32, 48.
    static let margin: CGFloat = 20
    /// One radius per role: tiles and buttons.
    static let radius: CGFloat = 14
    /// The staff card.
    static let cardRadius: CGFloat = 22

    /// Sign lettering: the wordmark and the words AVOID and ASK, nothing else.
    static let wordmark = Font.largeTitle.weight(.heavy).width(.expanded)
    static let signWord = Font.subheadline.weight(.heavy).width(.expanded)

    static func tile() -> RoundedRectangle { RoundedRectangle(cornerRadius: radius, style: .continuous) }
}

// MARK: Verdicts

extension Verdict {
    /// Never "safe". The none-listed copy comes from Remote Config through the caller.
    func title(noneCopy: String) -> String {
        switch self { case .avoid: "AVOID"; case .ask: "ASK"; case .noneListed: noneCopy }
    }
    var symbol: String {
        switch self { case .avoid: "xmark.octagon.fill"; case .ask: "questionmark.bubble.fill"; case .noneListed: "circle.dashed" }
    }
    /// What VoiceOver says before the reason.
    var spoken: String {
        switch self { case .avoid: "Avoid."; case .ask: "Ask the staff."; case .noneListed: "No listed allergens. Still ask." }
    }
    /// Label in the tally filters.
    var tallyName: String {
        switch self { case .avoid: "Avoid"; case .ask: "Ask"; case .noneListed: "None listed" }
    }
    /// Fixed reading order everywhere: Avoid, Ask, None listed.
    static let signOrder: [Verdict] = [.avoid, .ask, .noneListed]
}

/// The three verdict signs differ by silhouette and fill as well as color: a solid octagon with
/// an X, a solid speech bubble with a dark keyline and question mark, and a hollow dashed circle.
struct VerdictSign: View {
    let verdict: Verdict
    var size: CGFloat = 40

    var body: some View {
        Group {
            switch verdict {
            case .avoid:
                Image(systemName: "xmark.octagon.fill").resizable().scaledToFit()
                    .symbolRenderingMode(.palette).foregroundStyle(.white, Theme.stop)
            case .ask:
                ZStack {
                    Image(systemName: "questionmark.bubble.fill").resizable().scaledToFit()
                        .symbolRenderingMode(.palette).foregroundStyle(Theme.signInk, Theme.ask)
                    // The keyline: amber alone is 1.8:1 on white, so the bubble always has a dark outline.
                    Image(systemName: "questionmark.bubble").resizable().scaledToFit()
                        .foregroundStyle(Theme.signInk)
                }
            case .noneListed:
                Image(systemName: "circle.dashed").resizable().scaledToFit()
                    .fontWeight(.semibold).foregroundStyle(Theme.ink2)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: Routes

extension Route {
    var badgeTitle: String {
        switch self { case .onDevice: "On this phone"; case .cloud: "Google cloud"; case .rules: "Spelling match only" }
    }
    var symbol: String {
        switch self { case .onDevice: "iphone"; case .cloud: "cloud"; case .rules: "textformat.abc" }
    }
    /// First line of the "What was sent" sheet.
    var explanation: String {
        switch self {
        case .onDevice: "Apple's built-in model matched the dish names. Nothing left your phone."
        case .cloud: "Only the dish names were sent to Gemini. Never your allergies."
        case .rules: "No AI was used. Dishes were matched by spelling against the allergen list and the dish list."
        }
    }
}

/// Where the dish names are matched. The only capsule in the app; tapping it opens "What was sent".
struct RouteBadge: View {
    let route: Route
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: route.symbol)
                    .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                Text(route.badgeTitle)
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(Theme.rice, in: Capsule())
            .overlay(Capsule().strokeBorder(Theme.edge, lineWidth: 1))
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: route)
        .accessibilityLabel("Dish names are matched: \(route.badgeTitle)")
        .accessibilityHint("Shows what was sent")
    }
}

// MARK: Buttons

/// Press feedback in 120 ms. Opacity only, so it is the same with Reduce Motion on.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.7 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// The one filled button on a screen: indigo, full width.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .multilineTextAlignment(.center)
            .foregroundStyle(isEnabled ? Theme.paper : Theme.ink2)
            .padding(.horizontal, 16).padding(.vertical, 14)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(isEnabled ? Theme.indigo : Theme.line, in: Theme.tile())
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .contentShape(Rectangle())
    }
}

/// Every other button: outlined, same size.
struct SecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .multilineTextAlignment(.center)
            .foregroundStyle(isEnabled ? Theme.ink : Theme.ink2)
            .padding(.horizontal, 16).padding(.vertical, 14)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(Theme.paper, in: Theme.tile())
            .overlay(Theme.tile().strokeBorder(isEnabled ? Theme.edge : Theme.line, lineWidth: 1))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .contentShape(Rectangle())
    }
}

// MARK: Shared pieces

/// A hairline between list rows. Decorative only.
struct Hairline: View {
    var body: some View { Rectangle().fill(Theme.line).frame(height: 1).accessibilityHidden(true) }
}

/// A calm full-width note on `rice`: offline, privacy, and similar states that are not errors.
struct NoteRow: View {
    let symbol: String
    let text: String
    var fill: Color = Theme.rice
    var textColor: Color = Theme.ink

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).accessibilityHidden(true)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(textColor)
        .padding(.horizontal, 14).padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(fill, in: Theme.tile())
        .accessibilityElement(children: .combine)
    }
}

/// The dashed outline means "not confirmed", the same as the dashed circle sign.
struct SuggestedTag: View {
    var body: some View {
        Text("AI-suggested name")
            .font(.caption.weight(.semibold))
            .foregroundStyle(Theme.ink2)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(Theme.ink2, style: StrokeStyle(lineWidth: 1, dash: [3, 2])))
            .accessibilityLabel("AI-suggested name, not confirmed")
    }
}

extension View {
    /// The pinned bar under a screen's one primary button: opaque `paper` from edge to edge with
    /// a hairline on top, never a shadow or glass.
    func bottomBar() -> some View {
        padding(.horizontal, Theme.margin).padding(.top, 12).padding(.bottom, 8)
            .frame(maxWidth: .infinity)
            .background {
                Theme.paper.overlay(alignment: .top) { Hairline() }.ignoresSafeArea(edges: [.horizontal, .bottom])
            }
    }

    /// Marks menu or card text with its language, so Japanese renders with Japanese glyph shapes.
    func menuLanguage(_ lang: String) -> some View {
        typesettingLanguage(Locale.Language(identifier: lang))
    }
}

/// The language a menu line is written in: its script decides. Only two lists ship, so a line
/// that is not Japanese script is treated as Spanish for typesetting and VoiceOver.
func languageCode(of line: String) -> String { Normalizer.isCJK(line) ? "ja" : "es" }

/// Text tagged with its language so VoiceOver reads it in the right voice.
func spoken(_ text: String, lang: String) -> AttributedString {
    var s = AttributedString(text)
    s.languageIdentifier = lang
    return s
}
