import FirebaseAILogic
import Foundation

/// The cloud-only "Explain this dish" call: Gemini through Firebase AI Logic's `GenerativeModel`
/// with a JSON schema for the recipe, the lowest thinking level the model accepts, and one tool
/// picked by Remote Config `explain_tool`:
/// - `url_context` (default): the model reads Wikipedia search pages built from the dish name.
///   Grounding with Google Search has no free-tier quota (429 on every model, 2026-11-29), and
///   URL context does (probed: 200, both pages retrieved).
/// - `google_search`: kept for a paid tier. Its sources are Google redirect links, which the
///   Wikipedia-only source allowlist drops, so turning it on also means widening that allowlist.
/// Only the dish name and the country are sent; never the profile.
@MainActor
final class GroundedExplain {
    struct Recipe: Decodable, Equatable, Sendable {
        let englishName: String
        let ingredients: [String]
        let hidden: [String]
    }

    struct Result: Equatable, Sendable {
        let recipe: Recipe
        /// Allowlisted pages the model actually read (empty when none was retrieved).
        let sources: [GroundingSource]
        let searchQueries: [String]
        /// The tool the answer used, or nil after a quota refusal forced a plain call.
        let tool: ExplainTool?
        /// The model that answered: the main one, or the fallback after a 429 or 5xx.
        let model: String
        let thinking: String
    }

    static let instructions = """
    You describe typical restaurant recipes. Read the pages you are given when they help, then answer \
    with JSON only: {"englishName": short English name, "ingredients": usual ingredients, "hidden": \
    hidden ingredients such as broths, batters, sauces, oils and garnishes}. Use lowercase English words.
    """

    static func prompt(dishName: String, country: String, urls: [URL] = []) -> String {
        let base = "Typical recipe for the dish named \"\(dishName)\" in \(country)."
        return urls.isEmpty ? base : base + " Pages: " + urls.map(\.absoluteString).joined(separator: " ")
    }

    /// Wikipedia search pages for the dish, English first, then the pack language. Wikipedia
    /// redirects a search to the article when one matches, so the read page is usually the dish itself.
    nonisolated static func wikipediaURLs(dishName: String, lang: String?) -> [URL] {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=#")
        guard let q = dishName.trimmingCharacters(in: .whitespacesAndNewlines)
            .addingPercentEncoding(withAllowedCharacters: allowed), !q.isEmpty else { return [] }
        let langs = ["en"] + [lang].compactMap { $0 }.filter { DishDictionary.languages.contains($0) }
        return langs.compactMap { URL(string: "https://\($0).wikipedia.org/wiki/Special:Search?search=\(q)") }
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

    /// Runs the call on `modelName`; on a 429 or 5xx, retries once on `fallbackModel`. If
    /// `google_search` is still refused (it has no free-tier quota), retries once without a tool so
    /// the traveler still gets a typical recipe, with no sources. `Result.model` names who answered.
    func run(dishName: String, country: String, lang: String?, modelName: String, fallbackModel: String?,
             tool: ExplainTool) async throws -> Result {
        do {
            return try await call(dishName: dishName, country: country, lang: lang, modelName: modelName, tool: tool)
        } catch where Self.isRetryableModelError(error) {
            guard let fallbackModel, fallbackModel != modelName else { throw error }
            print("[Platecard] explain on \(modelName) refused (\(error)); retrying on \(fallbackModel)")
            do {
                return try await call(dishName: dishName, country: country, lang: lang, modelName: fallbackModel,
                                      tool: tool)
            } catch where tool == .googleSearch && Self.isQuotaError(error) {
                print("[Platecard] google_search refused on \(fallbackModel); retrying without a tool")
                return try await call(dishName: dishName, country: country, lang: lang, modelName: fallbackModel,
                                      tool: nil)
            }
        }
    }

    private func call(dishName: String, country: String, lang: String?, modelName: String,
                      tool: ExplainTool?) async throws -> Result {
        let urls = tool == .urlContext ? Self.wikipediaURLs(dishName: dishName, lang: lang) : []
        let tools: [GenerativeModel.Tool]? = switch tool {
        case .urlContext: [.urlContext()]
        case .googleSearch: [.googleSearch()]
        case nil: nil
        }
        var rung = acceptedRung[modelName] ?? 0
        while true {
            let step = Self.ladder[rung]
            let model = HybridRouter.firebaseAI.generativeModel(
                modelName: modelName,
                generationConfig: GenerationConfig(temperature: 0, responseMIMEType: "application/json",
                                                   responseSchema: Self.schema,
                                                   thinkingConfig: step.level.map { ThinkingConfig(thinkingLevel: $0) }),
                tools: tools,
                systemInstruction: ModelContent(role: "system", parts: Self.instructions),
                // gemini-4-hydrogen answered in 6 s on one run and timed out at 90 s on the next
                // (REST probe: 175 s), so 180 s bounds a stuck request without cutting a slow one.
                requestOptions: RequestOptions(timeout: 180))
            print("[Platecard] explain request: model=\(modelName) tool=\(tool?.rawValue ?? "none") thinking=\(step.name)")
            do {
                let response = try await model.generateContent(
                    Self.prompt(dishName: dishName, country: country, urls: urls))
                acceptedRung[modelName] = rung
                guard let recipe = Self.parse(response.text ?? "") else { throw PlatecardError.badModelOutput }
                let candidate = response.candidates.first
                let meta = candidate?.groundingMetadata
                let sources = tool == .urlContext ? Self.sources(from: candidate?.urlContextMetadata)
                    : Self.sources(from: meta)
                return Result(recipe: recipe, sources: sources,
                              searchQueries: meta?.webSearchQueries ?? [], tool: tool, model: modelName,
                              thinking: step.name)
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

    /// Pages URL context read successfully, titled by the page (the article name in the URL),
    /// allowlisted and without duplicates. A failed or off-list URL is never shown as a source.
    nonisolated static func sources(from meta: URLContextMetadata?) -> [GroundingSource] {
        sources(from: (meta?.urlMetadata ?? []).filter { $0.retrievalStatus == .success }.compactMap { m in
            m.retrievedURL.map { url in (title: pageTitle(url), url: url.absoluteString) }
        })
    }

    /// Web sources from Google Search grounding, in order, allowlisted and without duplicates.
    nonisolated static func sources(from meta: GroundingMetadata?) -> [GroundingSource] {
        sources(from: (meta?.groundingChunks ?? []).compactMap { chunk in
            chunk.web?.uri.map { (title: chunk.web?.title ?? chunk.web?.domain ?? $0, url: $0) }
        })
    }

    nonisolated private static func sources(from pairs: [(title: String, url: String)]) -> [GroundingSource] {
        var seen = Set<String>()
        return pairs.compactMap { p in
            guard DishDictionary.isAllowedSource(p.url), seen.insert(p.url).inserted else { return nil }
            return GroundingSource(title: p.title, url: p.url)
        }
    }

    /// "茶碗蒸し (Wikipedia)" from https://ja.wikipedia.org/wiki/%E8%8C%B6..., or the search term
    /// when the page is still the search page.
    nonisolated static func pageTitle(_ url: URL) -> String {
        let search = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
            .first { $0.name == "search" }?.value
        let name = search ?? url.lastPathComponent.removingPercentEncoding ?? url.lastPathComponent
        return "\(name.replacingOccurrences(of: "_", with: " ")) (Wikipedia)"
    }

    nonisolated static func isThinkingLevelError(_ error: Error) -> Bool {
        let s = String(describing: error).lowercased()
        return s.contains("thinking level") || s.contains("thinking_level") || s.contains("thinkinglevel")
    }

    nonisolated static func isQuotaError(_ error: Error) -> Bool {
        let s = String(describing: error)
        return s.contains("RESOURCE_EXHAUSTED") || s.contains("429")
    }

    /// Worth one retry on another model: quota spent (429) or a server-side failure (5xx).
    nonisolated static func isRetryableModelError(_ error: Error) -> Bool {
        let s = String(describing: error)
        return isQuotaError(error) || ["UNAVAILABLE", "INTERNAL", "DEADLINE_EXCEEDED", "500", "502", "503", "504"]
            .contains { s.contains($0) }
    }
}
