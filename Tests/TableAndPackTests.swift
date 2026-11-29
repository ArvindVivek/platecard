import UIKit
import XCTest
@testable import Platecard

final class NormalizerTests: XCTestCase {
    func testFoldsAccentsAndCase() {
        XCTAssertEqual(Normalizer.fold("Jamón IBÉRICO"), "jamon iberico")
        XCTAssertEqual(Normalizer.fold("Tortilla española"), "tortilla espanola")
    }

    func testKatakanaBecomesHiragana() {
        XCTAssertEqual(Normalizer.fold("エビ"), Normalizer.fold("えび"))
    }

    func testHalfWidthKatakanaFolds() {
        XCTAssertEqual(Normalizer.fold("ｴﾋﾞ"), Normalizer.fold("えび"))
    }

    func testJapaneseVoicingMarksSurvive() {
        // ご (go) and こ (ko) are different words; stripping the dakuten would merge them.
        XCTAssertNotEqual(Normalizer.fold("ごま"), Normalizer.fold("こま"))
    }

    func testDetectsCJK() {
        XCTAssertTrue(Normalizer.isCJK("海老天ぷら"))
        XCTAssertFalse(Normalizer.isCJK("Gambas al ajillo"))
    }
}

final class AllergenTableTests: XCTestCase {
    func testTableLoadsWithAllThreeLanguages() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "allergens", withExtension: "json"))
        let file = try JSONDecoder().decode(AllergenTableFile.self, from: Data(contentsOf: url))
        let langs = Set(file.terms.map(\.lang))
        XCTAssertEqual(langs, ["ja", "es", "en"])
        XCTAssertGreaterThan(file.terms.count, 500)
    }

    func testEveryTermMapsToAnAllergenAndHasEnglish() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "allergens", withExtension: "json"))
        let file = try JSONDecoder().decode(AllergenTableFile.self, from: Data(contentsOf: url))
        for t in file.terms {
            XCTAssertFalse(t.allergens.isEmpty, "\(t.term) maps to no allergen")
            XCTAssertFalse(t.en.isEmpty, "\(t.term) has no English meaning")
            XCTAssertFalse(t.term.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    func testJapaneseTermsAreSubstringMatched() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "allergens", withExtension: "json"))
        let file = try JSONDecoder().decode(AllergenTableFile.self, from: Data(contentsOf: url))
        for t in file.terms where t.lang == "ja" {
            XCTAssertFalse(t.wordBoundary, "\(t.term): Japanese has no spaces, so word boundaries never match")
        }
    }

    func testScanFindsShrimpInJapanese() {
        let hits = TestData.table.scan("海老天ぷら")
        XCTAssertTrue(hits.contains { $0.entry.allergens.contains(.crustacean) && $0.entry.strength == .direct })
    }

    func testScanFindsEggInSpanish() {
        let hits = TestData.table.scan("Flan de huevo")
        XCTAssertTrue(hits.contains { $0.entry.allergens.contains(.egg) })
    }

    func testWordBoundaryStopsPartialSpanishHits() {
        // "huevo" must not fire inside an unrelated longer word.
        let hits = TestData.table.scan("huevones")
        XCTAssertFalse(hits.contains { $0.entry.term == "huevo" })
    }
}

final class PackTests: XCTestCase {
    func testBothPacksLoadWithForty() {
        XCTAssertEqual(TestData.ja.dishes.count, 40)
        XCTAssertEqual(TestData.es.dishes.count, 40)
        XCTAssertEqual(TestData.ja.country, "Japan")
        XCTAssertEqual(TestData.es.country, "Spain")
    }

    func testDishIdsAreUnique() {
        for pack in [TestData.ja, TestData.es] {
            let ids = pack.dishes.map(\.id)
            XCTAssertEqual(ids.count, Set(ids).count, "duplicate dish id in \(pack.id)")
        }
    }

    func testEveryPhraseTemplateHasThePlaceholder() {
        for pack in [TestData.ja, TestData.es] {
            for t in [pack.phrases.contains, pack.phrases.sharedOil, pack.phrases.without] {
                XCTAssertTrue(t.contains("{allergen}"), "\(pack.id): \(t)")
            }
        }
    }

    func testEveryAllergenHasALocalName() {
        for pack in [TestData.ja, TestData.es] {
            for a in AllergenID.allCases {
                XCTAssertNotNil(pack.phrases.allergenNames[a.rawValue], "\(pack.id) lacks \(a.rawValue)")
            }
        }
    }

    func testOftenAllergensAreExplained() {
        for pack in [TestData.ja, TestData.es] {
            for d in pack.dishes where !d.often.isEmpty {
                XCTAssertFalse(d.noteEn.isEmpty, "\(d.id) has often-allergens but no note")
            }
        }
    }

    func testSummariesListBothPacks() {
        let s = TestData.store.summaries()
        XCTAssertEqual(s.map(\.id), ["ja", "es"])
        XCTAssertTrue(s.allSatisfy { $0.sizeKB >= 1 && $0.dishCount == 40 })
    }

    func testAllHeadingsMixLanguages() {
        let h = TestData.store.allHeadings()
        XCTAssertTrue(h.contains("お品書き"))
        XCTAssertTrue(h.contains("menu del dia") || h.contains("menú del día"))
    }
}

final class AllergenSymbolTests: XCTestCase {
    /// Every tile icon must exist on this OS; a missing name renders as a blank tile.
    func testEverySymbolExists() {
        for a in AllergenID.allCases {
            guard let s = a.symbol else { continue }
            XCTAssertNotNil(UIImage(systemName: s), "\(a) uses missing symbol \(s)")
        }
    }

    /// Only literal food pictures; everything else is a text-only tile.
    func testOnlyLiteralSymbols() {
        XCTAssertEqual(AllergenID.allCases.compactMap(\.symbol).sorted(), ["fish", "wineglass"])
        XCTAssertNil(AllergenID.crustacean.symbol)
    }
}
