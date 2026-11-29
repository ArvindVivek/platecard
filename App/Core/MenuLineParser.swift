import CoreGraphics
import Foundation

/// One piece of recognized text with its box in normalized image coordinates (origin top-left, 0...1).
struct OCRFragment: Equatable, Sendable, Codable {
    let text: String
    let box: CGRect
}

/// Turns raw OCR output into dish lines: merges fragments that sit on the same row (a separate
/// price column on macOS), strips prices, and drops headings and price-only lines.
enum MenuLineParser {
    /// Fragments whose vertical centers differ by less than this fraction of the taller box are one row.
    /// 0.5 merged a right-aligned price column back onto its dish without joining neighboring rows.
    static let rowTolerance: CGFloat = 0.5

    static func groupRows(_ fragments: [OCRFragment]) -> [String] {
        let sorted = fragments.sorted { $0.box.midY < $1.box.midY }
        var rows: [[OCRFragment]] = []
        for f in sorted {
            if let last = rows.last?.last,
               abs(last.box.midY - f.box.midY) < rowTolerance * max(last.box.height, f.box.height) {
                rows[rows.count - 1].append(f)
            } else {
                rows.append([f])
            }
        }
        return rows.map { row in
            row.sorted { $0.box.minX < $1.box.minX }.map(\.text).joined(separator: " ")
        }
    }

    /// A price at the end of a line: "950円", "9,50 €", "€4.50", "$12", "¥800".
    private static let trailingPrice = #"\s*(?:[€$¥£]\s*)?\d{1,5}(?:[.,]\d{1,2})?\s*(?:円|€|eur|\$|¥)?\s*$"#
    private static let priceOnly = #"^[\s\d.,円€$¥£-]*$"#

    /// Cleans OCR lines into dish lines. `headings` come from the destination pack.
    static func dishLines(from rawLines: [String], headings: [String]) -> [String] {
        let headingSet = Set(headings.map { Normalizer.fold($0) })
        return rawLines.compactMap { raw in
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.range(of: priceOnly, options: .regularExpression) != nil { return nil }
            var line = trimmed
            if let r = line.range(of: trailingPrice, options: [.regularExpression, .caseInsensitive]) {
                line.removeSubrange(r)
            }
            line = line.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            guard line.count >= 2 else { return nil }
            if headingSet.contains(Normalizer.fold(line)) { return nil }
            return line
        }
    }
}
