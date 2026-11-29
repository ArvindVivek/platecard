import FirebaseAILogic
import FoundationModels
import Foundation

// MARK: Guided-generation types (Apple Foundation Models @Generable; Gemini honors the same schema)

@Generable
struct LineMatch {
    @Guide(description: "One of the candidate ids listed under this line, or 'unknown'")
    var dishId: String
    @Guide(description: "Short English name of the dish, three to five words")
    var englishName: String
}

@Generable
struct LineMatches {
    @Guide(description: "Exactly one item per menu line, in the same order as the lines")
    var items: [LineMatch]
}

@Generable
struct DishRecipe {
    @Guide(description: "Short English name of the dish")
    var englishName: String
    @Guide(description: "Typical ingredients, lowercase English words")
    var ingredients: [String]
    @Guide(description: "Hidden ingredients such as broths, batters, sauces, oils, and garnishes, lowercase English words")
    var hidden: [String]
}

/// Picks on-device (Apple `SystemLanguageModel`) or cloud (Gemini through Firebase AI Logic)
/// per the routing table in RoutingPolicy, runs the call, and logs where it ran.
/// The allergy profile is never part of any prompt.
@MainActor
final class HybridRouter {
    private let log: InferenceLog
    var settings: RemoteSettings
    var online: Bool = true

    init(log: InferenceLog, settings: RemoteSettings = .defaults) {
        self.log = log
        self.settings = settings
    }

    // MARK: Routing inputs

    var onDeviceAvailable: Bool {
        if case .available = SystemLanguageModel.default.availability { return true }
        return false
    }

    /// For the console only: why the on-device model is (not) usable right now.
    var onDeviceAvailabilityDescription: String { String(describing: SystemLanguageModel.default.availability) }

    var inputs: RoutingInputs {
        RoutingInputs(onDeviceAvailable: onDeviceAvailable, onDeviceEnabled: settings.onDeviceEnabled,
                      cloudConfigured: FirebaseBoot.isConfigured,
                      cloudExplainEnabled: settings.cloudExplainEnabled, online: online)
    }

    /// The route the next line-matching call will take: drives the badge before any call runs.
    var plannedMatchRoute: Route { RoutingPolicy.matchRoute(inputs) }

    // MARK: Sessions

    private func onDeviceSession(instructions: String) -> LanguageModelSession {
        LanguageModelSession(model: SystemLanguageModel.default, instructions: instructions)
    }

    /// Cloud session: Apple's LanguageModelSession driven by Firebase AI Logic's Gemini model.
    private func cloudSession(instructions: String) -> LanguageModelSession {
        let ai = FirebaseAI.firebaseAI(backend: .googleAI())
        return LanguageModelSession(model: ai.geminiLanguageModel(name: settings.cloudModelName),
                                    instructions: instructions)
    }

    /// Greedy sampling so the same menu gives the same matches on every run.
    private let options = GenerationOptions(samplingMode: .greedy)

    // MARK: Line matching

    /// Matches one chunk of lines. Returns nil on the rules-only route or on any model error,
    /// in which case the spelling verdicts already on screen stand.
    func matchChunk(_ items: [MatchPrompt.Item]) async -> (matches: [ModelLineMatch], route: Route)? {
        let route = plannedMatchRoute
        guard route != .rules, !items.isEmpty else { return nil }
        let prompt = MatchPrompt.prompt(items)
        let session = route == .onDevice ? onDeviceSession(instructions: MatchPrompt.instructions)
                                         : cloudSession(instructions: MatchPrompt.instructions)
        let start = Date()
        do {
            let response = try await session.respond(to: prompt, generating: LineMatches.self, options: options)
            let raw = response.content.items.map { ModelLineMatch(dishId: $0.dishId, englishName: $0.englishName) }
            record(task: "Match menu lines", route: route, start: start,
                   payload: route == .cloud ? prompt : nil)
            print("[Platecard] \(route) matched \(raw.count) of \(items.count) lines in \(Int(Date().timeIntervalSince(start) * 1000)) ms")
            for (item, m) in zip(items, MatchPrompt.align(raw, to: items)) {
                print("[Platecard]   \(item.line) -> \(m.dishId) / \(m.englishName)")
            }
            return (MatchPrompt.align(raw, to: items), route)
        } catch {
            print("[Platecard] \(route) match failed: \(error)")
            return nil
        }
    }

    // MARK: Explain an unknown dish (cloud only)

    struct Explanation: Equatable, Sendable {
        let englishName: String
        let ingredients: [String]
    }

    /// Sends only the dish name and the country. Throws when the route is unavailable.
    func explain(dishName: String, country: String) async throws -> Explanation {
        guard RoutingPolicy.explainRoute(inputs) == .cloud else {
            throw online ? PlatecardError.cloudNotConfigured : PlatecardError.offline
        }
        let payload = "Typical recipe for the dish named \"\(dishName)\" in \(country)."
        let session = cloudSession(instructions: """
        You describe typical restaurant recipes. List the usual ingredients and the hidden ones \
        (broths, batters, sauces, oils, garnishes) as lowercase English words.
        """)
        let start = Date()
        let r = try await session.respond(to: payload, generating: DishRecipe.self, options: options)
        record(task: "Explain this dish", route: .cloud, start: start, payload: payload)
        return Explanation(englishName: r.content.englishName, ingredients: r.content.ingredients + r.content.hidden)
    }

    private func record(task: String, route: Route, start: Date, payload: String?) {
        let model = route == .cloud ? settings.cloudModelName : "Apple on-device model"
        log.append(InferenceEvent(task: task, route: route, model: model,
                                  ms: Int(Date().timeIntervalSince(start) * 1000), payload: payload, at: Date()))
    }
}
