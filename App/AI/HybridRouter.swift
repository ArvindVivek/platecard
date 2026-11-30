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

    /// Limited-use App Check tokens: each cloud call carries a short-lived, single-use token,
    /// ready for replay protection (doc 12, recommendation #8).
    static var firebaseAI: FirebaseAI {
        FirebaseAI.firebaseAI(backend: .googleAI(), useLimitedUseAppCheckTokens: true)
    }

    /// Cloud session: Apple's LanguageModelSession driven by Firebase AI Logic's Gemini model.
    /// `GeminiLanguageModel` takes only a model name (no tools or thinking settings), which is fine
    /// for line matching; the grounded Explain below uses `GenerativeModel` instead.
    private func cloudSession(instructions: String) -> LanguageModelSession {
        LanguageModelSession(model: Self.firebaseAI.geminiLanguageModel(name: settings.cloudModelName),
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
        /// Nil for a dictionary hit: the shared document stores ingredients, not a name.
        let englishName: String?
        /// Typical plus hidden ingredients: the words `VerdictEngine.mergeRecipe` scans.
        let ingredients: [String]
        let hidden: [String]
        /// Google Search grounding sources (title + link) to show under the recipe.
        let sources: [GroundingSource]
        /// Google's Search Suggestions HTML for a fresh grounded answer (nil for a dictionary hit
        /// or an ungrounded fallback). Render it as given, next to the sources.
        let searchSuggestionsHTML: String?
        /// True when the recipe came from the shared dictionary ("Saved by another traveler")
        /// and no cloud call ran.
        let savedByTraveler: Bool
    }

    private let grounded = GroundedExplain()
    /// The shared dish dictionary; nil turns it off (unit tests never touch Firestore).
    var dictionary: DishDictionaryStore? = ProcessInfo.processInfo.environment["PLATECARD_UNDER_TEST"] == "1"
        ? nil : .shared

    /// Sends only the dish name and the country. `lang` is the pack id (`ja`, `es`); with it, the
    /// shared dictionary is read first and a hit skips the cloud, and a fresh cloud answer is saved
    /// for the next traveler. Throws when neither the dictionary nor the cloud route can answer.
    func explain(dishName: String, country: String, lang: String? = nil) async throws -> Explanation {
        if let lang, let dictionary, let hit = await dictionary.lookup(name: dishName, lang: lang) {
            return Explanation(englishName: nil, ingredients: hit.ingredients + hit.hidden, hidden: hit.hidden,
                               sources: hit.sources, searchSuggestionsHTML: nil, savedByTraveler: true)
        }
        guard RoutingPolicy.explainRoute(inputs) == .cloud else {
            throw online ? PlatecardError.cloudNotConfigured : PlatecardError.offline
        }
        let payload = GroundedExplain.prompt(dishName: dishName, country: country)
        let model = settings.cloudModelName
        let start = Date()
        let r = try await grounded.run(dishName: dishName, country: country, modelName: model)
        record(task: r.grounded ? "Explain this dish (Google Search)" : "Explain this dish", route: .cloud,
               start: start, payload: payload)
        logExplain(dishName: dishName, model: model, ms: Int(Date().timeIntervalSince(start) * 1000), r)
        if let lang, let dictionary {
            let entry = DishDictionary.Entry(name: dishName, lang: lang, ingredients: r.recipe.ingredients,
                                             hidden: r.recipe.hidden, sources: r.sources, model: model)
            Task { await dictionary.save(entry) }
        }
        return Explanation(englishName: r.recipe.englishName, ingredients: r.recipe.ingredients + r.recipe.hidden,
                           hidden: r.recipe.hidden, sources: r.sources,
                           searchSuggestionsHTML: r.searchSuggestionsHTML, savedByTraveler: false)
    }

    /// One JSON console line per cloud Explain, so a run can be saved as a fixture.
    private func logExplain(dishName: String, model: String, ms: Int, _ r: GroundedExplain.Result) {
        let o: [String: Any] = [
            "dish": dishName, "model": model, "ms": ms, "grounded": r.grounded, "thinking": r.thinking,
            "englishName": r.recipe.englishName, "ingredients": r.recipe.ingredients, "hidden": r.recipe.hidden,
            "sources": r.sources.map { ["title": $0.title, "url": $0.url] }, "searchQueries": r.searchQueries,
            "hasSearchSuggestions": r.searchSuggestionsHTML != nil,
        ]
        if let d = try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys, .withoutEscapingSlashes]),
           let s = String(data: d, encoding: .utf8) {
            print("[Platecard] explain result \(s)")
        }
    }

    private func record(task: String, route: Route, start: Date, payload: String?) {
        let model = route == .cloud ? settings.cloudModelName : "Apple on-device model"
        log.append(InferenceEvent(task: task, route: route, model: model,
                                  ms: Int(Date().timeIntervalSince(start) * 1000), payload: payload, at: Date()))
    }
}
