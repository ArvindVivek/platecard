import Foundation
import XCTest
@testable import Platecard

/// Live checks against the real Firebase project. Skipped unless PLATECARD_LIVE=1 (pass it as
/// TEST_RUNNER_PLATECARD_LIVE=1 with TEST_RUNNER_FIRAAppCheckDebugToken=<token> to xcodebuild).
/// Each run prints one "[Platecard] explain result {...}" line to save as a fixture.
@MainActor
final class LiveCloudTests: XCTestCase {
    private var live: Bool { ProcessInfo.processInfo.environment["PLATECARD_LIVE"] == "1" }

    func testGroundedExplainThenDictionaryHit() async throws {
        try XCTSkipUnless(live, "set PLATECARD_LIVE=1 to call the real cloud")
        try XCTSkipUnless(FirebaseBoot.isConfigured, "needs the real GoogleService-Info.plist")
        // A dish not yet in the dictionary exercises the write; an existing doc is create-only.
        let dish = ProcessInfo.processInfo.environment["PLATECARD_LIVE_DISH"] ?? "茶碗蒸し"
        let lang = ProcessInfo.processInfo.environment["PLATECARD_LIVE_LANG"] ?? "ja"
        let country = lang == "ja" ? "Japan" : "Spain"

        let router = HybridRouter(log: InferenceLog())
        router.settings = await FirebaseBoot.fetchSettings()
        // Overrides the published Remote Config, to try a model before the template is published.
        if let model = ProcessInfo.processInfo.environment["PLATECARD_LIVE_MODEL"] { router.settings.cloudModelName = model }
        print("[Platecard] live models main=\(router.settings.cloudModelName) fallback=\(router.settings.cloudModelFallback)")
        router.dictionary = DishDictionaryStore.shared

        let first = try await router.explain(dishName: dish, country: country, lang: lang)
        print("[Platecard] live first explain isCommunityNote=\(first.isCommunityNote) "
              + "sources=\(first.sources.map(\.url)) ingredients=\(first.ingredients)")
        XCTAssertFalse(first.ingredients.isEmpty)
        XCTAssertNotNil(first.englishName, "a fresh cloud answer ran (a hit never suppresses the cloud)")

        // The save runs in the background after a cloud answer; poll until the shared doc reads back.
        var hit: DishDictionary.Entry?
        for _ in 0..<20 where hit == nil {
            try await Task.sleep(for: .milliseconds(500))
            hit = await DishDictionaryStore.shared.lookup(name: dish, lang: lang)
        }
        let entry = try XCTUnwrap(hit, "no dictionary read hit after the cloud explain")
        print("[Platecard] live dictionary read hit id=\(entry.id) platform=\(entry.platform) model=\(entry.model) "
              + "own=\(entry.isOwn)")

        let note = await router.communityNote(dishName: dish, lang: lang)
        XCTAssertNotNil(note, "the saved note is shown at once")
        XCTAssertEqual(note?.isCommunityNote, !entry.isOwn, "labeled only when another account saved it")
    }

    /// The six demo-menu lines the app sends to the cloud, checked against the recorded run.
    func testCloudMatchesTheSixDemoLines() async throws {
        try XCTSkipUnless(live, "set PLATECARD_LIVE=1 to call the real cloud")
        try XCTSkipUnless(FirebaseBoot.isConfigured, "needs the real GoogleService-Info.plist")
        let router = HybridRouter(log: InferenceLog())
        router.settings = await FirebaseBoot.fetchSettings()
        if let model = ProcessInfo.processInfo.environment["PLATECARD_LIVE_MODEL"] { router.settings.cloudModelName = model }
        router.settings.onDeviceEnabled = false
        let expected = try TestData.recordedMatches("app-match-demo-menu-cloud-gemini-4-hydrogen.json").items
        let engine = TestData.jaEngine
        let items = expected.map { MatchPrompt.Item(line: $0.line, candidates: engine.matcher.candidates(for: $0.line).map(\.dish)) }
        let start = Date()
        let result = await router.matchChunk(items)
        let out = try XCTUnwrap(result, "the cloud match returned nothing")
        print("[Platecard] live match on \(router.settings.cloudModelName) in \(Int(Date().timeIntervalSince(start) * 1000)) ms: "
              + out.matches.map { "\($0.dishId)/\($0.englishName)" }.joined(separator: ", "))
        XCTAssertEqual(out.route, .cloud)
        XCTAssertEqual(out.matches.map(\.dishId), expected.map(\.dishId))
    }
}
