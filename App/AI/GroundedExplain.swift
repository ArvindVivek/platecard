import FirebaseAILogic
import Foundation

/// The cloud-only "Explain this dish" call: Gemini through Firebase AI Logic's `GenerativeModel`
/// with Grounding with Google Search, a JSON schema for the recipe, and the lowest thinking level
/// the model accepts. Only the dish name and the country are sent; never the profile.
@MainActor
final class GroundedExplain {
    struct Recipe: Decodable, Equatable, Sendable {
        let englishName: String
        let ingredients: [String]
        let hidden: [String]
    }

    struct Result: Equatable, Sendable {
        let recipe: Recipe
        let sources: [GroundingSource]
        /// Google's Search Suggestions chip (HTML + CSS). The grounding terms ask apps to show it
        /// next to a grounded answer, so the UI renders it as given.
        let searchSuggestionsHTML: String?
        let searchQueries: [String]
        let grounded: Bool
        let thinking: String
    }

    static let instructions = """
    You describe typical restaurant recipes. Search the web for the dish, then answer with JSON only: \
    {"englishName": short English name, "ingredients": usual ingredients, "hidden": hidden ingredients \
    such as broths, batters, sauces, oils and garnishes}. Use lowercase English words.
    """

    static func prompt(dishName: String, country: String) -> String {
        "Typical recipe for the dish named \"\(dishName)\" in \(country)."
    }

    static let schema = Schema.object(properties: [
        "englishName": .string(description: "Short English name of the dish"),
        "ingredients": .array(items: .string(), description: "Typical ingredients, lowercase English words"),
        "hidden": .array(items: .string(),
                         description: "Hidden ingredients such as broths, batters, sauces, oils, garnishes"),
    ])

    /// Thinking levels to try, lowest first. Models differ: gemini-4-hydrogen rejects `minimal`
    /// with a 400 and accepts `low` (probed 2026-11-29). The level that worked is remembered per model.
    private static let ladder: [(name: String, level: ThinkingConfig.ThinkingLevel?)] = [
        ("minimal", .minimal), ("low", .low), ("default", nil),
    ]
    private var acceptedRung: [String: Int] = [:]

    /// Runs the call. If grounding itself is refused (for example its free-tier quota is spent),
    /// retries once without the search tool so the traveler still gets a typical recipe, with no sources.
    func run(dishName: String, country: String, modelName: String) async throws -> Result {
        do {
            return try await call(dishName: dishName, country: country, modelName: modelName, grounded: true)
        } catch where Self.isQuotaError(error) {
            print("[Platecard] grounded explain refused (\(error)); retrying without Google Search")
            return try await call(dishName: dishName, country: country, modelName: modelName, grounded: false)
        }
    }

    private func call(dishName: String, country: String, modelName: String, grounded: Bool) async throws -> Result {
        var rung = acceptedRung[modelName] ?? 0
        while true {
            let step = Self.ladder[rung]
            let model = HybridRouter.firebaseAI.generativeModel(
                modelName: modelName,
                generationConfig: GenerationConfig(temperature: 0, responseMIMEType: "application/json",
                                                   responseSchema: Self.schema,
                                                   thinkingConfig: step.level.map { ThinkingConfig(thinkingLevel: $0) }),
                tools: grounded ? [.googleSearch()] : nil,
                systemInstruction: ModelContent(role: "system", parts: Self.instructions),
                // gemini-4-hydrogen answered in 6 s on one run and timed out at 90 s on the next
                // (REST probe: 175 s), so 180 s bounds a stuck request without cutting a slow one.
                requestOptions: RequestOptions(timeout: 180))
            do {
                let response = try await model.generateContent(Self.prompt(dishName: dishName, country: country))
                acceptedRung[modelName] = rung
                guard let recipe = Self.parse(response.text ?? "") else { throw PlatecardError.badModelOutput }
                let meta = response.candidates.first?.groundingMetadata
                return Result(recipe: recipe, sources: Self.sources(from: meta),
                              searchSuggestionsHTML: meta?.searchEntryPoint?.renderedContent,
                              searchQueries: meta?.webSearchQueries ?? [], grounded: grounded, thinking: step.name)
            } catch where Self.isThinkingLevelError(error) && rung + 1 < Self.ladder.count {
                print("[Platecard] \(modelName) refused thinking level \(step.name); trying the next one")
                rung += 1
            }
        }
    }

    // MARK: Pure helpers (unit-tested)

    /// Decodes the recipe JSON, tolerating a fenced block or text around it.
    nonisolated static func parse(_ text: String) -> Recipe? {
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end else { return nil }
        return try? JSONDecoder().decode(Recipe.self, from: Data(text[start...end].utf8))
    }

    /// Web sources from grounding, in order, without duplicates.
    nonisolated static func sources(from meta: GroundingMetadata?) -> [GroundingSource] {
        var seen = Set<String>()
        return (meta?.groundingChunks ?? []).compactMap { chunk -> GroundingSource? in
            guard let uri = chunk.web?.uri, !uri.isEmpty, seen.insert(uri).inserted else { return nil }
            let title = chunk.web?.title ?? chunk.web?.domain ?? uri
            return GroundingSource(title: title, url: uri)
        }
    }

    nonisolated static func isThinkingLevelError(_ error: Error) -> Bool {
        let s = String(describing: error).lowercased()
        return s.contains("thinking level") || s.contains("thinking_level") || s.contains("thinkinglevel")
    }

    nonisolated static func isQuotaError(_ error: Error) -> Bool {
        let s = String(describing: error)
        return s.contains("RESOURCE_EXHAUSTED") || s.contains("429")
    }
}
