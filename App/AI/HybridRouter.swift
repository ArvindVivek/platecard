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
    private func cloudSession(instructions: String, model: String) -> LanguageModelSession {
        LanguageModelSession(model: Self.firebaseAI.geminiLanguageModel(name: model), instructions: instructions)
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
        let start = Date()
        do {
            var model = settings.cloudModelName
            let response: LanguageModelSession.Response<LineMatches>
            if route == .onDevice {
                response = try await onDeviceSession(instructions: MatchPrompt.instructions)
                    .respond(to: prompt, generating: LineMatches.self, options: options)
            } else {
                do {
                    response = try await cloudSession(instructions: MatchPrompt.instructions, model: model)
                        .respond(to: prompt, generating: LineMatches.self, options: options)
                } catch where GroundedExplain.isRetryableModelError(error)
                    && settings.cloudModelFallback != model && !settings.cloudModelFallback.isEmpty {
                    // 429 (daily free quota spent) or 5xx: one retry on the fallback model.
                    print("[Platecard] match on \(model) refused (\(error)); retrying on \(settings.cloudModelFallback)")
                    model = settings.cloudModelFallback
                    response = try await cloudSession(instructions: MatchPrompt.instructions, model: model)
                        .respond(to: prompt, generating: LineMatches.self, options: options)
                }
            }
            let raw = response.content.items.map { ModelLineMatch(dishId: $0.dishId, englishName: $0.englishName) }
            record(task: "Match menu lines", route: route, start: start,
                   payload: route == .cloud ? prompt : nil, model: model)
            print("[Platecard] \(route) matched \(raw.count) of \(items.count) lines in \(Int(Date().timeIntervalSince(start) * 1000)) ms"
                  + (route == .cloud ? " on \(model)" : ""))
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
        /// Nil for a dictionary hit alone: the shared document stores ingredients, not a name.
        let englishName: String?
        /// Typical plus hidden ingredients: the words `VerdictEngine.mergeRecipe` scans.
        let ingredients: [String]
        let hidden: [String]
        /// Wikipedia pages the model read (title + link), already allowlisted.
        let sources: [GroundingSource]
        /// True when some of these words came from the shared dictionary doc of another account
        /// (not this device's own earlier save), and not from a fresh cloud answer. Label it
        /// "Saved by another traveler".
        let isCommunityNote: Bool

        /// Old name, kept so the UI keeps compiling while it moves to `isCommunityNote`.
        var savedByTraveler: Bool { isCommunityNote }

        /// A dictionary hit shown on its own (before the fresh answer, or offline). Labeled unless
        /// this device wrote the doc itself.
        init(hit e: DishDictionary.Entry) {
            self.init(englishName: nil, ingredients: e.ingredients + e.hidden, hidden: e.hidden,
                      sources: e.sources, isCommunityNote: !e.isOwn)
        }

        init(englishName: String?, ingredients: [String], hidden: [String], sources: [GroundingSource], isCommunityNote: Bool) {
            self.englishName = englishName
            self.ingredients = ingredients
            self.hidden = hidden
            self.sources = sources.filter { DishDictionary.isAllowedSource($0.url) }
            self.isCommunityNote = isCommunityNote
        }

        /// A hit is advisory: it can only add words to a fresh answer, never remove one, so the
        /// union of cautions wins and a poisoned doc (say, an empty `hidden`) changes nothing.
        /// The label needs both: the hit added a word, and the hit is another account's doc.
        /// This device's own doc still adds its words (wording varies run to run), unlabeled.
        static func merge(fresh: Explanation, hit: Explanation?) -> Explanation {
            guard let hit else { return fresh }
            func union(_ a: [String], _ b: [String]) -> [String] {
                var seen = Set<String>()
                return (a + b).filter { seen.insert($0).inserted }
            }
            let ingredients = union(fresh.ingredients, hit.ingredients)
            var seen = Set<String>()
            return Explanation(englishName: fresh.englishName, ingredients: ingredients,
                               hidden: union(fresh.hidden, hit.hidden),
                               sources: (fresh.sources + hit.sources).filter { seen.insert($0.url).inserted },
                               isCommunityNote: hit.isCommunityNote && ingredients.count > fresh.ingredients.count)
        }
    }

    private let grounded = GroundedExplain()
    /// The shared dish dictionary; nil turns it off (unit tests never touch Firestore).
    var dictionary: (any DishDictionaryService)? = ProcessInfo.processInfo.environment["PLATECARD_UNDER_TEST"] == "1"
        ? nil : DishDictionaryStore.shared

    /// The shared dictionary's note for this dish, labeled as a community note, or nil. Fast:
    /// show it at once while `explain` runs the fresh cloud call.
    func communityNote(dishName: String, lang: String?) async -> Explanation? {
        guard let lang, let dictionary, let hit = await dictionary.lookup(name: dishName, lang: lang) else { return nil }
        return Explanation(hit: hit)
    }

    /// Sends only the dish name and the country. `lang` is the pack id (`ja`, `es`).
    /// A dictionary hit is advisory and never suppresses the cloud: when the cloud route is open,
    /// a fresh Explain always runs and the hit is merged in upgrade-only (`Explanation.merge`).
    /// Offline, or when the cloud call fails, the hit is returned alone and labeled. A fresh
    /// answer is saved for the next traveler only when there was no hit (`saveIfNew`).
    /// Calling this again is the "Check again" action.
    /// Throws when neither the cloud nor the dictionary can answer.
    func explain(dishName: String, country: String, lang: String? = nil) async throws -> Explanation {
        let hit = await communityNote(dishName: dishName, lang: lang)
        guard RoutingPolicy.explainRoute(inputs) == .cloud else {
            if let hit { return hit }
            throw online ? PlatecardError.cloudNotConfigured : PlatecardError.offline
        }
        let start = Date()
        let r: GroundedExplain.Result
        do {
            r = try await grounded.run(dishName: dishName, country: country, lang: lang, modelName: settings.cloudModelName,
                                       fallbackModel: settings.cloudModelFallback, tool: settings.explainTool)
        } catch {
            guard let hit else { throw error }
            print("[Platecard] explain failed, showing the saved note alone: \(error)")
            return hit
        }
        let urls = r.tool == .urlContext ? GroundedExplain.wikipediaURLs(dishName: dishName, lang: lang) : []
        let task = switch r.tool {
        case .urlContext: "Explain this dish (reads Wikipedia)"
        case .googleSearch: "Explain this dish (Google Search)"
        case nil: "Explain this dish"
        }
        record(task: task, route: .cloud, start: start,
               payload: GroundedExplain.prompt(dishName: dishName, country: country, urls: urls), model: r.model)
        logExplain(dishName: dishName, model: r.model, ms: Int(Date().timeIntervalSince(start) * 1000), r)
        Task { await saveIfNew(r, dishName: dishName, lang: lang, hit: hit) }
        let fresh = Explanation(englishName: r.recipe.englishName, ingredients: r.recipe.ingredients + r.recipe.hidden,
                                hidden: r.recipe.hidden, sources: r.sources, isCommunityNote: false)
        return Explanation.merge(fresh: fresh, hit: hit)
    }

    /// Saves a fresh answer for the next traveler, only on a miss. A hit means the doc exists,
    /// and the rules make it create-only (`allow update: if false`), so a write would only be
    /// refused: the first doc stands, and the fresh answer is merged with it on screen instead.
    func saveIfNew(_ r: GroundedExplain.Result, dishName: String, lang: String?, hit: Explanation?) async {
        guard hit == nil, let lang, let dictionary else { return }
        await dictionary.save(DishDictionary.Entry(name: dishName, lang: lang, ingredients: r.recipe.ingredients,
                                                   hidden: r.recipe.hidden, sources: r.sources, model: r.model))
    }

    /// One JSON console line per cloud Explain, so a run can be saved as a fixture.
    private func logExplain(dishName: String, model: String, ms: Int, _ r: GroundedExplain.Result) {
        let o: [String: Any] = [
            "dish": dishName, "model": model, "ms": ms, "tool": r.tool?.rawValue ?? "none", "thinking": r.thinking,
            "englishName": r.recipe.englishName, "ingredients": r.recipe.ingredients, "hidden": r.recipe.hidden,
            "sources": r.sources.map { ["title": $0.title, "url": $0.url] }, "searchQueries": r.searchQueries,
        ]
        if let d = try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys, .withoutEscapingSlashes]),
           let s = String(data: d, encoding: .utf8) {
            print("[Platecard] explain result \(s)")
        }
    }

    private func record(task: String, route: Route, start: Date, payload: String?, model cloudModel: String? = nil) {
        let model = route == .cloud ? cloudModel ?? settings.cloudModelName : "Apple on-device model"
        log.append(InferenceEvent(task: task, route: route, model: model,
                                  ms: Int(Date().timeIntervalSince(start) * 1000), payload: payload, at: Date()))
    }
}
