import CoreGraphics
import XCTest
@testable import Platecard

final class MenuLineParserTests: XCTestCase {
    private let headings = TestData.store.allHeadings()

    func testProbeOCRGivesTwelveDishes() throws {
        let raw = try TestData.fixtureText("ocr-ios27.2-sim.txt").split(separator: "\n").map(String.init)
        XCTAssertEqual(raw.count, 19)
        let lines = MenuLineParser.dishLines(from: raw, headings: headings)
        XCTAssertEqual(lines, [
            "揚げ出し豆腐", "鶏の唐揚げ", "海老天ぷら", "茶碗蒸し", "胡麻和え", "味噌ラーメン",
            "Gambas al ajillo", "Tortilla espanola", "Croquetas de jamon", "Pulpo a la gallega",
            "Ensalada con nueces", "Flan de huevo",
        ])
    }

    func testStripsPrices() {
        let got = MenuLineParser.dishLines(from: ["味噌ラーメン 950円", "Flan 4,50€", "Pulpo 14,00 €", "Burger $12", "Tea ¥800"],
                                           headings: [])
        XCTAssertEqual(got, ["味噌ラーメン", "Flan", "Pulpo", "Burger", "Tea"])
    }

    func testDropsPriceOnlyAndShortLines() {
        XCTAssertEqual(MenuLineParser.dishLines(from: ["580円", "9,50 €", "a", " ", "-"], headings: []), [])
    }

    func testDropsHeadingsCaseAndAccentInsensitive() {
        XCTAssertEqual(MenuLineParser.dishLines(from: ["MENU DEL DiA", "Menú del día", "お品書き", "Gazpacho"],
                                                headings: headings), ["Gazpacho"])
    }

    func testGroupsAPriceColumnOntoItsRow() {
        let f = [
            OCRFragment(text: "580円", box: CGRect(x: 0.8, y: 0.101, width: 0.1, height: 0.04)),
            OCRFragment(text: "揚げ出し豆腐", box: CGRect(x: 0.1, y: 0.1, width: 0.4, height: 0.05)),
            OCRFragment(text: "鶏の唐揚げ", box: CGRect(x: 0.1, y: 0.2, width: 0.4, height: 0.05)),
            OCRFragment(text: "680円", box: CGRect(x: 0.8, y: 0.205, width: 0.1, height: 0.04)),
        ]
        XCTAssertEqual(MenuLineParser.groupRows(f), ["揚げ出し豆腐 580円", "鶏の唐揚げ 680円"])
    }
}

final class RoutingPolicyTests: XCTestCase {
    private func inputs(device: Bool = true, deviceOn: Bool = true, cloud: Bool = true,
                        explainOn: Bool = true, online: Bool = true) -> RoutingInputs {
        RoutingInputs(onDeviceAvailable: device, onDeviceEnabled: deviceOn, cloudConfigured: cloud,
                      cloudExplainEnabled: explainOn, online: online)
    }

    func testOnDeviceFirst() {
        XCTAssertEqual(RoutingPolicy.matchRoute(inputs()), .onDevice)
        XCTAssertEqual(RoutingPolicy.matchRoute(inputs(online: false)), .onDevice, "on-device works offline")
    }

    func testCloudWhenNoOnDeviceModel() {
        XCTAssertEqual(RoutingPolicy.matchRoute(inputs(device: false)), .cloud)
        XCTAssertEqual(RoutingPolicy.matchRoute(inputs(deviceOn: false)), .cloud, "Remote Config kill switch")
    }

    func testRulesWhenNothingElse() {
        XCTAssertEqual(RoutingPolicy.matchRoute(inputs(device: false, online: false)), .rules)
        XCTAssertEqual(RoutingPolicy.matchRoute(inputs(device: false, cloud: false)), .rules)
    }

    func testExplainIsCloudOnly() {
        XCTAssertEqual(RoutingPolicy.explainRoute(inputs()), .cloud)
        XCTAssertNil(RoutingPolicy.explainRoute(inputs(online: false)))
        XCTAssertNil(RoutingPolicy.explainRoute(inputs(cloud: false)))
        XCTAssertNil(RoutingPolicy.explainRoute(inputs(explainOn: false)))
    }

    func testExplainDisabledReasonsArePlainEnglish() {
        XCTAssertNil(RoutingPolicy.explainUnavailableReason(inputs()))
        XCTAssertEqual(RoutingPolicy.explainUnavailableReason(inputs(online: false)), "Needs internet")
        XCTAssertEqual(RoutingPolicy.explainUnavailableReason(inputs(cloud: false)), "Cloud is not set up in this build")
        XCTAssertEqual(RoutingPolicy.explainUnavailableReason(inputs(explainOn: false)), "Turned off for now")
    }
}

final class MatchPromptTests: XCTestCase {
    private func item(_ line: String, _ ids: [String]) -> MatchPrompt.Item {
        MatchPrompt.Item(line: line, candidates: ids.compactMap { id in TestData.ja.dishes.first { $0.id == id } })
    }

    func testPromptListsLinesAndCandidates() {
        let p = MatchPrompt.prompt([item("えび天", ["ebi-tempura", "karaage"]), item("謎", [])])
        XCTAssertTrue(p.contains("1. \"えび天\""))
        XCTAssertTrue(p.contains("ebi-tempura:"))
        XCTAssertTrue(p.contains("(no candidates: answer unknown)"))
    }

    func testPromptNeverCarriesTheProfile() {
        // The prompt builder takes no profile at all; check nothing profile-like leaks in either.
        let p = MatchPrompt.prompt([item("えび天", ["ebi-tempura"])]) + MatchPrompt.instructions
        for word in ["severe", "my allerg", "profile", "I am allergic"] {
            XCTAssertFalse(p.lowercased().contains(word.lowercased()), word)
        }
    }

    func testAlignFillsMissingAndRejectsUnofferedIds() {
        let items = [item("a", ["karaage"]), item("b", ["ebi-tempura"]), item("c", ["goma-ae"])]
        let got = MatchPrompt.align([
            ModelLineMatch(dishId: "karaage", englishName: "fried chicken"),
            ModelLineMatch(dishId: "chawanmushi", englishName: "custard"),   // not offered for b
        ], to: items)
        XCTAssertEqual(got.map(\.dishId), ["karaage", "unknown", "unknown"])
        XCTAssertEqual(got[1].englishName, "custard")
    }

    func testAlignDropsExtras() {
        let got = MatchPrompt.align([ModelLineMatch(dishId: "karaage", englishName: "x"),
                                     ModelLineMatch(dishId: "karaage", englishName: "y")],
                                    to: [item("a", ["karaage"])])
        XCTAssertEqual(got.count, 1)
    }

    func testChunks() {
        XCTAssertEqual(MatchPrompt.chunks(Array(1...13), size: 6).map(\.count), [6, 6, 1])
        XCTAssertEqual(MatchPrompt.chunks([1, 2], size: 0).map(\.count), [1, 1], "size is clamped to 1")
        XCTAssertEqual(MatchPrompt.chunks([Int](), size: 6).count, 0)
    }
}

final class CopyTests: XCTestCase {
    func testVerdictCopySanitizerRejectsSafe() {
        let fallback = RemoteSettings.defaults.verdictCopyNone
        XCTAssertEqual(RemoteSettings.sanitizedVerdictCopy("Safe to eat"), fallback)
        XCTAssertEqual(RemoteSettings.sanitizedVerdictCopy("Looks fine"), fallback, "must tell the user to ask")
        XCTAssertEqual(RemoteSettings.sanitizedVerdictCopy("Nothing listed, still ask"), "Nothing listed, still ask")
    }

    func testDefaultsNeverSaySafe() {
        let d = RemoteSettings.defaults
        XCTAssertFalse(d.verdictCopyNone.lowercased().contains("safe"))
        XCTAssertTrue(d.verdictCopyNone.lowercased().contains("ask"))
        XCTAssertEqual(d.cloudModelName, "gemini-3.5-flash-lite")
        XCTAssertEqual(d.cloudModelFallback, "gemini-3.5-flash")
        XCTAssertEqual(d.chunkLines, MatchPrompt.defaultChunk)
    }

    /// The published Remote Config template (repo root) must match the in-app defaults exactly,
    /// so the app behaves the same whether or not the fetch succeeds.
    func testRemoteConfigTemplateMatchesInAppDefaults() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("remoteconfig.template.json")
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        let params = try XCTUnwrap(json?["parameters"] as? [String: [String: Any]])
        var published = params.compactMapValues { ($0["defaultValue"] as? [String: String])?["value"] }
        // The one web-only key (contract C): the web's live kill switch, ignored by the app.
        XCTAssertEqual(published.removeValue(forKey: "web_inference_mode"), "prefer_on_device")
        let expected = RemoteSettings.defaults.asDefaults.mapValues { v -> String in
            if let n = v as? NSNumber, CFGetTypeID(n) == CFBooleanGetTypeID() { return n.boolValue ? "true" : "false" }
            return "\(v)"
        }
        XCTAssertEqual(published, expected)
        XCTAssertEqual(Set(params.keys).subtracting(["web_inference_mode"]), Set(RemoteSettings.Key.allCases.map(\.rawValue)))
    }

    func testVerdictTitlesNeverSaySafe() {
        for v in Verdict.allCases {
            let t = v.title(noneCopy: RemoteSettings.defaults.verdictCopyNone).lowercased()
            XCTAssertFalse(t.contains("safe"), t)
        }
    }

    func testPackPhrasesNeverSaySafe() {
        // "safe" in English, "安全" in Japanese, "seguro" in Spanish.
        for pack in [TestData.ja, TestData.es] {
            let p = pack.phrases
            for s in [p.contains, p.sharedOil, p.without, p.yes, p.no, p.unsure] {
                for bad in ["safe", "安全", "seguro"] { XCTAssertFalse(s.lowercased().contains(bad), s) }
            }
        }
    }
}

final class StaffCardTests: XCTestCase {
    func testQuestionsAreInTheLocalLanguage() {
        let qs = StaffCard.questions(for: [.crustacean, .egg], phrases: TestData.ja.phrases, severe: false)
        XCTAssertEqual(qs.map(\.id), ["contains-crustacean", "contains-egg", "sharedOil-crustacean", "without-crustacean"])
        let shrimpWord = TestData.ja.phrases.allergenName(.crustacean)
        XCTAssertTrue(qs[0].local.contains(shrimpWord))
        XCTAssertFalse(qs.contains { $0.local.contains("{allergen}") })
    }

    func testSevereAsksSharedOilForEveryAllergen() {
        let qs = StaffCard.questions(for: [.crustacean, .egg, .fish], phrases: TestData.es.phrases, severe: true)
        XCTAssertEqual(qs.filter { $0.kind == .sharedOil }.count, 3)
    }

    func testAnswersReadBackInEnglish() {
        let q = StaffCard.questions(for: [.fish], phrases: TestData.ja.phrases, severe: false)[0]
        XCTAssertEqual(StaffCard.englishAnswer(q, .yes), "Yes, contains fish")
        XCTAssertTrue(StaffCard.englishAnswer(q, .unsure).contains("AVOID"), "unsure must not reassure")
        XCTAssertTrue(StaffCard.englishAnswer(q, .no).contains("careful"))
    }

    func testEmptyProfileGivesNoQuestions() {
        XCTAssertTrue(StaffCard.questions(for: [], phrases: TestData.ja.phrases, severe: true).isEmpty)
    }
}
