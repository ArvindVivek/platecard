import Foundation
import Observation

/// Every model call appends one event. It feeds the route badge and the What-was-sent sheet.
@MainActor @Observable
final class InferenceLog {
    private(set) var events: [InferenceEvent] = []

    /// The last route actually used: what the badge shows.
    var lastRoute: Route? { events.last?.route }

    func append(_ e: InferenceEvent) { events.append(e) }

    var cloudEvents: [InferenceEvent] { events.filter { $0.route == .cloud } }
}
