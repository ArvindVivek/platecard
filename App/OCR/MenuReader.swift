import CoreGraphics
import Foundation
import ImageIO
import Vision

/// Reads menu text on the device with Vision (no network). Proven in the iOS 27.2 Simulator:
/// 19 of 19 lines from the sample menu, Japanese dish names exact (fixtures/ocr-ios27.2-sim.txt).
struct MenuReader: Sendable {
    /// Japanese and Spanish packs ship today; English catches bilingual menus.
    static let languages = ["ja-JP", "es-ES", "en-US"]

    func fragments(in image: CGImage) async throws -> [OCRFragment] {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = Self.languages.map { Locale.Language(identifier: $0) }
        request.usesLanguageCorrection = true
        let observations = try await request.perform(on: image)
        return observations.compactMap { obs in
            guard let text = obs.topCandidates(1).first?.string else { return nil }
            let b = obs.boundingBox
            // Vision boxes start bottom-left; the parser expects top-left.
            let box = CGRect(x: b.origin.x, y: 1 - b.origin.y - b.height, width: b.width, height: b.height)
            return OCRFragment(text: text, box: box)
        }
    }

    /// OCR plus row grouping plus cleaning: the dish lines the verdict engine sees.
    func dishLines(in image: CGImage, headings: [String]) async throws -> [String] {
        let rows = MenuLineParser.groupRows(try await fragments(in: image))
        return MenuLineParser.dishLines(from: rows, headings: headings)
    }

    static func cgImage(from data: Data) -> CGImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }
}
