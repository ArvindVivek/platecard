import CoreGraphics
import Foundation
import Network
import Observation

/// App state and the per-scan pipeline: OCR -> rules pass (instant) -> model pass (streams in).
@MainActor @Observable
final class AppModel {
    // Profile: stored on this phone only, never sent anywhere.
    var profile: AllergyProfile = .empty { didSet { saveProfile() } }
    var hasOnboarded: Bool

    var packSummaries: [PackStore.Summary] = []
    var packID: String = "ja" {
        didSet { UserDefaults.standard.set(packID, forKey: "packID"); loadPack(); recheck() }
    }
    private(set) var pack: DestinationPack?
    private(set) var engine: VerdictEngine?

    // Scan state
    enum ScanState: Equatable { case idle, reading, done, failed(String) }
    var scanState: ScanState = .idle
    var rows: [LineResult] = []
    /// Row ids the model is still working on (each shows "Checking the name…", no layout jump).
    var refining: Set<UUID> = []
    /// What "Explain this dish" returned, by row id: the usual recipe, its Wikipedia sources,
    /// and whether another traveler's saved note from the shared dictionary is part of it.
    private(set) var explanations: [UUID: HybridRouter.Explanation] = [:]
    /// The dish lines of the menu on screen, kept so a change of dish list or allergies can
    /// re-check them without a new photo.
    private var lastLines: [String] = []

    var online = true
    var settings: RemoteSettings = .defaults
    let log = InferenceLog()
    let router: HybridRouter

    private let store = PackStore()
    private let reader = MenuReader()
    private let monitor = NWPathMonitor()
    private var table: AllergenTable?
    private var scanTask: Task<Void, Never>?

    init() {
        router = HybridRouter(log: log)
        hasOnboarded = UserDefaults.standard.bool(forKey: "hasOnboarded")
        if let data = UserDefaults.standard.data(forKey: "profile"),
           let p = try? JSONDecoder().decode(AllergyProfile.self, from: data) {
            profile = p
        }
        if let id = UserDefaults.standard.string(forKey: "packID"), PackStore.bundledIDs.contains(id) { packID = id }
        do { table = try AllergenTable.bundled() } catch { print("[Platecard] allergen table failed to load: \(error)") }
        packSummaries = store.summaries()
        loadPack()
        #if DEBUG
        applyDemoArgument()
        #endif
    }

    /// Screenshot hook (DEBUG only): `-PlatecardDemo <state>` sets the probe profile (fish,
    /// shellfish, egg) and opens that state, so captures need no taps. States that stop before a
    /// scan: onboarding, scan, reading, failed. States on the sample menu: results, filter, end,
    /// model, detail, ask, askhalf, explain, sources (a real Explain call), recipe (a canned
    /// Explain answer), nohit (a canned answer with none of the allergies), card, thanks, answers, picker, packs, sent. `tour` plays scan, results and
    /// a dish sheet in order, for the screen recording.
    private(set) var demo: String?
    /// `-PlatecardOffline YES` (DEBUG only): behave as if there is no network, to show the
    /// offline state on a simulator that shares the Mac's connection.
    private var forceOffline = false

    #if DEBUG
    private func applyDemoArgument() {
        forceOffline = UserDefaults.standard.bool(forKey: "PlatecardOffline")
        guard let d = UserDefaults.standard.string(forKey: "PlatecardDemo") else { return }
        demo = d
        profile = AllergyProfile(allergens: [.fish, .crustacean, .egg], severe: false)
        hasOnboarded = d != "onboarding"
    }

    /// The `recipe` demo state: what an Explain answer for assorted tempura looks like, merged
    /// through the same path as a real one, so the layout can be captured with no network call.
    /// `noHit` (the `nohit` state): a recipe that names none of the probe allergies, for the no-hit note.
    func showSampleRecipe(rowID: UUID, noHit: Bool = false) {
        guard let engine else { return }
        let sample = noHit ? HybridRouter.Explanation(
            englishName: "Matcha ice cream", ingredients: ["matcha", "milk", "cream", "sugar"], hidden: [],
            sources: [GroundingSource(title: "抹茶アイス (Wikipedia)",
                                      url: "https://ja.wikipedia.org/wiki/%E6%8A%B9%E8%8C%B6%E3%82%A2%E3%82%A4%E3%82%B9")],
            isCommunityNote: false) : HybridRouter.Explanation(
            englishName: "Assorted seasonal tempura",
            ingredients: ["shrimp", "seasonal vegetables", "wheat flour", "frying oil",
                          "egg in the batter", "bonito (fish) stock in the dipping sauce"],
            hidden: ["egg in the batter", "bonito (fish) stock in the dipping sauce"],
            sources: [GroundingSource(title: "天ぷら", url: "https://ja.wikipedia.org/wiki/%E5%A4%A9%E3%81%B7%E3%82%89"),
                      GroundingSource(title: "Tempura", url: "https://en.wikipedia.org/wiki/Tempura")],
            isCommunityNote: true)
        show(sample, rowID: rowID, engine: engine)
    }
    #endif

    func start() async {
        monitor.pathUpdateHandler = { [weak self] path in
            let satisfied = path.status == .satisfied
            Task { @MainActor in
                guard let self else { return }
                let up = satisfied && !self.forceOffline
                self.online = up
                self.router.online = up
                self.refreshRoute()
            }
        }
        monitor.start(queue: DispatchQueue(label: "platecard.network"))
        settings = await FirebaseBoot.fetchSettings()
        #if DEBUG
        // `-PlatecardForceCloud YES` turns the on-device model off for this launch only, so the
        // cloud route can be shown on a machine where the on-device model is available.
        if UserDefaults.standard.bool(forKey: "PlatecardForceCloud") {
            settings.onDeviceEnabled = false
            print("[Platecard] PlatecardForceCloud: on-device model off for this launch")
        }
        #endif
        router.settings = settings
        refreshRoute()
        print("[Platecard] route inputs: \(router.inputs) -> \(router.plannedMatchRoute); model: \(router.onDeviceAvailabilityDescription)")
        switch demo {
        case nil, "onboarding", "scan", "tour": break
        case "reading": scanState = .reading
        case "failed": scanState = .failed(Self.noTextMessage)
        default: scanSample()
        }
    }

    func finishOnboarding() {
        hasOnboarded = true
        UserDefaults.standard.set(true, forKey: "hasOnboarded")
    }

    private func saveProfile() {
        if let data = try? JSONEncoder().encode(profile) { UserDefaults.standard.set(data, forKey: "profile") }
    }

    private func loadPack() {
        do {
            let p = try store.load(packID)
            pack = p
            if let table { engine = VerdictEngine(table: table, pack: p) }
        } catch {
            print("[Platecard] pack \(packID) failed to load: \(error)")
            pack = nil
            engine = nil
        }
    }

    /// Stored (not computed) so the badge re-renders: the router's inputs include the on-device
    /// model's availability, which SwiftUI cannot observe. Refreshed on start and network changes.
    private(set) var badgeRoute: Route = .rules
    private func refreshRoute() { badgeRoute = router.plannedMatchRoute }

    // MARK: Scan

    /// Shown when a photo has no readable menu text. The first sentence is the headline.
    static let noTextMessage = "No menu text found in this photo. Try again closer, with less glare."

    func scan(image: CGImage) {
        scanTask?.cancel()
        rows = []
        refining = []
        explanations = [:]
        lastLines = []
        scanState = .reading
        scanTask = Task { await runScan(image) }
    }

    /// Checks the menu on screen again after the dish list or the allergies change, so no row
    /// keeps a verdict that was worked out for different allergies or another country's list.
    func recheck() {
        guard scanState == .done, let engine, !lastLines.isEmpty else { return }
        scanTask?.cancel()
        refining = []
        explanations = [:]
        rows = engine.evaluate(lines: lastLines, profile: profile)
        scanTask = Task { await refine(engine: engine) }
    }

    func scanSample() {
        guard let url = Bundle.main.url(forResource: "sample-menu", withExtension: "png"),
              let data = try? Data(contentsOf: url), let img = MenuReader.cgImage(from: data) else {
            scanState = .failed("The sample menu is missing from this build.")
            return
        }
        scan(image: img)
    }

    private func runScan(_ image: CGImage) async {
        guard let engine, pack != nil else {
            scanState = .failed("The dish list could not be opened. Pick a dish list and scan again.")
            return
        }
        let lines: [String]
        do {
            lines = try await reader.dishLines(in: image, headings: store.allHeadings())
        } catch {
            print("[Platecard] OCR failed: \(error)")
            scanState = .failed(Self.noTextMessage)
            return
        }
        guard !Task.isCancelled else { return }
        print("[Platecard] OCR \(lines.count) lines: \(lines.joined(separator: " | "))")
        if lines.isEmpty {
            scanState = .failed(Self.noTextMessage)
            return
        }
        // 1. Rules pass: instant verdicts on screen.
        lastLines = lines
        rows = engine.evaluate(lines: lines, profile: profile)
        scanState = .done
        // 2. Model pass on lines without an exact spelling match.
        await refine(engine: engine)
    }

    private func refine(engine: VerdictEngine) async {
        guard router.plannedMatchRoute != .rules else { return }
        // Only lines written in the pack's language; a Spanish line has no Japanese dish to match.
        let targets = rows.filter { row in
            engine.fits(row.raw) && (engine.matcher.match(row.raw)?.distance ?? 1) > 0
        }
        print("[Platecard] refine: \(targets.count) of \(rows.count) lines via \(router.plannedMatchRoute)")
        refining = Set(targets.map(\.id))
        for chunk in MatchPrompt.chunks(targets, size: settings.chunkLines) {
            guard !Task.isCancelled else { return }
            let items = chunk.map { MatchPrompt.Item(line: $0.raw, candidates: engine.matcher.candidates(for: $0.raw).map(\.dish)) }
            let out = await router.matchChunk(items)
            for (i, row) in chunk.enumerated() {
                refining.remove(row.id)
                guard let out, i < out.matches.count,
                      let idx = rows.firstIndex(where: { $0.id == row.id }) else { continue }
                rows[idx] = engine.merge(rows[idx], model: out.matches[i],
                                         candidates: items[i].candidates.map(\.id),
                                         route: out.route, profile: profile)
            }
        }
        refining = []
    }

    // MARK: Explain

    var explainDisabledReason: String? { RoutingPolicy.explainUnavailableReason(router.inputs) }

    func explain(rowID: UUID) async -> String? {
        guard let engine, let pack, let row = rows.first(where: { $0.id == rowID }) else { return nil }
        refining.insert(rowID)
        defer { refining.remove(rowID) }
        // Another traveler's saved note shows at once, while the fresh answer is on its way.
        if explanations[rowID] == nil, let note = await router.communityNote(dishName: row.raw, lang: pack.id) {
            show(note, rowID: rowID, engine: engine)
        }
        do {
            // The list id lets the router read the shared dish dictionary and save a fresh answer
            // to it; only the dish name and the country ever leave the phone.
            let fresh = try await router.explain(dishName: row.raw, country: pack.country, lang: pack.id)
            show(fresh, rowID: rowID, engine: engine)
            return nil
        } catch {
            print("[Platecard] explain failed: \(error)")
            return "Could not get a typical recipe right now. Ask the staff instead."
        }
    }

    /// A typical recipe can raise a verdict, never lower one (`mergeRecipe`).
    private func show(_ recipe: HybridRouter.Explanation, rowID: UUID, engine: VerdictEngine) {
        // The row may have gone while the call ran (a new scan, another dish list).
        guard let idx = rows.firstIndex(where: { $0.id == rowID }) else { return }
        // Sources are allowed Wikipedia pages only, so having one is what "per Wikipedia" means.
        var merged = engine.mergeRecipe(rows[idx], ingredients: recipe.ingredients, profile: profile,
                                        fromWikipedia: !recipe.sources.isEmpty)
        if merged.gloss == nil, let name = recipe.englishName { merged.gloss = name; merged.glossIsSuggested = true }
        rows[idx] = merged
        explanations[rowID] = recipe
    }
}
