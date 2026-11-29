import Foundation

/// Builds the line-matching prompt (spec section 4: up to 6 lines, top 5 candidates each, about
/// 900 tokens, fits the 4,096-token on-device window). The prompt holds menu text and pack dish
/// names only: never the allergy profile.
enum MatchPrompt {
    static let instructions = """
    You match restaurant menu lines to dish ids. For each line, choose the id whose names best match \
    the line, or 'unknown'. Only use ids listed under that line. Never invent ids. Give a short English \
    name for the dish. Do not mention allergens. Return exactly one item per line, in the same order.
    """

    /// Default chunk size; Remote Config `chunk_lines` can lower it.
    static let defaultChunk = 6

    struct Item: Equatable, Sendable {
        let line: String
        let candidates: [PackDish]
    }

    static func prompt(_ items: [Item]) -> String {
        var out = "Menu lines and their candidate dishes:\n"
        for (i, item) in items.enumerated() {
            out += "\n\(i + 1). \"\(item.line)\"\n"
            if item.candidates.isEmpty {
                out += "   (no candidates: answer unknown)\n"
            }
            for d in item.candidates {
                out += "   - \(d.id): \(d.names.prefix(2).joined(separator: " / ")) | \(d.en)\n"
            }
        }
        return out
    }

    /// Aligns model output to the input lines. Missing items become "unknown"; extras are dropped;
    /// ids that were not offered for that line become "unknown" (the model may not invent dishes).
    static func align(_ matches: [ModelLineMatch], to items: [Item]) -> [ModelLineMatch] {
        items.enumerated().map { i, item in
            guard i < matches.count else { return ModelLineMatch(dishId: "unknown", englishName: "") }
            let m = matches[i]
            let offered = item.candidates.contains { $0.id == m.dishId }
            return offered ? m : ModelLineMatch(dishId: "unknown", englishName: m.englishName)
        }
    }

    static func chunks<T>(_ xs: [T], size: Int) -> [[T]] {
        let n = max(1, size)
        return stride(from: 0, to: xs.count, by: n).map { Array(xs[$0..<min($0 + n, xs.count)]) }
    }
}
