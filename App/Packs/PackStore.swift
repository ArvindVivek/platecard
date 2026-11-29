import Foundation

/// Destination packs: the dish table plus the staff phrases. Bundled packs always work offline.
/// A newer copy fetched later (owner-run Firestore seed, see docs/build-plan.md) is cached in
/// Application Support and wins when its version is higher.
struct PackStore: Sendable {
    static let bundledIDs = ["ja", "es"]

    struct Summary: Identifiable, Equatable, Sendable {
        let id: String
        let country: String
        let version: Int
        let dishCount: Int
        let sizeKB: Int
    }

    let bundle: Bundle

    init(bundle: Bundle = .main) { self.bundle = bundle }

    func load(_ id: String) throws -> DestinationPack {
        if let cached = try? loadCached(id), let bundled = try? loadBundled(id), cached.version > bundled.version {
            return cached
        }
        return try loadBundled(id)
    }

    func loadBundled(_ id: String) throws -> DestinationPack {
        guard let url = bundle.url(forResource: id, withExtension: "json") else {
            throw PlatecardError.missingResource("\(id).json")
        }
        return try JSONDecoder().decode(DestinationPack.self, from: Data(contentsOf: url))
    }

    /// Headings from every bundled pack: menus abroad often mix languages ("お品書き", "MENU DEL DÍA").
    func allHeadings() -> [String] {
        Self.bundledIDs.flatMap { (try? loadBundled($0).headings) ?? [] }
    }

    func summaries() -> [Summary] {
        Self.bundledIDs.compactMap { id in
            guard let url = bundle.url(forResource: id, withExtension: "json"),
                  let data = try? Data(contentsOf: url),
                  let pack = try? JSONDecoder().decode(DestinationPack.self, from: data) else { return nil }
            return Summary(id: id, country: pack.country, version: pack.version,
                           dishCount: pack.dishes.count, sizeKB: max(1, data.count / 1024))
        }
    }

    // MARK: Cache for packs downloaded later

    private func cacheURL(_ id: String) throws -> URL {
        let dir = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                              appropriateFor: nil, create: true)
            .appendingPathComponent("packs", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("\(id).json")
    }

    private func loadCached(_ id: String) throws -> DestinationPack {
        try JSONDecoder().decode(DestinationPack.self, from: Data(contentsOf: cacheURL(id)))
    }

    func saveCached(_ pack: DestinationPack) throws {
        try JSONEncoder().encode(pack).write(to: cacheURL(pack.id), options: .atomic)
    }
}
