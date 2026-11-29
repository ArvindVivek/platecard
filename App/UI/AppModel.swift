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
    var packID: String = "ja" { didSet { UserDefaults.standard.set(packID, forKey: "packID"); loadPack() } }
    private(set) var pack: DestinationPack?
    private(set) var engine: VerdictEngine?

    // Scan state
    enum ScanState: Equatable { case idle, reading, done, failed(String) }
    var scanState: ScanState = .idle
    var rows: [LineResult] = []
    /// Row ids the model is still working on (each shows a small spinner, no layout jump).
    var refining: Set<UUID> = []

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

    /// Screenshot hook (DEBUG only): `-PlatecardDemo onboarding|results|end|model|detail|card` sets the probe
    /// profile (fish, shellfish, egg) and opens that screen, so captures need no taps.
    private(set) var demo: String?

    #if DEBUG
    private func applyDemoArgument() {
        guard let d = UserDefaults.standard.string(forKey: "PlatecardDemo") else { return }
        demo = d
        profile = AllergyProfile(allergens: [.fish, .crustacean, .egg], severe: false)
        hasOnboarded = d != "onboarding"
    }
    #endif

    func start() async {
        monitor.pathUpdateHandler = { [weak self] path in
            let up = path.status == .satisfied
            Task { @MainActor in
                self?.online = up
                self?.router.online = up
                self?.refreshRoute()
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
        if let demo, demo != "onboarding" { scanSample() }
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

    func scan(image: CGImage) {
        scanTask?.cancel()
        rows = []
        refining = []
        scanState = .reading
        scanTask = Task { await runScan(image) }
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
        guard let engine, let pack else {
            scanState = .failed("The \(packID.uppercased()) dish list could not be opened.")
            return
        }
        let lines: [String]
        do {
            lines = try await reader.dishLines(in: image, headings: store.allHeadings())
        } catch {
            print("[Platecard] OCR failed: \(error)")
            scanState = .failed("Could not read text in this photo. Try a sharper, flatter photo.")
            return
        }
        guard !Task.isCancelled else { return }
        print("[Platecard] OCR \(lines.count) lines: \(lines.joined(separator: " | "))")
        if lines.isEmpty {
            scanState = .failed("No dish names found. Try a closer photo of the menu.")
            return
        }
        // 1. Rules pass: instant verdicts on screen.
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
        guard let engine, let pack, let idx = rows.firstIndex(where: { $0.id == rowID }) else { return nil }
        refining.insert(rowID)
        defer { refining.remove(rowID) }
        do {
            let e = try await router.explain(dishName: rows[idx].raw, country: pack.country)
            var merged = engine.mergeRecipe(rows[idx], ingredients: e.ingredients, profile: profile)
            if merged.gloss == nil { merged.gloss = e.englishName; merged.glossIsSuggested = true }
            rows[idx] = merged
            return nil
        } catch {
            print("[Platecard] explain failed: \(error)")
            return "Could not get a typical recipe right now. Ask the staff instead."
        }
    }
}
