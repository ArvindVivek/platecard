import Foundation

/// Matches a menu line to pack dishes by spelling. Absorbs OCR slips such as "jamon" or "esparola".
struct FuzzyMatcher: Sendable {
    struct Candidate: Equatable, Sendable {
        let dish: PackDish
        /// 0 is an exact match; a match needs `distance <= threshold`.
        let distance: Double
    }

    /// Normalized edit distance accepted as a spelling match (spec section 4: ≤ 0.25).
    /// 0.25 lets one slip through in every four characters; tighter missed "esparola", looser
    /// started matching different dishes that share a word.
    static let threshold = 0.25

    private struct Name: Sendable { let dish: PackDish; let folded: String }
    private let names: [Name]

    init(pack: DestinationPack) {
        var all: [Name] = []
        for dish in pack.dishes {
            let spellings = dish.names + [dish.romaji].compactMap { $0 }
            for s in spellings {
                let f = Normalizer.fold(s)
                if !f.isEmpty { all.append(Name(dish: dish, folded: f)) }
            }
        }
        names = all
    }

    /// Candidates sorted best first, one per dish.
    func candidates(for line: String, limit: Int = 5) -> [Candidate] {
        let folded = Normalizer.fold(line)
        guard !folded.isEmpty else { return [] }
        var best: [String: Candidate] = [:]
        for n in names {
            let d = Self.distance(line: folded, name: n.folded)
            if let old = best[n.dish.id], old.distance <= d { continue }
            best[n.dish.id] = Candidate(dish: n.dish, distance: d)
        }
        return best.values
            .sorted { $0.distance == $1.distance ? $0.dish.id < $1.dish.id : $0.distance < $1.distance }
            .prefix(limit)
            .map { $0 }
    }

    /// Best spelling match within the threshold, if any.
    func match(_ line: String) -> Candidate? {
        guard let top = candidates(for: line, limit: 1).first, top.distance <= Self.threshold else { return nil }
        return top
    }

    /// Normalized distance between a folded menu line and a folded dish name. A name that appears
    /// whole inside the line ("gambas al ajillo" in "gambas al ajillo con pan") scores by how much
    /// of the line it covers, so longer names win over short ones.
    static func distance(line: String, name: String) -> Double {
        if line == name { return 0 }
        if contains(line: line, name: name) {
            let coverage = Double(name.count) / Double(max(line.count, 1))
            return 0.2 * (1 - coverage)
        }
        let a = Array(line), b = Array(name)
        return Double(levenshtein(a, b)) / Double(max(a.count, b.count))
    }

    private static func contains(line: String, name: String) -> Bool {
        if Normalizer.isCJK(name) {
            return name.count >= 2 && line.contains(name)
        }
        let paddedLine = " " + AllergenTable.wordSpaced(line) + " "
        let paddedName = " " + AllergenTable.wordSpaced(name) + " "
        return name.count >= 4 && paddedLine.contains(paddedName)
    }

    static func levenshtein(_ a: [Character], _ b: [Character]) -> Int {
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var prev = Array(0...b.count)
        var cur = [Int](repeating: 0, count: b.count + 1)
        for i in 1...a.count {
            cur[0] = i
            for j in 1...b.count {
                cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
            }
            swap(&prev, &cur)
        }
        return prev[b.count]
    }
}
