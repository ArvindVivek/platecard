// Parity oracle: runs the real Swift engine (platecard/App/Core) on macOS and prints the answers.
// Usage: harness <Resources dir> <in.json> <out.json>
import CoreGraphics
import CryptoKit
import Foundation

let args = CommandLine.arguments
let res = URL(fileURLWithPath: args[1])
let table = try AllergenTable.load(from: Data(contentsOf: res.appendingPathComponent("allergens.json")))
func pack(_ id: String) throws -> DestinationPack {
    try JSONDecoder().decode(DestinationPack.self, from: Data(contentsOf: res.appendingPathComponent("Packs/\(id).json")))
}
let packs = ["ja": try pack("ja"), "es": try pack("es")]
let engines = packs.mapValues { VerdictEngine(table: table, pack: $0) }
let allHeadings = ["ja", "es"].flatMap { packs[$0]!.headings }

let input = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: args[2]))) as! [String: Any]

func verdictName(_ v: Verdict) -> String {
    switch v { case .avoid: "avoid"; case .ask: "ask"; case .noneListed: "noneListed" }
}
func reasonsJSON(_ rs: [Reason]) -> [[String: Any]] {
    rs.map { ["allergen": $0.allergen.map { $0.rawValue as Any } ?? NSNull(), "source": $0.source.rawValue, "evidence": $0.evidence] }
}
func profileOf(_ p: [String: Any]) -> AllergyProfile {
    AllergyProfile(allergens: Set((p["allergens"] as! [String]).map { AllergenID(rawValue: $0)! }), severe: p["severe"] as! Bool)
}

var out: [String: Any] = [:]

out["cases"] = (input["cases"] as! [[String: Any]]).map { c -> [String: Any] in
    let line = c["line"] as! String
    let packId = c["pack"] as! String
    let r = engines[packId]!.evaluate(line: line, profile: profileOf(c["profile"] as! [String: Any]))
    var o = c
    o["expectedVerdict"] = verdictName(r.verdict)
    o["expectedReasons"] = reasonsJSON(r.reasons)
    o["expectedDishId"] = r.dish?.id ?? NSNull()
    o["expectedGloss"] = r.gloss ?? NSNull()
    return o
}

out["merges"] = (input["merges"] as? [[String: Any]] ?? []).map { c -> [String: Any] in
    let line = c["line"] as! String
    let e = engines[c["pack"] as! String]!
    let p = profileOf(c["profile"] as! [String: Any])
    let rules = e.evaluate(line: line, profile: p)
    var o = c
    let m: LineResult
    if let ingredients = c["recipe"] as? [String] {
        m = e.mergeRecipe(rules, ingredients: ingredients, profile: p, fromWikipedia: c["fromWikipedia"] as? Bool ?? false)
    } else {
        let candidates = (c["candidates"] as? [String]) ?? e.matcher.candidates(for: line).map(\.dish.id)
        o["candidates"] = candidates
        m = e.merge(rules, model: ModelLineMatch(dishId: c["dishId"] as! String, englishName: c["englishName"] as? String ?? ""),
                    candidates: candidates, route: .onDevice, profile: p)
    }
    o["expectedVerdict"] = verdictName(m.verdict)
    o["expectedReasons"] = reasonsJSON(m.reasons)
    o["expectedDishId"] = m.dish?.id ?? NSNull()
    o["expectedGloss"] = m.gloss ?? NSNull()
    o["expectedGlossIsSuggested"] = m.glossIsSuggested
    return o
}

out["fold"] = (input["fold"] as! [String]).map { ["input": $0, "folded": Normalizer.fold($0), "isCJK": Normalizer.isCJK($0)] }

out["dishKeys"] = (input["dishKeys"] as! [[String: String]]).map { d -> [String: String] in
    let digest = SHA256.hash(data: Data(Normalizer.fold(d["name"]!).utf8))
    let hex = digest.map { String(format: "%02x", $0) }.joined()
    return ["name": d["name"]!, "lang": d["lang"]!, "id": "\(d["lang"]!)_\(hex)"]
}

out["parser"] = (input["parser"] as! [[String: Any]]).map { p -> [String: Any] in
    let raw = p["raw"] as! [String]
    let headings = (p["headings"] as? String) == "all" ? allHeadings : []
    var o = p
    o["expected"] = MenuLineParser.dishLines(from: raw, headings: headings)
    return o
}

out["candidates"] = (input["candidates"] as! [[String: String]]).map { c -> [String: Any] in
    let e = engines[c["pack"]!]!
    let cs = e.matcher.candidates(for: c["line"]!)
    return ["line": c["line"]!, "pack": c["pack"]!,
            "expected": cs.map { ["id": $0.dish.id, "distance": $0.distance] },
            "match": e.matcher.match(c["line"]!)?.dish.id ?? NSNull()]
}

let data = try JSONSerialization.data(withJSONObject: out, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
try data.write(to: URL(fileURLWithPath: args[3]))
print("ok", (out["cases"] as! [Any]).count, "cases")
